# Etapa 16 — Argo CD local e External Secrets Operator

## Objetivo

Registrar o Management no Argo CD central e os clusters PCI e Non-PCI no Argo CD da Spoke.

## O que será feito

Vamos configurar o Management como destino do Argo CD central e instalar nele o Argo CD local e o ESO, sem entregar workloads nesta etapa.

- `uat_connect` valida o destino e `uat_ready` confirma a stack anterior.
- O operador aplica o RBAC inicial e o NodePool pequeno no Management. É o bootstrap da autorização; Argo CD e ESO são entregues por GitOps. O Hub atualiza os projetos e reaplica o ConfigMap da Etapa 01 para atender também a instalações anteriores. O cadastro do Management limita o cache aos namespaces autorizados.
- A CloudFormation configura Pod Identity no Management e uma Access Entry por destino. A instalação do Argo CD local vem depois, já com identidade para o controller e o servidor.
- `uat_application` sincroniza os charts fixados. Ao final, o script lê os dois destinos do Bridge, confirma os metadados e a CA no EKS e aplica os registros declarativos no Argo CD local.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/argocd-local.sh
uat_connect 16
uat_ready contoso-bank-uat-eks
uat_management apply -f foundation/stacks/eks/manifests/management-addons-rbac.yaml
uat_management apply -f foundation/stacks/eks/manifests/small-nodepool.yaml
repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')"
sed "s|HUB_EKS_ARN|$hub_arn|g" workflow-plane/argocd/hub/bootstrap/projects.yaml | hub apply -f -
hub apply --server-side --field-manager=platform-poc-bootstrap -f workflow-plane/argocd/hub/bootstrap/argocd-cm.yaml
uat_register_management "$repository"
uat_argocd_local_identity
uat_application uat-argocd 10.17.0
uat_application uat-eso 2.15.0
hub -n argocd wait application/uat-argocd application/uat-eso --for=jsonpath='{.status.health.status}'=Healthy --timeout=15m
uat_argocd_local_clusters
```

## Preparar a entrada padrão dos três clusters, sem publicar serviços

A etapa instala a classe compartilhada do EKS Auto Mode em Management, PCI e Non-PCI. Um `GatewayClass` não aloca balanceador nem abre tráfego: isso só acontece quando um recurso `Gateway` usa a classe. Faturas, Ping e os serviços do Management continuam sem publicação por padrão.

O mesmo operador UAT usado no bootstrap precisa de `eks:DescribeCluster`, `eks:UpdateClusterConfig` e `eks:DescribeUpdate` nos três clusters da UAT, além da Access Entry administrativa já configurada para aplicar e conferir recursos de cluster. Não assuma a role de execução Terraform nem amplie os acessos do Argo CD. PCI e Non-PCI continuam privados e são acessados pelo relay autenticado já usado no Lab 22. A configuração de Gateway API é habilitada somente quando ausente, sem assumir a propriedade de CRDs previamente instalados. CRDs externos precisam servir a API v1. Se já estiver habilitada, a etapa só verifica os CRDs e a classe.

<!-- make:up -->
```bash
source labs/workload-private.sh
source labs/uat-gateway-baseline.sh
uat_gateway_install management
uat_gateway_install pci
uat_gateway_install nonpci
```

## Por que fizemos assim

O Hub usa a conectividade gerenciada da capability para alcançar apenas o Management da Spoke. O Argo CD local usa a rede privada da VPC para chegar às APIs PCI e Non-PCI em HTTPS, assumindo uma role por destino. O Parameter Store publica metadados, não credenciais; o Argo CD reconhece os destinos pelos [Secrets nativos de cluster](https://argo-cd.readthedocs.io/en/stable/operator-manual/declarative-setup/#clusters), sem `argocd cluster add`. O ESO permanece em `external-secrets` para consumir os outros metadados na etapa seguinte.

## Resultado esperado

As Applications `uat-argocd` e `uat-eso` estão `Synced` e `Healthy` no Hub. No Management, o Argo CD local recebeu o cadastro de `contoso-bank-uat-pci` e `contoso-bank-uat-nonpci`. Nos três clusters UAT, a classe `eks-auto-alb` deve estar `Accepted`, sem um ALB novo. O registro não prova sincronização: o RBAC e os workloads de cada destino entram no [Lab 22](22-uat-faturas.md). O consumo de metadados pelo ESO segue no [Lab 17](17-uat-bridge.md).

## O que observar

Se a Application ficar em `Unknown` com `ComparisonError` ao listar `LimitRange` ou `StorageVersionMigration`, confira o [cadastro](../workflow-plane/argocd/hub/bootstrap/uat.yaml) e o [ConfigMap do Hub](../workflow-plane/argocd/hub/bootstrap/argocd-cm.yaml). A [capability](https://docs.aws.amazon.com/eks/latest/userguide/argocd-configure-settings.html) usa `resource.respectRBAC: normal`. O [registro do cluster](https://argo-cd.readthedocs.io/en/stable/operator-manual/declarative-setup/#clusters) limita as consultas a `argocd` e `external-secrets`. O campo `clusterResources` mantém os CRDs dos charts no escopo. O AppProject permite apenas CRDs no nível de cluster. O cadastro inclui `observability` quando o RoleBinding da Etapa 26 já existe.

Se falhar na instalação, conferir a Access Entry da capability e os bindings no Management. Se falhar no registro local, conferir a leitura dos parâmetros SSM, a Access Entry de cada destino e a associação de Pod Identity. O operador usa o perfil UAT já conferido e precisa de autorização para criar a stack de identidade e ler os metadados de EKS e SSM.

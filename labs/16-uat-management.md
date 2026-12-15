# Etapa 16 — Argo CD local e External Secrets Operator

## Objetivo

Registrar o Management no Argo CD central e os clusters PCI e Non-PCI no Argo CD da Spoke.

## O que será feito

Vamos configurar o Management como destino do Argo CD central e instalar nele o Argo CD local e o ESO, sem entregar workloads nesta etapa.

- `uat_connect` valida o destino e `uat_ready` confirma a stack anterior.
- O operador aplica o RBAC inicial e o NodePool pequeno no Management. É o bootstrap da autorização; Argo CD e ESO são entregues por GitOps. Os outros dois `apply` atualizam os projetos do Hub e registram o ARN e o repositório do Management.
- A CloudFormation configura Pod Identity no Management e uma Access Entry por destino. A instalação do Argo CD local vem depois, já com identidade para o controller e o servidor.
- `uat_application` sincroniza os charts fixados. Ao final, o script lê os dois destinos do Bridge, confirma os metadados e a CA no EKS e aplica os registros declarativos no Argo CD local.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/argocd-local.sh
uat_connect 16
uat_ready entity-a-uat-eks
uat_management apply -f foundation/stacks/eks/manifests/management-addons-rbac.yaml
uat_management apply -f foundation/stacks/eks/manifests/small-nodepool.yaml
repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')"
sed "s|HUB_EKS_ARN|$hub_arn|g" workflow-plane/argocd/hub/bootstrap/projects.yaml | hub apply -f -
sed -e "s|MANAGEMENT_EKS_ARN|$management_arn|g" -e "s|GIT_REPOSITORY|$repository|g" \
  workflow-plane/argocd/hub/bootstrap/uat.yaml | hub apply -f -
uat_argocd_local_identity
uat_application uat-argocd 10.17.0
uat_application uat-eso 2.15.0
hub -n argocd wait application/uat-argocd application/uat-eso --for=jsonpath='{.status.health.status}'=Healthy --timeout=15m
uat_argocd_local_clusters
```

## Por que fizemos assim

O Hub usa a conectividade gerenciada da capability para alcançar apenas o Management da Spoke. O Argo CD local usa a rede privada da VPC para chegar às APIs PCI e Non-PCI em HTTPS, assumindo uma role por destino. O Parameter Store publica metadados, não credenciais; o Argo CD reconhece os destinos pelos [Secrets nativos de cluster](https://argo-cd.readthedocs.io/en/stable/operator-manual/declarative-setup/#clusters), sem `argocd cluster add`. O ESO permanece em `external-secrets` para consumir os outros metadados na etapa seguinte.

## Resultado esperado

As Applications `uat-argocd` e `uat-eso` estão `Synced` e `Healthy` no Hub. No Management, o Argo CD local recebeu o cadastro de `entity-a-uat-pci` e `entity-a-uat-nonpci`. O registro não prova sincronização: o RBAC e os workloads de cada destino entram no [Lab 22](22-uat-faturas.md). O consumo de metadados pelo ESO segue no [Lab 17](17-uat-bridge.md).

## O que observar

Se falhar na instalação, conferir a Access Entry da capability e os bindings no Management. Se falhar no registro local, conferir a leitura dos parâmetros SSM, a Access Entry de cada destino e a associação de Pod Identity. O operador usa o perfil UAT já conferido e precisa de autorização para criar a stack de identidade e ler os metadados de EKS e SSM.

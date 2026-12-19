# Etapa 22 — Helm: Faturas no PCI e Ping no Non-PCI

[← Aurora](21-uat-database.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

O Argo CD local da Spoke, no Management, renderiza dois charts Helm versionados neste repositório e sincroniza seus manifests: **Faturas** no EKS PCI e **Ping** no EKS Non-PCI. O Argo CD central do Hub não sincroniza nesses clusters. O Argo CD local reconcilia os objetos Kubernetes; Helm só renderiza os manifests. Terraform continua responsável pela infraestrutura AWS.

## O que será feito

- O [Lab 16](16-uat-management.md) registra os dois clusters no Argo local. Nesta etapa, o operador prepara os namespaces, o RBAC e o NodePool pequeno usando um relay temporário no Management para acessar as APIs privadas. O [relay](workload-private.sh) não recebe credenciais AWS. A sonda de prontidão espera a porta TCP 8443 entrar em escuta no loopback do Pod antes de abrir o port-forward. Se o Pod não ficar pronto, confira os eventos no namespace `default` do Management e a condição da sonda.
- Os charts vivem em `data-plane/contoso-bank/domains/<domínio>/uat/application/chart/`. O Argo CD renderiza os charts e reaplica o estado declarado. Não se usa `helm install` nas estações nem se instala Crossplane no caminho ativo.
- O Argo local sincroniza o chart de Ping no namespace `ping`, sem S3, banco ou Pod Identity. No PCI, sincroniza primeiro o ESO e depois o chart de Faturas, incluindo os manifests do Bridge. Os charts geram os Deployments e Services e, no PCI, o ServiceAccount `faturas`. O helper existente de identidades AWS continua separado.
- O ESO do PCI materializa apenas os metadados de S3 e Aurora publicados pelo GitOps Bridge em `faturas-runtime`. A identidade do pod de Faturas lê a credencial no Secrets Manager e acessa o bucket privado. A conexão PostgreSQL usa TLS `verify-full`.
- Ambos os serviços são ClusterIP. A Etapa 22 não cria Ingress nem LoadBalancer; para abrir os sites por HTTPS durante o teste, veja [a publicação opcional por ALB](apoio/spoke-apps-alb.md). A classificação PCI é parte do cenário didático, não uma certificação. Use apenas dados fictícios.

### Subir

Conclua as etapas 13 a 21 que constam no Make. Revise custos, conta, região e aprovações. A receita aceita uma Spoke nova ou uma execução Helm já gerenciada pelas mesmas Applications. Se o check encontrar uma entrega anterior (Crossplane ou Kustomize) ou objetos sem o owner esperado, ele para sem adotar ou excluir nada. Em um lab usado em outra revisão, revise e autorize o teardown específico de aplicações na revisão que instalou o workload, com o reconciliador antigo em execução. Confirme a remoção das Applications e dos seus recursos antes de retomar, sem remover namespaces, outros workloads ou dependências AWS. Não use remoção forçada de finalizers.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/faturas-identity.sh
source labs/workload-private.sh
source labs/lab22-helm.sh
bash labs/check-faturas-image.sh
uat_connect 22
uat_ready contoso-bank-uat-eks
uat_ready contoso-bank-uat-object-storage
uat_ready contoso-bank-uat-database
uat_helm_guard pci faturas
uat_helm_guard nonpci ping
faturas_deploy_identity

uat_workload_kubectl pci apply -f workflow-plane/argocd/pci/bootstrap/rbac.yaml \
  -f observability-plane/uat/bootstrap/pci-rbac.yaml \
  -f foundation/stacks/eks/manifests/small-nodepool.yaml
uat_workload_kubectl nonpci apply -f workflow-plane/argocd/nonpci/bootstrap/rbac.yaml \
  -f observability-plane/uat/bootstrap/nonpci-rbac.yaml \
  -f foundation/stacks/eks/manifests/small-nodepool.yaml

# Cada cluster de workload tem dois namespaces no cadastro do Argo. O RBAC dos dois vem antes do primeiro sync;
# os workloads de observabilidade só entram no Lab 26c.
repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')"
uat_local_workload_projects "$repository"
uat_local_application uat-ping "$repository"
uat_local_application uat-faturas-eso "$repository" 2.15.0
uat_local_application uat-faturas "$repository"

uat_workload_kubectl pci -n faturas wait secretstore/faturas-ssm externalsecret/faturas-runtime \
  --for=condition=Ready --timeout=5m
uat_workload_kubectl pci -n faturas rollout status deployment/faturas --timeout=10m
uat_workload_kubectl nonpci -n ping rollout status deployment/ping --timeout=10m
```

## Resultado esperado

No Argo local, `uat-ping`, `uat-faturas-eso` e `uat-faturas` ficam `Synced` e `Healthy`, e os Deployments concluem o rollout. Os recursos do chart são rastreados pela Application que os sincronizou; o Secret gerado pelo ESO pertence ao ExternalSecret. Ping responde `pong` em `/healthz`; Faturas confirma acesso ao Aurora e ao S3. Na demo, faça duas compras no cartão A, uma no B e feche a fatura do A. O total na tela e o PDF devem corresponder apenas às compras do A.

Para abrir Faturas em `http://127.0.0.1:8080` sem expor o serviço, mantenha o comando abaixo em execução na sessão autorizada. Para Ping, use `nonpci -n ping`, `service/ping` e a rota `/healthz`.

```bash
source labs/uat.sh
source labs/workload-private.sh
uat_connect 22
uat_workload_kubectl pci -n faturas port-forward --address 127.0.0.1 service/faturas 8080:80
```

A credencial administrativa gerenciada do Aurora é usada no laboratório descartável para inicializar o schema. Em produção, use um login de aplicação com permissões limitadas e identidade de migração separada.

## Desmontagem

Suspenda primeiro o sync das Applications de workload. Remova apenas os objetos administrados por cada Application de app, pelo Argo CD local; no PCI, preserve o ESO até o SecretStore e o ExternalSecret de Faturas terem sido removidos. Verifique que os namespaces, outros workloads e dependências AWS permanecem. Para desmontar o restante, siga o [teardown da UAT](apoio/teardown-uat.md) com autorização e revisão de cada plano.

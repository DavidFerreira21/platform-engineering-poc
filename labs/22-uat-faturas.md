# Etapa 22 — API Crossplane: Faturas no PCI e Ping no Non-PCI

[← Aurora](21-uat-database.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

O Argo CD local da Spoke, no Management, sincroniza dois pedidos namespaced `Microservice`: **Faturas** no EKS PCI e **Ping** no EKS Non-PCI. O Crossplane local de cada cluster reconcilia os objetos Kubernetes. O Argo CD central do Hub não sincroniza nesses clusters, e o Crossplane não provisiona recursos AWS.

## O que será feito

- O [Lab 16](16-uat-management.md) registra os dois clusters no Argo local. Nesta etapa, o operador prepara os namespaces, o RBAC e o NodePool pequeno usando um relay temporário no Management para acessar as APIs privadas. O relay não recebe credenciais AWS.
- O operador instala o runtime do Crossplane com o chart oficial, a Function e a Composition de cada destino. **Helm instala somente o runtime; não faz parte da entrega da aplicação.** Os namespaces continuam separados e são preparados antes dos pedidos.
- O Argo local sincroniza o pedido de Ping no namespace `ping`, sem S3, banco ou Pod Identity. No PCI, sincroniza primeiro o ESO e depois o Bridge e o pedido de Faturas. O Crossplane cria Deployment, Service e, no PCI, o ServiceAccount `faturas`. O helper de identidades AWS do lab continua separado; o Crossplane não assume as roles nem cria essas associações.
- O ESO do PCI materializa apenas os metadados de S3 e Aurora publicados pelo GitOps Bridge em `faturas-runtime`. A identidade do pod de Faturas lê a credencial no Secrets Manager e acessa o bucket privado. A conexão PostgreSQL usa TLS `verify-full`.
- Ambos os serviços são ClusterIP. A Etapa 22 não cria Ingress nem LoadBalancer; para abrir os sites por HTTPS durante o teste, veja [a publicação opcional por ALB](apoio/spoke-apps-alb.md). A classificação PCI é parte do cenário didático, não uma certificação. Use apenas dados fictícios.

### Subir

Conclua as etapas 13 a 21 que constam no Make e confirme que a estação tem Helm. Esta receita pressupõe uma Spoke nova ou uma execução anterior já gerenciada por Crossplane. Ela recusa objetos do deploy direto antigo em vez de adotar ou apagar silenciosamente. Se houver uma instalação anterior, desmonte a entrega de aplicações usando a revisão que a instalou, com aprovação, antes de retomar aqui. Revise custos, conta, região e os pedidos de aprovação. Os primeiros comandos conferem a imagem e as stacks. Depois o operador prepara os destinos privados e associa as identidades do app na UAT. Por fim, o Argo local sincroniza os workloads e o lab espera que cada um esteja pronto.

<!-- make:up -->
```bash
source labs/uat.sh
source labs/faturas-identity.sh
source labs/workload-private.sh
source labs/lab22-crossplane.sh
command -v helm >/dev/null || { echo 'Helm é necessário para instalar o runtime Crossplane.' >&2; exit 1; }
bash labs/check-faturas-image.sh
uat_connect 22
uat_ready entity-a-uat-eks
uat_ready entity-a-uat-object-storage
uat_ready entity-a-uat-database
uat_crossplane_guard_application faturas
uat_crossplane_guard_application ping
uat_crossplane_guard pci faturas
uat_crossplane_guard nonpci ping
faturas_deploy_identity

uat_workload_kubectl pci apply -f workflow-plane/argocd/pci/bootstrap/rbac.yaml \
  -f foundation/stacks/eks/manifests/small-nodepool.yaml
uat_workload_kubectl nonpci apply -f workflow-plane/argocd/nonpci/bootstrap/rbac.yaml \
  -f observability-plane/uat/bootstrap/nonpci-rbac.yaml \
  -f foundation/stacks/eks/manifests/small-nodepool.yaml
uat_crossplane_install pci
uat_crossplane_install nonpci

# O Non-PCI tem dois namespaces no cadastro do Argo. O RBAC dos dois vem antes do primeiro sync;
# os workloads de observabilidade só entram no Lab 26c.
repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')"
uat_local_workload_projects "$repository"
uat_local_application uat-ping "$repository"
uat_local_application uat-faturas-eso "$repository" 2.15.0
uat_local_application uat-faturas "$repository"

uat_workload_kubectl pci -n faturas wait secretstore/faturas-ssm externalsecret/faturas-runtime \
  --for=condition=Ready --timeout=5m
uat_workload_kubectl pci -n faturas wait "$LAB22_XR/faturas" --for=condition=Ready --timeout=10m
uat_workload_kubectl nonpci -n ping wait "$LAB22_XR/ping" --for=condition=Ready --timeout=10m
uat_workload_kubectl pci -n faturas rollout status deployment/faturas --timeout=10m
uat_workload_kubectl nonpci -n ping rollout status deployment/ping --timeout=10m
```

## Resultado esperado

No Argo local, `uat-ping`, `uat-faturas-eso` e `uat-faturas` ficam `Synced`; no destino, os dois pedidos têm `Ready=True` e os Deployments concluem o rollout. Confirme que o UID em `ownerReferences` de cada Deployment e Service é o do pedido, não de uma Application. Ping responde `pong` em `/healthz`; Faturas confirma acesso ao Aurora e ao S3. Na demo, faça duas compras no cartão A, uma no B e feche a fatura do A. O total na tela e o PDF devem corresponder apenas às compras do A.

Para abrir Faturas em `http://127.0.0.1:8080` sem expor o serviço, mantenha o comando abaixo em execução na sessão autorizada. Para Ping, use `nonpci -n ping`, `service/ping` e a rota `/healthz`.

```bash
source labs/uat.sh
source labs/workload-private.sh
uat_connect 22
uat_workload_kubectl pci -n faturas port-forward --address 127.0.0.1 service/faturas 8080:80
```

A credencial administrativa gerenciada do Aurora é usada no laboratório descartável para inicializar o schema. Em produção, use um login de aplicação com permissões limitadas e identidade de migração separada.

## Desmontagem

Suspenda primeiro o sync no Argo local. Apague os pedidos de microsserviço usando o fluxo autorizado e aguarde a remoção dos objetos compostos com o Crossplane ainda em execução. Verifique que namespaces, outros workloads e dependências AWS permanecem. Depois retire Bridge, ESO e as Applications e siga o [teardown da UAT](apoio/teardown-uat.md) com autorização e revisão de cada plano. Não remova CRDs ou finalizers à força.

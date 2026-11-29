# Argo CD do Hub EKS

O Hub EKS hospeda o Control Plane e o Workflow Plane. Este diretório reúne os manifests de cadastro dos add-ons na **EKS Capability for Argo CD**. A Etapa 01 provisiona a capability, registra o Hub por ARN e cria os AppProjects. A Etapa 02 valida o primeiro sync. [Bootstrap do Hub](../../../labs/01-platform-management-cluster.md) · [Primeiro sync](../../../labs/02-argocd-central.md)

O catálogo reúne Applications do Argo Workflows, do Crossplane e das solicitações do TerraformStack Simulator. O Argo CD renderiza o chart Helm do Argo Workflows com values versionados; o Argo CD sincroniza o CRD do TerraformStack; o Argo CD também sincroniza as Applications do runtime com overrides de imagem por digest. [Etapa 03](../../../labs/03-argo-workflows.md) · [Etapa 04](../../../labs/04-terraformstack-crd.md) · [Etapa 05](../../../labs/05-terraformstack-runtime.md)

## Organização dos arquivos

| Caminho | Responsabilidade |
| :--- | :--- |
| [bootstrap/cluster.yaml](bootstrap/cluster.yaml) | Cadastro declarativo do Hub por ARN |
| [bootstrap/namespaces.yaml](bootstrap/namespaces.yaml) | Namespaces compartilhados |
| [bootstrap/projects.yaml](bootstrap/projects.yaml) | Quatro AppProjects |
| [bootstrap/kustomization.yaml](bootstrap/kustomization.yaml) | Composição opcional dos manifests de bootstrap |
| `catalog/<componente>/` | Applications permanentes, com ciclo próprio |
| [../demo/application.yaml](../demo/application.yaml) | Application descartável da Etapa 02 |
| [../demo/manifests/configmap.yaml](../demo/manifests/configmap.yaml) | Recurso sincronizado pelo exercício |

A Etapa 01 aplica os manifests separadamente, em ordem explícita. Para inspecionar a composição completa, usar `kubectl kustomize workflow-plane/argocd/hub/bootstrap`; o marcador `HUB_EKS_ARN` precisa ser resolvido antes de qualquer apply. A Etapa 02 não altera os projetos compartilhados. O diretório de origem da demo contém apenas os workloads, não o manifesto da própria Application.

## Ciclo das Applications

Cada componente com sincronização própria tem uma `Application` com auto-sync e self-heal, sem prune automático. A instalação fixa a revisão Git do checkout publicado; para atualizar, reaplicar o manifesto na nova revisão aprovada. O [bootstrap](bootstrap/kustomization.yaml), aplicado na Etapa 01, reúne quatro `AppProjects` organizacionais (`control-plane`, `workflow-plane`, `data-plane` e `observability-plane`) e prepara os namespaces platform-system e crossplane-system. Todos permitem qualquer origem, destino e tipo de recurso. O acesso humano continua restrito aos grupos autorizados; as permissões efetivas nos clusters dependem das respectivas Access Entries. Antes de delegar acesso ou registrar spokes, revisar as restrições dos projetos. Os arquivos em `catalog/<componente>/` precisam ser registrados na API do Hub para aparecer no Argo CD. Ao mudar a definição de uma Application no Git, reaplicar o arquivo do catálogo atualiza o cadastro. O Argo CD reconcilia automaticamente a revisão fixada de cada Application registrada.

O [registro do Hub](bootstrap/cluster.yaml) e o bootstrap são aplicados na [Etapa 01](../../../labs/01-platform-management-cluster.md#4-configurar-o-argo-cd-central). Na raiz do monorepo, reutilizar as funções de conexão e renderização:

```bash
source labs/hub.sh
hub_connect
hub -n argocd get appprojects
```

A identidade da capability tem `AmazonEKSClusterAdminPolicy` no Hub, provisionada pelo Terraform. Não é necessário cadastrar RBAC adicional por recurso. Os AppProjects organizam as Applications por plano, sem restrições de origem, destino e tipo nesta etapa. Crossplane, API, controller e solicitações TerraformStack pertencem ao `control-plane`; Argo Workflows, pipeline TerraformStack, recursos auxiliares do Simulator e a demo GitOps pertencem ao `workflow-plane`.

```bash
application=workflow-plane/argocd/hub/catalog/crossplane/crossplane-demo.yaml
hub_render_app "$application" | hub diff -f -
# Após revisar o diff.
hub_render_app "$application" | hub apply -f -
hub_wait_app crossplane-demo
hub -n argocd get applications -o 'custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision'
```

Em um Hub limpo, sincronizar `crossplane-core` (chart e values), depois `crossplane-demo-api` na Etapa 07 e `crossplane-demo` na Etapa 08. Preservar os três Secrets TLS gerenciados pelo componente. Não adotar automaticamente uma instalação Helm CLI anterior. O sync de `argo-workflows` ocorre na Etapa 03, antes de instalar o runtime do TerraformStack. O sync de `terraformstack-crd` ocorre na Etapa 04; na Etapa 05 sincronizar `terraformstack-pipeline` antes de `terraformstack-controller`. O CRD é protegido contra prune e exclusão pelo Argo CD; sua remoção é explícita no teardown. Na Etapa 06 sincronizar `terraformstack-simulator-runtime` antes de `terraformstack-simulator`; a segunda Application inicia a reconciliação. A distribuição por ApplicationSet nas spokes está prevista na Etapa 16. [Sync seletivo](https://argo-cd.readthedocs.io/en/stable/user-guide/selective_sync/) · [Etapa 06](../../../labs/06-terraformstack-simulator.md)

## Teardown

Seguir o [procedimento de desmontagem](teardown.md) enquanto a capability e o Hub ainda estão acessíveis. O Terraform destrói a Foundation somente depois da limpeza Kubernetes.

---

[← Página inicial](../../../README.md) · [Arquitetura](../../../docs/architecture.md) · [Roteiro prático](../../../docs/learning-roadmap.md)

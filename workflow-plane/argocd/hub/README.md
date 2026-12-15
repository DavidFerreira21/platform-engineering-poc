# Argo CD do Hub EKS

O Hub EKS hospeda o Control Plane e o Workflow Plane. Este diretório reúne os manifests de cadastro dos add-ons na **EKS Capability for Argo CD**. A Etapa 01 provisiona a capability, registra o Hub por ARN e cria os AppProjects. O teste manual valida o primeiro sync. [Bootstrap do Hub](../../../labs/01-platform-management-cluster.md) · [Primeiro sync manual](../../../labs/apoio/primeiro-sync-argo-cd.md)

O catálogo reúne Applications do Argo Workflows, do IaC Stack, da Spoke UAT e do Simulator opcional. O Argo CD renderiza o chart Helm do Argo Workflows com values versionados; o Argo CD sincroniza o CRD do IaCStack; o Argo CD também sincroniza as Applications do runtime com overrides de imagem por digest. [Etapa 02](../../../labs/02-argo-workflows.md) · [Etapa 03](../../../labs/03-iacstack-crd.md) · [Etapa 04](../../../labs/04-iacstack-runtime.md)

## Organização dos arquivos

| Caminho | Responsabilidade |
| :--- | :--- |
| [bootstrap/cluster.yaml](bootstrap/cluster.yaml) | Cadastro declarativo do Hub por ARN |
| [bootstrap/namespaces.yaml](bootstrap/namespaces.yaml) | Namespaces compartilhados |
| [bootstrap/projects.yaml](bootstrap/projects.yaml) | Quatro AppProjects |
| [bootstrap/kustomization.yaml](bootstrap/kustomization.yaml) | Composição opcional dos manifests de bootstrap |
| `catalog/<componente>/` | Applications permanentes, com ciclo próprio |
| [../demo/application.yaml](../demo/application.yaml) | Application descartável do teste manual |
| [../demo/manifests/configmap.yaml](../demo/manifests/configmap.yaml) | Recurso sincronizado pelo exercício |

A Etapa 01 aplica os manifests separadamente, em ordem explícita. Para inspecionar a composição completa, usar `kubectl kustomize workflow-plane/argocd/hub/bootstrap`; o marcador `HUB_EKS_ARN` precisa ser resolvido antes de qualquer apply. A Etapa 01 também aplica o [ConfigMap de saúde do IaCStack](bootstrap/argocd-cm.yaml) para a capability gerenciada. O teste manual não altera os projetos compartilhados. Veja o [ensaio para o vídeo](../../../labs/apoio/iacstack-simulator.md#ensaio-para-o-vídeo) para observar o drift pelo Argo CD. O diretório de origem da demo contém apenas os workloads, não o manifesto da própria Application.

## Ciclo das Applications

Cada componente com sincronização própria tem uma `Application` com auto-sync e self-heal, sem prune automático. A instalação fixa a revisão Git do checkout publicado; para atualizar, reaplicar o manifesto na nova revisão aprovada. O [bootstrap](bootstrap/kustomization.yaml), aplicado na Etapa 01, reúne quatro `AppProjects` organizacionais (`control-plane`, `workflow-plane`, `data-plane` e `observability-plane`) e prepara o namespace `platform-system`. Todos permitem qualquer origem, destino e tipo de recurso. O acesso humano continua restrito aos grupos autorizados; as permissões efetivas nos clusters dependem das respectivas Access Entries. Antes de delegar acesso ou registrar spokes, revisar as restrições dos projetos. Os arquivos em `catalog/<componente>/` precisam ser registrados na API do Hub para aparecer no Argo CD. Ao mudar a definição de uma Application no Git, reaplicar o arquivo do catálogo atualiza o cadastro. O Argo CD reconcilia automaticamente a revisão fixada de cada Application registrada.

O [registro do Hub](bootstrap/cluster.yaml) e o bootstrap são aplicados na [Etapa 01](../../../labs/01-platform-management-cluster.md#4-configurar-o-argo-cd-central). Para cadastrar uma Application do catálogo, seguir os comandos da etapa correspondente. A [Spoke Foundation UAT](../../../labs/13-uat-spoke-foundation.md) mostra um cadastro com ARN e revisão publicados e a espera pelo sync.

A identidade da capability tem `AmazonEKSClusterAdminPolicy` no Hub, provisionada pelo Terraform. Não é necessário cadastrar RBAC adicional por recurso. Os AppProjects organizam as Applications por plano, sem restrições de origem, destino e tipo nesta etapa. A API, o controller e as solicitações do Simulator pertencem ao `control-plane`; Argo Workflows, pipeline IaCStack, recursos auxiliares do Simulator e a demo GitOps pertencem ao `workflow-plane`.

Os manifests em `catalog/crossplane/` registram um ensaio histórico e não são aplicados na montagem atual. O sync de `argo-workflows` ocorre na Etapa 02, antes de instalar o runtime do IaCStack. O sync de `iacstack-crd` ocorre na Etapa 03; na Etapa 04 sincronizar `iacstack-pipeline` antes de `iacstack-controller`. O CRD é protegido contra prune e exclusão pelo Argo CD; sua remoção é explícita no teardown. No exercício do Simulator, sincronizar `iacstack-simulator-runtime` antes de `iacstack-simulator`; a segunda Application inicia a reconciliação. A distribuição por ApplicationSet nas spokes está prevista na Etapa 16. [Sync seletivo](https://argo-cd.readthedocs.io/en/stable/user-guide/selective_sync/) · [Simulator](../../../labs/apoio/iacstack-simulator.md)

## Teardown

Seguir o [procedimento de desmontagem](teardown.md) enquanto a capability e o Hub ainda estão acessíveis. O Terraform destrói a Foundation somente depois da limpeza Kubernetes.

---

[← Página inicial](../../../README.md) · [Arquitetura](../../../docs/architecture.md) · [Roteiro prático](../../../docs/learning-roadmap.md)

# IaC Stack na POC

O controller é instalado da [release oficial v0.1.0-alpha.2](https://github.com/iacstack/iac-stack-controller/releases/tag/v0.1.0-alpha.2). Esta POC mantém somente as configurações e os exemplos que consomem a ferramenta.

| Arquivo | Responsabilidade |
| --- | --- |
| [crd/kustomization.yaml](crd/kustomization.yaml) | Referencia o schema oficial da release e protege a API contra remoção implícita pelo Argo CD. |
| [values.yaml](values.yaml) | Registra o alias, os nomes de transporte e a ServiceAccount do WorkflowTemplate da POC. |
| [overlays/eks](overlays/eks/kustomization.yaml) | Proteções de admissão e Role/RoleBinding do claim desse executor. |
| [Application do controller](../../workflow-plane/argocd/hub/catalog/iacstack/iacstack-controller.yaml) | Instala o chart do GHCR por OCI com valores e overlay desta POC. Não instala CRDs novamente. |
| [Dockerfile do executor](../../workflow-plane/terraform-executor/Dockerfile) | Estende os runners de Terraform e OpenTofu da mesma release com as ferramentas usadas na POC. |

Siga [Etapa 04: API do IaCStack](../../labs/04-iacstack-crd.md) e [Etapa 05: runtime](../../labs/05-iacstack-runtime.md).
Para homologar a troca, execute a [Etapa 06 com o Simulator](../../labs/06-iacstack-simulator.md). Se o Hub tem uma instalação legada, siga a seção de migração da Etapa 05 antes de tocar no Deployment. O CRD e o state não são apagados na troca.

Em upgrades, revise juntos a versão do chart, o tag do schema e as imagens-base do runner, e drene as execuções ativas antes de mudar o contrato. A [documentação oficial de observabilidade](https://iacstack.io/pt-br/docs/operations/observability/) descreve os logs, Events e métricas do controller.

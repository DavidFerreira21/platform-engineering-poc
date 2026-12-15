# ADR-0003 — Execução e reconciliação sem sobreposição

**Estado:** decisão vigente, com IaCStack validado no Hub local · **Data:** 19/11/2026

**Decisão:** **um Crossplane central** no Control Plane com XRDs/Compositions/Providers para Capabilities AWS, sem Crossplane em cascata. **Argo CD central** sincroniza CRs de Capability do Git com a Kubernetes API do Hub; não observa YAMLs lógicos de Domain/Environment como CRs. **Argo CD local** do Management EKS administra configuração, namespaces, políticas e workloads em clusters autorizados. **Terraform + Argo Workflows** coordena Foundation/EKS, plan, gates, apply e verificação; Argo CD não executa Terraform.

**Complemento sobre personas e GitOps (ADR-0007):** **DevOps Federado** gerencia os manifests de **Domain Infrastructure** no monorepo de laboratório; o **Application Team** possui o repositório separado com código, GitHub Actions e **manifests Kubernetes da aplicação**. Argo CD **central** aplica CRs Crossplane do repositório de infraestrutura; Argo CD **local** observa manifests do **repositório da aplicação** e entrega os workloads. O **Platform Team** mantém Foundation, Entity Core e os padrões de ambos. O antigo caminho `data-plane/<entity>/domains/<domain>/<env>/applications/` não é mais o destino-alvo da aplicação.

**Por quê:** evita controllers concorrendo pelos mesmos recursos, isola operação AWS dos Deployments e preserva autonomia federada via Git.

**IaCStack.** O CRD declara a infraestrutura desejada. O Argo CD central sincroniza o CR e o controller agenda tentativas em Argo Workflows. Cada CR conserva uma tentativa ativa, selecionando um alias de integração ou o default. A pipeline de referência resolve a fonte e o destino, gera o plano e consulta OPA. Seu apply usa o plano autorizado depois do claim da execução. Integrações alternativas podem desabilitar o handshake sem impor ou remover gates internos. O Simulator valida aplicação automática, aprovação, bloqueio e drift no Hub local. [ADR-0006](0006-terraformrun-and-application-ci.md) · [ADR-0009](0009-iacstack-runtime.md).

**Telemetria.** O IaCStack já expõe logs JSON, Events e métricas nativas e por CR, sem dependência de backends. O desenho AWS prevê um Collector em cada EKS do Environment e envio direto ao AMP. Logs e traces seguem para o Gateway no Management EKS e a visualização é centralizada no Managed Grafana. A telemetria essencial do IaCStack no Hub segue para CloudWatch. [ADR-0010](0010-observability-topology.md)

**Consequências:** Crossplane não monitora Git, apenas a API. Credenciais IAM precisam de associação autorizada por Environment e validação de Domain. O Argo CD local pode precisar de segregação de acesso PCI. Terraform só converge quando é executado; indisponibilidade do Hub interrompe reconciliação das Capabilities centrais, não necessariamente os workloads.

## Applications e sincronização no Hub

O catálogo do Hub declara uma `Application` por componente ou solicitação entregue via GitOps. Cada recurso sincronizado pertence a uma Application. As etapas 02–08 registram Applications individualmente, com auto-sync e self-heal habilitados e prune automático desabilitado. A revisão Git publicada é fixada no cadastro para manter a instalação reproduzível. A etapa aguarda a prontidão da Application anterior; o Makefile executa os mesmos blocos Bash dos guias. Prune e aprovação Terraform continuam explícitos.

O Platform Team registra a Application do Argo Workflows na Etapa 03, e o Argo CD sincroniza o chart Helm oficial com values do monorepo e sincroniza a Application do CRD IaCStack na Etapa 04. O CRD usa Prune=false e Delete=false; sua remoção é explícita após limpar consumidores. Na Etapa 05, o Argo CD instala o controller pelo chart OCI oficial, com valores da POC. A pipeline permanece em Kustomize e fixa o digest do runner da POC publicado no GHCR pelo GitHub Actions. O operador administrativo usa o acesso existente ao Argo Workflows; os controles de execução e claim permanecem ativos. Na Etapa 06, o Argo CD sincroniza os recursos auxiliares do Simulator antes de entregar suas solicitações na API do Hub. Nas Etapas 07–08, sincroniza Crossplane Core por Helm, API de demonstração e XR em Applications independentes. O controller cria cada Workflow em resposta à solicitação. O Simulator da Etapa 06 validou a pausa para aprovação dentro do Workflow. A Etapa 13 usa o mesmo contrato de autorização no primeiro apply da rede UAT. [ADR-0006](0006-terraformrun-and-application-ci.md)

[Arquitetura](../architecture.md) · [Índice](README.md)

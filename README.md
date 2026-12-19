# Platform Engineering POC

Nesta POC, construímos uma plataforma interna para testar padrões de **Engenharia de Plataforma** e consolidar aprendizados sobre APIs de infraestrutura, GitOps, governança e experiência do desenvolvedor. O repositório registra as decisões, os resultados dos experimentos e os guias para reproduzir a construção por etapas.

**[Comece aqui: índice da documentação](docs/README.md)** · [Laboratórios](labs/README.md) · [Estado da POC](docs/learning-roadmap.md#estado-da-poc)

## Onde a POC está hoje

| Estado | O que já sabemos |
| --- | --- |
| **Observado na AWS** | Hub sincronizado pelo Argo CD gerenciado. Spoke UAT com Management, PCI e Non-PCI, Bridge, S3/Aurora e respostas de saúde de Faturas e Ping. Houve leitura de sinais de observabilidade na UAT; o ambiente descartável foi desmontado. |
| **Próximos aceites** | Revalidar a montagem a partir do Git; comprovar compras, fechamento e PDF de Faturas; confirmar a nova entrada do Argo Workflows e a leitura central no Grafana. |
| **Fora do aceite atual** | Isolamento PCI, implantação em PROD e Golden Path completo. |

É uma POC em evolução, não um ambiente permanente nem uma arquitetura validada em produção. [Evidências e próximos aceites](docs/learning-roadmap.md#estado-da-poc).

## Arquitetura

[Infraestrutura AWS: contas, VPCs, sub-redes e conectividade](docs/infrastructure/README.md) · [Arquitetura lógica e responsabilidades](docs/architecture.md)

![Arquitetura de referência da POC com Hub EKS, contas UAT e PROD, três personas e quatro camadas de ownership](docs/arquitetura%20Plataform.png)

O desenho mostra a **topologia-alvo**. O Hub EKS concentra o Control Plane e o Workflow Plane. UAT e PROD têm contas AWS separadas, com infraestrutura compartilhada e destinos autorizados para workloads. A observabilidade mantém coleta e armazenamento por ambiente e centraliza a consulta na conta da plataforma.

O **Platform Team** mantém a base e os contratos. O **DevOps Federado** gerencia a infraestrutura dos Domains por meio desses contratos. As **squads** são donas do código, do CI e da entrega das aplicações. No recorte do lab, o código e o CI de Faturas ficam em repo separado; o CD de referência fica nesta POC. Os desenhos não comprovam deploy em PROD. [Topologia de contas e clusters](docs/arquitetura%20Plataform.png) · [Arquitetura detalhada](docs/architecture.md) · [Personas e responsabilidades](docs/adr/0007-personas-and-developer-experience.md)

## Três fluxos centrais da POC

### 1. IaC Stack: provisionamento Terraform via GitOps

Uma intenção aprovada no Git chega ao Hub como `IaCStack`. O controller coordena a execução, e o Argo Workflows roda o Terraform e os gates. O Argo CD sincroniza a intenção, mas não executa Terraform. [Fluxo IaC Stack](docs/flows/iacstack.md)

### 2. GitOps Bridge: do output Terraform ao consumo no cluster

A stack publica metadados não secretos no SSM Parameter Store. O ESO entrega esses valores ao cluster sem ler o state Terraform. [Fluxo do Bridge](docs/flows/gitops-bridge.md)

### 3. GitOps da plataforma e das aplicações

O Argo CD gerenciado atende o Hub e o Management. O Argo CD local no Management entrega Faturas e Ping, via Helm, aos destinos PCI e Non-PCI. [Fluxo GitOps](docs/flows/gitops.md)

## Execução completa

Depois de preparar [contas, sessões e backends](labs/apoio/pre-requisitos.md), o [`make all`](labs/README.md) executa Hub → [interface autenticada do Argo Workflows via ALB público HTTPS](labs/apoio/argo-workflows-alb.md) → Spoke UAT → S3/Aurora → Faturas e Ping → coleta da Spoke (26a–26c). Faturas e Ping são privados por padrão. A [publicação web das demos](labs/apoio/spoke-apps-alb.md) e a [consulta central pelo Grafana (26d–26e)](labs/26d-hub-grafana.md) são opcionais.

O percurso cria recursos cobrados. Cada apply Terraform deve ser revisado e aprovado. Use apenas dados fictícios e preserve os backends conforme o [guia de desmontagem](workflow-plane/argocd/hub/teardown.md).

## Acompanhar ou reproduzir

- **Acompanhar a construção.** O roteiro mostra a sequência, as dependências e os critérios de aceite por etapa. [Roteiro](docs/learning-roadmap.md)
- **Reproduzir um marco.** O índice distingue guias executáveis de etapas que ainda têm critérios de aceite. O percurso começa no bootstrap do Hub EKS. [Laboratórios](labs/README.md)
- **Entender as decisões e encontrar os componentes.** [ADRs](docs/adr/README.md) · [Estrutura do monorepo](docs/repository-structure.md) · [Fundamentos de Platform Engineering](docs/fundamentos/README.md)

Antes de operar na AWS, confirme identidade, conta, região, permissões, custo e autorização da operação. [Segurança e entrega incremental](docs/adr/0004-aws-security-and-roadmap.md)

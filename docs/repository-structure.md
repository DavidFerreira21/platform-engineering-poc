# Estrutura do repositório

[Índice da documentação](README.md) · [Laboratórios](../labs/README.md) · [Arquitetura](architecture.md) · [Roadmap](learning-roadmap.md)

O monorepo separa a implementação por responsabilidade. A numeração de `labs/` indica a ordem de montagem; ela não é usada para nomear pastas de implementação.

## Pastas e o que elas contêm

| Pasta | Conteúdo |
| :--- | :--- |
| [`foundation/`](../foundation/README.md) | Configuração AWS, IAM, módulos Terraform reutilizáveis e raízes de implantação do Hub e das spokes. |
| [`control-plane/`](../control-plane/README.md) | API de infraestrutura no Hub: CRD, valores do controller IaC Stack, proteções e exemplos. O código Go está no [repositório do controller](https://github.com/iacstack/iac-stack-controller). |
| [`workflow-plane/`](../workflow-plane/README.md) | Catálogo do Argo CD, Argo Workflows, executor Terraform e políticas OPA. |
| [`data-plane/`](../data-plane/README.md) | Intenções de infraestrutura por entidade e ambiente, além dos charts e valores de Faturas e Ping. Na UAT: três stacks de base, duas ofertas para Cartões e Faturas e uma stack de observabilidade. PRD está planejado. |
| [`experience-layer/backstage/`](../experience-layer/backstage/README.md) | Portal local e um template de prévia S3. Não faz parte de `make all`. |
| [`observability-plane/`](../observability-plane/README.md) | Helm e manifests OTel da Spoke UAT, ativos nos Labs 26a–26c. O catálogo do Argo define a entrega de Loki e Tempo. A [GatewayClass compartilhada](../observability-plane/gateway/eks-auto-alb.yaml) e os dashboards de [Faturas](../observability-plane/hub/dashboards/faturas.json) e [Ping](../observability-plane/hub/dashboards/ping.json) ficam aqui também. |
| [`labs/`](../labs/README.md) | Sequência executável e scripts de apoio ao Make. [`apoio/`](../labs/apoio/README.md) tem pré-requisitos, exercícios e validações manuais; `historico/` preserva os labs desativados. |
| [`docs/`](README.md) | Arquitetura lógica, [infraestrutura AWS](infrastructure/README.md), [decisões](adr/README.md), fluxos e [fundamentos](fundamentos/README.md). |
| [`tests/`](../tests/README.md) | Checagem de documentação, configuração, contrato IaC Stack e integração Kind. Os testes unitários Rego ficam junto às políticas. |
| [`.github/workflows/`](../.github/workflows/validate.yml) | CI do repositório. Não é a pipeline Terraform da POC nem o CI da aplicação de referência. |

## Configuração e implantação AWS

```text
foundation/
├── config/                       # valores YAML e cadastro de destinos
│   ├── common.yaml                # contas, regiões, SSO, backend e padrão de roles
│   ├── network.yaml e eks.yaml    # defaults compartilhados
│   ├── platform/hub/              # ajustes de rede e EKS do Hub
│   └── contoso-bank/{uat,prod}/       # registros do ambiente e ajustes locais, se presentes
├── iam/executor/                  # referências para IAM de bootstrap
├── modules/                       # Configuration, Network, EKS, Argo CD e Bridge
└── stacks/                        # raízes executáveis: Hub, IAM, Network, EKS, S3, Aurora e observabilidade
```

[`common.yaml`](../foundation/config/common.yaml) é o cadastro que a pipeline usa para resolver conta e região. [`environment.yaml`](../foundation/config/contoso-bank/uat/environment.yaml) descreve a topologia; não é o cadastro de destinos. O módulo [Configuration](../foundation/modules/configuration/main.tf) aplica os defaults primeiro e os valores mais específicos depois. Em UAT, os ajustes ficam em [`network.yaml`](../foundation/config/contoso-bank/uat/network.yaml) e [`eks.yaml`](../foundation/config/contoso-bank/uat/eks.yaml); o Hub usa seus [valores próprios](../foundation/config/platform/hub/eks.yaml).

## GitOps, pipeline e políticas

```text
workflow-plane/
├── argocd/
│   ├── hub/bootstrap/             # registro do Hub e AppProjects
│   ├── hub/catalog/               # Applications por componente e para UAT
│   ├── management/uat/bridge/     # consumo de metadados via ESO
│   └── management/uat/workloads/  # Applications e AppProjects de Faturas e Ping
├── argo-workflows/
│   ├── helm/                      # values do Argo Workflows
│   └── iacstack/                  # template, scripts e perfis de execução
├── terraform-executor/            # imagem e ferramentas do runner
└── policy-engine/                 # OPA: módulos, composição e decisão
```

O [catálogo do Hub](../workflow-plane/argocd/hub/README.md) registra **o que sincronizar**; o [Data Plane UAT](../data-plane/contoso-bank/core-infrastructure/uat/README.md) contém **as intenções IaCStack**; as [raízes da Foundation](../foundation/stacks/README.md) contêm **o código Terraform**. Exemplo: a Application da Etapa 14 lê a intenção Network no Data Plane, que aponta para a raiz Terraform em Foundation.

Para a aplicação do Lab 22, consulte os charts de [Faturas](../data-plane/contoso-bank/domains/faturas/uat/application/chart/Chart.yaml) e [Ping](../data-plane/contoso-bank/domains/ping/uat/application/chart/Chart.yaml), com os valores nas mesmas pastas. As Applications de [Faturas](../workflow-plane/argocd/management/uat/workloads/uat-faturas.yaml) e [Ping](../workflow-plane/argocd/management/uat/workloads/uat-ping.yaml) apontam para esses charts e restringem o destino aos EKS autorizados da Spoke.

Em [`policy-engine/`](../workflow-plane/policy-engine/README.md):

- `modules/`: regras Rego por escopo, com os testes ao lado. `common/` concentra regras transversais;  `iam/`, `network/`, `eks/` e `bridge/` tratam seus próprios recursos.
- [`profiles/profiles.yaml`](../workflow-plane/policy-engine/profiles/profiles.yaml): composição dos módulos em cada perfil de política.
- [`engine/decision.rego`](../workflow-plane/policy-engine/engine/decision.rego): combina resultados e aplica precedência e cobertura.

O [perfil de execução da UAT](../workflow-plane/argo-workflows/iacstack/aws-spoke.json) seleciona a política pelo campo `policyProfile`. O CR não escolhe a política. O [WorkflowTemplate](../workflow-plane/argo-workflows/iacstack/workflowtemplate.yaml) chama o OPA e conduz o fluxo de plan, aprovação quando exigida e apply; as regras de produto não ficam no template.

## O que é ativo, apoio ou planejado

- **Ativo na trilha:** Hub 01–04, UAT 13–17, S3/Aurora 20–21, workloads 22 e observabilidade UAT 26a–26c. O `make all` inclui `argo-ui` antes da UAT. A publicação `apps-ui` continua opcional. Ativo no Git não significa implantado ou validado de ponta a ponta; veja as [evidências do roadmap](learning-roadmap.md#estado-da-poc).
- **Apoio:** primeiro sync, Simulator, testes manuais e diagnóstico não são alvos de instalação, exceto as publicações explícitas `make argo-ui` e `make apps-ui`. O teardown é manual e segue as [dependências do Hub e da UAT](../workflow-plane/argocd/hub/teardown.md).
- **Histórico:** Crossplane em [`labs/historico/`](../labs/historico/07-crossplane-core.md), no Control Plane e no catálogo histórico do Hub está fora da montagem atual. `data-plane/uat/` e `data-plane/prod/` são marcadores documentais antigos.
- **Opt-in:** os [Labs 26d–26e](../labs/26d-hub-grafana.md) entregam consulta central e dashboards, com aceite AWS pendente. As sondas PCI do Faturas já foram [observadas no Loki](../labs/apoio/observability-uat.md#consultar-as-sondas-do-faturas-no-pci).
- **Planejado:** PRD, validação de isolamento PCI e [avaliação de uma API de aplicações com Crossplane](adr/0012-crossplane-application-api.md). [Ownership das personas](adr/0007-personas-and-developer-experience.md).

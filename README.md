# Platform Engineering POC

Nesta POC, construímos uma plataforma interna para testar padrões de **Engenharia de Plataforma** e consolidar aprendizados sobre APIs de infraestrutura, GitOps, governança e experiência do desenvolvedor. O repositório registra as decisões, os resultados dos experimentos e os guias para reproduzir a construção por etapas.

[Laboratórios](labs/README.md) · [Mapa das pastas](docs/repository-structure.md) · [Roadmap](docs/learning-roadmap.md) · [Testes](tests/README.md)

## Onde a POC está hoje

| Estado | O que já sabemos |
| --- | --- |
| **Observado na AWS** | Hub EKS com primeiro sync do Argo CD e Simulator em `Verified`. Em uma rodada anterior da Spoke UAT, existiram os três EKS (Management, PCI e Non-PCI) e a rede necessária; o ambiente descartável foi desmontado. |
| **Próximo aceite em UAT** | Confirmar onboarding do Argo local, acesso aos destinos e consumo do Bridge via ESO na trilha atual (Labs 16–17). Depois, S3 e Aurora (20–21), Faturas e Ping via Helm e Argo CD (22) e ingestão de observabilidade (26a–26c). |
| **Próximo aceite no Hub** | [Grafana e AMP](labs/26d-hub-grafana.md), [consulta privada e dashboards](labs/26e-hub-private-observability.md). A trilha é opt-in; o aceite na AWS ainda precisa ser registrado. |
| **Desenho-alvo** | Validação de isolamento PCI e conta de produção. A existência de guias ou código não comprova um apply nem um teste ponta a ponta. |

É uma POC em evolução, não um ambiente permanente nem uma arquitetura validada em produção. [Evidências e próximos aceites](docs/learning-roadmap.md#estado-da-poc).

## Arquitetura

[Infraestrutura AWS: contas, VPCs, sub-redes e conectividade](docs/infrastructure/README.md) · [Arquitetura lógica e responsabilidades](docs/architecture.md)

![Arquitetura de referência da POC com Hub EKS, contas UAT e PROD, três personas e quatro camadas de ownership](docs/arquitetura%20Plataform.png)

O desenho mostra a **topologia-alvo**. O Hub EKS concentra o Control Plane e o Workflow Plane. UAT e PROD têm contas AWS separadas, com infraestrutura compartilhada e destinos autorizados para workloads. A observabilidade mantém coleta e armazenamento por ambiente e centraliza a consulta na conta da plataforma.

O **Platform Team** mantém a base e os contratos. O **DevOps Federado** gerencia a infraestrutura dos Domains por meio desses contratos. As **squads** são donas do código, do CI e da entrega das aplicações. No recorte do lab, o código e o CI de Faturas ficam em repo separado; o CD de referência fica nesta POC. Os desenhos não comprovam deploy em PROD. [Topologia de contas e clusters](docs/arquitetura%20Plataform.png) · [Arquitetura detalhada](docs/architecture.md) · [Personas e responsabilidades](docs/adr/0007-personas-and-developer-experience.md)

## Três fluxos centrais da POC

### 1. IaC Stack: provisionamento Terraform via GitOps

O [IaC Stack](https://iacstack.io/) é um controller Kubernetes que acompanha intenções declaradas como objetos `IaCStack` e coordena o ciclo de execução da infraestrutura. Na POC, o controller e o Argo Workflows rodam **centralizados no Hub**. O bootstrap inicial do Hub é a exceção: o Terraform roda de fora para criar a base que permitirá o uso de GitOps.

Depois do bootstrap, o fluxo de provisionamento é:

`PR aprovado no Git → Argo CD cria/sincroniza o IaCStack no Hub → controller dispara Argo Workflow → Terraform plan → OPA → aprovação humana quando exigida → apply do plano aprovado → status no IaCStack`

A intenção declara **entidade e ambiente**, não credenciais. Na Spoke UAT, use `entity: contoso-bank` e `environment: uat`; os IaCStacks são sincronizados em `contoso-bank-uat` **no Hub**. `contoso-bank-prd` está reservado, sem controller, permissões ou stacks de PRD. O cadastro mantém `entity-a` como ID técnico para preservar nomes AWS, roles, parâmetros SSM e state. A esteira resolve conta, região, role autorizada e state segregado por stack a partir da configuração da plataforma. A trilha usa UAT, com states separados para IAM, rede e EKS. S3 e Aurora entram junto com o deploy do domínio Faturas no `make all`; PROD fica para depois. O Argo CD sincroniza o objeto, mas não executa Terraform. [Fluxo na POC](docs/flows/iacstack.md) · [Contrato de execução](docs/flows/iacstack-execution-contract.md)

### 2. GitOps Bridge: do output Terraform ao consumo no cluster

Cada raiz Terraform escolhe os **metadados não secretos** que publica. As raízes publicam no **SSM Parameter Store**, no próprio apply: ARNs de runtime em IAM, IDs de VPC e sub-redes em Network, metadados dos clusters em EKS e metadados separados para S3/Aurora. O **External Secrets Operator (ESO)** materializa os valores no cluster; o Argo CD sincroniza os manifests que os referenciam, **sem ler o state Terraform**. [GitOps Bridge](docs/flows/gitops-bridge.md)

### 3. GitOps da plataforma e das aplicações

O **Argo CD central** do Hub instala os componentes compartilhados e sincroniza as intenções de infraestrutura. O **Argo CD local** no Management da Spoke renderiza os charts Helm e sincroniza os workloads nos clusters autorizados. No Lab 22, os charts e valores de referência ficam neste monorepo; o código e o CI de Faturas ficam no repositório da aplicação. Cada recurso Kubernetes tem um responsável pela sincronização; o GitOps local não é um segundo executor de infraestrutura. [Fluxo GitOps](docs/flows/gitops.md)

> **Divisão escolhida:** IaC Stack executa Terraform para provisionar recursos AWS, inclusive EKS, S3 e Aurora. No [Lab 22](labs/22-uat-faturas.md), Helm define os objetos de Faturas e Ping e o Argo CD local faz o deploy e a reconciliação. O Hub não aplica workloads diretamente nos EKS PCI e Non-PCI. Namespaces compartilhados pertencem ao onboarding; o helper de CloudFormation para a Pod Identity de Faturas permanece uma exceção de bootstrap. Crossplane é uma [evolução futura](docs/adr/0012-crossplane-application-api.md), não um requisito.

## Execução completa

[`make all`](labs/README.md) verifica a imagem pública e monta Hub, UAT, S3, Aurora e [Faturas no PCI e Ping no Non-PCI](labs/22-uat-faturas.md), seguidos da [observabilidade da Spoke UAT](labs/26a-uat-observability-infra.md). Com o Lab 22 pronto, `make observability-uat` retoma as etapas 26a–26c. AMP e S3 geram cobrança. A coleta abrange Management, PCI e Non-PCI. Consulte os [testes de ingestão e consulta](labs/apoio/observability-uat.md). Para validar os charts localmente, veja os [pré-requisitos do Helm](labs/apoio/pre-requisitos.md#1-preparar-wsl2-e-ferramentas). Antes da UAT, o `make all` expõe o login do [Argo Workflows em um ALB público HTTPS](labs/apoio/argo-workflows-alb.md). O ALB e os IPv4 públicos geram cobrança. Cada apply Terraform exige revisão e aprovação. O Aurora e a infraestrutura AWS têm custo. Faturas e Ping são privados por padrão. [`make apps-ui`](labs/apoio/spoke-apps-alb.md) publica Faturas e Ping por dois ALBs HTTPS da UAT, com acesso IPv4 público e custo separado. É uma exceção para o lab descartável: subir, testar e desmontar, sem dados reais. O backend S3 do Terraform continua separado do ciclo da infraestrutura.

## Acompanhar ou reproduzir

- **Acompanhar a construção.** O roteiro mostra a sequência, as dependências e os critérios de aceite por etapa. [Roteiro](docs/learning-roadmap.md)
- **Reproduzir um marco.** O índice distingue guias executáveis de etapas que ainda têm critérios de aceite. O percurso começa no bootstrap do Hub EKS. [Laboratórios](labs/README.md)
- **Entender as decisões e encontrar os componentes.** [ADRs](docs/adr/README.md) · [Estrutura do monorepo](docs/repository-structure.md) · [Fundamentos de Platform Engineering](docs/fundamentos/README.md)

Antes de operar na AWS, confirme identidade, conta, região, permissões, custo e autorização da operação. [Segurança e entrega incremental](docs/adr/0004-aws-security-and-roadmap.md)

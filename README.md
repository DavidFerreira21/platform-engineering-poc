# Platform Engineering POC

Nesta POC, construímos uma plataforma interna para testar padrões de **Engenharia de Plataforma** e consolidar aprendizados sobre APIs de infraestrutura, GitOps, governança e experiência do desenvolvedor. O repositório registra as decisões, os resultados dos experimentos e os guias para reproduzir a construção por etapas.

[Laboratórios](labs/README.md) · [Mapa das pastas](docs/repository-structure.md) · [Roadmap](docs/learning-roadmap.md) · [Testes](tests/README.md)

## Arquitetura

[Infraestrutura AWS: contas, VPCs, sub-redes e conectividade](docs/infrastructure/README.md) · [Arquitetura lógica e responsabilidades](docs/architecture.md)

![Arquitetura de referência da POC com Hub EKS, contas UAT e PROD, três personas e quatro camadas de ownership](docs/arquitetura%20Plataform.png)

O desenho mostra a **topologia-alvo**. O Hub EKS concentra o Control Plane e o Workflow Plane. UAT e PROD têm contas AWS separadas, com infraestrutura compartilhada e destinos autorizados para workloads. A observabilidade mantém coleta e armazenamento por ambiente e centraliza a consulta na conta da plataforma.

O **Platform Team** mantém a base e os contratos. O **DevOps Federado** gerencia a infraestrutura dos Domains por meio desses contratos. As **squads** são donas do código, do CI e da entrega das aplicações. No recorte do lab, o código e o CI de Faturas ficam em repo separado; o CD de referência fica nesta POC. A figura mostra a topologia-alvo de ambientes, não comprova deploy em PROD nem representa a API de aplicações proposta no ADR-0012. [Diagrama em tamanho completo](docs/arquitetura%20Plataform.png) · [Arquitetura detalhada](docs/architecture.md) · [Personas e responsabilidades](docs/adr/0007-personas-and-developer-experience.md)

## Três fluxos centrais da POC

### 1. IaC Stack: provisionamento Terraform via GitOps

O [IaC Stack](https://iacstack.io/) é um controller Kubernetes que acompanha intenções declaradas como objetos `IaCStack` e coordena o ciclo de execução da infraestrutura. Na POC, o controller e o Argo Workflows rodam **centralizados no Hub**. O bootstrap inicial do Hub é a exceção: o Terraform roda de fora para criar a base que permitirá o uso de GitOps.

Depois do bootstrap, o fluxo de provisionamento é:

`PR aprovado no Git → Argo CD cria/sincroniza o IaCStack no Hub → controller dispara Argo Workflow → Terraform plan → OPA → aprovação humana quando exigida → apply do plano aprovado → status no IaCStack`

A intenção declara **entidade e ambiente**, não credenciais. Na Spoke UAT, use `entity: contoso-bank` e `environment: uat`; os IaCStacks são sincronizados em `contoso-bank-uat` **no Hub**. `contoso-bank-prd` está reservado, sem controller, permissões ou stacks de PRD. O cadastro mantém `entity-a` como ID técnico para preservar nomes AWS, roles, parâmetros SSM e state. A esteira resolve conta, região, role autorizada e state segregado por stack a partir da configuração da plataforma. A trilha usa UAT, com states separados para IAM, rede e EKS. S3 e Aurora entram junto com o deploy do domínio Faturas no `make all`; PROD fica para depois. O Argo CD sincroniza o objeto, mas não executa Terraform. [Fluxo na POC](docs/flows/iacstack.md) · [Contrato de execução](docs/flows/iacstack-execution-contract.md)

### 2. GitOps Bridge: do output Terraform ao consumo no cluster

Cada raiz Terraform escolhe os **metadados não secretos** que publica. As raízes publicam no **SSM Parameter Store**, no próprio apply: ARNs de runtime em IAM, IDs de VPC e sub-redes em Network, metadados dos clusters em EKS e metadados separados para S3/Aurora. O **External Secrets Operator (ESO)** materializa os valores no cluster; o Argo CD sincroniza os manifests que os referenciam, **sem ler o state Terraform**. [GitOps Bridge](docs/flows/gitops-bridge.md)

### 3. GitOps da plataforma e das aplicações

O **Argo CD central** do Hub instala os componentes compartilhados e sincroniza as intenções de infraestrutura. O **Argo CD local** no Management da Spoke entrega aplicações aos clusters autorizados a partir dos repositórios das squads. Cada recurso Kubernetes tem um responsável pela sincronização; o GitOps local não é um segundo executor de infraestrutura. [Fluxo GitOps](docs/flows/gitops.md)

> **Arquitetura-alvo:** Terraform via IaC Stack provisiona os recursos AWS, inclusive EKS. Dentro dos clusters, o Crossplane vai reconciliar a API de microsserviços e os recursos Kubernetes que ela compõe, como namespaces, Deployments e Services. O Argo CD sincroniza as declarações no Git; não gerencia os mesmos objetos gerados pelo Crossplane. O Lab 22 e o `make all` mantêm a implementação de referência atual até a validação da nova API. [Divisão de responsabilidades](docs/adr/0012-crossplane-application-api.md)

## Execução completa

[`make all`](labs/README.md) verifica a imagem pública e monta Hub, UAT, S3, Aurora e [Faturas no PCI e Ping no Non-PCI](labs/22-uat-faturas.md), seguidos da [observabilidade da Spoke UAT](labs/26a-uat-observability-infra.md). O bootstrap do Hub é o mesmo da trilha inicial. Cada apply Terraform exige revisão e aprovação. O Aurora e a infraestrutura AWS têm custo. Os serviços K8s são privados por padrão; [`make apps-ui`](labs/apoio/spoke-apps-alb.md) publica Faturas e Ping por dois ALBs HTTPS da UAT, com acesso IPv4 público e custo separado. É uma exceção para o lab descartável: subir, testar e desmontar, sem dados reais. O backend S3 do Terraform continua separado do ciclo da infraestrutura.

## Onde a POC está hoje

- **Hub EKS:** primeiro sync gerenciado a partir de `main` e Simulator concluído em `Verified` no EKS. [Bootstrap](labs/01-platform-management-cluster.md) · [Evidências do Simulator](labs/apoio/iacstack-simulator.md#evidências-de-aceite)
- **UAT:** o roteiro separa IAM, Network e EKS, depois faz onboarding e consumo do Bridge. [Estado e próximos aceites](docs/learning-roadmap.md#estado-da-poc)
- **Observabilidade:** topologia definida, com coleta por ambiente e consulta central. [Fluxo e critérios de aceite](docs/flows/observability.md)

## Acompanhar ou reproduzir

- **Acompanhar a construção.** O roteiro mostra a sequência, as dependências e os critérios de aceite por etapa. [Roteiro](docs/learning-roadmap.md)
- **Reproduzir um marco.** O índice distingue guias executáveis de etapas que ainda têm critérios de aceite. O percurso começa no bootstrap do Hub EKS. [Laboratórios](labs/README.md)
- **Entender as decisões e encontrar os componentes.** [ADRs](docs/adr/README.md) · [Estrutura do monorepo](docs/repository-structure.md) · [Fundamentos de Platform Engineering](docs/fundamentos/README.md)

Antes de operar na AWS, confirme identidade, conta, região, permissões, custo e autorização da operação. [Segurança e entrega incremental](docs/adr/0004-aws-security-and-roadmap.md)

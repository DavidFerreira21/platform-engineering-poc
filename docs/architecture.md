# 🏗️ Arquitetura da Platform Engineering POC

[← Índice da documentação](README.md) · [Infraestrutura física AWS](infrastructure/README.md)

[← Início](../README.md) · [Infraestrutura AWS](infrastructure/README.md) · [Decisões atuais](adr/README.md) · [GitOps Flow](flows/gitops.md) · [Monorepo](repository-structure.md) · [Roadmap](learning-roadmap.md)

> [!NOTE]
> O lab usa o Hub EKS Auto Mode na conta da plataforma. O desenho descreve a topologia-alvo na AWS e o modelo de ownership que o monorepo exercita. Os exemplos usam entidades e Domains fictícios. Operações AWS exigem autorização por etapa.

## 1. Modelo arquitetural

A POC demonstra uma plataforma **Kubernetes-native** de governança central e consumo federado. Existem duas dimensões distintas:

- **Planos:** Experience Layer, Control Plane, Workflow Plane, Observability Plane e Data Plane. Control Plane e Workflow Plane ficam na conta da Plataforma em torno do Hub EKS. O Observability Plane distribui coleta e armazenamento por Environment e centraliza a consulta.
- **Quatro camadas de ownership:** **Foundation → Entity Core Infrastructure → Domain Infrastructure → Domain Applications**. Elas classificam responsabilidade de mudança e lifecycle, **não** representam planos ou clusters adicionais.

A **Entity** reúne a operação organizacional. Um **Environment** (UAT/PROD) é o contexto de uma conta AWS. O **Domain** é a unidade lógica de negócio, consumo, ownership e governança: possui Capabilities e aplicações em um ou mais Environments. **Capability** é o produto técnico provisionável, como `ObjectStorage`.

**Environment não é sinônimo de Core Infrastructure**: o ambiente é a conta toda, incluindo Core e os recursos dos Domains.

## 2. Visão geral

**Fluxos técnicos.** [GitOps Flow](flows/gitops.md) · [IaCStack Flow](flows/iacstack.md) · [GitOps Bridge Flow](flows/gitops-bridge.md) · [Fluxo de observabilidade](flows/observability.md).

![Conectividade do Hub com a Spoke UAT do Contoso Bank](infrastructure/diagrams/infra-conectividade-aws.svg)

[Abrir as vistas de infraestrutura do Contoso Bank](infrastructure/README.md). O desenho resume as fronteiras do Argo CD; a [entrega com Helm](../labs/22-uat-faturas.md) está detalhada no Lab 22. PROD/PRD não está ativo. O [diagrama original](arquitetura%20Plataform.png) fica como registro histórico das contas e responsabilidades. A coleta distribuída foi exercitada no recorte da Spoke UAT; a consulta central pelo Grafana ainda aguarda aceite na AWS.

A topologia-alvo abrange o Hub EKS, as spokes, as Capabilities AWS, o GitOps Bridge e o plano de observabilidade. O estado dos aceites, as dependências entre etapas e as evidências ficam no roteiro. [Estado da POC](learning-roadmap.md#estado-da-poc)

| Plano | Responsabilidade |
| :--- | :--- |
| **Experience Layer** | Consumidores independentes: Backstage, CLI, PR GitOps, AI/MCP; Backstage não é gateway obrigatório |
| **Control Plane** | Kubernetes API Server, IaC Stack Controller, RBAC e admission Kubernetes |
| **Workflow Plane** | Argo CD central, Argo Workflows, runner e Policy Engine da implementação de referência |
| **Observability Plane** | Amazon Managed Grafana para consulta central e CloudWatch para os sinais do Hub, na conta da Plataforma. OTel Collectors por cluster, AMP e S3 por Environment, OTel Gateway, Loki e Tempo no Management EKS. |
| **Data Plane** | Contas AWS das Entities, Core compartilhado, Domains, Management EKS com Argo CD local e EKS PCI/Non-PCI |

## 3. Quatro conceitos e seus contratos

| Conceito | Definição | Implementação **inicial** |
| :--- | :--- | :--- |
| **Entity** | Identidade organizacional que contém Environments e Domains | Organização declarativa no Git |
| **Environment** | Ambiente UAT/PROD da Entity associado a conta AWS, região e componentes previstos de Foundation e Core | Registros `common.yaml` e `environment.yaml` versionados/validados, **não CRD** |
| **Domain** | Unidade lógica de negócio que possui aplicações, namespaces, Capabilities, owners, padrões e políticas | Registro **único** `domain.yaml` por Domain, **não XRD** |
| **Capability** | Produto técnico consumível, com tipo, schema, lifecycle e status próprios | Oferta especializada; implementação inicial via módulos Terraform e `IaCStack` |

A mesma identidade de Domain pode ter recursos diferentes em UAT e PROD. Um bucket, banco ou aplicação pertence ao par **Domain + Environment**. O namespace é a materialização do Domain em um cluster, não sua definição. O Core pertence ao Environment, nunca ao lifecycle de um Domain específico. **MSK está fora do escopo inicial**.

Os registros de Environment e Domain usam o identificador lógico `contoso-bank` do [cadastro comum](../foundation/config/common.yaml). Os arquivos ficam sob `contoso-bank/`; o ID técnico `entity-a` preserva o vínculo com o state, os nomes AWS e os parâmetros SSM. A Foundation mantém o registro da UAT.

```yaml
# foundation/config/contoso-bank/uat/environment.yaml
entity: contoso-bank
environment: uat
foundation:
  networkBaseline: true
core:
  eksManagement: true
  eksNonPci: true
  eksPci: true
```

As flags de Foundation e Core do registro descrevem a topologia prevista; não habilitam diretamente os recursos das raízes Terraform. Os YAMLs de stack (`network.yaml`, `eks.yaml`) e seus overrides determinam a configuração efetiva. Em UAT, as raízes IAM e Network preparam roles e VPC; a raiz EKS cria Management, Non-PCI e PCI. A entrega dos workloads é posterior, pelo Argo local (Lab 22). A integração AWS deve validar a conta e região do cadastro comum e identidade do destino aprovado. O provisionamento exige execução e aprovação próprias. [Foundation](../foundation/README.md).

Exemplo **ilustrativo** de Domain (identidade única):

```yaml
# data-plane/contoso-bank/domains/faturas/domain.yaml
domain: faturas
entity: contoso-bank
owners: [team-faturas]
environments: [uat, prod]
policies:
  profile: standard
```

Esses YAMLs **não são manifests Kubernetes** e não devem ser sincronizados diretamente pelo Argo CD central. Inicialmente são lidos por validações e ferramentas de workflow. A vinculação confiável **Entity + Environment + Domain → conta/IAM/namespace** precisa ser construída e testada: consumidores não podem escolher credenciais AWS arbitrárias.

**`ObjectStorage` e `Database` são as duas primeiras Capabilities da POC**, nessa ordem. A implementação de referência de `Database` usa **Amazon Aurora PostgreSQL** (cluster Aurora), sem assumir que uma definição lógica de `Database` tenha de se limitar a Aurora em versões futuras; `Messaging` e `ComputeInstance` ficam no roadmap. **Não criar `CapabilityClaim` genérico.** Capabilities e Deployments são solicitações independentes.

### Decisões complementares da arquitetura-alvo

- **Contrato Terraform.** `IaCStack` é o CRD Kubernetes próprio do Hub que representa **infraestrutura desejada** de Foundation/Entity Core. O Argo CD central sincroniza o manifesto. O controller Go coordena a execução inicial, as checagens periódicas e as dependências, preservando um Workflow ativo por CR. O CR seleciona um alias cadastrado ou o default. A autorização operacional é habilitada por padrão, mas configurável por integração. A pipeline de referência em Argo Workflows resolve Git, contexto e state, avalia o plano com OPA e aplica a alteração autorizada após o claim. O adapter entrega o resultado tipado ao controller, que atualiza o status do CR. [ADR-0009](adr/0009-iacstack-runtime.md) · [Execution Contract](flows/iacstack-execution-contract.md).
- **Domain Applications:** o código e o CI ficam no repositório separado da aplicação. Neste recorte do lab, os charts e valores de referência ficam no Git do monorepo e o Argo CD local renderiza Helm e reconcilia os objetos de aplicação. No modelo-alvo, a squad pode manter a própria declaração no repositório do serviço. O pipeline faz build/testes/scans e publicação, propõe atualização declarativa GitOps; **Argo CD local** em cada Management EKS faz o deploy nos EKS PCI/Non-PCI autorizados. O workflow CI existente neste monorepo só valida a POC.
- **Management EKS.** Argo CD local, Operators a escolher, Collector local e serviços de ingestão de logs e traces do ambiente. O Collector captura também as métricas do Argo CD local.
- **Observabilidade do controller:** logs JSON, Events Kubernetes e métricas nativas e por CR já são disponibilizados sem dependência de coletores ou backends externos. A saúde deriva do status persistido; a coleta e os alertas pertencem ao operador. [Operação](../control-plane/iacstack/README.md).
- **Observabilidade por ambiente.** Collectors enviam métricas diretamente ao AMP. Logs e traces vão ao OTel Gateway no Management EKS e seguem para Loki e Tempo com armazenamento S3. O Grafana na conta da Plataforma consulta AMP via IAM cross-account e Loki/Tempo via PrivateLink e proxy autenticado. O Hub configura logs de control plane do EKS para o CloudWatch; o [Lab 26d](../labs/26d-hub-grafana.md) verifica a ingestão, sem presumir coleta de logs de workloads. Já foram observados no Loki os logs das sondas `/health` e `/ready` do Faturas no PCI. Isso não valida o isolamento PCI, traces de negócio do Faturas nem o acesso central pelo Grafana. [ADR-0010](adr/0010-observability-topology.md) · [Diagrama e critérios de aceite](flows/observability.md)

### Personas, limites de abstração e modelo de consumo

Existem **três personas**, não quatro equipes para as quatro camadas de ownership:

| Persona | Papel | Conhecimento e responsabilidades |
| :--- | :--- | :--- |
| **Platform Team** | Construir/operar a plataforma como produto | Control/Workflow/Observability Planes, contratos, módulos/Compositions, policies, Golden Paths, Foundation e Entity Core compartilhados |
| **DevOps Federado (Federated DevOps Team)** | Ponte técnica entre plataforma e squads | Conhece catálogo/contratos e mantém **Domain Infrastructure**, usando Capabilities para Database, ObjectStorage, Messaging, alterações e upgrades; solicita evolução da plataforma quando necessário |
| **Squads de Produto (Application Team / Developers)** | Construir o produto de negócio | Código, testes, CI/CD, imagens e **manifests Kubernetes da aplicação** no repositório da squad, consumindo Starter Kits e padrões da plataforma sem conhecer motores internos |

**O desenvolvimento não precisa aprender a implementação interna de Terraform ou Argo para criar um serviço.** O DevOps Federado tem conhecimento mais aprofundado de consumo e lifecycle das Capabilities, mas não administra o Control Plane nem os módulos centrais. EKS compartilhado e seu upgrade/provisioning são governados pelo Platform Team (DevOps Federado pode propor).

**Dois tipos de Capabilities:** **Infrastructure Capabilities** (ofertas de recursos AWS consumidas pelo DevOps Federado) e **Application Capabilities** (padrões de runtime/build/deploy/telemetria consumidos pelos desenvolvedores; não exigem CRD próprio). Um **Golden Path / Starter Kit** combina padrões e automações para uma jornada específica. Backstage, CLI e Git são canais alternativos; Backstage não é gateway obrigatório.

**Aplicação de referência da POC: Python FastAPI + Jinja2/HTML/CSS.** A Etapa 22 declara um Ping HTTP mínimo no Non-PCI e Faturas no PCI. O Argo local renderiza o Helm e sincroniza os objetos Kubernetes nos destinos autorizados. Na **Fase 5 (Etapas 22–25)**, a squad entrega **Cartões e Faturas**, a aplicação de referência do banco digital fictício. O **Aurora PostgreSQL** guarda compras simuladas e fechamentos; a interface mostra a fatura na tela e oferece o PDF armazenado no bucket privado **S3**, com provisionamento via IaC Stack. A esteira **GitHub Actions → GHCR → atualização GitOps → Argo CD local** constrói e entrega a aplicação. A **Fase 7 (32–33)** estrutura a experiência e a **Fase 8 (34–35)** reutiliza a aplicação para comprovar o Golden Path com as três personas. [ADR-0007](adr/0007-personas-and-developer-experience.md)

## 4. Quatro camadas de ownership

| Camada | Quem solicita | Quem controla execução e lifecycle | Recursos / motor |
| :--- | :--- | :--- | :--- |
| **Foundation** | Plataforma central; federado pode propor PR | Plataforma central | Conta, landing zone, rede, IAM; **Terraform** e configurações por Entity/Environment |
| **Entity Core Infrastructure** | DevOps federado nos limites autorizados | Plataforma governa componentes críticos | Três EKS e recursos comuns por Environment; **Terraform para EKS** |
| **Domain Infrastructure** | DevOps Federado (solicita/gerencia intenção no Git) | DevOps Federado sob guardrails da plataforma; IaC Stack central coordena | Database e ObjectStorage via perfis Terraform da trilha UAT; Messaging em planejamento |
| **Domain Applications** | Application Team | Squad mantém código e manifests no repo da aplicação; GitHub Actions CI/CD + Argo CD local | Código, testes, build/scan/publicação, manifests de aplicação, Deployments/Services/HPA e runtime autorizado |

Cada objeto tem **um único responsável pelo seu estado desejado**. Terraform via IaC Stack gerencia os recursos AWS. O Argo CD local é o único reconciliador dos workloads do Lab 22; Helm é o formato de empacotamento e renderização, não outro motor de deploy. Terraform administra Foundation/EKS e também entrega S3 e Aurora de Domain Infrastructure na UAT nesta fase, com execução via IaC Stack. Core futuro pode conter Capability compartilhada, desde que tenha owner explícito e não seja excluída pela remoção de um Domain consumidor.

## 5. Organização do monorepo

```text
platform-engineering-poc/
├── control-plane/                       # IaCStack e contratos ativos
├── workflow-plane/                      # GitOps central, Workflows, runner e Policy Engine
│   └── argocd/hub/                      # AppProjects e catálogo de add-ons do Hub
├── observability-plane/
├── foundation/                          # infraestrutura central
│   ├── modules/
│   ├── stacks/platform-hub/             # bootstrap Terraform e perfis de capacidade do Hub
│   └── config/contoso-bank/
│       ├── uat/environment.yaml
│       └── prod/environment.yaml
├── data-plane/
│   └── contoso-bank/
│       ├── core-infrastructure/         # compartilhado por ambiente
│       │   ├── uat/
│       │   │   ├── iam/                # roles de runtime
│       │   │   ├── network/            # VPC e sub-redes
│       │   │   └── eks/                # Management, PCI e Non-PCI
│       │   └── prod/
│       │       ├── management-eks/
│       │       ├── eks-pci/
│       │       └── eks-non-pci/
│       └── domains/
│           └── faturas/
│               ├── domain.yaml          # identidade única
│               ├── uat/
│               │   └── infrastructure/  # intenções IaCStack · DevOps Federado
│               └── prod/
│                   └── infrastructure/  # intenções IaCStack · DevOps Federado
├── docs/
├── labs/                               # guias das etapas
└── tests/
```

**Repositório da aplicação de teste.** [Cartões e Faturas](https://github.com/DavidFerreira21/platform-engineering-poc-app) já mantém `app/`, `tests/`, `container/` e `.github/workflows/`. O **Argo CD local** da UAT usa os charts e os valores de referência deste monorepo no Lab 22 para aplicar os workloads.

**Esta é a árvore-alvo.** A Etapa 01 provisiona o Hub EKS na conta de plataforma. As Etapas 13–15 usam o registro UAT para IAM, Network e EKS; a Etapa 31 prevê PROD para testar isolamento. Novos diretórios de Domain e Foundation acompanham as respectivas entregas. A [estrutura](repository-structure.md) especifica essa transição.

O monorepo demonstra autonomia via PR, revisão de paths e eventualmente CODEOWNERS. **CODEOWNERS sem regras de proteção não basta;** também são necessários RBAC Kubernetes, admission, IAM por conta e AppProjects Argo CD. Terraform state fica fora do Git.


## 6. Registro e entrega de um Domain

A Etapa 34 generaliza a jornada do registro de Domain em `data-plane/<entity>/domains/<domain>/domain.yaml` com identidade, ownership e Environments autorizados. Cada entrega passa por revisão no Git.

- **Infraestrutura do Domain.** O DevOps Federado declara as Capabilities necessárias em `data-plane/<entity>/domains/<domain>/<env>/infrastructure/`. O Argo CD central sincroniza os objetos `IaCStack` no Hub; o workflow executa Terraform no destino aprovado. S3 e Aurora têm perfis habilitados para a trilha UAT; PROD e outras ofertas seguem no roteiro.
- **Configuração e aplicação.** O onboarding prepara namespaces e controles compartilhados; o Argo CD local renderiza Helm e reconcilia os workloads nos destinos autorizados. Na Etapa 35, a squad demonstra a entrega com código, CI e manifests Kubernetes no repositório da aplicação.
- **Prontidão.** Verificar, por Environment, as condições `Ready` das Capabilities solicitadas e o estado de sincronização e saúde dos recursos Kubernetes. O registro de Domain documenta identidade e ownership.
- **Remoção.** Descomissionar recursos por operação aprovada, após avaliar dependências e retenção.

## 7. Três fluxos sem sobreposição

### Foundation / Entity Core: Terraform orquestrado

```text
foundation/config/ ou core-infrastructure/ (Git)
  → validação de intenção + PR/aprovação
  → Argo CD central → Kubernetes API / IaCStack CR
  → IaC Stack Controller → Argo Workflows
  → Pipeline: resolução de Git, contexto e state → plan → OPA e decisão
     ├─ NoChanges → resultado sem alteração
     ├─ AutoApply ou aprovação → autorização e claim → apply → verify
     └─ Bloqueio → status ReconcileBlocked
  → resultado tipado e nova checagem conforme o intervalo de drift
```

O Bootstrap Terraform central é reutilizado por configuração de Entity/Environment, com **state segregado**. Inicialmente pode rodar em um lab manual e auditável. **Argo CD não executa Terraform**. Criar conta AWS automaticamente é possibilidade futura, **não exige `AWSEnvironment` CRD/controller próprio agora**.

O controller encaminha a fonte declarada e o mapa de inputs. A interface de execução e o adapter Argo traduzem os sinais de execução. Git, identidade efetiva, backend, variáveis e política são resolvidos pela pipeline, que publica uma referência imutável e um vínculo opaco de destino. Argo é o único tipo de adapter implementado; a instalação pode cadastrar vários WorkflowTemplates Argo, com aliases e ServiceAccounts próprios. O fluxo acima representa a pipeline de referência governada, não etapas obrigatórias para todo template. Cada integração respeita o contrato configurado, incluindo resolução e resultado; o handshake pode ser desabilitado sem desabilitar políticas ou aprovação humana. Sem claim, o controller não infere o início do apply nem cancela automaticamente uma execução ativa para substituí-la. O Platform Team controla templates, identidades e políticas. [ADR-0009](adr/0009-iacstack-runtime.md) · [Execution Contract](flows/iacstack-execution-contract.md).

### Evolução planejada do IaCStack

1. **Etapas 01–02.** Provisionar o Hub EKS e validar o primeiro sync com Argo CD gerenciado.
2. **Etapas 02–04.** Instalar Argo Workflows, API e runtime do IaC Stack no Hub; o Simulator é opcional.
3. **Etapas 13–15.** Preparar UAT e backend; gerar, aprovar e aplicar IAM, Network e EKS nessa ordem.

No Simulator, a alteração verificada chega a um ConfigMap no Hub. A integração das raízes AWS ao mesmo contrato de execução começa na Etapa 13. As Etapas 28–29 exercitam drift e políticas em UAT.

### Domain Infrastructure: IaC Stack central

```mermaid
flowchart LR
  D["DevOps Federado"] --> G["PR: intenção do Domain"]
  G --> CD["Argo CD central"]
  CD --> API["IaCStack na API do Hub"]
  API --> C["IaC Stack Controller"]
  C --> W["Argo Workflows: plan → OPA → aprovação"]
  W --> AWS["Terraform: apply na conta autorizada"]
  W -. "resultado" .-> C
```

A trilha usa o mesmo contrato central que entrega Foundation e Entity Core. A intenção identifica `entity` e `environment`; a esteira resolve conta, região, role e state autorizado. As ofertas `ObjectStorage` e `Database` estão nos Labs 20–21; a homologação ponta a ponta na AWS permanece separada. [Fluxo do IaCStack](flows/iacstack.md) · [Decisão de escopo](adr/0011-iacstack-central-first.md)

### Domain Applications: GitHub Actions → Helm → Argo CD local

```text
Repositório da squad: código + CI → imagem publicada no GHCR
Git da POC no Lab 22: chart + values.yaml → Argo CD do Management
  → Helm renderiza Deployment, Service e demais objetos do chart
  → Argo CD aplica e reconcilia no EKS PCI ou Non-PCI autorizado
```

No Lab 22, o código e o CI de Faturas já estão no repositório da aplicação; os charts, os valores e as Applications de referência ficam no monorepo. No modelo federado futuro, a squad pode manter sua configuração de entrega no próprio repositório. O CI publica a imagem; a promoção propõe um novo digest no Git. Nem o CI nem o Hub aplicam esses workloads diretamente. **Infrastructure Capabilities** continuam no monorepo sob gestão federada, executadas por IaC Stack e Terraform. Namespaces e controles compartilhados são do onboarding, não dos charts das aplicações.

**Lab 22: aplicações com Helm.** O Argo CD local renderiza os charts a partir do Git e sincroniza Faturas no PCI e Ping no Non-PCI. Namespaces e controles compartilhados ficam no onboarding. CI, provisionamento AWS e GitOps Bridge mantêm seus responsáveis. O aceite AWS ainda precisa conferir prontidão e integração. Crossplane é uma [evolução futura](adr/0012-crossplane-application-api.md), não uma dependência deste fluxo.

## 8. Segurança, exclusão, drift e falhas

- **AWS real.** Validar o registro de UAT antes da primeira execução real e o de PROD para os testes de isolamento entre contas. Conferir identidade e conta via STS, região de destino, credenciais temporárias, IAM mínimo, orçamento e aprovação explícita **a cada execução**. A automação de criação de contas é uma extensão opcional.
- **Isolamento:** validar negativa para tentativas de Domain A acessar Domain B ou UAT selecionar role/conta PROD. Paths Git e namespaces não equivalem a isolamento de contas AWS.
- **Exclusão:** conta AWS **nunca** é apagada por excluir YAML; EKS só com gate e análise de dependências. Capabilities devem ter políticas de retenção/deletion testadas. Finalizer **não é aprovação humana**.
- **Drift:** IaC Stack pode agendar verificação de drift e remediação conforme a política; Terraform não reconcilia sem execução; Argo CD local continua operando aplicações se seu acesso ao Git e clusters permanecer válido.
- **Observabilidade:** correlacionar revisão Git, aplicação Argo CD, execução Terraform, XR, condições `Ready` e eventos AWS.

## 9. Nascimento de uma entidade e ordem de implementação

**Conectividade GitOps.** O Hub EKS adota Amazon EKS Capability for Argo CD como Argo CD central. Platform, UAT e PROD têm VPCs isoladas, NAT Gateway e acesso privado às APIs EKS. O Hub e o Management da UAT também habilitam acesso público IPv4 (`0.0.0.0/0`) apenas no lab descartável. PCI e Non-PCI permanecem só privados. Registro por ARN e Access Entries permite sincronização cross-account pela conectividade gerenciada AWS, sem Peering/TGW. O próprio Hub EKS também requer registro por ARN. Argo CD local permanece no Management EKS. Essa conectividade gerenciada se limita à sincronização de APIs pelo Argo CD central. [ADR-0008](adr/0008-managed-argocd-connectivity.md)

**Fluxo operacional alvo.** Foundation cria ou adota contas e rede → Entity Core prepara EKS e Argo CD local → intenções aprovadas de infraestrutura são executadas pelo IaC Stack central → workloads de Domain Applications são entregues por Argo CD local.

**Ordem incremental da POC.** Hub EKS e primeiro sync GitOps → IaC Stack → IAM → Network → EKS (Management, PCI e Non-PCI) → registro dos clusters e consumo do Bridge → S3/Aurora via IaC Stack → Faturas no PCI e Ping no Non-PCI via Argo local → observabilidade, drift e isolamento → Experience Layer → Golden Path. O [Roadmap V2](learning-roadmap.md) organiza o trabalho em **8 fases**, com numeração histórica preservada. A UAT usa `contoso-bank-uat` para organizar as intenções no Hub. O destino PCI é didático e não comprova isolamento ou conformidade. O PRD está reservado, sem operação na trilha.

## 10. Decisões vigentes e pontos abertos

**Observabilidade.** A topologia por Environment e a consulta pelo Hub estão definidas no [ADR-0010](adr/0010-observability-topology.md). Dimensionamento, retenção, recuperação após falha de ingestão e fronteiras PCI serão verificados no roadmap. A seleção de Operators locais segue por add-on.

**Fechado:** Domain como unidade lógica de consumo/ownership, Environment como destino AWS, Entity como organização, Capability como oferta especializada, quatro camadas (incluindo **Domain Applications**), monorepo, Terraform via IaC Stack central para a trilha de infraestrutura, GitOps central de infra e local de aplicações, AWS real gradual e Auto Mode como preferência.

**A validar no roteiro:** federação do Provider AWS na UAT com renovação de sessão, arquitetura de rede e custo do Aurora PostgreSQL, schema dos YAMLs, transformação segura de registros lógicos em escopo/credenciais, distribuição de namespaces/quotas ao GitOps local, gates, observabilidade, PCI e necessidade eventual de uma API/controller de ciclo de vida de contas.

[Decisões](adr/README.md) · [Monorepo](repository-structure.md) · [Roteiro](learning-roadmap.md)

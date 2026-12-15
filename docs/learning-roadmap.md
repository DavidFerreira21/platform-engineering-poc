# Roteiro da POC

[← Início](../README.md) · [Arquitetura](architecture.md) · [Guias das etapas](../labs/README.md) · [GitOps](flows/gitops.md) · [IaCStack](flows/iacstack.md) · [Observabilidade](flows/observability.md)

A POC é montada em **oito fases**. Cada etapa instala um bloco ou valida um comportamento sobre os blocos já instalados. Os diretórios de implementação seguem os componentes. A numeração existente foi preservada para manter links e referências. Primeiro sync, Simulator e LabMessage são exercícios opcionais; os pré-requisitos da UAT estão no guia da Spoke Foundation. As etapas futuras descrevem entregas e evidências esperadas. [Convenção dos guias](../labs/README.md#como-ler-e-reproduzir-uma-etapa)

## Estado da POC

| Marco | Evidência registrada | Próximo aceite |
| --- | --- | --- |
| Hub EKS | Workload descartável concluído e primeiro sync gerenciado a partir de `main`. [Etapa 01](../labs/01-platform-management-cluster.md#o-que-observar) · [Etapa 02](../labs/02-argocd-central.md#evidência-no-hub-eks) | Consolidar o catálogo de add-ons no EKS. |
| IaCStack e Crossplane | O Simulator terminou em `Verified` e o Crossplane reconciliou o ConfigMap de demonstração no Hub EKS. [Simulator](../labs/06-iacstack-simulator.md#evidências-de-aceite) · [Crossplane](../labs/08-crossplane-gitops.md#evidências-de-aceite) | Conferir a prontidão na instalação do Hub; usar as demos apenas se for preciso reproduzir evidências. |
| Spokes AWS e observabilidade | A rede da UAT foi exercitada no ciclo anterior; a Spoke Foundation está versionada; os EKS de workload ficam para depois. A topologia de observabilidade está definida. [Raízes Terraform](../foundation/stacks/README.md) · [ADR-0010](adr/0010-observability-topology.md) | Preparar UAT, validar identidade e backend, aplicar a Spoke Foundation e avançar até o aceite de observabilidade nas Etapas 26–27. |

Os quadros das fases descrevem **evidências esperadas para aceitar cada etapa**. O estado acima registra o que foi observado nas execuções documentadas.

## Trilha atual: da preparação até a Spoke Foundation

A ordem abaixo é a ordem do roteiro. Os nomes dos arquivos e os alvos do Makefile preservam os identificadores anteriores. Verificações funcionais ficam no [guia de testes manuais](../labs/testes-eks.md), fora da subida padrão.

| Passo | O que entra |
| :--- | :--- |
| **01** | [Preparar contas, entidades e ambiente local](../labs/00-prerequisites.md). Reutilizar o IAM já existente na UAT. |
| **02** | [Bootstrap do Hub](../labs/01-platform-management-cluster.md): backend S3, rede, EKS e Argo CD gerenciado. Registrar o Hub por ARN. |
| **03** | [Instalar o Argo Workflows](../labs/03-argo-workflows.md) pelo Argo CD. Não é preciso fazer um sync de demonstração antes. |
| **04** | Instalar [API do IaC Stack](../labs/04-iacstack-crd.md), [controller e runtime](../labs/05-iacstack-runtime.md). Não iniciar o Simulator na subida padrão. |
| **05** | [Instalar o Crossplane Core](../labs/07-crossplane-core.md). Não instalar LabMessage na subida padrão. |
| **06** | [Subir a Spoke Foundation](../labs/09-14-uat-spoke-foundation.md) com a pipeline GitOps: VPC, quatro grupos de subnets, IAM do cluster, EKS Management e GitOps Bridge. Parar aqui, sem criar EKS Non-PCI nem PCI. |

Neste lab descartável, o Hub e o Management da UAT mantêm a API privada e habilitam o endpoint público IPv4 com `0.0.0.0/0`. É uma exceção de laboratório para simplificar a subida e a desmontagem, não um padrão de produção. A autorização IAM e Kubernetes continua obrigatória.

## Depois do recorte atual

Os IDs históricos abaixo preservam dependências e ligações com os guias posteriores. São próximas entregas documentadas, não instruções para executá-las agora.

| ID de referência | Entrega posterior |
| :--- | :--- |
| **15** | EKS Non-PCI em state separado, consumindo VPC e subnets da Foundation. |
| **16** | Onboarding pelo Argo CD central, add-ons e Argo CD local no Management. |
| **17** | Consumo por ESO dos parâmetros do GitOps Bridge. |
| **18** | Primeiro deploy de workload Non-PCI, após provisionar o destino. |

O EKS PCI fica para o exercício de isolamento da Etapa 30. A consulta privada da observabilidade permanece prevista nas Etapas 26–27.

## Fase 4 — Domain Infrastructure com Crossplane

Entregar as primeiras Capabilities AWS a partir de contratos Kubernetes declarativos. Os Providers reconciliam recursos no Environment autorizado, sem Terraform Workflow para cada Capability.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **19** | Provider AWS e identidade Crossplane no Hub | Provider assume role temporária em UAT; conferir acesso correto, renovação e rejeição de destino não autorizado |
| **20** | `ObjectStorage` via Crossplane | XRD/Composition solicitam um bucket S3 na conta UAT; verificar condições, permissões e política de remoção |
| **21** | `Database` via Crossplane | XRD/Composition criam Aurora PostgreSQL em sub-redes autorizadas; conferir prontidão, acesso, custo e teardown planejado |

**Marco da fase:** `ObjectStorage` e `Database` são capacidades reais e disponíveis para a aplicação da Fase 5. O **Domain Infrastructure** é gerenciado pelo DevOps Federado no Golden Path; a primeira implantação técnica das Capabilities é conduzida pelo Platform Team.

## Fase 5 — Primeira aplicação e esteira CI/CD

Construir uma aplicação **mínima e funcional** usando a infraestrutura pronta. O cenário é **Rastreamento de Encomendas**: uma tela permite registrar o recebimento e consultar os últimos recebimentos. O código, os testes, a configuração de deployment e a pipeline CI ficam em **repositório separado, sob ownership da squad**, conforme o [ADR-0007](adr/0007-personas-and-developer-experience.md).

**Stack escolhida:** **Python + FastAPI** para backend HTTP/API e **Jinja2 + HTML/CSS** para uma interface renderizada pelo servidor. Não usar Django, React ou um segundo backend nesta POC. O banco será **Aurora PostgreSQL** da Capability `Database`; a API gravará um **JSON de evidência de recebimento** no S3 da Capability `ObjectStorage`. O S3 não substitui logs operacionais.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **22** | Aplicação de referência: FastAPI + Jinja2 | Frontend simples registra código da encomenda e lista recebimentos; API e testes locais funcionando |
| **23** | Integração da aplicação com Capabilities | API persiste código e timestamp no Aurora, grava evidência JSON no S3 e valida leituras, IAM mínimo e conectividade; sem credenciais fixas no código |
| **24** | CI da aplicação: GitHub Actions e Amazon ECR | Pipeline executa testes, build do contêiner, scan de segurança e push ao ECR com OIDC/credenciais temporárias; imagem identificada por digest |
| **25** | CD GitOps: promoção e deploy no EKS Non-PCI | CI propõe atualização de digest no manifesto/overlay versionado; após revisão, Argo CD local sincroniza a nova imagem; confirmar rollout e funcionamento da tela |

**Responsabilidades:** Platform Team oferece ECR, workflow/template reutilizável, RBAC e guardrails; a squad é owner do código, da versão e do release da aplicação; DevOps Federado é owner das solicitações de Capabilities. A pipeline **não faz `kubectl apply` imperativo**. Manifests e código permanecem inicialmente no mesmo repositório da aplicação, para reduzir complexidade. O deploy pode usar Helm ou Kustomize com defaults mantidos pela plataforma; não criar agora um CRD `Application` próprio.

**Decisão técnica ainda aberta para a Etapa 24:** escolher se o repositório ECR ficará na conta de plataforma ou na conta do Environment. O critério é permitir publicação autorizada por OIDC e pull da mesma imagem pelo EKS Non-PCI; se for cross-account, validar IAM e repository policy antes do deploy. Não decidir isso implicitamente pelo desenho do fluxo.

**Marco da fase:** uma alteração de código gera uma imagem versionada no ECR e chega ao Non-PCI via GitOps, usando Aurora e S3 reais. O objetivo aqui é implementar e validar a entrega; **a experiência self-service das três personas será demonstrada na Fase 8**, sem criar outra pipeline.

## Fase 6 — Observabilidade, operação e governança

Integrar a coleta e a consulta dos sinais do Hub e dos clusters do Environment. A Etapa 26 começa com Management e Non-PCI em UAT. As Etapas 30–31 ampliam a validação para PCI e PROD quando autorizados. O controller já expõe seus sinais operacionais localmente. A fase também consolida as validações de lifecycle e políticas na AWS. [ADR-0010](adr/0010-observability-topology.md) · [Fluxo e critérios de aceite](flows/observability.md)

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **26** | Telemetria do Hub e de UAT | Validar Collectors no Management e no Non-PCI, envio direto ao AMP e scrape do Argo CD local. Correlacionar métrica, log e trace de aplicação no Managed Grafana. Validar consulta ao AMP via IAM cross-account, a Loki/Tempo via PrivateLink e proxy autenticado. Conferir os sinais essenciais do Hub no CloudWatch. |
| **27** | Diagnóstico, recuperação e custos | Interromper o OTel Gateway em UAT, confirmar amostras no AMP com horário posterior ao início da falha e receber alerta de um check externo ao Management EKS. Após recuperar o Gateway, medir fila, perda de logs e traces e custo. |
| **28** | Drift Detection do IaCStack | Validar na AWS `driftCheckInterval` configurável, agendamento idempotente com jitter e verificação periódica; detectar alteração externa em stack UAT, registrar última/próxima checagem e condição/alerta **sem aplicar correção** |
| **29** | Reconciliação, destroy e políticas | Ampliar as regras OPA da Etapa 13 e comprovar **Auto Apply / Require Approval / Deny** com três planos de teste e evidências da etapa alcançada; testar drift, `plan -destroy` explícito, destroy on deletion com finalizer, proteção de dependências, aprovação humana e bloqueio de ações sensíveis |
| **30** | EKS PCI e isolamento PCI/Non-PCI em UAT | Reutilizar a **stack EKS** e habilitar PCI somente com autorização/custo aprovados; registrar com perfil restrito, aplicar add-ons autorizados e testar negações entre PCI e Non-PCI, incluindo escrita e consulta de telemetria. Sem PCI real, declarar somente validação lógica, não isolamento operacional |
| **31** | Registro de PROD e isolamento por Environment | Registrar conta PROD distinta, validar identity/mapping/negações e políticas UAT/PROD. Após provisionamento autorizado, validar segregação de workspaces, armazenamento e consulta, e testar continuidade da telemetria PROD durante falha em UAT. |

**Lifecycle de destruição na Etapa 29.** Validar na AWS o destroy explícito e o destroy na exclusão com finalizer. O Simulator já exercita os dois caminhos com plano salvo, proteção de dependências e aprovação humana. A exclusão padrão retém o recurso. A validação AWS inclui a política de retenção/orphan e usa o controller e a pipeline aprovados no Hub. [Dependências e destruição](flows/iacstack.md#5-dependências-e-destruição)

### Etapa 31 — Isolamento por Environment

Conferir a identidade e o mapeamento de PROD em uma conta distinta. Usar o registro declarativo e testar negações entre UAT e PROD antes de qualquer oferta de provisionamento em PROD.

**Marco da fase:** plataforma observável e governada, com drift controlado e provas de isolamento compatíveis com os ambientes **efetivamente provisionados**. Os testes avançados de PCI/PROD não autorizam automaticamente novas despesas AWS.

## Fase 7 — Experience Layer e Developer Experience

Formalizar os canais de consumo **sem colocar Backstage ou uma REST API adicional como pré-requisito**. A Kubernetes API continua sendo o contrato técnico das Capabilities e do IaCStack; Git, templates e ferramentas de acesso são interfaces possíveis.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **32** | Personas, ownership e permissões | Platform Team, DevOps Federado e Application Team operam com caminhos Git, RBAC, IAM, AppProjects e políticas limitados ao seu escopo |
| **33** | Catálogo de contratos e Starter Kit | Configuração mínima de aplicação, template de CI, padrão de deployment e instruções de consumo das Capabilities acessíveis por Git/CLI; Backstage permanece opcional |

**Marco da fase:** a experiência padronizada está pronta para ser exercitada por cada persona, com add-ons e módulos Terraform sob gestão do Platform Team.

## Fase 8 — Golden Path ponta a ponta

Reutilizar a mesma aplicação de Rastreamento de Encomendas e a pipeline construída na Fase 5. Aqui o foco é **validar a jornada federada inteira**, não reimplementar ferramentas ou fazer outro projeto de aplicação.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **34** | Primeiro Domain e solicitações de Capabilities via GitOps | Registrar `Domain`, ownership e Environments permitidos; DevOps Federado solicita `ObjectStorage` e `Database` por PR e acompanha condições no Crossplane central |
| **35** | Entrega integrada da aplicação pelo Golden Path | Squad altera FastAPI, CI testa e publica imagem no ECR, PR atualiza GitOps, Argo CD local promove e aplica no Non-PCI; frontend registra e consulta recebimentos no Aurora, com evidência S3 e telemetria |

**Marco da fase:** fluxo completo demonstrado com responsabilidades separadas, contratos versionados, governança, infraestrutura de domínio, CI/CD, GitOps e observabilidade.

## Regras transversais da POC

- **Construção incremental:** cada etapa deve **criar/integrar**, executar uma verificação objetiva e preservar as capacidades necessárias às etapas posteriores. O guia não é um curso exaustivo de cada ferramenta.
- **Contratos e ownership:** `Entity`, `Environment` e `Domain` são registros lógicos em Git; Capabilities são XRDs/Compositions do Crossplane; `IaCStack` é um CRD com controller próprio para Foundation/Entity Core. [ADRs](adr/README.md).
- **Um reconciliador por recurso:** Argo CD central mantém add-ons da plataforma e entrega CRs de infraestrutura; Crossplane reconcilia Capabilities; IaCStack governa Terraform; Argo CD local entrega Domain Applications.
- **CI separado de CD:** GitHub Actions testa, constrói, verifica e publica a imagem; Git registra o digest desejado; Argo CD local efetua o deploy. O workflow da aplicação pertence ao repositório da squad, não a este monorepo.
- **Segurança na etapa de origem:** IAM/STS, RBAC, validação de destino, state/plan protegido, custos e política de deleção são requisitos das operações correspondentes — não ficam pendentes até a Fase 6.
- **Arquitetura lógica versus implementação:** o Hub EKS e as integrações cross-account exigem testes de identidade e conectividade. UAT, PROD, PCI e Non-PCI são escopos distintos; não afirmar validação real de recursos não criados.
- **Custos e limpeza:** Aurora, EKS e outros serviços AWS têm custo; confirmar autorização e teardown antes de provisionar. Remover um CR `IaCStack` não implica `destroy` automático.

## Evoluções opcionais

EKS Auto Mode e EKS Capability for Argo CD entram nas Etapas 01–02 e são exercitados nas spokes a partir da Etapa 14; validar custo e disponibilidade. Avaliar posteriormente portal Backstage, um contrato abstrato de aplicação e automação de criação de contas.

[Arquitetura](architecture.md) · [GitOps](flows/gitops.md) · [IaCStack](flows/iacstack.md) · [GitOps Bridge](flows/gitops-bridge.md) · [Guia das etapas](../labs/README.md)

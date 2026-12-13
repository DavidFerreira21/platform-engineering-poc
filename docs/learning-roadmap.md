# Roteiro da POC

[← Início](../README.md) · [Arquitetura](architecture.md) · [Guias das etapas](../labs/README.md) · [GitOps](flows/gitops.md) · [IaCStack](flows/iacstack.md) · [Observabilidade](flows/observability.md)

A POC é montada em **oito fases e 36 etapas (00–35)**. Cada etapa instala um bloco ou valida um comportamento sobre os blocos já instalados. Os diretórios de implementação seguem os componentes. A numeração organiza os guias e o roteiro. As etapas futuras descrevem entregas e evidências esperadas. [Convenção dos guias](../labs/README.md#como-ler-e-reproduzir-uma-etapa)

## Estado da POC

| Marco | Evidência registrada | Próximo aceite |
| --- | --- | --- |
| Hub EKS | Workload descartável concluído e primeiro sync gerenciado a partir de `main`. [Etapa 01](../labs/01-platform-management-cluster.md#o-que-observar) · [Etapa 02](../labs/02-argocd-central.md#evidência-no-hub-eks) | Consolidar o catálogo de add-ons no EKS. |
| IaCStack e Crossplane | O Simulator terminou em `Verified` e o Crossplane reconciliou o ConfigMap de demonstração no Hub EKS. [Simulator](../labs/06-iacstack-simulator.md#evidências-de-aceite) · [Crossplane](../labs/08-crossplane-gitops.md#evidências-de-aceite) | Consolidar a instalação GitOps e repetir os cenários restantes de governança no EKS. |
| Spokes AWS e observabilidade | A rede da UAT foi exercitada no ciclo anterior; a Spoke Foundation e a raiz de EKS de workloads estão versionadas. A topologia de observabilidade está definida. [Raízes Terraform](../foundation/stacks/README.md) · [ADR-0010](adr/0010-observability-topology.md) | Preparar UAT, validar identidade e backend, aplicar a Spoke Foundation e avançar até o aceite de observabilidade nas Etapas 26–27. |

Os quadros das fases descrevem **evidências esperadas para aceitar cada etapa**. O estado acima registra o que foi observado nas execuções documentadas.

## Visão das oito fases

| Fase | Etapas | Marco técnico |
| --- | --- | --- |
| **1 — Base do Hub EKS** | 00–03 | Hub EKS Auto Mode, Argo CD gerenciado e Argo Workflows |
| **2 — Control Plane no Hub** | 04–08 | IaCStack e Crossplane validados com recursos Kubernetes de teste |
| **3 — Foundation e spokes** | 09–18 | Preparação para UAT, rede e clusters das spokes, GitOps e Bridge |
| **4 — Domain Infrastructure** | 19–21 | Capabilities S3 e Aurora PostgreSQL via Crossplane |
| **5 — Primeira aplicação e CI/CD** | 22–25 | FastAPI, Aurora, S3, GitHub Actions, ECR e deploy GitOps |
| **6 — Observabilidade e operação** | 26–31 | Telemetria, diagnóstico, drift, políticas e isolamento |
| **7 — Experience Layer** | 32–33 | Personas, permissões, catálogo e Starter Kit |
| **8 — Golden Path ponta a ponta** | 34–35 | Solicitação federada e entrega integrada da aplicação |


## Fase 1 — Base do Hub EKS

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **00** | [Documentação e monorepo](repository-structure.md) | Estrutura, camadas e ownership definidos |
| **01** | [Bootstrap do Hub EKS Auto Mode](../labs/01-platform-management-cluster.md) | Bucket S3 do Hub preparado antes do Terraform. State remoto com lockfile; bucket central e Pod Identity do IaCStack preparados. Rede, EKS e Argo CD gerenciado provisionados; registro por ARN, quatro AppProjects, acesso, NodePools e primeiro workload verificados |
| **02** | [Primeiro sync no Argo CD gerenciado](../labs/02-argocd-central.md) | Login SSO, conferência do registro e projetos da Etapa 01 e ConfigMap sincronizado a partir de main |
| **03** | [Argo Workflows](../labs/03-argo-workflows.md) | Chart Helm sincronizado pelo Argo CD no projeto workflow-plane; Workflow executado com Pod, resultado e logs observáveis |

## Fase 2 — Control Plane no Hub

Concluir o ciclo IaCStack antes do Crossplane. Cada reconciliador gerencia seu próprio recurso de teste no Kubernetes. Os aceites no Hub EKS usam dados fictícios e recursos de teste.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **04** | [API do IaCStack](../labs/04-iacstack-crd.md) | CRD `v1alpha1` sincronizado pelo Argo CD, estabelecido e validado por dry-run positivo, negativo e defaults |
| **05** | [Controller e pipeline do IaCStack](../labs/05-iacstack-runtime.md) | Controller e WorkflowTemplate sincronizados pelo Argo CD com Kustomize, imagens por digest no ECR, duas réplicas prontas, Lease e RBAC verificados |
| **06** | [Simulator do IaCStack](../labs/06-iacstack-simulator.md) | GitOps, Terraform real, três decisões OPA, aprovação auditada, claim, drift, retry e destroy comprovados no ConfigMap e no status. Repetir com OpenTofu e state próprio |
| **07** | [Crossplane Core e smoke test](../labs/07-crossplane-core.md) | Core Helm e API sincronizados pelo Argo CD; Function saudável, XRD estabelecido e Composition disponível |
| **08** | [Crossplane de ponta a ponta](../labs/08-crossplane-gitops.md) | Argo CD sincroniza XR e o Crossplane cria, atualiza e remove um ConfigMap distinto do Simulator. Conferir schema, `Synced`, `Ready`, ownership, re-sync e permissões |

**Marco da fase.** IaCStack e Crossplane reconciliam pelo GitOps com os blocos instalados no Hub EKS. A identidade AWS do Provider Crossplane e as Capabilities reais entram nas Etapas 19–21.

## Fase 3 — Foundation, spokes e GitOps Bridge

Conferir os pré-requisitos da conta de plataforma e consolidar os aceites do Hub EKS antes de preparar as spokes. Cada destino mantém identidade e state próprios. Aplicações e workloads de negócio entram nas fases seguintes.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **09** | Foundation e módulos para as spokes | Conferir o escopo do state do executor, os destinos e os planos da Spoke Foundation e dos EKS de workloads |
| **10** | Aceite operacional do Hub EKS | Consolidar as evidências de IaCStack e Crossplane, acesso ao Git e aos registries, imagens por digest e armazenamento antes do primeiro apply de spoke |
| **11** | Registro de UAT | Validar o profile de UAT e preparar as roles Client e Execution da conta |
| **12** | Identidade do executor e state | Conferir o RBAC de claim compartilhado e usar o primeiro Workflow da Spoke Foundation para comprovar a cadeia de roles até a Execution UAT |
| **13** | Spoke Foundation via GitOps | Em uma stack, planejar e aplicar VPC, quatro grupos de subnets, IAM do cluster, EKS Management e publicação dos outputs no Parameter Store |
| **14** | Aceite da Spoke Foundation | Verificar Management ativo com acesso privado, API pública limitada ao IPv4 /32 do operador e subnets dedicadas, stack Ready e sete metadados publicados. Sem segundo apply de cluster |
| **15** | EKS Non-PCI em UAT | Habilitar Non-PCI na raiz EKS de workloads, em state separado. Exigir Foundation Ready e consumir VPC/subnets por SSM. PCI segue para a Etapa 30 |
| **16** | Platform GitOps multicluster e add-ons | Criar Access Entries, registrar ARNs e labels, comprovar sincronização por ARN entre VPCs isoladas pela EKS Capability for Argo CD. ApplicationSets entregam add-ons por perfil. Argo CD local recebe destinos autorizados na própria VPC. A instalação dos componentes de observabilidade em UAT entra nas Etapas 26–27. [ADR-0008](adr/0008-managed-argocd-connectivity.md) |
| **17** | GitOps Bridge | Comprovar consumo via ESO no Management EKS dos outputs permitidos e publicados pela Spoke Foundation na Etapa 13 |
| **18** | Smoke test HTTP do Non-PCI | Argo CD local sincroniza workload mínimo, verifica serviço e remove os recursos do teste |

### Etapa 11 — Registro de UAT

Seguir o [guia operacional das Etapas 09–14](../labs/09-14-uat-spoke-foundation.md). Usar o [modelo de Environment](../foundation/environment.example.yaml) e o registro de UAT da POC. Criar manualmente somente a role de execução e sua policy na conta UAT; a partir daí, provisionar por GitOps. Conferir conta e região com uma sessão temporária do operador. O registro fornece o destino confiável para as stacks da spoke.

### Etapa 12 — Identidade do executor e state

Conferir o RBAC compartilhado instalado na Etapa 05. O primeiro Workflow confirma a Client da Plataforma e a assunção da Client e da Execution de UAT usando STS. Reutilizar o bucket central preparado na Etapa 01 e validar chaves e locks por destino e stack. Conferir autorização, região e custo antes das operações AWS. A etapa termina com identidade e backend verificados.

**Plan e apply da Etapa 13.** Usar a raiz Spoke Foundation e o contrato de execução validado no Simulator. O perfil AWS restringe fonte, destino, backend e identidade ao cadastro autorizado de UAT; o módulo Terraform GitOps Bridge integra os parâmetros SSM ao plan, apply e state da Spoke Foundation. O ciclo anterior exercitou rede e drift; o aceite da nova fundação integrada ainda está pendente. A revisão GitOps e os SHAs efetivos ligam o plano à configuração. O OPA encaminha um plano permitido à aprovação humana e bloqueia violações ou erro de avaliação. Os cenários de auto apply e remediação de drift na AWS entram na Etapa 29. [Raízes Terraform](../foundation/stacks/README.md) · [Contrato de execução](flows/iacstack-execution-contract.md).

**Marco da fase.** O Hub EKS conduz o IaCStack de UAT. Management e Non-PCI passam pelo GitOps, e o smoke test confirma a entrega antes da aplicação de negócio. A definição de perfil e os testes de isolamento governam o avanço de PCI e PROD.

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

# Roteiro da POC

[← Início](../README.md) · [Arquitetura](architecture.md) · [Guias das etapas](../labs/README.md) · [GitOps](flows/gitops.md) · [IaCStack](flows/iacstack.md) · [Observabilidade](flows/observability.md)

A POC é montada em **oito fases**. A trilha numerada monta a infraestrutura; verificações exploratórias ficam no material de apoio. Os diretórios de implementação seguem os componentes. Os identificadores atuais do Hub e da UAT acompanham os alvos do Make; testes e explicações vivem em Apoio. Primeiro sync e Simulator são exercícios opcionais; as experiências anteriores com Crossplane são históricas, e o Lab 22 usa Helm e Argo CD local; os pré-requisitos da UAT estão no guia de IAM. As etapas futuras descrevem entregas e evidências esperadas. [Convenção dos guias](../labs/README.md#como-ler-e-reproduzir-uma-etapa)

## Estado da POC

| Marco | Evidência registrada | Próximo aceite |
| --- | --- | --- |
| Hub EKS | Workload descartável concluído e primeiro sync gerenciado a partir de `main`. [Etapa 01](../labs/01-platform-management-cluster.md#o-que-observar) · [Teste manual do Argo CD](../labs/apoio/primeiro-sync-argo-cd.md#evidência-no-hub-eks) | Consolidar o catálogo de add-ons no EKS. |
| IaC Stack | O Simulator terminou em `Verified` no Hub EKS. [Evidência](../labs/apoio/iacstack-simulator.md#evidências-de-aceite) | Conferir a prontidão da versão atual; o Simulator é opcional. |
| Spoke UAT e Bridge | Management, PCI e Non-PCI provisionados. Argo CD local e ESO sincronizados. Conferimos o consumo dos parâmetros do Bridge no Management nas [Etapas 16](../labs/16-uat-management.md) e [17](../labs/17-uat-bridge.md). | Revalidar o [acesso privado](../labs/apoio/rede-management-uat.md) após recriar os clusters. |
| Faturas e Ping | S3 privado e Aurora PostgreSQL provisionados na UAT. No [Lab 22](../labs/22-uat-faturas.md), Faturas respondeu na página inicial e em `/ready` no PCI. Ping retornou `pong` em `/healthz` no Non-PCI. O [teste Kind](https://github.com/DavidFerreira21/platform-engineering-poc/actions/runs/50391875545/job/155471714033) cobre também drift e remoção do Ping. | Validar compras, fechamento e PDF na AWS antes de concluir o aceite funcional de Faturas. |
| Observabilidade | O `make all` executa 26a–26c após o Lab 22. Para retomar somente essa fase, use `make observability-uat`. Na UAT, confirmamos [logs, traces, métrica do Argo e escrita no S3](../labs/apoio/observability-uat.md#conferir-persistência-e-distinguir-os-logs-do-ping) no Management e no Non-PCI. Também [consultamos as sondas do Faturas no PCI](../labs/apoio/observability-uat.md#consultar-as-sondas-do-faturas-no-pci). | Validar isolamento conforme os [critérios de aceite](flows/observability.md#critérios-de-aceite). |

Os quadros das fases descrevem **evidências esperadas para aceitar cada etapa**. O estado acima registra o que foi observado nas execuções documentadas.

## Fase 1 — Preparar o ambiente

[Pré-requisitos](../labs/apoio/pre-requisitos.md): preparar a estação, contas, profiles e backends. Reutilizar as roles de execução preexistentes da UAT. A preparação não é um alvo numerado de instalação.

## Fase 2 — Hub EKS: `make up`

| Etapa | Instalação |
| --- | --- |
| **01** | [Bootstrap](../labs/01-platform-management-cluster.md): rede, EKS e Argo CD gerenciado; registrar o Hub por ARN. |
| **02** | [Argo Workflows](../labs/02-argo-workflows.md) pelo Argo CD central. |
| **03** | [API do IaC Stack](../labs/03-iacstack-crd.md): CRDs oficiais. |
| **04** | [Runtime do IaC Stack](../labs/04-iacstack-runtime.md): controller e pipeline de referência. |

O [primeiro sync](../labs/apoio/primeiro-sync-argo-cd.md) e o [Simulator](../labs/apoio/iacstack-simulator.md) são validações manuais, não pré-requisitos do Make. Crossplane não faz parte do bootstrap nem da entrega ativa de aplicações.

## Fase 3 — Spoke UAT: `make uat`

O banco fictício **Contoso Bank** declara `entity: contoso-bank` e `environment: uat`. O Argo do Hub entrega os IaCStacks em `contoso-bank-uat`, com controller dedicado a esse namespace e a mesma pipeline central. `contoso-bank-prd` é uma reserva, não uma implantação. O nome `contoso-bank` é usado em todos os caminhos Git, no state, no SSM e na AWS para as novas montagens. Evidências de ciclos anteriores não validam a subida AWS com essa nomenclatura.

| Etapa | Instalação |
| --- | --- |
| **13** | [IAM de runtime](../labs/13-uat-iam.md): roles de serviço e nodes EKS; Client, Execution e ESO de bootstrap ficam fora da stack. |
| **14** | [Rede](../labs/14-uat-network.md): VPC e 12 subnets privadas; publicação no Bridge. |
| **15** | [EKS Management, Non-PCI e PCI](../labs/15-uat-eks.md): state próprio; consome roles e sub-redes pelo SSM. |
| **16** | [Onboarding, Argo CD local e ESO](../labs/16-uat-management.md) no Management e registro automático dos destinos PCI/Non-PCI. |
| **17** | [SecretStore e ExternalSecret](../labs/17-uat-bridge.md) para consumo do Bridge. |

`make all` monta o Hub, publica o [Argo Workflows por ALB público pago](../labs/apoio/argo-workflows-alb.md), executa a UAT e segue pelos labs 20, 21, 22 e 26a–26c. Cada plano com mudanças exige aprovação. A validação detalhada continua no [guia manual](../labs/apoio/rede-management-uat.md), fora do Make. O Ping HTTP, antes previsto para a Etapa 18, entra na Etapa 22 com o NodePool pequeno. O nome PCI aqui identifica o destino de teste; a validação de isolamento fica na Etapa 30.

No lab descartável, Hub e Management da UAT mantêm API privada e a exceção de endpoint público IPv4 `0.0.0.0/0`; IAM e RBAC continuam obrigatórios. Não reutilizar essa abertura em produção. Os EKS de workload continuam privados.

## Fase 4 — Domain Infrastructure com IaC Stack

O código das primeiras ofertas já está na trilha UAT, com stacks e perfis separados no IaC Stack central. Na UAT, conferimos o provisionamento das duas ofertas e seus parâmetros no Bridge. `make app-infra` executa 20 e 21 separadamente da aplicação. Ambas entram no `make all` e podem gerar cobrança.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **19** | Perfis de execução para Domain Infrastructure | Validar entidade/ambiente, role, state próprio e policy OPA; recusar destino e stack não autorizados |
| **20** | [`ObjectStorage` via IaC Stack](../labs/20-uat-object-storage.md) | Um PR cria a intenção de um bucket S3 em UAT; conferir plano, aprovação, status e política de remoção |
| **21** | [`Database` via IaC Stack](../labs/21-uat-database.md) | Aurora PostgreSQL em sub-redes autorizadas; conferir prontidão, acesso, custo e teardown |

**Marco da fase:** `ObjectStorage` e `Database` disponíveis para o teste da aplicação da Fase 5, sem compartilharem state com Foundation e EKS. O DevOps Federado gerencia as intenções do Domain; a oferta inicial e os guardrails são mantidos pelo Platform Team.

## Fase 5 — Primeira aplicação e esteira CI/CD

Construir uma aplicação **mínima e funcional** para um banco digital fictício. **Cartões e Faturas** permite escolher entre dois cartões de teste, registrar compras simuladas, consultar o ciclo aberto e fechar uma fatura manualmente. A fatura fechada fica visível na tela, com histórico e opção de baixar o PDF. O código, os testes e a pipeline CI ficam no **repositório da aplicação**. O Lab 22 mantém os charts e valores de referência neste monorepo. O Argo CD local usa Helm para renderizar e reconciliar os objetos Kubernetes. No modelo-alvo, a squad também é responsável pelo deployment, conforme o [ADR-0007](adr/0007-personas-and-developer-experience.md).

**Stack escolhida:** **Python + FastAPI** para a API e **Jinja2 + HTML/CSS** para a interface. O **Aurora PostgreSQL** (`Database`) guarda as compras e a composição das faturas fechadas. O bucket privado **S3** (`ObjectStorage`) guarda o PDF de cada fechamento. Não há integração de pagamento nem entrada de número real de cartão, validade ou CVV.

**Demo de aceite:** registrar R$ 30 e R$ 20 no cartão A e R$ 99 no B. Fechar o ciclo simulado do A: a tela e o PDF mostram R$ 50. Uma nova compra de R$ 10 no A aparece só no mês simulado seguinte; o fechamento anterior permanece em R$ 50. O avanço é manual, sem depender do calendário real. O Ping HTTP da Etapa 22 continua independente da aplicação e das Capabilities.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **22** | [Faturas no PCI e Ping no Non-PCI](../labs/22-uat-faturas.md) | A imagem pública 02 está no GHCR. O Argo local renderiza os charts Helm e reconcilia Faturas no EKS PCI e Ping no EKS Non-PCI. O ESO do PCI consome o Bridge e o app usa Pod Identity. Saúde HTTP validada na UAT. O fluxo de fechamento e PDF tem aceite separado. |
| **23** | Integração da aplicação com Capabilities | Aurora guarda compras e fechamentos; a aplicação gera e baixa o PDF do bucket privado S3; conferir segregação por cartão, IAM mínimo e conectividade, sem credenciais fixas |
| **24** | CI da aplicação: GitHub Actions e GHCR | CI e imagem verificados no repositório da aplicação. O GHCR publica tags sequenciais e `latest`; o Lab 22 já fixa o digest. Automatizar a proposta de atualização fica para a Etapa 25. |
| **25** | CD GitOps: promoção e deploy no EKS PCI | CI propõe atualização de digest nos valores Helm versionados; após revisão, Argo CD local renderiza e aplica a nova revisão; confirmar rollout e funcionamento da tela |

**Responsabilidades:** Platform Team mantém workflow/template reutilizável, RBAC e guardrails; a squad é owner do código, da versão e do release da aplicação; DevOps Federado é owner das solicitações de Capabilities. A pipeline **não faz `kubectl apply` imperativo**. Conforme o recorte do lab, código e CI ficam no repo da aplicação; a intenção de CD fica nesta POC. Helm define o empacotamento da aplicação; o Argo CD local aplica e reconcilia os manifests nos destinos autorizados.

**Publicação opcional:** [`make apps-ui`](../labs/apoio/spoke-apps-alb.md) cria os dois ALBs HTTPS após a Etapa 22, fora do `make all`.

**Conexão do CD:** a imagem é pública e o ESO do PCI materializa apenas metadados do domínio Faturas. O SDK do app usa Pod Identity para ler a credencial exata no Secrets Manager; o Secret no Management não é compartilhado com outros clusters.

**Marco da fase:** uma alteração de código gera uma imagem versionada no GHCR e chega ao PCI via GitOps, usando Aurora e S3 reais. O objetivo aqui é implementar e validar a entrega; **a experiência self-service das três personas será demonstrada na Fase 8**, sem criar outra pipeline.

## Fase 6 — Observabilidade, operação e governança

Integrar a coleta e a consulta dos sinais do Hub e dos clusters do Environment. A Etapa 26 inclui Management, PCI e Non-PCI na UAT descartável. As Etapas 30–31 ampliam a validação para PCI e PROD quando autorizados. O controller já expõe seus sinais operacionais localmente. A fase também consolida as validações de lifecycle e políticas na AWS. [ADR-0010](adr/0010-observability-topology.md) · [Fluxo e critérios de aceite](flows/observability.md)

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **26a–26c** | [Observabilidade da Spoke UAT](../labs/26a-uat-observability-infra.md) | AMP e S3 via IaC Stack, Loki/Tempo via Argo do Hub, Gateway e coletores via Argo local. Os coletores PCI e Non-PCI usam o NodePort privado para logs e traces. O Faturas fornece logs das sondas HTTP. O tráfego OTLP segue sem certificados no lab UAT. O `make all` encerra com essa fase. Use `make observability-uat` para repeti-la. |
| **26d** | [Grafana e AMP no Hub](../labs/26d-hub-grafana.md) | Consultar a série conhecida da UAT via IAM cross-account; conferir sinais existentes do Hub no CloudWatch. Opt-in e aceite AWS pendente. |
| **26e** | [Consulta privada e dashboards da UAT](../labs/26e-hub-private-observability.md) | Resource Endpoint, Resource Gateway e ALB interno da Gateway API; verificar consulta autorizada de Loki/Tempo e abrir Ping Pong e Faturas. Opt-in e aceite AWS pendente. |
| **27 (ensaio opcional)** | Diagnóstico, recuperação e custos | Interromper o OTel Gateway em UAT, confirmar amostras no AMP com horário posterior ao início da falha e receber alerta de um check externo ao Management EKS. Após recuperar o Gateway, medir fila, perda de logs e traces e custo. |
| **28** | Drift Detection do IaCStack | Validar na AWS `driftCheckInterval` configurável, agendamento idempotente com jitter e verificação periódica; detectar alteração externa em stack UAT, registrar última/próxima checagem e condição/alerta **sem aplicar correção** |
| **29** | Reconciliação, destroy e políticas | Ampliar as regras OPA da Etapa 13 e comprovar **Auto Apply / Require Approval / Deny** com três planos de teste e evidências da etapa alcançada; testar drift, `plan -destroy` explícito, destroy on deletion com finalizer, proteção de dependências, aprovação humana e bloqueio de ações sensíveis |
| **30** | EKS PCI e isolamento PCI/Non-PCI em UAT | Reutilizar o EKS PCI já provisionado e conferir o registro restrito, aplicar add-ons autorizados e testar negações entre PCI e Non-PCI, incluindo escrita e consulta de telemetria. Sem PCI real, declarar somente validação lógica, não isolamento operacional |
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
| **33** | Catálogo de contratos e Starter Kit | Configuração mínima de aplicação, template de CI, padrão de deployment e instruções de consumo das Capabilities acessíveis por Git/CLI; Backstage permanece opcional; [prévia local de S3 privado](../experience-layer/backstage/README.md) sem criar recursos |

**Marco da fase:** a experiência padronizada está pronta para ser exercitada por cada persona, com add-ons e módulos Terraform sob gestão do Platform Team.

## Fase 8 — Golden Path ponta a ponta

Reutilizar a aplicação Cartões e Faturas e a pipeline construída na Fase 5. Aqui o foco é **validar a jornada federada inteira**, não reimplementar ferramentas ou fazer outro projeto de aplicação.

| Etapa | Entrega | Evidência esperada |
| :--- | :--- | :--- |
| **34** | Primeiro Domain e solicitações de Capabilities via GitOps | Registrar `Domain`, ownership e Environments permitidos; DevOps Federado solicita `ObjectStorage` e `Database` por PR e acompanha o status dos objetos IaCStack no Hub |
| **35** | Entrega integrada da aplicação pelo Golden Path | Squad altera FastAPI, CI testa e publica imagem no GHCR, PR atualiza GitOps, Argo CD local promove e aplica no PCI; a interface registra compras e exibe a fatura fechada do Aurora, permite baixar o PDF do S3 e emite telemetria |

**Marco da fase:** fluxo completo demonstrado com responsabilidades separadas, contratos versionados, governança, infraestrutura de domínio, CI/CD, GitOps e observabilidade.

## Regras transversais da POC

- **Construção incremental:** cada etapa deve **criar/integrar**, executar uma verificação objetiva e preservar as capacidades necessárias às etapas posteriores. O guia não é um curso exaustivo de cada ferramenta.
- **Contratos e ownership:** `Entity`, `Environment` e `Domain` são registros lógicos em Git; `IaCStack` é o contrato ativo de provisionamento Terraform para Foundation/Entity Core e será reutilizado nas ofertas futuras de Domain. [ADRs](adr/README.md).
- **Um reconciliador por recurso:** Argo CD central mantém add-ons da plataforma e entrega CRs de infraestrutura; IaC Stack coordena a execução governada de Terraform; Argo CD local entrega Domain Applications.
- **CI separado de CD:** GitHub Actions testa, constrói, verifica e publica a imagem; Git registra o digest desejado nos valores Helm; Argo CD local efetua o deploy. O workflow da aplicação pertence ao repositório da squad, não a este monorepo.
- **Segurança na etapa de origem:** IAM/STS, RBAC, validação de destino, state/plan protegido, custos e política de deleção são requisitos das operações correspondentes — não ficam pendentes até a Fase 6.
- **Arquitetura lógica versus implementação:** o Hub EKS e as integrações cross-account exigem testes de identidade e conectividade. UAT, PROD, PCI e Non-PCI são escopos distintos; não afirmar validação real de recursos não criados.
- **Custos e limpeza:** Aurora, EKS e outros serviços AWS têm custo; confirmar autorização e teardown antes de provisionar. Remover um CR `IaCStack` não implica `destroy` automático.

## Evoluções opcionais

**Bankline (futuro):** aplicação de consulta com deploy independente. Exibe o resumo do cartão e a última fatura pela API de Cartões e Faturas, sem acesso direto ao banco da outra aplicação. Pode demonstrar o contrato entre serviços e um trace distribuído, sem ser pré-requisito do primeiro Golden Path.

EKS Auto Mode e EKS Capability for Argo CD entram nas Etapas 01–02 e são exercitados nas spokes nas Etapas 15–16; validar custo e disponibilidade. Uma API de aplicações com Crossplane é uma evolução a avaliar, fora da trilha ativa. Qualquer experimento deve manter a intenção no Git, evitar dois proprietários de um workload e preservar a separação entre o Hub e as APIs dos clusters PCI/Non-PCI. Portal Backstage e automação de criação de contas continuam como evoluções opcionais. [Decisão de escopo](adr/0012-crossplane-application-api.md).

[Arquitetura](architecture.md) · [GitOps](flows/gitops.md) · [IaCStack](flows/iacstack.md) · [GitOps Bridge](flows/gitops-bridge.md) · [Guia das etapas](../labs/README.md)

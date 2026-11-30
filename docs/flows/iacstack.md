# Fluxo do IaCStack

[Arquitetura](../architecture.md) · [GitOps](gitops.md) · [ADR-0006](../adr/0006-terraformrun-and-application-ci.md) · [Roadmap](../learning-roadmap.md) · [Padrões em avaliação](../../README.md#padrões-em-avaliação)

O `IaCStack` declara a infraestrutura desejada de Foundation e Entity Core. O IaC Stack Controller coordena seu ciclo de vida. O Simulator usa o provider Kubernetes para gerenciar um ConfigMap com a configuração efetiva de Network. Os ensaios iniciais usaram a API anterior. O aceite de `iacstack.io/v1alpha1` entra na próxima montagem do Hub. [Guia do Simulator](../../labs/06-iacstack-simulator.md)

O diagrama ilustra a pipeline de referência com autorização habilitada e os caminhos de execução, política e drift validados no Simulator. O painel da conta AWS representa o destino das próximas fases.

![Fluxo do IaCStack e reconciliação de drift](iacstack-flow.png)

## Separação de responsabilidades — Manage · Orchestrate · Execute

Nesta POC, separamos o gerenciamento declarativo do lifecycle da orquestração e da implementação da pipeline. O núcleo, a interface de execução e o adapter Argo pertencem ao mesmo processo do IaC Stack Controller. O Execution Contract é o protocolo compartilhado com o workflow; a CLI implementa seu lado cliente dentro do runner, sem criar outro serviço.

```mermaid
flowchart TD
    I["IaCStack CR<br/>Intenção declarativa · Kubernetes API"]

    subgraph CP["CONTROL PLANE · IaC Stack Controller"]
        direction TB
        C["Controller Core<br/>Reconciliação · Lifecycle · Dependências<br/>Concorrência · Drift · Retry · Autorização<br/>Status · Events · Logs · Métricas"]
        E["Execution Contract<br/>Intent · Resolution · Progress · Authorization · Result"]
        A["Argo Adapter<br/>Traduzir · Submeter · Observar · Cancelar"]
        C <--> E
        E <--> A
    end

    subgraph WP["WORKFLOW PLANE · Argo Workflows"]
        W["Workflow Engine<br/>Orquestração · Steps · Pods<br/>Artifacts · Suspend / Resume · Inputs / Outputs"]
    end

    subgraph EX["EXECUTION LAYER · Pipeline de referência"]
        direction TB
        P["Resolve / Prepare<br/>Fonte imutável · Identidade · Backend · Inputs"]
        V["Init / Validate"]
        L["Plan"]
        O["OPA / Decision"]
        D{"Decisão"}
        H["Aprovação humana<br/>Approve / Reject"]
        R["Authorization request"]
        K["Revalidar plano e binding<br/>Claim atômico"]
        T["Terraform / OpenTofu Apply"]
        Z["Verify"]
        N["NoChanges"]
        B["Blocked"]
        X["Cancelled"]
        Y["Verified"]
        F["Falha operacional"]
        S["Resultado tipado ou fase nativa de falha"]
        CLI["IaC Stack CLI<br/>Cliente reutilizável do Execution Contract"]

        P --> V --> L --> O --> D
        P -->|Recusa de entrada| B
        D -->|NoChanges| N
        D -->|Deny ou erro de política| B
        D -->|RequireApproval| H
        D -->|AutoApply| R
        H -->|Approve| R
        H -->|Reject| B
        R --> K
        K -->|Claim confirmado| T
        K -->|Intenção rejeitada| X
        K -->|Timeout ou erro| F
        T --> Z --> Y
        T -->|Falha| F
        Z -->|Falha| F
        N --> S
        B --> S
        X --> S
        Y --> S
        F --> S
        CLI -.-> P
        CLI -.-> O
        CLI -.-> R
        CLI -.-> K
        CLI -.-> S
    end

    INF["Infraestrutura gerenciada<br/>Simulator Kubernetes ou destino AWS autorizado"]

    I <--> C
    A <--> W
    W --> P
    S -. "Outputs e fase via Workflow status" .-> W
    K -. "Autorização e claim via API Kubernetes" .-> I
    T --> INF

    classDef intent fill:#f1f5f9,stroke:#64748b,color:#0f172a
    classDef control fill:#dbeafe,stroke:#2563eb,color:#172554
    classDef orchestration fill:#fef3c7,stroke:#d97706,color:#78350f
    classDef execute fill:#ccfbf1,stroke:#0d9488,color:#134e4a
    classDef good fill:#dcfce7,stroke:#16a34a,color:#14532d
    classDef stop fill:#fee2e2,stroke:#dc2626,color:#7f1d1d
    classDef wait fill:#fef3c7,stroke:#d97706,color:#78350f
    class I,INF intent
    class C,E,A control
    class W orchestration
    class P,V,L,O,D,R,K,T,Z,S,CLI execute
    class N,Y good
    class B,X,F stop
    class H wait
    style CP fill:#eff6ff,stroke:#2563eb,stroke-width:2px,color:#172554
    style WP fill:#fffbeb,stroke:#d97706,stroke-width:2px,color:#78350f
    style EX fill:#f0fdfa,stroke:#0d9488,stroke-width:2px,color:#134e4a
```

*As etapas e decisões do desenho representam a integração governada de referência, com handshake habilitado; não são etapas obrigatórias do controller. As setas tracejadas representam comunicação de contrato e participação transversal da CLI, não novos steps. Falhas podem ocorrer em qualquer etapa; o cleanup de artifacts foi omitido para destacar as responsabilidades.*

| Camada | Responsabilidade | Não é responsabilidade desta camada |
| --- | --- | --- |
| **Manage — Controller Core** | Observar a intenção e as dependências, selecionar a integração cadastrada, agendar e acompanhar uma tentativa por CR, coordenar lifecycle, drift, retry, autorização operacional e status. | Interpretar Git, backend, variáveis, plano Terraform, OPA ou aprovar mudanças de negócio. |
| **Manage — Execution Contract e Argo Adapter** | Definir a interface de execução e traduzir a intenção, fase e outputs do Workflow em sinais tipados; criar, observar e solicitar cancelamento conforme a decisão do reconciliador. | Executar comandos IaC ou impor steps, políticas e aprovação. |
| **Orchestrate — Argo Workflows** | Executar a estrutura do WorkflowTemplate, agendar Pods, transportar parâmetros e artifacts e suspender/retomar steps. | Definir a intenção declarativa de infraestrutura ou decidir por conta própria se um plano pode ser aplicado. |
| **Execute — Pipeline** | Resolver fonte e destino, identidade, configuração, state e locking; executar plan, OPA, aprovação, revalidação, claim, apply e verificação. | Implementar o reconciliation loop global ou redefinir o protocolo. |
| **Execute — IaC Stack CLI** | Ler a intenção, construir os envelopes padronizados e registrar o claim com controle de concorrência. | Decidir políticas, resolver backend ou executar e verificar a infraestrutura. |

### Comunicação e reconciliação contínua

- O adapter cria o Workflow com o parâmetro `intent`. A pipeline recebe esse parâmetro; os comandos da CLI escrevem os arquivos de saída, que o Argo publica em `status.outputs.parameters` após a conclusão dos steps correspondentes.
- O controller observa alterações de IaCStacks e Workflows via watches da API Kubernetes. O adapter interpreta os outputs da tentativa e o reconciliador atualiza o status e as conditions do CR. Não há webhook nem API REST própria entre a pipeline e o controller.
- O handshake tem dois momentos: a pipeline publica `authorization-request`; o controller verifica se a intenção continua elegível e grava o token em `status.execution.authorization`. Em outro step, após revalidar o plano e o destino, a CLI lê essa autorização e registra `status.claim` por patch condicional com `resourceVersion`. Somente após claim confirmado a pipeline pode iniciar a mutação.
- O retorno da pipeline alimenta a reconciliação contínua: o controller acompanha a fase nativa do Workflow e o resultado funcional, atualiza a stack e agenda as próximas checagens conforme a política. O sucesso nativo do Argo sozinho não comprova a convergência.
- Integrações sem handshake podem omitir autorização e claim; continuam obrigadas a cumprir o contrato, validar destino e proteger o state. Nesse modo, o controller não infere o início do apply nem cancela automaticamente uma tentativa ativa para substituí-la.

**Manage → Orchestrate → Execute.** Padronizamos o contrato e o lifecycle sem impor a implementação da execução. Argo Workflows é a única integração de execução da POC.

[Controller](../../control-plane/iacstack/controller/README.md) · [Execution Contract](iacstack-execution-contract.md) · [CLI de execução](iacstack-execution-cli.md) · [WorkflowTemplate](../../workflow-plane/argo-workflows/iacstack/workflowtemplate.yaml) · [Pipeline](../../workflow-plane/argo-workflows/iacstack/pipeline.sh)

## 1. Do Git ao Workflow

1. O Git versiona o manifesto e os YAMLs de configuração. O Argo CD sincroniza o CR na API do Hub e injeta o SHA resolvido pela Application em `iacstack.io/revision`. O estado `Synced` indica que o manifesto foi entregue à API. [Application do Simulator](../../workflow-plane/argocd/hub/catalog/iacstack/iacstack-simulator.yaml)
2. O controller Go usa Controller Runtime (padrão Kubebuilder), watches de IaCStacks e Workflows, cache de informers e fila com rate limiting. Eventos de dependências e alterações de status ou revisão GitOps reativam a reconciliação; drift e retry usam RequeueAfter. Ele valida a estrutura da intenção, verifica as dependências e grava em `status.execution` a intenção declarada e o nome do Workflow antes de criá-lo. Em seguida, cria ou acompanha o Workflow na integração selecionada por `spec.workflowRef.name` ou pelo default da instalação; na POC, o namespace é `argo-workflows`. O CR permanece como a identidade da stack e cada Workflow representa uma tentativa. [Controller](../../control-plane/iacstack/controller/internal/controller/reconciler.go)
3. Na pipeline de referência, o Argo Workflows executa a pipeline governada. Terraform calcula o plano, OPA avalia as mudanças e o apply depende da decisão e da autorização para aquela execução. O adapter Argo traduz os resultados e a fase do Workflow para a interface interna; o reconciliador decide as transições e atualiza o CR. [WorkflowTemplate](../../workflow-plane/argo-workflows/iacstack/workflowtemplate.yaml)

## 2. Contrato e resolução de revisões

O CRD publica o tipo `IaCStack` com API `iacstack.io/v1alpha1`, escopo Namespaced e subrecurso `/status`. Este exemplo mostra a solicitação principal do Simulator com a fonte, os inputs e o intervalo de drift. [Schema](../../control-plane/iacstack/crd/iacstack.yaml) · [Manifestos completos](../../control-plane/iacstack/examples/simulator/stacks.yaml)

```yaml
apiVersion: iacstack.io/v1alpha1
kind: IaCStack
metadata:
  name: simulator-network
  namespace: platform-system
spec:
  sourceRef:
    repository: https://github.com/DavidFerreira21/platform-engineering-poc.git
    path: foundation/stacks/simulator
  inputs:
    entity: entity-a
    environment: simulator
  reconciliation:
    driftCheckInterval: 45s
    retryPolicy:
      strategy: Fixed
      interval: 10s
      maxRetries: 1
```

- `workflowRef.name` é opcional e seleciona apenas um alias cadastrado pelo Platform Team. A instalação da POC cadastra uma única integração de referência por padrão; outras podem coexistir, mas cada CR conserva no máximo uma tentativa ativa. Outras integrações podem implementar suas próprias ferramentas e etapas; a autorização operacional é habilitada por padrão e pode ser desabilitada na configuração da integração, não diretamente no CR. [Execution Contract](iacstack-execution-contract.md)
- `sourceRef.repository` identifica a origem e `sourceRef.path` aponta para a raiz da stack. O controller encaminha o mapa opcional de strings `inputs` ao workflow. Na pipeline desta POC, o perfil autorizado usa `entity` e `environment` para resolver Configuration, backend, variáveis e perfil OPA. Outras integrações podem definir suas próprias chaves de entrada. [Perfil do Simulator](../../workflow-plane/argo-workflows/iacstack/simulator.json)
- A pipeline resolve `sourceRef.version` para um commit imutável. Quando a origem coincide com o repositório GitOps configurado, `latest` usa o SHA da Application. Sem essa revisão ou para outra origem previamente autorizada, `latest` resolve `HEAD`. Versões explícitas aceitam referência Git válida, incluindo SHA, branch e tag. A pipeline busca a mesma revisão para código e configuração e confere o checkout. [Pipeline](../../workflow-plane/argo-workflows/iacstack/pipeline.sh)
- O controller considera o UID, a geração e a revisão GitOps na intenção. Um commit que muda apenas YAML pode iniciar outro plan após o sync, porque a anotação muda mesmo com o mesmo `metadata.generation`.
- A raiz Terraform consome o módulo genérico Configuration. O Simulator usa `network.yaml` com o perfil de dados `entity-a/uat` para o destino lógico `entity-a/simulator`. Os arquivos são compostos na ordem global → entidade → ambiente. A camada mais específica substitui escalares e listas, e objetos são mesclados recursivamente. [Raiz do Simulator](../../foundation/stacks/simulator/main.tf) · [Configuration](../../foundation/README.md#configuration)

## 3. Pipeline e aprovação

Os steps Terraform usam a mesma imagem de runner com ferramentas, e o `pipeline.sh` define os comandos de cada step. Scripts e regras Rego são montados a partir de ConfigMaps imutáveis com nomes derivados do conteúdo. O OPA roda em sua própria imagem. O backend S3 central usa uma chave de state por stack em `backend/`. Os artifacts nativos do Argo transportam o workspace efêmero entre Pods pelo prefixo `artifacts/`; o plano aprovado permanece vinculado ao hash. O locking do backend protege cada operação e é liberado enquanto o Workflow aguarda aprovação. O perfil seleciona o CLI da tentativa, com Terraform como padrão. Testes com OpenTofu usam outro state. [Binário de IaC no Simulator](../../workflow-plane/README.md#binário-de-iac-no-simulator) [Runner](../../workflow-plane/terraform-executor/Dockerfile) · [Kustomize](../../workflow-plane/argo-workflows/iacstack/kustomization.yaml)

| Step | Comportamento |
| --- | --- |
| `resolve` | Verifica o perfil, fixa o SHA e resolve a chave S3 do destino. |
| `prepare` | Confere o vínculo persistido no S3, publica a referência e o vínculo confirmados, faz checkout do commit imutável e monta o arquivo de variáveis. |
| `init` e `validate` | Inicializam backend e providers e validam a configuração. |
| `plan` | Gera o binário e o JSON do plano. Mostra o plano salvo em formato nativo nos Logs e no artifact `plan-review`. Calcula SHA-256 do binário, do JSON e do contexto da decisão. |
| `opa` e `decision` | Avaliam as ações propostas sobre o JSON e o contexto. A pipeline valida os hashes devolvidos e publica o estado operacional, a decisão, o hash do plano e o digest do pacote de políticas. |
| `approval` | Abre um nó suspenso na UI quando a política retorna `RequireApproval`. O aprovador escolhe `Approve` ou `Reject` para o plano da execução. |
| `authorize` | Emite o hash calculado no `plan` como pedido de apply quando a decisão permite. No caminho manual, exige `Approve`. |
| `apply` e `verify` | Revalidam e aplicam o binário salvo, executam o `verify.sh` da stack quando presente e exigem um plan pós-apply sem mudanças. |
| `cleanup` | Libera o diretório da tentativa quando a execução dos passos termina. Preserva state e vínculo. Uma falha na limpeza é observada no Workflow e não invalida o resultado funcional. |

| Decisão | Exemplo no Simulator | Efeito |
| --- | --- | --- |
| `AutoApply` | Criar o ConfigMap com `10.81.0.0/16` ou restaurar esse baseline após drift. | Segue para autorização e apply sem pausa. |
| `RequireApproval` | Alterar o CIDR desejado para `10.82.0.0/16` ou executar um destroy permitido. | Pausa para aprovação do plano. |
| `Deny` | Tentar configurar `0.0.0.0/0` ou mudar recursos fora do contrato do Simulator. | Encerra antes do apply e preserva o recurso. |
| `NoChanges` | Plan regular sem diferenças. | Encerra a verificação sem apply. |

Uma falha de avaliação do OPA ou uma decisão incompatível com o plano bloqueia o apply. No caminho manual, o aprovador autorizado revisa os **Logs** do nó `plan` ou abre o artifact `plan-review`. Depois abre o nó `approval`, seleciona **Resume**, escolhe `Approve` e confirma. A pipeline usa o hash calculado pelo nó `plan` da mesma execução para emitir a autorização. O runner valida o hash do plano salvo antes do apply. O gate tem `Reject` como padrão. No Hub descartável, o operador usa a identidade administrativa existente, sem perfil dedicado de aprovador. O gate e a verificação do hash continuam ativos, mas não constituem uma barreira contra um administrador com acesso amplo. A auditoria da identidade que retomou a execução permanece um critério de aceite. [Rego](../../workflow-plane/policy-engine/README.md) · [Aprovação pela UI](../../labs/06-iacstack-simulator.md#3-exercitar-as-decisões-opa-pelo-gitops) · [Referência de admissão](../../control-plane/iacstack/overlays/eks/admission.yaml)

A saída de revisão vem de `terraform show -no-color` ou `tofu show -no-color` sobre o mesmo plano binário usado na aprovação. Ela inclui o diff e as observações do plano. As linhas de refresh ficam no log privado do workspace. Antes de publicar o texto, a pipeline também oculta cópias de valores identificados como sensíveis nas mudanças do JSON. [Terraform show](https://developer.hashicorp.com/terraform/cli/commands/show)

### Autorização final do apply

1. O controller recebe o pedido de apply produzido por `authorize`. Se o pedido pertence à execução e a intenção ainda está vigente e elegível, registra o token opaco em `status.execution.authorization`.
2. O step `apply` copia o plano salvo, confere seu SHA-256 e gera um plano de revalidação. Ele compara `resource_changes`, `resource_drift` e `output_changes` com os do binário salvo. Uma divergência encerra a tentativa antes do apply.
3. O comando `iacstack authorization claim` confere UID, geração, revisão GitOps, Workflow, intenção, estado de exclusão, suspensão e hash autorizado. Faz um patch condicional com `resourceVersion` para registrar `status.claim` com Workflow, hash da intenção e autorização. Se a intenção mudar ou a autorização ficar fora de vigência, a execução encerra sem aplicar.
4. Com o claim obtido, Terraform aplica a cópia verificada do binário original. O plano de revalidação serve para comparação. O step `verify` verifica o recurso e publica o resultado para o controller.

O claim registrado pela CLI marca a aquisição da autorização para iniciar o apply no CR. [Pipeline](../../workflow-plane/argo-workflows/iacstack/pipeline.sh) · [Controller](../../control-plane/iacstack/controller/internal/controller/reconciler.go)

## 4. Gatilhos, drift e concorrência

Na lista do Argo Workflows, cada tentativa começa com o nome do IaCStack, como `entity-a-uat-network-95fa9fa945dd3c0c-2`. O sufixo distingue a intenção e a sequência da tentativa. Consulte `status.execution.workflow` para obter o nome completo da execução registrada no CR.

| `status.execution.trigger` | Quando o controller agenda |
| --- | --- |
| `GitOps` | Primeira intenção válida ou mudança na intenção declarada, inclusive geração, revisão GitOps ou exclusão que pede teardown. |
| `DriftCheck` | A última execução ficou `Ready` e já decorreu o `driftCheckInterval` desde `status.execution.finishedAt`. |
| `ManualRetry` | O operador solicitou nova tentativa para a execução identificada na anotação. |
| `DependencyReady` | Uma dependência se recuperou após interromper a tentativa antes do claim. |
| `Retry` | A última execução ficou `Failed` e `retryPolicy` permite outra tentativa após o intervalo. |

Drift e retry preservam a referência imutável já resolvida. A pipeline do Simulator sinaliza mudanças externas pelo campo `resource_drift` do plan e aplica as regras OPA para decidir a remediação. O controller registra `lastCheckTime` no fim da tentativa (inclusive falha), conserva a última detecção em `lastDriftTime` e mantém `driftPending` após drift reportado até confirmação de convergência. A ausência de `driftPending` significa estado desconhecido, não ausência de drift. O jitter e a exposição da próxima checagem de drift são evoluções planejadas. [Ensaio de drift](../../labs/06-iacstack-simulator.md#4-observar-drift) · [Roadmap](../learning-roadmap.md#fase-6--observabilidade-operação-e-governança)

A exclusividade de execução é uma garantia estrutural: no máximo um Workflow ativo por CR, independentemente de alias, intenção ou modo de autorização. CRs independentes podem executar em paralelo; dependências são respeitadas. O lock de state continua necessário, inclusive quando CRs distintos apontam para o mesmo backend. Um sync repetido com a mesma intenção ou um reinício do controller conserva a execução ativa. Com autorização habilitada, se chega uma nova revisão enquanto o Workflow espera aprovação, o controller encerra o Workflow anterior antes de agendar o novo. Se o apply já fez o claim, ele aguarda a conclusão da execução anterior. `suspend: true` impede novas execuções e cancela a ativa quando a autorização está habilitada e ela ainda não marcou o início do apply. Sem autorização, o controller aguarda o término de qualquer Workflow ativo, inclusive diante de nova intenção; não há claim que delimite o início da alteração. Antes de submeter, o controller persiste `launchAttempted`; se a submissão ficar ambígua ou o Workflow desaparecer, bloqueia novas tentativas com `ExecutionMissing` até investigação. Alterar a configuração de uma integração ativa também bloqueia a reconciliação até restaurar o snapshot original. [Reconciliação](../../control-plane/iacstack/controller/internal/controller/reconciler.go)

O retry operacional cria outro Workflow com outro plano e, quando exigido, outra aprovação. A política aceita `None`, `Fixed` e `ExponentialBackoff`. O runtime efetivamente faz zero retries quando `maxRetries` é omitido. Na pipeline de referência, `PolicyDenied`, `PolicyError` e `ApprovalRejected` terminam em `ReconcileBlocked` e encerram a tentativa sem retry automático. [Contrato de retry](../../control-plane/iacstack/crd/iacstack.yaml) · [Controller](../../control-plane/iacstack/controller/internal/controller/reconciler.go)

## 5. Dependências e destruição

`dependsOn` referencia stacks no mesmo namespace. O controller detecta ciclos e verifica as condições das dependências sem interpretar seus contextos. Para aplicar, cada dependência precisa estar `Ready` para a geração e a intenção atuais. Para destruir, uma dependente que ainda referencia a stack precisa estar `Destroyed` para sua intenção atual. [Exemplo com duas stacks](../../control-plane/iacstack/examples/simulator/stacks.yaml)

Na tabela, plan, política e aprovação descrevem a pipeline de referência; o controller exige o resultado tipado de destroy e o claim somente nas integrações que habilitam o handshake.

| Solicitação | Comportamento |
| --- | --- |
| `spec.lifecycle.destroy: true` | Gera `terraform plan -destroy`, passa pela política e pela aprovação humana e mantém o CR em `Destroyed / Verified` após verificar o teardown. |
| Excluir o CR com o padrão `deletionPolicy: Retain` | Retém o recurso e o state S3. O controller libera o finalizer após tratar a execução ativa. |
| Excluir o CR com `deletionPolicy: Destroy` | Registra `status.deletionIntent` e mantém o finalizer durante o teardown. Libera a exclusão após o destroy aprovado e verificado. Negativa ou rejeição conserva o CR em exclusão e preserva o recurso. |

A aprovação do PR autoriza a alteração da intenção no Git. Na referência governada, a aprovação do Workflow autoriza o plano específico, inclusive no destroy. Essa política não é imposta pelo adapter a outros templates. [Exercício de teardown](../../labs/06-iacstack-simulator.md#7-exercitar-destroy-e-limpar)

## 6. Status e diagnóstico

O controller publica a condição corrente em `status.conditions`, preservando condições anteriores com status False. A condição ativa usa True, inclusive em Failed ou ReconcileBlocked. Consulte por type e status, não pela posição na lista. Leia `type` e `reason` juntos. Consulte a fase no objeto `Workflow` indicado em `status.execution.workflow`. [Schema de status](../../control-plane/iacstack/crd/iacstack.yaml) · [Condições do controller](../../control-plane/iacstack/controller/internal/controller/reconciler.go)

| `type` | `reason` | Como interpretar |
| --- | --- | --- |
| `Reconciling` | `Scheduling`, `Submitting`, `Running`, `AuthorizationRequested`, `Applying` | Tentativa registrada, em execução, ou com claim do apply registrado. Para o step exato, consulte o Workflow. |
| `ExecutionWaiting` | `Waiting` | A pipeline aguarda uma condição externa. No Simulator, consulte a decisão e o hash em `status.result.details`. |
| `DriftDetected` | `ExternalChange` | O plan identificou divergência externa. Consulte `lastDriftTime` após a transição de condição. |
| `Ready` | `NoChanges`, `Verified` | O plan saiu sem mudanças ou o apply passou na verificação. |
| `ReconcilePending` | `Suspended`, `DependencyBlocked`, `DependencyCycle`, `Cancelling`, `PreviousExecutionFinished` | Execução suspensa, dependência pendente ou transição entre intenções. |
| `ReconcileBlocked` | `InvalidIntent`, `UnknownWorkflow`, `IntegrationChanged`, `InvalidExecution`, `InvalidExecutionContract`, `ExecutionBlocked`, `Cancelled` | Validação, política, aprovação ou cancelamento interrompeu a tentativa. |
| `Failed` | `ExecutionFailed`, `ExecutionMissing` | O Workflow falhou ou desapareceu. Consulte os Pods e a última execução antes de intervir no state. |
| `Destroyed` | `Verified` | O teardown foi aplicado e verificado. |

Correlacione `status.observedGeneration` com a geração do CR e `status.resolvedSource.reference` com o commit efetivo. `status.resolvedSource.binding` identifica o destino autorizado. `status.execution` guarda a intenção, a fase, a referência do Workflow e o gatilho. O `status.result` informa o resultado e o diagnóstico do executor, como `PolicyDenied`, `PolicyError`, `ApprovalRejected` e `StateBindingMismatch`. O resultado acompanha a tentativa registrada em `status.execution`. Uma suspensão ou dependência pode atualizar a condição antes de existir uma nova tentativa. O binário e o JSON integral são artifacts privados da tentativa. O workspace do Pod é efêmero; `cleanup` não exclui state nem binding. Os artifacts expiram pela política S3 após sete dias. O gate de aprovação tem duração de 24 horas e usa Reject como default; sem aprovação válida, não há autorização. O plan publica o hash do manifesto de integridade por parâmetro do Workflow, e o apply verifica o manifesto e os arquivos restaurados antes de inicializar o Terraform. Se um artifact expirar antes da aprovação, a execução deve falhar sem apply e exigir novo plano. [Consultas do exercício](../../labs/06-iacstack-simulator.md#o-que-observar)

## 7. Operação do controller

O manager usa quatro workers por padrão, Leader Election por Lease e duas réplicas, com apenas um líder ativo. A API Kubernetes conserva a intenção e o claim com resourceVersion; o controller lê diretamente a stack, o Workflow e as dependências antes de autorizar mudanças; o cache/index é usado nos watches. O controller publica logs JSON, Kubernetes Events e métricas nativas e customizadas em `:8080/metrics`, com probes em `:8081`. `internal/observability` deriva gauges do status no cache e emite contadores de transições persistidas. A integração dos sinais do Hub com CloudWatch está prevista nas Etapas 26–27, conforme o [fluxo de observabilidade](observability.md). Consulte o [catálogo de métricas e diagnóstico](../../control-plane/iacstack/controller/README.md#observabilidade-operacional). Mudanças na configuração do controller são aplicadas por rollout. [Implementação Go](../../control-plane/iacstack/controller/README.md)

## 8. Evolução na AWS

- **Etapas 10–12.** Reinstalar os blocos no Hub EKS, registrar UAT e validar identidade temporária do Pod, role autorizada na conta de destino e backend S3 com state segregado e locking. O destino é resolvido pelo cadastro da plataforma.
- **Etapas 13–15.** Aplicar o plano aprovado da Network UAT e validar a dependência dos EKS. O primeiro apply na AWS exige aprovação humana.
- **Etapas 13–14 e 17.** As raízes AWS gerenciam os parâmetros do [GitOps Bridge](gitops-bridge.md) com Terraform durante o apply; o consumo ESO é validado na Etapa 17. O Workflow não contém um step específico de publicação.
- **Etapas 28–29.** Validar detecção de drift na AWS primeiro e depois remediação, auto apply sob política explícita e destroy governado.

O Workflow define limites por step no template e pode executar o `verify.sh` da raiz aprovada. O gate local pode ficar suspenso sem prazo fixo e usa revalidação antes do apply. [Roteiro de evolução](../learning-roadmap.md) · [Decisões de arquitetura](../adr/0006-terraformrun-and-application-ci.md)

## Referências de arquitetura

O contrato da POC se inspira no [Tofu Controller](https://github.com/flux-iac/tofu-controller) para reconciliação declarativa, no [HCP Terraform Operator](https://developer.hashicorp.com/validated-designs/terraform/user-guide/hcp-terraform-operator-for-kubernetes) para solicitação via API Kubernetes e no [Atlantis](https://www.runatlantis.io/guide) para gates de aprovação. A implementação do IaCStack usa Argo CD para entregar a intenção e Argo Workflows para executar a pipeline.

## Contrato Controller / Workflow

O [Execution Contract](iacstack-execution-contract.md) define a intenção, os estados operacionais, a autorização, o claim e os resultados. O [controller-config.yaml](../../control-plane/iacstack/controller/controller-config.yaml) configura os nomes de transporte, a ServiceAccount e o template. O snapshot por tentativa protege a interpretação de execuções ativas. Drene os Workflows antes de mudar o contrato e revise RBAC, políticas de admissão e GitOps quando mudar a integração. [ADR-0009](../adr/0009-iacstack-runtime.md)

### Recuperação de uma tentativa

Um erro terminal usa exclusivamente a política de retry da intenção. Com `Fixed`, intervalo de `24h` e `maxRetries: 3`, há uma execução inicial e até três adicionais. A tentativa registra `attempt`, o motivo original em `reason` e a data da próxima tentativa em `nextRetryAt` enquanto aguarda. Ao atingir `RetriesExhausted`, o drift também fica parado até uma nova intenção ou um retry manual. Um resultado funcional bloqueado aguarda intervenção.

Para repetir uma tentativa encerrada em falha ou bloqueio, copie seu identificador de `status.execution.workflow` para a anotação. A nova tentativa reinicia o orçamento de retries e preserva o alvo congelado em uma exclusão. Reaplicar a mesma anotação não repete a operação.

```bash
stack=simulator-network
attempt=$(kubectl -n platform-system get iacstack "$stack" -o jsonpath='{.status.execution.workflow}')
kubectl -n platform-system annotate iacstack "$stack" "iacstack.io/retry-execution=$attempt" --overwrite
```

Se a execução desaparecer antes do claim obrigatório, o controller encerra a tentativa com controle de versão e aplica a política de falhas. Com claim registrado ou handshake desabilitado, `ExecutionMissing` exige verificar que o executor anterior terminou e conferir o destino antes de usar a anotação. Nesse caso a anotação reconhece explicitamente o término incerto. Uma retomada após perda de dependência conserva o contador de retries e espera o encerramento da execução interrompida.

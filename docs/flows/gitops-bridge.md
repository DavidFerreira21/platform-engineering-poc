# GitOps Bridge Flow — Platform Engineering POC

[← Arquitetura](../architecture.md) · [GitOps Flow](gitops.md) · [IaCStack Flow](iacstack.md) · [Roadmap](../learning-roadmap.md) · [Padrões em avaliação](../../README.md#padrões-em-avaliação)

O Simulator termina com a verificação do ConfigMap local. Na Etapa 13, a Spoke Foundation seleciona seus outputs e instancia o módulo Terraform compartilhado [GitOps Bridge](../../foundation/modules/gitops-bridge/README.md), que gerencia os parâmetros SSM no mesmo state da stack. A Etapa 17 valida o consumo por External Secrets Operator (ESO) no Management EKS. O diagrama mostra a topologia-alvo.

![GitOps Bridge — provisionamento, publicação de outputs e consumo no Environment](./gitops-bridge-flow.png)

[Ver o diagrama em tamanho completo](./gitops-bridge-flow.png)

## 1. Objetivo

O **GitOps Bridge** conecta informações produzidas pela infraestrutura com as configurações consumidas por componentes Kubernetes, **sem exigir que o Argo CD leia o Terraform state** ou execute o provisionamento.

A responsabilidade é dividida em três processos:

1. **Produzir e publicar:** cada raiz Terraform provisiona infraestrutura e parâmetros SSM com uma allowlist explícita de metadados; o IaCStack apenas orquestra.
2. **Distribuir e consumir:** consumidores específicos leem os parâmetros na conta AWS correta; o ESO, quando usado, materializa informações como Kubernetes Secrets.
3. **Configurar e reconciliar:** aplicações e add-ons utilizam os dados por interfaces declarativas, conforme seu ownership.

**Fonte de verdade não significa armazenamento único:** Git define intenção, contratos e versões desejadas. O Parameter Store armazena **valores resultantes/dinâmicos**. O `IaCStack.status` registra condições e referências de execução. Nenhum deles substitui o Terraform state.

## 2. Topologia e ownership

Na arquitetura AWS futura há pelo menos **duas fronteiras**: a conta de plataforma e a conta AWS do **Environment** da Entity. `entity-a/uat` e `entity-a/prod` representam contas AWS **distintas**, e o exemplo abaixo descreve **um Environment por vez**.

| Componente | Onde executa / reside | Ownership |
| --- | --- | --- |
| **Argo CD central** | EKS Capability for Argo CD na conta da Plataforma | Platform Team |
| **IaC Stack Controller e Argo Workflows** | Hub EKS na topologia-alvo | Platform Team |
| **VPC, IAM, Management EKS, PCI e Non-PCI** | Conta AWS do Environment selecionado | Foundation / Entity Core, sob governança do Platform Team |
| **AWS SSM Parameter Store** | **Mesma conta e região autorizadas do Environment** para os parâmetros publicados nesse destino | Lifecycle da stack produtora, governado pela plataforma |
| **External Secrets Operator para consumo de gestão** | **Management EKS do Environment**, quando esse cluster já existir | Instalação/configuração-base via Platform GitOps |
| **ESO de workloads (quando necessário)** | **EKS PCI ou Non-PCI** correspondente, sem compartilhamento automático entre clusters | Platform Team para instalação; consumidores autorizados para ExternalSecrets |
| **Kubernetes Secrets gerados pelo ESO** | Namespace do **cluster onde o ESO reconcilia** | Consumidor e políticas Kubernetes do cluster |
| **ApplicationSet da plataforma** | **Argo CD central**, não no Management EKS apenas por haver ESO local | Platform Team |
| **Argo CD local** | Instância autogerenciada no Management EKS do Environment | Aplicações e extensões locais autorizadas |

**Regra:** o ESO **não é um serviço por conta AWS**. É um controller executando **dentro de um cluster Kubernetes**. Uma instância no Management EKS não distribui Kubernetes Secrets automaticamente para PCI, Non-PCI ou Control Plane.

Da mesma forma, **o ESO do Management não entrega automaticamente metadados ao ApplicationSet do Argo CD central**. São domínios Kubernetes distintos; o canal de integração precisaria ser explicitamente implementado e autorizado.

## 3. Fluxo principal: publicar outputs e consumi-los localmente

### 3.1 Provisionamento

```text
Git (IaCStack) → Argo CD central → Kubernetes API
  → IaC Stack Controller → Argo Workflows
  → plan → política / aprovação → autorização → claim → apply → verify
  → recursos na conta AWS de Entity / Environment
```

Este é o fluxo AWS governado previsto para a POC, não uma obrigação de steps para qualquer integração do controller. A publicação pertence à raiz Terraform, não ao Workflow, ao controller nem à coleta de métricas. O processo completo de aprovação e status está documentado no [IaCStack Flow](iacstack.md). **Não criar uma segunda pipeline de Terraform dentro do Bridge.**

### 3.2 Publicação declarativa no apply Terraform

Cada stack define quais outputs não secretos serão publicados e um prefixo próprio. O módulo Network ou EKS fornece os outputs de infraestrutura; a raiz chama o módulo reutilizável `gitops_bridge` passando o mapa explícito de chaves relativas e valores. O módulo utiliza `aws_ssm_parameter` do provider AWS já configurado pela raiz; não possui credenciais próprias nem assume outra role.

O plan inclui os parâmetros e a política OPA verifica tipo String, tier Standard, allowlist e escopo Entity/Environment/stack. A aprovação autoriza o mesmo plan da infraestrutura e do SSM. O apply cria/atualiza os parâmetros conforme as dependências Terraform; o verify normal exige convergência. O controller mantém o contrato genérico de execução. A stack EKS de workloads aguarda Spoke Foundation Ready antes de consumir parâmetros via data sources SSM. O Management usa diretamente a VPC e suas subnets no grafo da fundação.

Exemplo **ilustrativo** de caminhos:

```text
/platform/entity-a/uat/spoke-foundation/vpc-id
/platform/entity-a/uat/spoke-foundation/management/cluster-name
/platform/entity-a/uat/spoke-foundation/management/cluster-endpoint
/platform/entity-a/uat/spoke-foundation/web-nonpci-subnet-ids
```

Esses exemplos representam **metadados operacionais não secretos**. Não publicar state, plan binário, kubeconfig, tokens, senhas nem outputs classificados como sensíveis. Mesmo valores não secretos precisam de acesso restrito quando revelam topologia interna.

Na Etapa 13, os sete parâmetros integram o state da Spoke Foundation. A raiz EKS de workloads pode publicar os metadados dos clusters que ela gerencia no próprio prefixo. Alterações externas aparecem no plan de drift; uma reconciliação autorizada restaura o valor. O destroy aprovado remove os parâmetros. Uma operação parcialmente aplicada pode deixar parte dos parâmetros visível antes de Ready; SSM não garante publicação atômica de múltiplas chaves. A Etapa 17 valida o consumo por ESO. [Módulo](../../foundation/modules/gitops-bridge/README.md)

### 3.3 Consumo no Management EKS

Depois de o Management EKS existir, o Platform GitOps instala o ESO com identidade e permissões adequadas, resolvendo o bootstrap sem dependência circular.

```text
Parameter Store (conta do Environment)
  → ESO no Management EKS (IAM autorizado)
  → ExternalSecret / SecretStore
  → Kubernetes Secret no Management EKS
  → consumidor LOCAL explicitamente configurado
```

Na [Etapa 17](../../labs/17-uat-bridge.md), o SecretStore `uat-ssm` usa a Pod Identity do ESO no Management. A [policy da UAT](../../foundation/iam/executor/uat-eso-policy.json) permite GetParameter apenas para os onze caminhos declarados. Os dois ExternalSecrets atualizam Secrets no namespace `external-secrets` a cada hora.

| Secret | Origem no SSM | Conteúdo |
| --- | --- | --- |
| [uat-vpc](../../workflow-plane/argocd/management/uat/bridge/vpc.yaml) | `spoke-foundation/` | ID da VPC, quatro listas de subnets, nome e endpoint do Management |
| [uat-eks](../../workflow-plane/argocd/management/uat/bridge/eks.yaml) | `eks/` | Nome e endpoint de PCI e Non-PCI |

As listas de IDs preservam a separação por vírgulas. A barra nas chaves relativas vira hífen no Secret, como em `pci-cluster-name`. O consumo dos metadados não concede acesso às APIs dos clusters.

O ESO reconcilia periodicamente o `ExternalSecret` com o provedor e atualiza o `Secret` de destino segundo a configuração. **Não implica atualização automática de um Helm value ou de uma ApplicationSet**: o consumidor precisa ler o Secret ou receber os metadados por um caminho declarativo suportado.

No PCI e no Non-PCI, instalar ESO **apenas se existir consumidor local** que o exija. Cada instância usa os limites de IAM e Kubernetes apropriados para seu cluster e classificação de segurança.

## 4. Dois caminhos de consumo — sem misturar controles

### A. Consumo local (padrão inicial recomendado)

Use ESO no **cluster em que o dado será consumido**:

- Um add-on ou Pod do Management EKS usa um Secret local.
- Um workload de PCI/Non-PCI utiliza um ESO/ExternalSecret **do próprio cluster**, se essa for a estratégia aprovada.
- O Git contém os `ExternalSecrets`, `SecretStores` e contratos declarativos, **não os valores sensíveis**.

Esse caminho **não depende** de o Argo CD central ler Secrets do Management EKS.

### B. Metadados para geração de Applications no Argo CD central (opcional)

O **Cluster Generator** do ApplicationSet lê **os clusters registrados no próprio Argo CD central** e seus metadados. Se um valor derivado do Terraform for realmente necessário para gerar Applications corporativas, é preciso:

1. Registrar e autorizar o cluster no Argo CD central, por um fluxo de onboarding próprio.
2. Publicar **somente metadados não sensíveis** no **registro central** que o Cluster Generator consulta, por um publisher/integração autorizada.
3. Selecionar a Application pela combinação de catálogo Git + labels e parâmetros de cluster; instalar os addons corporativos nos destinos permitidos.

**Não basta criar um Kubernetes Secret genérico no Management EKS.** Ele não será lido automaticamente pelo Cluster Generator central. O Secret de registro de cluster reconhecido pelo Argo CD é um objeto distinto, localizado no contexto do Argo CD que faz a descoberta.

Essa integração de metadados é **opcional**, requer desenho de segurança próprio e **não transfere o ApplicationSet da plataforma para a entidade**. Os Platform Addons continuam sob ownership central; o Argo CD local mantém o ownership das aplicações e extensões autorizadas.

## 5. Onboarding é separado do GitOps Bridge

Os três passos são independentes:

| Operação | Mecanismo | Resultado |
| --- | --- | --- |
| **Provisionar** | IaCStack + Argo Workflows | EKS e recursos AWS no Environment |
| **Registrar e autorizar** | Automação de onboarding | Cluster conhecido pelo Argo CD apropriado, com identidade, RBAC, destino e conectividade autorizados |
| **Configurar** | Argo CD + ApplicationSet + operadores locais | Add-ons e aplicações permitidos |

**Outputs no Parameter Store não registram clusters.** A conectividade de API Kubernetes, as EKS Access Entries/IAM, as labels de classificação e os limites PCI/Non-PCI devem ser estabelecidos explicitamente.

A arquitetura AWS adota a **EKS Capability for Argo CD** como Argo CD central. A Etapa 16 valida registro por ARN, Access Entries e conectividade gerenciada antes do aceite do Bridge. [ADR-0008](../adr/0008-managed-argocd-connectivity.md)

## 6. Segurança e contratos de publicação

| Tema | Regra |
| --- | --- |
| **Allowlist de outputs** | Publicar somente chaves contratadas; proibir exportação genérica de `terraform output -json` para todos os parâmetros |
| **Sensibilidade** | Não expor credenciais nem tokens como annotations, labels ou parâmetros públicos; quando houver necessidade legítima de segredo, avaliar provedor/criptografia e política específicos |
| **IAM** | Role do provider Terraform com escrita limitada ao prefixo e destino; ESO com leitura restrita aos parâmetros necessários |
| **KMS** | Se `SecureString` for usado, controlar chave e autorização de `kms:Decrypt`; acesso ao Parameter Store não basta automaticamente |
| **Isolamento** | `Entity + Environment` validado contra account/region reais; UAT e PROD com parâmetros e papéis separados |
| **Kubernetes** | Restringir `SecretStore`, `ExternalSecret`, Secrets, namespaces e service accounts por RBAC/admission policies |
| **Auditoria** | Correlacionar `IaCStack`, revisão, Workflow, versão de output, parâmetro e resultado do consumidor |
| **Falhas** | Falha de criação/atualização SSM falha o apply da stack; sem Ready até convergência. Consumidor possui aceite independente |

**Observação:** o tipo `Secret` do Kubernetes **não torna seu conteúdo automaticamente criptografado ou inacessível**. O cluster precisa de controles adequados de acesso, criptografia em repouso e distribuição. O nome do componente External Secrets não autoriza replicar dados sensíveis para qualquer namespace.

## 7. Atualização, drift e remoção

**Mudança desejada via Git:** um novo `IaCStack` produz novo plan e, após autorização, aplica novos valores e verifica convergência. Consumidores reconciliam as atualizações conforme seus intervalos e contratos.

**Drift detectado:** uma checagem sem apply **não deve sobrescrever parâmetros automaticamente** com valores externos não aprovados. O plan detecta drift no recurso SSM; somente apply autorizado reconcilia o valor.

**Alteração externa no Parameter Store:** um valor mudado manualmente pode propagar-se ao consumidor; portanto, controles IAM, alertas e verificação de integridade são necessários. O Parameter Store **não é um mecanismo de aprovação** por si.

**Remoção/recriação de recurso:** retirar um parâmetro pode quebrar consumidores. O state Terraform gerencia a remoção; a política inicial bloqueia delete/replacement durante apply e permite destroy explícito aprovado. Planejar migração dos consumidores antes de descontinuar parâmetros. **Deletar `IaCStack` não apaga automaticamente parâmetros e nem autoriza `terraform destroy`.**

**Idempotência:** republicar a mesma versão não pode provocar efeitos colaterais indevidos. Eventos duplicados, falhas parciais e parâmetros ausentes devem gerar sinais observáveis, não estados falsamente saudáveis.

## 8. Laboratório do GitOps Bridge

### Ensaio local opcional

Objetivo: demonstrar o conceito produtor → distribuição → consumidor, sem depender de IAM ou EKS.

1. Simular o resultado verificado de uma execução Terraform (valores fictícios, não credenciais).
2. Manter um **store fictício de outputs** em ConfigMap ou fixture de teste, claramente rotulado como simulação de Parameter Store.
3. Publicar/atualizar um Secret **de demonstração**, por uma automação local; observar um consumidor Kubernetes reagir à alteração.
4. Alterar a versão do output e verificar a atualização; simular falha e parâmetro ausente.
5. Documentar que **isso não comprova a integração ESO + SSM real**. Um ensaio genuíno do ESO exigirá um provedor suportado, por exemplo um provedor local de teste ou a AWS na etapa correspondente.

### Integração AWS na Etapa 17

A evolução exige conta UAT autorizada, IaCStack real, role de execução do provider AWS, parâmetros criados na Etapa 13, Management EKS consumidor, ESO, RBAC e verificações. O [Roadmap V2](../learning-roadmap.md) prevê o aceite do consumo ESO na **Etapa 17**, após o provisionamento e onboarding dos clusters das Etapas 14–16.

Não antecipar contas, clusters ou custos AWS apenas para validar o desenho.

## 9. Critérios de aceite propostos

- O módulo Terraform gerencia **somente** os outputs allowlisted na conta/região autorizadas.
- UAT não consegue ler ou gravar parâmetros de PROD sem permissão explicitamente concedida.
- ESO do Management EKS lê e materializa o valor aprovado **somente no namespace de destino permitido**.
- Alterar um output propagado atualiza o consumidor conforme o contrato, com atraso de reconciliação mensurável.
- Um Secret local **não aparece automaticamente** no ApplicationSet central.
- O fluxo de registro de clusters funciona independentemente da publicação de outputs.
- Falhas de publicação, leitura, configuração, atualização e remoção são diferenciáveis e auditáveis.
- Nenhuma senha, token, kubeconfig, plan ou state aparece em Git, annotation, logs ou status.

## 10. Inspirações externas

O fluxo proposto adapta o padrão GitOps Bridge ao contexto de **contas AWS separadas por Environment**, publicação seletiva no **Parameter Store** e consumo por operadores Kubernetes locais. Os projetos abaixo ilustram partes desse problema, sem afirmar que tenham implementado nosso desenho completo.

**[AWS EKS Blueprints — GitOps Bridge com Argo CD](https://aws-ia.github.io/terraform-aws-eks-blueprints/patterns/gitops/gitops-getting-started-argocd/).** O exemplo provisiona infraestrutura com Terraform e utiliza metadados gerados durante essa etapa para configurar add-ons posteriormente pelo Argo CD, sem acoplar sua instalação ao Terraform. **Inspiração na POC:** tratar outputs como um contrato de integração entre a infraestrutura provisionada e seus consumidores GitOps.

**[AWS AppMod Blueprints — GitOps Bridge Architecture](https://github.com/aws-samples/appmod-blueprints/blob/main/docs/platform/gitops-bridge-architecture.md).** Esse projeto reúne **metadados de clusters, cluster secrets, ApplicationSets e External Secrets Operator** para automatizar a distribuição de componentes entre clusters EKS. **Inspiração na POC:** descobrir e configurar add-ons a partir de informações produzidas pela plataforma, mantendo claro que o registro central de um cluster é diferente de um Secret local. O exemplo utiliza mecanismos próprios, inclusive AWS Secrets Manager; a POC escolheu estudar o Parameter Store.

**[External Secrets Operator — AWS Parameter Store](https://external-secrets.io/latest/provider/aws-parameter-store/).** O ESO oferece um mecanismo declarativo para consultar parâmetros SSM autorizados e materializar seus valores em Kubernetes Secrets no cluster onde opera. **Inspiração na POC:** consumir outputs dinamicamente no Management EKS — e em PCI/Non-PCI quando necessário — sem conceder aos consumidores acesso ao Terraform state. O ESO não registra automaticamente clusters no Argo CD central.

**Síntese:** a ligação entre **Terraform → Parameter Store → ESO → consumidor** é uma adaptação da POC; ownership, IAM, contas e política de publicação são definidos e validados localmente.

## 11. Documentos relacionados

- [Arquitetura da POC](../architecture.md)
- [GitOps Flow](gitops.md)
- [IaCStack Flow](iacstack.md)
- [ADR-0006 — IaCStack, status, aprovação e drift](../adr/0006-terraformrun-and-application-ci.md)
- [Roadmap](../learning-roadmap.md)

**Sequência aprovada:** o [Roadmap V2](../learning-roadmap.md) coloca a publicação seletiva no SSM na **Etapa 13** e o consumo ESO no Management EKS na **Etapa 17**. A simulação local é opcional; a validação real exige identidade AWS e cluster autorizados. A documentação não provisiona infraestrutura.

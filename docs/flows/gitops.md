# GitOps Flow — Platform Engineering POC

[Padrões em avaliação](../../README.md#três-fluxos-centrais-da-poc) · [Arquitetura](../architecture.md)

A Etapa 01 provisiona o Hub EKS com a capability Argo CD. Um teste manual valida o primeiro sync no próprio Hub. O Argo CD autogerenciado dos Management EKS atende à entrega de workloads nos destinos locais autorizados. [Roadmap](../learning-roadmap.md) · [ADR-0008](../adr/0008-managed-argocd-connectivity.md)

![Fluxo GitOps: Platform Add-ons, IaCStack e Domain Applications](./gitops-flow.png)

[Visualizar o diagrama em tamanho completo](./gitops-flow.png). O [Lab 22](../../labs/22-uat-faturas.md) detalha como Helm entra na entrega pelo Argo CD local.

## 1. Objetivo e princípio

O **Git é a fonte de verdade das configurações desejadas**. Argo CD sincroniza manifests com as APIs Kubernetes; cada controller especializado é responsável por transformar a intenção em recursos e acompanhar seu estado. O desenho separa **como a intenção é entregue** de **como a infraestrutura ou a aplicação é reconciliada**.

O quadro resume três fluxos de sincronização; o GitOps Bridge conecta infraestrutura e aplicações.

| Fluxo | Entrada declarativa | Responsável pela execução/reconciliação | Resultado |
| --- | --- | --- | --- |
| **Platform GitOps** | Catálogo de add-ons e Applications | Argo CD central | Componentes Kubernetes da plataforma |
| **Infrastructure GitOps — Terraform** | CR `IaCStack` | IaC Stack Controller → Argo Workflows → Terraform Executor | ConfigMap no Simulator. Foundation, rede, IAM e EKS no alvo AWS |
| **Domain GitOps** | Chart Helm e valores versionados no Git | Argo CD local renderiza o Helm, aplica e reconcilia os workloads | Aplicações nos clusters PCI/Non-PCI autorizados |

> **Importante:** o diagrama é **lógico**, não prova de conectividade entre VPCs/landing zones nem de recursos AWS já implantados. O Argo CD central sincroniza a intenção, não executa Terraform.

## 2. Bootstrap do Control Plane

A [Etapa 01](../../labs/01-platform-management-cluster.md) usa a stack Terraform `platform-hub` para provisionar o cluster e a **EKS Capability for Argo CD** com IAM Identity Center. A Etapa 01 também verifica a política administrativa local, registra o Hub por ARN e cria os quatro AppProjects. A [Etapa 02](../../labs/apoio/primeiro-sync-argo-cd.md) confere essa configuração e sincroniza o primeiro recurso do Git.

O catálogo em `workflow-plane/argocd/hub/catalog/` organiza as Applications por componente. O bootstrap registra os AppProjects. A política de acesso do Hub permite que a capability compare e sincronize os recursos; os quatro AppProjects organizam as Applications por plano com permissões abertas nesta etapa. Restrições por destino e persona serão validadas antes da delegação nas spokes. Registrar cada Application no Hub com o destino por ARN e revisão publicada fixada. O auto-sync e self-heal são habilitados; aguardar prontidão antes da próxima etapa. Prune permanece manual. [Cadastro e sincronização no Hub](../../workflow-plane/argocd/hub/README.md#ciclo-das-applications)

## 3. Platform GitOps — governança dos add-ons

O **Platform Team** mantém o padrão de componentes Kubernetes da plataforma ao longo de seu ciclo de vida: instalação, atualização, configuração e reconciliação.

O catálogo pode incluir componentes como External Secrets Operator, OTel Collector e add-ons de segurança. Os **recursos AWS associados**, como IAM Roles, são provisionados pelo motor de infraestrutura designado, e não automaticamente pelo Helm Chart.

### Distribuição nas spokes

- **Git Generator:** descobre as entradas versionadas do catálogo.
- **Cluster Generator:** seleciona clusters **registrados e autorizados** por labels e outras informações de destino.
- **Matrix Generator:** pode combinar os dois para gerar uma Application por combinação aprovada de componente e cluster.

Na Etapa 16, o registro dos dois destinos da UAT no Argo local é declarativo, com Secrets de cluster; o Cluster Generator do ApplicationSet só seleciona destinos depois do registro. No Hub, o catálogo contém manifests de Applications separados por componente.

Perfis previstos:

| Perfil | Escopo de add-ons |
| --- | --- |
| **Hub** | Argo Workflows (Helm via Argo CD) e, no exercício opcional, solicitações do IaCStack Simulator. O CRD, controller e pipeline IaCStack também são sincronizados pelo Argo CD; a EKS Capability entra na Foundation. |
| **Management** | Argo CD local, OTel Collector, OTel Gateway, Loki e Tempo |
| **PCI** | Add-ons do perfil PCI, incluindo Collector quando a fronteira de telemetria for aprovada |
| **Non-PCI** | Add-ons do perfil padrão, incluindo OTel Collector |

O [fluxo de observabilidade](observability.md) detalha os destinos e acessos de cada perfil.

Cada cluster poderá receber labels como `entity`, `environment`, `cluster-role` e `compliance`. Essas labels são **metadados de seleção**, não mecanismo de autorização por si sós. O onboarding estabelece previamente acesso, identidade, RBAC e confiança do cluster.

**Overrides por Entity/Environment** são permitidos quando definidos e aprovados pelo Platform Team. O Platform Team mantém o ownership do add-on após a customização de parâmetros.

## 4. GitOps Bridge: metadados entre Terraform e Kubernetes

Cada raiz Terraform publica os outputs não secretos selecionados no SSM Parameter Store. Os manifests GitOps do ambiente referenciam os parâmetros; o ESO materializa os valores para os consumidores no cluster. O Argo CD não lê o state e o controller não implementa a publicação. [GitOps Bridge](gitops-bridge.md)

## 5. Infrastructure GitOps — IaCStack

1. O Platform Team (ou persona autorizada) propõe um `IaCStack` em Git.
2. Após validação e revisão, o Argo CD central sincroniza **o CR de intenção** no Hub.
3. O **IaC Stack Controller** valida a estrutura da intenção, verifica dependências e agenda cada tentativa. O CR identifica a fonte em `spec.sourceRef` e pode informar `spec.inputs` e `spec.workflowRef.name`. O alias seleciona uma integração cadastrada, ou usa o default. Há no máximo um Workflow ativo por CR.
4. A pipeline de referência no **Argo Workflows** resolve a revisão Git, o destino e o state conforme o perfil confiável. O Terraform Executor disponibiliza os binários para `plan`, avaliação OPA e, quando exigida, validação da aprovação humana.
5. Com o handshake habilitado (default), o controller concede autorização e o executor registra o claim antes do apply. Uma integração compatível pode desabilitar esse handshake; nesse caso, o controller aguarda o término da execução ativa antes de agendar outra. A pipeline publica o resultado tipado e o controller atualiza `IaCStack.status`. Logs JSON, Events e métricas expõem a saúde da reconciliação independentemente de coleta externa.

**Não há `terraform apply` em todo reconcile da API Kubernetes.** O Simulator manual exercita Terraform, OPA, aprovação e drift no Simulator. A Etapa 13 leva o apply aprovado à IAM da UAT; Network e EKS seguem nas Etapas 14–15. As Etapas 28–29 validam drift e políticas na AWS.

A exclusão padrão do CR retém os recursos. O teardown habilitado explicitamente exige execução verificada; a referência governada aplica plano, política e aprovação conforme a decisão da pipeline. O fluxo detalha também concorrência, state e retry. [Fluxo do IaCStack](iacstack.md) · [ADR-0006](../adr/0006-terraformrun-and-application-ci.md)

## 6. Domain GitOps — aplicações das entidades

Cada **Environment** da Entity possui, na topologia-alvo, três clusters: **Management**, **PCI** e **Non-PCI**.

O Argo CD **central** instala e mantém a configuração-base do **Argo CD local** no Management Cluster, quando esse modelo for autorizado. O Argo CD **local** gerencia as Applications das squads nos clusters PCI e Non-PCI permitidos, além de extensões locais não conflitantes e expressamente autorizadas.

A squad mantém **código, testes e CI** no repositório da aplicação. No Lab 22, os charts e os valores de referência ficam neste monorepo. O modelo federado prevê que a squad possa manter também sua configuração de deploy. Na promoção, um PR altera o digest em `values.yaml`; o Argo CD local aplica a revisão autorizada. A pipeline não faz deploy direto no cluster.

No Lab 22, o Argo CD local usa Helm para renderizar os manifests; quem aplica e mantém o estado desejado dos workloads é o Argo CD, sem `helm install` separado. A mesma aplicação não é reconciliada por um segundo controlador. A validação ponta a ponta na AWS é um aceite separado. [Argo CD com Helm](https://argo-cd.readthedocs.io/en/stable/user-guide/helm/).

**Nenhum recurso Kubernetes pode ser administrado por dois reconciliadores simultaneamente.** Os limites são aplicados por AppProjects, RBAC, admission policies, permissões de repositório e identidades. Em particular, Argo CD local não administra os add-ons corporativos cujo owner é o Argo central.

## 7. Reconciliação, segurança e drift

| Tipo de recurso | Quem detecta divergência | Comportamento |
| --- | --- | --- |
| Componentes Kubernetes da plataforma | Argo CD central | Detecta OutOfSync; `selfHeal` corrige quando habilitado e autorizado |
| Domain Applications | Argo CD local | Sync e rollback conforme políticas de aplicação |
| Foundation, EKS e infraestrutura futura de Domain via Terraform | IaC Stack Controller + Terraform | Plan/avaliação de drift e remediação conforme política |

**GitOps não substitui controles preventivos.** IAM, RBAC, admission, segregação PCI/Non-PCI, revisão de PR e autorização de destinos continuam obrigatórios.

## 8. Onboarding dos clusters

O onboarding futuro tem três operações independentes:

1. **Provisionar:** IaCStack cria EKS e suas dependências AWS.
2. **Registrar e autorizar:** automação estabelece identidade, permissões, endpoint/acesso e labels do destino no Argo CD apropriado. **Publicar outputs no Parameter Store, por si só, não registra o cluster.**
3. **Configurar:** ApplicationSet identifica o cluster autorizado e gera Applications para os perfis aprovados.

As landing zones podem ser isoladas, sem VPC Peering nem Transit Gateway. O padrão GitOps não deve pressupor conectividade irrestrita. Na AWS, as três VPCs (Platform, UAT e PROD) permanecem isoladas e têm saída via NAT. A EKS Capability for Argo CD acessa as APIs privadas por conectividade gerenciada AWS após registro por ARN e Access Entries. Essa conectividade não se estende a Pods, kubectl ou telemetria. [ADR-0008](../adr/0008-managed-argocd-connectivity.md)

## 9. Limites e GitOps Bridge

Git define **configuração e intenção declarativas**; não é obrigatório armazenar nele outputs dinâmicos, credenciais ou Terraform state.

As raízes Terraform publicam os metadados no Parameter Store. O Lab 16 usa metadados do EKS para cadastrar PCI e Non-PCI no Argo local, e o ESO consome outros metadados nas Etapas 17 e 22. O ApplicationSet, quando adotado, seleciona destinos já cadastrados. [GitOps Bridge](gitops-bridge.md)

## 10. Implementação incremental

| Etapa | Evidência principal |
| --- | --- |
| 01–03 | Hub EKS, Argo CD gerenciado e Argo Workflows |
| 04–06 | CRD, controller, pipeline e Simulator com Terraform e OpenTofu |
| 13–15 | IAM, Network e EKS da UAT sob o namespace `contoso-bank-uat` no Hub |
| 16–17 | Onboarding do Management, registro PCI/Non-PCI pelo Argo local e consumo do Bridge |
| 19–21 | Contratos, perfis e ofertas S3/Aurora via IaC Stack; aceite AWS separado |
| 22–25 | Faturas no PCI e Ping no Non-PCI via Helm e Argo CD local; CI e imagens no GHCR |
| 26–31 | Observabilidade, drift, reconciliação por políticas e isolamento |
| 32–35 | Experience Layer e Golden Path integrado |

O bootstrap manual do Hub e o primeiro sync precedem a instalação dos add-ons.

## 11. Princípios arquiteturais

1. Git é a fonte de verdade da **intenção aprovada**.
2. Argo CD sincroniza contratos; motores especializados reconciliam seus respectivos domínios.
3. Os add-ons corporativos pertencem permanentemente ao Platform Team.
4. Aplicações e extensões locais autorizadas têm lifecycle independente.
5. Cada recurso Kubernetes possui **um único owner de reconciliação**.
6. Bootstrap, registro de cluster, configuração e operação são atividades distintas.
7. `Synced` na API Kubernetes não implica infraestrutura AWS convergida.
8. O desenho lógico preserva os contratos entre o Hub EKS e os destinos autorizados.

## 12. Documentos relacionados

- [Arquitetura principal](../architecture.md)
- [Roadmap](../learning-roadmap.md)
- [IaCStack Flow](iacstack.md) · [GitOps Bridge Flow](gitops-bridge.md)
- [ADR-0003 — Reconciliação e GitOps](../adr/0003-reconciliation-and-gitops.md)

## 13. Inspirações externas

Os exemplos abaixo mostram **formas diferentes de resolver problemas parecidos**. Eles ajudaram a orientar a separação de responsabilidades e os limites de cada fluxo, mas não representam uma arquitetura copiada integralmente.

**[RELEX Solutions — Where State Meets Sync (PlatformCon 2026)](https://2026.platformcon.com/sessions/where-state-meets-sync-scaling-platforms-without-the-hype).** A RELEX apresentou a evolução de uma plataforma AKS em que infraestrutura e releases Helm eram acoplados ao Terraform. A empresa passou a gerenciar infraestrutura com Terraform Cloud e aplicações com Argo CD, dando a cada camada seu próprio ciclo de vida. **Inspiração na POC:** separar o provisionamento da infraestrutura da entrega GitOps de componentes e aplicações, sem começar obrigatoriamente por um portal.

**[Quince — Scaling Across Continents with Crossplane](https://tech.quince.com/from-whiteboard-to-production-scaling-quince-across-continents-with-crossplane-41dfb51d37a2).** A equipe descreveu a divisão da plataforma entre **Foundation em Terraform** — redes, EKS e IAM compartilhado — e **recursos específicos das aplicações em Crossplane**, como S3, filas e bancos. **Inspiração na POC:** distinguir Foundation/Entity Core de Domain Infrastructure, dando a cada camada um ownership explícito. O case usa motores diferentes para recursos AWS. Nesta POC, a AWS permanece com Terraform via IaC Stack; as aplicações são entregues por Helm e Argo CD, com Crossplane fora da trilha ativa.

**[AWS EKS Blueprints — Multi-Cluster Hub & Spoke](https://aws-ia.github.io/terraform-aws-eks-blueprints/patterns/gitops/gitops-multi-cluster-hub-spoke-argocd/).** O exemplo da AWS provisiona clusters EKS e utiliza um Argo CD no Hub para descobrir destinos e distribuir add-ons por ApplicationSets. **Inspiração na POC:** governança central e instalação declarativa de Platform Addons em Management, PCI e Non-PCI, preservando a autonomia do Argo CD local para aplicações.

**Síntese:** a inspiração está nos **princípios de separação e reconciliação**, não na adoção das mesmas ferramentas, topologia, permissões ou políticas de cada projeto.

# ADR-0011 — IaC Stack central na trilha atual

**Status:** aceito para a trilha AWS. O [ADR-0012](0012-crossplane-application-api.md) define a API de aplicações do Lab 22 sem mudar a trilha de infraestrutura AWS.

**Contexto.** O laboratório pode demonstrar provisionamento por API, GitOps e governança com o IaC Stack no Hub. Operar outro motor em paralelo ou repetir controller e executor por Spoke aumentaria a manutenção sem ser necessário para provar o fluxo atual.

**Decisão.** Manter a execução de Terraform central no Hub, com destino, permissões e state segregados por entidade, ambiente e stack. O bootstrap inicial do Hub permanece externo; depois, o Argo CD central sincroniza `IaCStack`, e o controller coordena o Argo Workflows. A pipeline de referência faz plan, avalia OPA, obtém aprovação quando exigida e aplica o plano autorizado. A entrega de aplicações permanece no Argo CD local, sem sobreposição de ownership.

**Consequências.** Crossplane não provisiona recursos AWS e não faz parte do bootstrap do Hub. Ele entra no Lab 22 como reconciliador dos objetos Kubernetes de aplicações. As experiências de Core e LabMessage são históricas; a experiência passada não é um pré-requisito. S3 e Aurora foram implementados via Terraform no recorte UAT (Labs 20–21). O provisionamento AWS exige aceite separado; a decisão não habilita produção. Uma eventual mudança no motor de infraestrutura AWS ou na execução Terraform central exigirá uma nova decisão; cada recurso externo continuará com um único responsável por seu lifecycle.

Este ADR atualiza o escopo de provisionamento dos ADRs [0001](0001-platform-contracts.md), [0002](0002-topology-and-ownership.md), [0003](0003-reconciliation-and-gitops.md), [0004](0004-aws-security-and-roadmap.md), [0006](0006-terraformrun-and-application-ci.md), [0007](0007-personas-and-developer-experience.md), [0008](0008-managed-argocd-connectivity.md) e [0010](0010-observability-topology.md), sem alterar as decisões de personas, isolamento e observabilidade.

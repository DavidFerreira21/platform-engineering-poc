# 🏗️ Platform Management Cluster

O **Platform Management Cluster** hospeda os componentes de **Control Plane** e **Workflow Plane**. Na topologia AWS, a conta da Plataforma usa Managed Grafana para a consulta central e CloudWatch para os sinais essenciais do Hub. Os caminhos de ingestão dos workloads ficam nos respectivos Environments. [Fluxo de observabilidade](../../docs/flows/observability.md)

## Hub EKS

- **Etapa 01.** O bootstrap prepara o bucket S3 de state primeiro. A raiz Terraform `platform-hub` provisiona rede, EKS Auto Mode e EKS Capability for Argo CD usando esse backend. O acesso à API, os NodePools e a capability já foram verificados. O workload de teste validou agendamento, DNS e HTTP. [Guia da Etapa 01](../../labs/01-platform-management-cluster.md)
- **Etapa 02.** O primeiro sync a partir da `main` foi validado com destino por ARN e permissões de escrita limitadas ao exercício. [Guia da Etapa 02](../../labs/02-argocd-central.md)
- **Etapas 03–08.** O catálogo em `addons/catalog/` organiza Applications explícitas por Argo Workflows, Crossplane e TerraformStack. O Argo Workflows, o runtime do TerraformStack, o Simulator e o Crossplane têm evidências no EKS. A instalação completa pelo catálogo segue com aceite próprio. [Guias das etapas](../../labs/README.md)

## Capacidade do laboratório

O perfil [`lab-graviton`](compute/lab-graviton.yaml) restringe um NodePool de teste a `t4g.medium` On-Demand, arquitetura `arm64`, com limite de 4 vCPUs e consolidação de nós vazios. Ele reutiliza a NodeClass `default`; pelo menos um NodePool gerenciado precisa continuar habilitado para a AWS manter essa NodeClass. O limite de CPU controla a capacidade do pool. As cobranças do control plane, do NAT Gateway e do armazenamento têm ciclo próprio. [Instâncias suportadas](https://docs.aws.amazon.com/eks/latest/userguide/automode-learn-instances.html) · [NodePools gerenciados](https://docs.aws.amazon.com/eks/latest/userguide/set-builtin-node-pools.html)

Para o primeiro teste, usar um Pod descartável com imagem ARM64, seletor `karpenter.sh/nodepool: lab-graviton` e toleration para `platform.example.io/lab-graviton=true:NoSchedule`. Conferir a arquitetura e o tipo do nó alocado. Para migrar componentes, confirmar antes o suporte ARM64 das imagens principais, init containers e providers. As imagens do TerraformStack usadas no primeiro ensaio foram publicadas para `linux/amd64`. [Runtime do TerraformStack](../../labs/05-terraformstack-runtime.md#imagens-e-armazenamento-no-hub-eks)

## Ciclo das Applications

Cada componente com sincronização própria tem uma `Application` com sync manual. O bootstrap reúne os `AppProjects` e prepara os namespaces de Argo Workflows e Crossplane. Os arquivos em `addons/catalog/<componente>/` precisam ser registrados na API do Hub para aparecer no Argo CD. Ao mudar a definição de uma Application no Git, reaplicar o arquivo do catálogo atualiza o cadastro. O Argo CD acompanha a revisão da fonte declarada em cada Application já registrada.

Na raiz do monorepo, usar a função `hub` da Etapa 02 para revisar o bootstrap. Aplicar após conferir o diff.

```bash
render_hub_addon() {
  sed "s|HUB_EKS_ARN|${hub_arn:?Confirme o ARN do Hub}|g" "$1"
}

bootstrap=platform/hub/addons/bootstrap.yaml
render_hub_addon "$bootstrap" | hub diff -f -
# Após revisar o diff.
render_hub_addon "$bootstrap" | hub apply -f -
```

Revisar o [RBAC de leitura](addons/catalog-read.yaml) para o grupo `platform-hub-argocd` configurado na Etapa 02. A capability usa essas permissões para comparar os recursos declarados com o estado atual. Revisar também o cadastro da Application da etapa. Neste exemplo usamos `crossplane-demo`.

```bash
catalog_read=platform/hub/addons/catalog-read.yaml
application=platform/hub/addons/catalog/crossplane/crossplane-demo.yaml
hub diff -f "$catalog_read"
render_hub_addon "$application" | hub diff -f -

# Após revisar os diffs.
hub apply -f "$catalog_read"
render_hub_addon "$application" | hub apply -f -
hub -n argocd get applications -o 'custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision'
```

Para o controller e o WorkflowTemplate do TerraformStack, substituir também `HUB_CONTROLLER_IMAGE` ou `HUB_RUNNER_IMAGE` pela imagem do ECR privado por digest, antes do diff e do apply. Em um Hub em uso, usar as referências em execução no registro inicial. Antes do sync manual, conferir revisão, destino, diff, escopo do AppProject e permissões de escrita da capability. Para componentes já instalados, revisar a transição de ownership e os hooks do Helm. Aguardar o término dos Workflows ativos antes de alterar o runtime. O Simulator tem sync próprio, que pode disparar uma reconciliação. A distribuição por ApplicationSet nas spokes está prevista na Etapa 16. [Guia da Etapa 05](../../labs/05-terraformstack-runtime.md) · [Guia da Etapa 06](../../labs/06-terraformstack-simulator.md) · [ADR-0003](../../docs/adr/0003-reconciliation-and-gitops.md#applications-e-sincronização-no-hub)

---

[← Página inicial](../../README.md) · [Arquitetura](../../docs/architecture.md) · [Roteiro prático](../../docs/learning-roadmap.md)

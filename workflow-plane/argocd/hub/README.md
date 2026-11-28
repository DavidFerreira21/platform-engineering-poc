# Argo CD do Hub EKS

O Hub EKS hospeda o Control Plane e o Workflow Plane. Este diretório reúne os manifests de cadastro dos add-ons na **EKS Capability for Argo CD**. A Etapa 01 provisiona a capability e a Etapa 02 valida o registro do Hub por ARN e o primeiro sync. [Bootstrap do Hub](../../../labs/01-platform-management-cluster.md) · [Primeiro sync](../../../labs/02-argocd-central.md)

O catálogo organiza as Applications em `catalog/argo-workflows/`, `catalog/crossplane/` e `catalog/terraformstack/`. Os guias das Etapas 03–08 registram as evidências de cada componente no EKS. A instalação completa pelo catálogo segue com aceite próprio. [Guias das etapas](../../../labs/README.md)

## Ciclo das Applications

Cada componente com sincronização própria tem uma `Application` com sync manual. O [bootstrap](bootstrap.yaml) reúne os `AppProjects` e prepara os namespaces de Argo Workflows e Crossplane. Os arquivos em `catalog/<componente>/` precisam ser registrados na API do Hub para aparecer no Argo CD. Ao mudar a definição de uma Application no Git, reaplicar o arquivo do catálogo atualiza o cadastro. O Argo CD acompanha a revisão da fonte declarada em cada Application já registrada.

Na raiz do monorepo, usar a função `hub` da Etapa 02 para revisar o bootstrap. Aplicar após conferir o diff.

```bash
render_hub_addon() {
  sed "s|HUB_EKS_ARN|${hub_arn:?Confirme o ARN do Hub}|g" "$1"
}

bootstrap=workflow-plane/argocd/hub/bootstrap.yaml
render_hub_addon "$bootstrap" | hub diff -f -
# Após revisar o diff.
render_hub_addon "$bootstrap" | hub apply -f -
```

Revisar o [RBAC de leitura](catalog-read.yaml) para o grupo `platform-hub-argocd` configurado na Etapa 02. A capability usa essas permissões para comparar os recursos declarados com o estado atual. Revisar também o cadastro da Application da etapa. Neste exemplo usamos `crossplane-demo`.

```bash
catalog_read=workflow-plane/argocd/hub/catalog-read.yaml
application=workflow-plane/argocd/hub/catalog/crossplane/crossplane-demo.yaml
hub diff -f "$catalog_read"
render_hub_addon "$application" | hub diff -f -

# Após revisar os diffs.
hub apply -f "$catalog_read"
render_hub_addon "$application" | hub apply -f -
hub -n argocd get applications -o 'custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision'
```

Para o controller e o WorkflowTemplate do TerraformStack, substituir também `HUB_CONTROLLER_IMAGE` ou `HUB_RUNNER_IMAGE` pela imagem do ECR privado por digest, antes do diff e do apply. Em um Hub em uso, usar as referências em execução no registro inicial. Antes do sync manual, conferir revisão, destino, diff, escopo do AppProject e permissões de escrita da capability. Para componentes já instalados, revisar a transição de ownership e os hooks do Helm. Aguardar o término dos Workflows ativos antes de alterar o runtime. O Simulator tem sync próprio, que pode disparar uma reconciliação. A distribuição por ApplicationSet nas spokes está prevista na Etapa 16. [Guia da Etapa 05](../../../labs/05-terraformstack-runtime.md) · [Guia da Etapa 06](../../../labs/06-terraformstack-simulator.md) · [ADR-0003](../../../docs/adr/0003-reconciliation-and-gitops.md#applications-e-sincronização-no-hub)

## Adotar componentes já instalados

Em um Hub com os Labs 03–08 executados, carregar `source labs/hub.sh` e rodar `hub_connect`. O bloco resolve os digests, renderiza as oito Applications em um diretório temporário e mostra o diff dos cadastros.

```bash
tag="${HUB_IMAGE_TAG:-lab-7fc2e31cc920}"
catalog=workflow-plane/argocd/hub
controller_image="$(hub_image terraformstack-controller "$tag")" &&
runner_image="$(hub_image terraformstack-runner "$tag")" &&
rendered="$(mktemp -d)" &&
for file in "$catalog"/catalog/*/*.yaml; do
  hub_render "$file" |
    sed -e "s|HUB_CONTROLLER_IMAGE|$controller_image|g" -e "s|HUB_RUNNER_IMAGE|$runner_image|g" \
    > "$rendered/${file##*/}"
done
hub diff -f "$catalog/catalog-adoption.yaml" -f "$rendered"
```

Após revisar, executar `hub apply -f "$catalog/catalog-adoption.yaml" -f "$rendered"`. O RBAC de adoção restringe a atualização aos nomes da instalação existente. Revisar essa lista quando a revisão gerar novos nomes de ConfigMaps.

Na UI, revisar e sincronizar primeiro `argo-workflows` e `crossplane-core`, depois `crossplane-demo-api`, `crossplane-demo`, `terraformstack-crd`, `terraformstack-workflows`, `terraformstack-controller` e `terraformstack-simulator`. Para os charts já instalados e `terraformstack-workflows`, usar sync seletivo e desmarcar `Role`, `RoleBinding`, `ClusterRole` e `ClusterRoleBinding`. A primeira adoção preserva os CRDs do Argo Workflows e o conteúdo dos três Secrets TLS do Crossplane. A Application `terraformstack-controller` usa o overlay `eks-gitops` e pode receber sync integral depois que o operador aplicar o RBAC da Etapa 05. Conferir o diff e manter o prune desabilitado durante a transição. [Etapa 05](../../../labs/05-terraformstack-runtime.md#instalação-pela-application) · [Sync seletivo](https://argo-cd.readthedocs.io/en/stable/user-guide/selective_sync/)

---

[← Página inicial](../../../README.md) · [Arquitetura](../../../docs/architecture.md) · [Roteiro prático](../../../docs/learning-roadmap.md)

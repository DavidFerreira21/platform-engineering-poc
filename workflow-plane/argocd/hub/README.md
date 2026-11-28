# Argo CD do Hub EKS

O Hub EKS hospeda o Control Plane e o Workflow Plane. Este diretório reúne os manifests de cadastro dos add-ons na **EKS Capability for Argo CD**. A Etapa 01 provisiona a capability e a Etapa 02 valida o registro do Hub por ARN e o primeiro sync. [Bootstrap do Hub](../../../labs/01-platform-management-cluster.md) · [Primeiro sync](../../../labs/02-argocd-central.md)

O catálogo reúne Applications do Crossplane e das solicitações do TerraformStack Simulator. O Platform Team instala o Argo Workflows com Helm e o CRD e o runtime do TerraformStack com os manifests do Hub. [Etapa 03](../../../labs/03-argo-workflows.md) · [Etapa 04](../../../labs/04-terraformstack-crd.md) · [Etapa 05](../../../labs/05-terraformstack-runtime.md)

## Ciclo das Applications

Cada componente com sincronização própria tem uma `Application` com sync manual. O [bootstrap](bootstrap.yaml) reúne os `AppProjects` e prepara o namespace do Crossplane. Os arquivos em `catalog/<componente>/` precisam ser registrados na API do Hub para aparecer no Argo CD. Ao mudar a definição de uma Application no Git, reaplicar o arquivo do catálogo atualiza o cadastro. O Argo CD acompanha a revisão da fonte declarada em cada Application já registrada.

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

Para reutilizar o Crossplane já instalado, conferir o [RBAC de adoção](catalog-adoption.yaml) e aplicar após revisar o diff. Usar sync seletivo do `crossplane-core`, preservando o RBAC do bootstrap e o conteúdo dos três Secrets TLS. Sincronizar `crossplane-demo-api` antes de `crossplane-demo`. O sync de `terraformstack-simulator` ocorre depois da Etapa 05 e pode iniciar uma reconciliação. A distribuição por ApplicationSet nas spokes está prevista na Etapa 16. [Sync seletivo](https://argo-cd.readthedocs.io/en/stable/user-guide/selective_sync/) · [Etapa 06](../../../labs/06-terraformstack-simulator.md)

---

[← Página inicial](../../../README.md) · [Arquitetura](../../../docs/architecture.md) · [Roteiro prático](../../../docs/learning-roadmap.md)

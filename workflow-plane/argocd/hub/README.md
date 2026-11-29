# Argo CD do Hub EKS

O Hub EKS hospeda o Control Plane e o Workflow Plane. Este diretório reúne os manifests de cadastro dos add-ons na **EKS Capability for Argo CD**. A Etapa 01 provisiona a capability e a Etapa 02 valida o registro do Hub por ARN e o primeiro sync. [Bootstrap do Hub](../../../labs/01-platform-management-cluster.md) · [Primeiro sync](../../../labs/02-argocd-central.md)

O catálogo reúne Applications do Crossplane e das solicitações do TerraformStack Simulator. O Platform Team instala o Argo Workflows com Helm e o CRD e o runtime do TerraformStack com os manifests do Hub. [Etapa 03](../../../labs/03-argo-workflows.md) · [Etapa 04](../../../labs/04-terraformstack-crd.md) · [Etapa 05](../../../labs/05-terraformstack-runtime.md)

## Ciclo das Applications

Cada componente com sincronização própria tem uma `Application` com sync manual. O [bootstrap](bootstrap.yaml), aplicado na Etapa 02, reúne quatro `AppProjects` organizacionais (`control-plane`, `workflow-plane`, `data-plane` e `observability-plane`) e prepara o namespace do Crossplane. Todos permitem qualquer origem, destino e tipo de recurso. O acesso humano continua restrito aos grupos autorizados; as permissões efetivas nos clusters dependem das respectivas Access Entries. Antes de delegar acesso ou registrar spokes, revisar as restrições dos projetos. Os arquivos em `catalog/<componente>/` precisam ser registrados na API do Hub para aparecer no Argo CD. Ao mudar a definição de uma Application no Git, reaplicar o arquivo do catálogo atualiza o cadastro. O Argo CD acompanha a revisão da fonte declarada em cada Application já registrada.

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

A identidade da capability tem `AmazonEKSClusterAdminPolicy` no Hub, provisionada pelo Terraform. Não é necessário cadastrar RBAC adicional por recurso. Os AppProjects organizam as Applications por plano, sem restrições de origem, destino e tipo nesta etapa. Crossplane e TerraformStack Simulator pertencem ao `control-plane`; a demo GitOps pertence ao `workflow-plane`.

```bash
application=workflow-plane/argocd/hub/catalog/crossplane/crossplane-demo.yaml
render_hub_addon "$application" | hub diff -f -
# Após revisar o diff.
render_hub_addon "$application" | hub apply -f -
hub -n argocd get applications -o 'custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision'
```

Para reutilizar o Crossplane já instalado, revisar a diferença de ownership antes da adoção. Usar sync seletivo do `crossplane-core`, preservando o RBAC do bootstrap e o conteúdo dos três Secrets TLS. Sincronizar `crossplane-demo-api` antes de `crossplane-demo`. O sync de `terraformstack-simulator` ocorre depois da Etapa 05 e pode iniciar uma reconciliação. A distribuição por ApplicationSet nas spokes está prevista na Etapa 16. [Sync seletivo](https://argo-cd.readthedocs.io/en/stable/user-guide/selective_sync/) · [Etapa 06](../../../labs/06-terraformstack-simulator.md)

---

[← Página inicial](../../../README.md) · [Arquitetura](../../../docs/architecture.md) · [Roteiro prático](../../../docs/learning-roadmap.md)

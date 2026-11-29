# Teardown do TerraformStack

O lifecycle das solicitações é distinto do lifecycle do runtime e da API. Executar a desmontagem na ordem inversa das dependências: solicitações (Etapa 06), runtime (Etapa 05), API (Etapa 04), Argo Workflows (Etapa 03). A limpeza detalhada das Etapas 05–06 será consolidada nos respectivos guias; não avançar enquanto estiver incompleta.

## Etapa 04 — Remover a API

Aplicável diretamente a um Hub que chegou apenas à Etapa 04. Se o runtime ou o Simulator foram instalados, concluir sua limpeza primeiro. A exclusão do CRD não equivale a executar terraform destroy e pode apagar todas as instâncias de TerraformStack do cluster.

### 1. Conectar e verificar consumidores

Na raiz do monorepo, usar o profile e região do Hub.

```bash
source labs/hub.sh
hub_connect
hub -n argocd get applications
hub get terraformstacks -A
hub -n platform-system get deployment terraformstack-controller --ignore-not-found
hub -n argo-workflows get workflowtemplate terraformstack --ignore-not-found
hub -n argo-workflows get workflows
```

Interromper se houver solicitações, runtime, workflows ativos ou Applications que possam recriar TerraformStacks. Concluir destroy autorizado e verificado ou retenção explicitamente revisada enquanto o controller e o motor ainda estiverem ativos. Não remover finalizers à força e não apagar state para contornar bloqueios. A listagem das instâncias deve estar vazia em todos os namespaces antes de avançar.

### 2. Remover a Application e preservar o CRD

Confirmar que não existe sync ativo ou automação que recrie a Application. A Application não possui finalizer de cascata; o CRD possui Prune=false,Delete=false.

```bash
hub -n argocd delete application terraformstack-crd --ignore-not-found --wait=true --timeout=120s
hub get crd terraformstacks.platform.example.io
hub get terraformstacks -A
```

O CRD ainda deve existir e a listagem de instâncias deve continuar vazia. Se não for possível verificar a API, interromper e investigar antes de prosseguir.

### 3. Excluir explicitamente o CRD

Somente após aprovar a remoção da API e confirmar novamente a ausência de instâncias:

```bash
hub delete -f control-plane/terraformstack/crd/terraformstack.yaml --ignore-not-found --wait=true --timeout=180s
hub get crd terraformstacks.platform.example.io --ignore-not-found
hub api-resources --api-group=platform.example.io
```

Confirmar a ausência do CRD e do tipo TerraformStack. Preservar o namespace platform-system e os AppProjects compartilhados. Continuar com o [teardown do Argo Workflows](../../workflow-plane/argo-workflows/teardown.md) e depois o [teardown do Hub](../../workflow-plane/argocd/hub/teardown.md), conforme o escopo da desmontagem.

A execução e o aceite deste procedimento no EKS permanecem pendentes.

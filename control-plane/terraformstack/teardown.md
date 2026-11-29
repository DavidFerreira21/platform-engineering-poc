# Teardown do TerraformStack

O lifecycle das solicitações é distinto do lifecycle do runtime e da API. Executar a desmontagem na ordem inversa das dependências: solicitações (Etapa 06), runtime (Etapa 05), API (Etapa 04), Argo Workflows (Etapa 03). Não avançar enquanto a limpeza das dependências estiver incompleta.

## Etapa 06 — Remover o Simulator

Conectar ao Hub, confirmar as duas Applications e revisar as stacks, execuções e PVCs. Se houver outras stacks, não aplicar este procedimento a elas.

```bash
source labs/hub.sh
hub_connect
hub -n platform-system get terraformstacks
hub -n argo-workflows get workflows,pvc
hub -n argocd get applications terraformstack-simulator terraformstack-simulator-runtime
```

Na branch de ensaio da Etapa 06, manter o baseline aprovado e editar primeiro apenas simulator-dependent em control-plane/terraformstack/examples/simulator/stacks.yaml: definir suspend: false e lifecycle.destroy: true. Publicar a revisão, selecionar o SHA na Application terraformstack-simulator e executar Sync manual após revisar o diff. Se a dependente nunca foi executada, verificar a inexistência de recurso e state antes de decidir se é necessário exercitar seu destroy.

```bash
git add control-plane/terraformstack/examples/simulator/stacks.yaml
git commit -m 'Lab 06: solicita destroy da dependente'
git push
revision="$(git rev-parse HEAD)"
hub -n argocd patch application terraformstack-simulator --type merge -p "{\"spec\":{\"source\":{\"targetRevision\":\"$revision\"}}}"
```

Conferir o novo Workflow e aprovar o plano de destroy pelo gate e hash. Confirmar Destroyed/Verified e ausência do ConfigMap dependente. Repetir o procedimento para simulator-network, mantendo a dependente com destroy solicitado. Não excluir nenhum CR antes de concluir o destroy das duas stacks.

```bash
hub -n platform-system get terraformstack simulator-network simulator-dependent -o yaml
hub -n terraformstack-simulator get configmaps
hub -n argo-workflows get workflows
```

Confirmar que não há execução ativa e que os ConfigMaps de infraestrutura foram removidos. A exclusão da Application de solicitações é não-cascata; depois remover explicitamente os CRs já destruídos.

```bash
hub -n argocd delete application terraformstack-simulator --ignore-not-found --wait=true --timeout=120s
hub -n platform-system delete terraformstack simulator-dependent simulator-network --ignore-not-found --wait=true --timeout=180s
hub -n platform-system get terraformstacks
```

Revisar Workflows terminais pertencentes ao Simulator; preservar evidências necessárias e excluir somente os Workflows do exercício pelo nome, aguardando seus Pods terminarem. Registrar os PVs e volumeHandles associados aos dois PVCs:

```bash
hub -n argo-workflows get pvc simulator-network simulator-dependent -o wide
hub get pv -o custom-columns='NAME:.metadata.name,CLAIM:.spec.claimRef.name,NAMESPACE:.spec.claimRef.namespace,VOLUME:.spec.csi.volumeHandle'
```

Somente depois de verificar destroy, ausência de consumidores e autorizar a perda do state local, remover a Application auxiliar sem cascata e excluir os manifests na ordem de dependências:

```bash
hub -n argocd delete application terraformstack-simulator-runtime --ignore-not-found --wait=true --timeout=120s
hub -n argo-workflows delete pvc simulator-dependent simulator-network --ignore-not-found --wait=true --timeout=300s
hub delete -k control-plane/terraformstack/examples/simulator/runtime --ignore-not-found --wait=true --timeout=300s
hub get pv
```

Conferir na AWS os IDs de volume registrados, aguardando a exclusão pelo reclaimPolicy Delete. Não excluir volumes desconhecidos. Preservar o runtime, API e ECR. Retornar ao checkout main quando terminar o ensaio. A exclusão definitiva das branches de teste é opcional.

## Etapa 05 — Remover o runtime

Antes de remover o runtime, concluir o destroy autorizado ou a retenção explicitamente revisada de todas as solicitações do Lab 06, remover as Applications que recriam solicitações e confirmar que não existem TerraformStacks ou Workflows ativos. Preservar state até concluir a verificação. Não excluir PVCs para contornar falhas.

```bash
source labs/hub.sh
hub_connect
hub get terraformstacks -A
hub -n argo-workflows get workflows,pvc
hub -n argocd get applications
```

A infraestrutura do Simulator deve ter sido removida conforme a Etapa 06 abaixo, ou nunca instalada. Na UI, conferir que as Applications do runtime não têm sync ativo e que não serão recriadas automaticamente. Excluir primeiro o controller, com cascata explicitamente autorizada na UI do Argo CD; aguardar a remoção dos recursos gerenciados. Depois excluir a pipeline da mesma forma. Não usar exclusão não-cascata como substituto para remover os recursos. Conferir:

```bash
hub -n argocd get applications
hub -n platform-system get deployment terraformstack-controller --ignore-not-found
hub -n argo-workflows get workflowtemplate terraformstack --ignore-not-found
hub get validatingadmissionpolicies
hub -n platform-system get configmaps,serviceaccounts,roles,rolebindings,leases
hub -n argo-workflows get configmaps,serviceaccounts,roles,rolebindings
```

Revisar resíduos do runtime, incluindo ConfigMaps imutáveis antigos e a Lease gerada pelo controller. Excluir apenas objetos comprovadamente pertencentes ao runtime e sem consumidores. Preservar Argo Workflows, os AppProjects, a API TerraformStack, ECR e backend. Prosseguir para a Etapa 04.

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

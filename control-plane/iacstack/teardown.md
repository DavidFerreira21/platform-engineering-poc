# Teardown do IaCStack

O lifecycle das solicitações é distinto do lifecycle do runtime e da API. Executar a desmontagem na ordem inversa das dependências: solicitações da UAT e do Simulator opcional, runtime (Etapa 04), API (Etapa 03), Argo Workflows (Etapa 02). Não avançar enquanto a limpeza das dependências estiver incompleta.

## Exercício opcional — Remover o Simulator

Conectar ao Hub, confirmar as duas Applications e revisar as stacks, execuções e PVCs. Se houver outras stacks, não aplicar este procedimento a elas.

```bash
source labs/hub.sh
hub_connect
hub -n platform-system get iacstacks
hub -n argo-workflows get workflows
hub -n argocd get applications iacstack-simulator iacstack-simulator-runtime
```

Na branch de ensaio do Simulator, manter o baseline aprovado e editar primeiro apenas simulator-dependent em control-plane/iacstack/examples/simulator/stacks.yaml: definir suspend: false e lifecycle.destroy: true. Publicar a revisão, revisar a intenção de destroy e selecionar o SHA na Application iacstack-simulator; o auto-sync entrega a intenção. A aprovação do plano de destroy continua explícita no Workflow. Se a dependente nunca foi executada, verificar a inexistência de recurso e state antes de decidir se é necessário exercitar seu destroy.

```bash
git add control-plane/iacstack/examples/simulator/stacks.yaml
git commit -m 'Simulator: solicita destroy da dependente'
git push
revision="$(git rev-parse HEAD)"
hub -n argocd patch application iacstack-simulator --type merge -p "{\"spec\":{\"source\":{\"targetRevision\":\"$revision\"}}}"
```

Conferir o novo Workflow e aprovar o plano de destroy pelo gate e hash. Confirmar Destroyed/Verified e ausência do ConfigMap dependente. Repetir o procedimento para simulator-network, mantendo a dependente com destroy solicitado. Não excluir nenhum CR antes de concluir o destroy das duas stacks.

```bash
hub -n platform-system get iacstack simulator-network simulator-dependent -o yaml
hub -n terraformstack-simulator get configmaps
hub -n argo-workflows get workflows
```

Confirmar que não há execução ativa e que os ConfigMaps de infraestrutura foram removidos. A exclusão da Application de solicitações é não-cascata; depois remover explicitamente os CRs já destruídos.

```bash
hub -n argocd delete application iacstack-simulator --ignore-not-found --wait=true --timeout=120s
hub -n platform-system delete iacstack simulator-dependent simulator-network --ignore-not-found --wait=true --timeout=180s
hub -n platform-system get iacstacks
```

Revisar Workflows terminais do Simulator e preservar evidências necessárias. Excluir somente os Workflows do exercício pelo nome. Remover a Application auxiliar sem cascata e seus manifests após confirmar ausência de consumidores:

```bash
hub -n argocd delete application iacstack-simulator-runtime --ignore-not-found --wait=true --timeout=120s
hub delete -k control-plane/iacstack/examples/simulator/runtime --ignore-not-found --wait=true --timeout=300s
```

Preservar bucket, state versionado e marcador de binding. Artifacts expiram conforme lifecycle. Se existirem PVCs de instalação antiga, interromper e concluir destroy com o runtime antigo ou migração explícita do state antes de removê-los. Não excluir state para contornar BindingChanged. Retornar ao checkout main.

## Etapa 04 — Remover o runtime

Antes de remover o runtime, concluir o destroy autorizado ou a retenção explicitamente revisada de todas as solicitações do Simulator, remover as Applications que recriam solicitações e confirmar que não existem IaCStacks ou Workflows ativos. Preservar state até concluir a verificação. Não excluir PVCs para contornar falhas.

```bash
source labs/hub.sh
hub_connect
hub get iacstacks -A
hub -n argo-workflows get workflows,pvc
hub -n argocd get applications
```

**Instalação legada via Helm.** se existir `configmap/iacstack-candidate` em `platform-system`, o
controller foi instalado pelo Helm, não pela Application do Argo CD. Depois de
confirmar que não há consumidores ou execuções ativas, desinstale só a release
candidata e remova o overlay local:

```bash
helm --kube-context "${hub_arn:?}" uninstall iacstack-controller -n platform-system --wait
hub delete -k control-plane/iacstack/overlays/eks --ignore-not-found --wait=true
```

Depois remova a Application da pipeline pelo procedimento abaixo. Preserve o
ConfigMap marcador até limpar as CRDs na Etapa 03.

A infraestrutura Kubernetes do Simulator deve ter sido removida conforme a seção do Simulator acima, ou nunca instalada. Na UI, conferir que as Applications do runtime não têm sync ativo e que não serão recriadas automaticamente. No modo oficial, depois do [teardown da UAT](../../labs/apoio/teardown-uat.md), excluir a Application `iacstack-controller-contoso-uat` e depois `iacstack-controller`, com cascata explicitamente autorizada na UI do Argo CD. Aguardar a remoção dos recursos gerenciados de ambas. Depois excluir a pipeline da mesma forma. Não usar exclusão não-cascata como substituto para remover os recursos. Conferir:

```bash
hub -n argocd get applications
hub -n platform-system get deployment iacstack-controller --ignore-not-found
hub -n contoso-bank-uat get deployment iacstack-controller-contoso-uat --ignore-not-found
hub -n argo-workflows get workflowtemplate iacstack --ignore-not-found
hub get validatingadmissionpolicies
hub -n platform-system get configmaps,serviceaccounts,roles,rolebindings,leases
hub -n contoso-bank-uat get iacstacks,iacstackapprovals,configmaps,serviceaccounts,roles,rolebindings,leases
hub -n argo-workflows get configmaps,serviceaccounts,roles,rolebindings
```

Revisar resíduos do runtime, incluindo ConfigMaps imutáveis antigos e as Leases nos dois namespaces. Remover o AppProject `contoso-bank-uat-stacks` e o namespace `contoso-bank-uat` somente após confirmar que não há Applications, CRs, aprovações nem outros consumidores. Excluir apenas objetos comprovadamente pertencentes ao runtime e sem consumidores. Após remover a pipeline, excluir os ConfigMaps de bootstrap iacstack-artifact-repository e iacstack-platform se não houver outros consumidores. Preservar Argo Workflows, os AppProjects, a API IaCStack e ambos os buckets. Prosseguir para a Etapa 03.

## Etapa 03 — Remover a API

Aplicável diretamente a um Hub que chegou apenas à Etapa 03. Se o runtime ou o Simulator foram instalados, concluir sua limpeza primeiro. A exclusão do CRD não equivale a executar terraform destroy e pode apagar todas as instâncias de IaCStack do cluster.

### 1. Conectar e verificar consumidores

Na raiz do monorepo, usar o profile e região do Hub.

```bash
source labs/hub.sh
hub_connect
hub -n argocd get applications
hub get iacstacks -A
hub -n platform-system get deployment iacstack-controller --ignore-not-found
hub -n contoso-bank-uat get deployment iacstack-controller-contoso-uat --ignore-not-found
hub -n argo-workflows get workflowtemplate iacstack --ignore-not-found
hub -n argo-workflows get workflows
```

Interromper se houver solicitações, runtime, workflows ativos ou Applications que possam recriar IaCStacks. Concluir destroy autorizado e verificado ou retenção explicitamente revisada enquanto o controller e o motor ainda estiverem ativos. Não remover finalizers à força e não apagar state para contornar bloqueios. A listagem das instâncias deve estar vazia em todos os namespaces antes de avançar.

### 2. Remover a Application e preservar o CRD

Confirmar que não existe sync ativo ou automação que recrie a Application. A Application não possui finalizer de cascata; o CRD possui Prune=false,Delete=false.

```bash
hub -n argocd delete application iacstack-crd --ignore-not-found --wait=true --timeout=120s
hub get crd iacstacks.iacstack.io
hub get iacstacks -A
```

O CRD ainda deve existir e a listagem de instâncias deve continuar vazia. Se não for possível verificar a API, interromper e investigar antes de prosseguir.

### 3. Excluir explicitamente o CRD

Somente após aprovar a remoção da API e confirmar novamente a ausência de instâncias.
Se o Hub usa a instalação legada via Helm, confirme também que não existem instâncias de aprovação
e remova a API de aprovação da candidata:

```bash
if [[ -n "$(hub -n platform-system get configmap iacstack-candidate --ignore-not-found -o name)" ]]; then
  test "$(hub get iacstackapprovals -A -o json | jq '.items | length')" = 0 || exit 1
  hub delete crd iacstackapprovals.iacstack.io --ignore-not-found --wait=true --timeout=180s
fi
```

Em seguida, remova a API principal:

```bash
hub delete crd iacstacks.iacstack.io --ignore-not-found --wait=true --timeout=180s
hub get crd iacstacks.iacstack.io --ignore-not-found
hub api-resources --api-group=iacstack.io
hub -n platform-system delete configmap iacstack-candidate --ignore-not-found --wait=true
```

Confirmar a ausência do CRD e do tipo IaCStack. Preservar o namespace platform-system e os AppProjects compartilhados. Continuar com o [teardown do Argo Workflows](../../workflow-plane/argo-workflows/teardown.md) e depois o [teardown do Hub](../../workflow-plane/argocd/hub/teardown.md), conforme o escopo da desmontagem.

A execução e o aceite deste procedimento no EKS permanecem pendentes.

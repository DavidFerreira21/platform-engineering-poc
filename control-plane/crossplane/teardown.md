# Teardown histórico — Crossplane (Etapas 07–08)

> Somente para ambientes que executaram os ensaios históricos no Hub. O Lab 22 ativo usa Helm e Argo CD e não requer este procedimento. Para o antigo protótipo de apps com Crossplane, use o procedimento da revisão que o instalou.

Executar com o Hub, o Argo CD e o Crossplane ainda disponíveis. Não remover o Core enquanto houver XRs, Providers ou recursos externos de outras etapas.

## 1. Remover as instâncias

Na raiz do monorepo, conectar ao Hub:

```bash
source labs/hub.sh
hub_connect
hub -n argocd get applications
hub get labmessages -A
```

Se o exercício de prune da Etapa 08 não foi concluído, desabilitar qualquer sync automático, conferir que não há sync ativo e excluir a Application sem cascata; depois excluir somente o XR do exercício e aguardar a remoção do ConfigMap composto. Se o XR ainda existir, registrar seu resourceRef antes de excluir.

```bash
hub -n argocd delete application crossplane-demo --ignore-not-found --wait=true --timeout=120s
hub -n platform-system delete labmessage lab03-demo --ignore-not-found --wait=true --timeout=180s
hub -n platform-system delete configmap crossplane-demo-prune-marker --ignore-not-found
hub get labmessages -A
hub -n platform-system get configmaps -l lab.platform.example/exercise=lab03
```

Confirmar ausência das instâncias e dos compostos; não remover finalizers à força.

## 2. Remover a API de demonstração

Somente quando não houver consumidores, remover a Application sem cascata (os manifests têm Prune=false,Delete=false) e excluir explicitamente Composition, XRD e Function. Conferir que nenhuma outra Composition usa a Function.

```bash
hub -n argocd delete application crossplane-demo-api --ignore-not-found --wait=true --timeout=120s
hub get compositions
hub delete -f control-plane/crossplane/demo/api/composition.yaml --ignore-not-found --wait=true --timeout=180s
hub delete -f control-plane/crossplane/demo/api/xrd.yaml --ignore-not-found --wait=true --timeout=180s
hub delete -f control-plane/crossplane/demo/api/function.yaml --ignore-not-found --wait=true --timeout=180s
hub get crd labmessages.lab.platform.example --ignore-not-found
hub get functions,compositions,compositeresourcedefinitions
```

Confirmar a remoção da API gerada, Function e revisões/pods correspondentes. Se existirem outras APIs, Providers, XRs ou recursos gerenciados, interromper e concluir seu lifecycle.

## 3. Remover o Core

Na UI do Argo CD, conferir recursos gerenciados e ausência de sync ativo. Excluir crossplane-core com cascata explicitamente autorizada. Aguardar a exclusão e conferir os recursos do chart, incluindo CRDs, Deployments, RBAC e Secrets TLS. Não executar Helm uninstall nem apagar CRDs com consumidores.

```bash
hub -n argocd get applications
hub -n crossplane-system get deployments,pods,services
hub get crds | grep crossplane || true
```

Investigar resíduos antes de continuar. Preservar o namespace crossplane-system, criado na Etapa 01, até o teardown do Hub. Continuar pelo [teardown IaCStack](../iacstack/teardown.md) se instalado.

O aceite do procedimento completo no EKS permanece pendente.

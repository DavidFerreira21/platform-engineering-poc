# Etapa 07 — Crossplane Core

[← Etapa 05](05-iacstack-runtime.md) · [Spoke Foundation →](09-14-uat-spoke-foundation.md)

## Objetivo

Instalar o Crossplane Core no Hub pelo Argo CD.

## O que será feito

Sincronizar o chart Helm 2.4.3 e conferir a prontidão do Core durante a própria instalação.

## Por que fizemos assim

O Core tem lifecycle independente das APIs e das solicitações. O chart oficial usa [values versionados](../control-plane/crossplane/helm/values.yaml), preservando os defaults já utilizados. As Capabilities e seus Providers têm lifecycle próprio. Os recursos de demonstração ficam no exercício opcional.

## 1. Conectar e sincronizar o Core

Na raiz do monorepo, em um Hub limpo para esta etapa:

<!-- make:up -->
```bash
bash labs/preflight.sh --before 07
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
revision="$(git rev-parse HEAD)"
kubectl --context "${hub_arn:?}" get namespace crossplane-system
kubectl --context "${hub_arn:?}" -n argocd get appproject control-plane
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/crossplane/crossplane-core.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revisions[1]}=$revision" \
  application/crossplane-core --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/crossplane-core --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/crossplane-core --timeout=10m
```

O cadastro dispara auto-sync do Core. Aguardar Synced/Healthy e conferir a versão 2.4.3.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n crossplane-system get deployments,pods
kubectl --context "${hub_arn:?}" -n crossplane-system wait --for=condition=Available deployment --all --timeout=300s
kubectl --context "${hub_arn:?}" wait crd/functions.pkg.crossplane.io crd/compositeresourcedefinitions.apiextensions.crossplane.io --for=condition=Established --timeout=120s
kubectl --context "${hub_arn:?}" -n argocd get application crossplane-core
```

O manifest mantém ignoreDifferences limitado ao campo data dos três Secrets TLS do chart, com RespectIgnoreDifferences=true. O objetivo é preservar certificados gerados e mantidos pelo componente em novos syncs. Não ignorar outros campos ou recursos; conferir os Secrets e a saúde dos webhooks sem imprimir seu conteúdo. Não instalar Helm CLI em paralelo nem adotar automaticamente uma instalação anterior. Se o diff ou sync falhar, consultar a Application e os eventos do namespace.

## O que observar

A Application do Core está Synced e Healthy, os Deployments estão disponíveis e as APIs do Crossplane estabelecidas. O LabMessage e seus recursos de demonstração não entram na montagem padrão.

## Exercício opcional

O [exercício 08](08-crossplane-gitops.md) contém a demonstração da API e da reconciliação, com evidências anteriores. Para remover o Core ou a demonstração, seguir o [teardown Crossplane](../control-plane/crossplane/teardown.md) de acordo com o que foi instalado.

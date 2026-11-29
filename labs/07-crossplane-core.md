# Etapa 07 — Crossplane Core

[← Etapa 06](06-terraformstack-simulator.md) · [Etapa 08 →](08-crossplane-gitops.md)

## Objetivo

Instalar o Crossplane pelo Argo CD e publicar a API LabMessage no Hub.

## O que será feito

Sincronizar o chart Helm 2.4.3, validar o Core e instalar Function, XRD e Composition de demonstração por uma Application separada.

## Por que fizemos assim

O Core tem lifecycle independente das APIs e das solicitações. O chart oficial usa [values versionados](../control-plane/crossplane/helm/values.yaml), preservando os defaults já utilizados. A Function permanece na versão v0.8.2. O exercício compõe um ConfigMap Kubernetes; não instala Provider AWS.

## 1. Conectar e sincronizar o Core

Na raiz do monorepo, em um Hub limpo para esta etapa:

<!-- make:up -->
```bash
bash labs/preflight.sh --before 07
source labs/hub.sh
hub_connect
hub get namespace crossplane-system
hub -n argocd get appproject control-plane
hub_render_app workflow-plane/argocd/hub/catalog/crossplane/crossplane-core.yaml | hub apply -f -
hub_wait_app crossplane-core
```

O cadastro dispara auto-sync do Core. Aguardar Synced/Healthy e conferir a versão 2.4.3.

<!-- make:up -->
```bash
hub -n crossplane-system get deployments,pods
hub -n crossplane-system wait --for=condition=Available deployment --all --timeout=300s
hub wait crd/functions.pkg.crossplane.io crd/compositeresourcedefinitions.apiextensions.crossplane.io --for=condition=Established --timeout=120s
hub -n argocd get application crossplane-core
```

O manifest mantém ignoreDifferences limitado ao campo data dos três Secrets TLS do chart, com RespectIgnoreDifferences=true. O objetivo é preservar certificados gerados e mantidos pelo componente em novos syncs. Não ignorar outros campos ou recursos; conferir os Secrets e a saúde dos webhooks sem imprimir seu conteúdo. Não instalar Helm CLI em paralelo nem adotar automaticamente uma instalação anterior. Se o diff ou sync falhar, consultar a Application e os eventos do namespace.

## 2. Publicar a API de demonstração

<!-- make:up -->
```bash
hub_render_app workflow-plane/argocd/hub/catalog/crossplane/crossplane-demo-api.yaml | hub apply -f -
hub_wait_app crossplane-demo-api
```

Após o Core pronto, o cadastro dispara auto-sync da API de demonstração. Conferir Function, XRD e Composition. Os manifests ficam em [demo/api](../control-plane/crossplane/demo/api/xrd.yaml). As anotações Prune=false,Delete=false protegem esses recursos de exclusão automática pelo Argo CD.

<!-- make:up -->
```bash
hub wait function.pkg.crossplane.io/lab03-patch-and-transform --for=condition=Healthy --timeout=300s
hub wait crd/labmessages.lab.platform.example --for=condition=Established --timeout=180s
hub get composition lab03-message
hub get xrd labmessages.lab.platform.example
hub api-resources --api-group=lab.platform.example
hub -n argocd get application crossplane-demo-api
```

## O que observar

Core disponível, Function Healthy, XRD e API namespaced estabelecidos, Composition presente e duas Applications sincronizadas. Ainda não há XR do exercício. Repetir a comparação do Core e conferir que os Secrets TLS não são substituídos indevidamente.

## Limpar o exercício

Preservar Core e API para a Etapa 08. Para desmontar, seguir o [teardown Crossplane](../control-plane/crossplane/teardown.md), removendo primeiro as instâncias.

## Evidências

O Core e a API foram validados anteriormente no EKS com instalação direta e na revisão inicial com GitOps. O sync completo pelo catálogo com as permissões atuais e o teardown precisam de novo aceite.

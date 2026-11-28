# Etapa 07 — Crossplane Core

[← Etapa 06](06-terraformstack-simulator.md) · [Etapa 08 →](08-crossplane-gitops.md)

## Objetivo

Instalar o Crossplane e publicar a API `LabMessage` no Hub.

## O que será feito

Instalar o Core com Helm e aplicar a Function, o XRD e a Composition de demonstração.

## Por que fizemos assim

A API precisa estar disponível antes que o Argo CD entregue a primeira solicitação. A Composition do exercício gera um ConfigMap no Hub.

## 1. Instalar o Core e a API

```bash
helm upgrade --install crossplane crossplane --repo https://charts.crossplane.io/stable \
  --version 2.4.3 --kube-context "$hub_arn" --namespace crossplane-system --create-namespace \
  --wait --timeout 5m

demo=control-plane/crossplane/demo
hub wait crd/functions.pkg.crossplane.io crd/compositeresourcedefinitions.apiextensions.crossplane.io \
  --for=create --timeout=120s
hub wait crd/functions.pkg.crossplane.io crd/compositeresourcedefinitions.apiextensions.crossplane.io \
  --for=condition=Established --timeout=120s
hub apply -f "$demo/function.yaml" -f "$demo/xrd.yaml" -f "$demo/composition.yaml"
hub wait function.pkg.crossplane.io/lab03-patch-and-transform --for=condition=Healthy --timeout=180s
hub wait crd/labmessages.lab.platform.example --for=condition=Established --timeout=120s
```

## O que observar

A Function fica `Healthy` e o CRD de `LabMessage` fica `Established`. A Etapa 08 entrega a primeira solicitação.

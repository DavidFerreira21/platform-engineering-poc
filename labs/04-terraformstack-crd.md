# Etapa 04 — API do TerraformStack

[← Etapa 03](03-argo-workflows.md) · [Etapa 05 →](05-terraformstack-runtime.md)

## Objetivo

Publicar o tipo `TerraformStack` e validar o schema na API do Hub.

## O que será feito

Aplicar o CRD, validar os exemplos e registrar a Application que acompanha esse manifesto na `main`.

## Por que fizemos assim

O bootstrap aplica o CRD com a identidade do operador. O Argo CD ganha acesso de atualização somente a esse CRD. A Application declara `spec.source.path: control-plane/terraformstack/crd`. Cada Application define sua fonte e precisa ser cadastrada na API.

## 1. Aplicar e validar o CRD

```bash
hub apply -f control-plane/terraformstack/crd
hub wait --for=condition=Established crd/terraformstacks.platform.example.io --timeout=120s
hub apply --dry-run=server -k control-plane/terraformstack/examples/simulator
```

## 2. Registrar a Application

Preparar os AppProjects e o RBAC de leitura do catálogo uma vez por Hub. Revisar o diff do bootstrap antes de aplicar.

```bash
catalog=workflow-plane/argocd/hub
hub_render "$catalog/bootstrap.yaml" | hub diff -f -
```

```bash
hub_render "$catalog/bootstrap.yaml" | hub apply -f -
hub apply -f "$catalog/catalog-read.yaml"
hub create clusterrole terraformstack-crd-argocd --verb=get,patch,update \
  --resource=customresourcedefinitions.apiextensions.k8s.io \
  --resource-name=terraformstacks.platform.example.io --dry-run=client -o yaml | hub apply -f -
hub create clusterrolebinding terraformstack-crd-argocd --clusterrole=terraformstack-crd-argocd \
  --group=platform-hub-argocd --dry-run=client -o yaml | hub apply -f -
app="$catalog/catalog/terraformstack/terraformstack-crd.yaml"
hub_render "$app" | hub apply -f -
```

No Argo CD, abrir `terraformstack-crd`, conferir revisão, ARN e diff, e executar **Sync**.

## O que observar

O CRD fica `Established`, os dois exemplos passam no dry-run e a operação da Application termina em `Succeeded`.

```bash
hub -n argocd get application terraformstack-crd
```

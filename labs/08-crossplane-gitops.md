# Etapa 08 — Crossplane ponta a ponta

[← Etapa 07](07-crossplane-core.md) · [Guias das etapas](README.md)

## Objetivo

Entregar um `LabMessage` via Argo CD e conferir a reconciliação do ConfigMap pelo Crossplane.

## O que será feito

Registrar a Application da demo, sincronizar o XR e provocar um desvio no ConfigMap de teste.

## Por que fizemos assim

A Application acompanha `control-plane/crossplane/demo` na `main` e seleciona `xr.yaml`. O Crossplane reconcilia o ConfigMap a partir da intenção do XR.

## 1. Registrar e sincronizar

```bash
hub -n platform-system create role crossplane-demo-argocd --resource=labmessages.lab.platform.example \
  --verb=get,list,watch,create,patch,update,delete --dry-run=client -o yaml | hub apply -f -
hub -n platform-system create rolebinding crossplane-demo-argocd --role=crossplane-demo-argocd \
  --group=platform-hub-argocd --dry-run=client -o yaml | hub apply -f -
app=workflow-plane/argocd/hub/catalog/crossplane/crossplane-demo.yaml
hub_render "$app" | hub apply -f -
```

No Argo CD, abrir `crossplane-demo`, conferir a revisão, o ARN e o diff do `LabMessage` e executar **Sync**.

## 2. Conferir o XR e testar drift

```bash
hub -n platform-system wait labmessage/lab03-demo --for=condition=Ready --timeout=150s
cm="$(hub -n platform-system get labmessage lab03-demo -o jsonpath='{.spec.crossplane.resourceRefs[0].name}')"
hub -n platform-system get configmap "$cm" -o 'jsonpath={.data.mensagem}{"\n"}'
hub -n platform-system patch configmap "$cm" --type merge -p '{"data":{"mensagem":"drift-do-lab"}}'
hub -n platform-system wait --for=jsonpath='{.data.mensagem}'=reconciliado-pelo-crossplane "configmap/$cm" --timeout=150s
```

## O que observar

O XR fica `Ready`. O ConfigMap volta para `reconciliado-pelo-crossplane` após o desvio.

## Evidências de aceite

### Aceite do XR no Hub EKS

Em 28/11/2026, o Argo CD gerenciado sincronizou a Application `crossplane-demo` a partir de `main`, com operação `Succeeded`. O `LabMessage` ficou `Ready`, e o Crossplane criou o ConfigMap e restaurou seu conteúdo após uma alteração externa. O dry-run rejeitou mensagem vazia. A exclusão do XR pela API removeu o ConfigMap composto, e um novo sync recriou o XR em `Ready`. A remoção por prune no Argo CD segue pendente.

### Ensaio inicial

Em 27/11/2026, sincronizamos o Core 2.4.3 no cluster do ensaio inicial. A Function `v0.8.2` ficou saudável e o CRD foi estabelecido. Com os AppProjects da etapa e manifests locais fornecidos ao Argo CD, a criação e a atualização do XR passaram. O ConfigMap manteve o UID no re-sync e o Crossplane corrigiu o desvio sem outro sync. O dry-run recusou a mensagem vazia e o AppProject recusou o ConfigMap proposto como recurso da Application.

O Argo CD também sincronizou o XR a partir do commit `1b48874` de `main`. Para exercitar o prune com essa mesma revisão, excluímos temporariamente `xr.yaml` pelo filtro da Application. O XR e o ConfigMap desapareceram e o Core permaneceu `Synced` e `Healthy`. O roteiro usa commits publicados para a atualização e a remoção. A instalação da API pelo catálogo e a sequência completa de commits ainda precisam de aceite no EKS.

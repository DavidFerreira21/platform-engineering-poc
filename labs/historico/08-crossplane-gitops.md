# Exercício 08 — Crossplane ponta a ponta

> **Ensaio histórico, fora da trilha atual.** Não execute este guia na montagem atual. Para reproduzir os comandos originais, consulte a [revisão histórica](https://github.com/DavidFerreira21/platform-engineering-poc/blob/27377a0/labs/08-crossplane-gitops.md).

[← Etapa 07](07-crossplane-core.md) · [Guias das etapas](../README.md)

Este exercício é opcional. A montagem padrão não depende do LabMessage.

## Objetivo

Entregar um LabMessage via Argo CD e conferir criação, atualização, drift e remoção do ConfigMap pelo Crossplane.

## O que será feito

Sincronizar o XR, validar seu schema, atualizar a intenção via Git, provocar drift e exercitar prune manual.

## Por que fizemos assim

A Application acompanha exclusivamente [demo/instances](../../control-plane/crossplane/demo/instances/xr.yaml). A API e a Composition têm lifecycle separado. O ConfigMap composto pertence ao Crossplane, não à Application do XR.

## 1. Registrar e sincronizar

```bash
bash labs/preflight.sh --before 08
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
revision="$(git rev-parse HEAD)"
# Instalar os objetos da demo; a Etapa 07 instala apenas o Core.
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/crossplane/crossplane-demo-api.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/crossplane-demo-api --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/crossplane-demo-api --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/crossplane-demo-api --timeout=10m
kubectl --context "${hub_arn:?}" wait function.pkg.crossplane.io/lab03-patch-and-transform --for=condition=Healthy --timeout=300s
kubectl --context "${hub_arn:?}" wait crd/labmessages.lab.platform.example --for=condition=Established --timeout=180s
kubectl --context "${hub_arn:?}" get composition lab03-message
kubectl --context "${hub_arn:?}" get xrd labmessages.lab.platform.example
kubectl --context "${hub_arn:?}" api-resources --api-group=lab.platform.example
kubectl --context "${hub_arn:?}" -n argocd get application crossplane-demo-api
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/crossplane/crossplane-demo.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/crossplane-demo --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/crossplane-demo --timeout=10m
```

O registro dispara auto-sync do XR; conferir revisão e destino.

```bash
kubectl --context "${hub_arn:?}" -n platform-system wait labmessage/lab03-demo --for=condition=Ready --timeout=150s
cm="$(kubectl --context "${hub_arn:?}" -n platform-system get labmessage lab03-demo -o jsonpath='{.spec.crossplane.resourceRefs[0].name}')"
kubectl --context "${hub_arn:?}" -n platform-system get configmap "$cm" -o 'jsonpath={.data.mensagem}{"\n"}'
uid="$(kubectl --context "${hub_arn:?}" -n platform-system get configmap "$cm" -o jsonpath='{.metadata.uid}')"
```

## 2. Validar o contrato

```bash
kubectl --context "${hub_arn:?}" create --dry-run=server -f control-plane/crossplane/demo/validation/invalid-message.yaml
```

Esperado: rejeição de spec.message vazio; não aceitar erro de autenticação como evidência de validação. O XR válido foi aceito no início desta etapa.

## 3. Atualizar a intenção via Git

Criar uma branch de ensaio sem alterações em main. Editar somente a mensagem do XR, publicar o commit e selecionar seu SHA na Application descartável.

```bash
git switch -c lab08/update-message
sed -i 's/reconciliado-pelo-crossplane/mensagem-atualizada-pelo-git/' control-plane/crossplane/demo/instances/xr.yaml
git add control-plane/crossplane/demo/instances/xr.yaml
git commit -m 'Lab 08: atualiza intenção do XR'
git push -u origin lab08/update-message
revision="$(git rev-parse HEAD)"
kubectl --context "${hub_arn:?}" -n argocd patch application crossplane-demo --type merge -p "{\"spec\":{\"source\":{\"targetRevision\":\"$revision\"}}}"
```

A alteração de targetRevision dispara auto-sync. Conferir o conteúdo e a preservação do UID:

```bash
kubectl --context "${hub_arn:?}" -n platform-system wait --for=jsonpath='{.data.mensagem}'=mensagem-atualizada-pelo-git "configmap/$cm" --timeout=150s
test "$(kubectl --context "${hub_arn:?}" -n platform-system get configmap "$cm" -o jsonpath='{.metadata.uid}')" = "$uid"
```

## 4. Testar drift

```bash
kubectl --context "${hub_arn:?}" -n platform-system patch configmap "$cm" --type merge -p '{"data":{"mensagem":"drift-do-lab"}}'
kubectl --context "${hub_arn:?}" -n platform-system wait --for=jsonpath='{.data.mensagem}'=mensagem-atualizada-pelo-git "configmap/$cm" --timeout=150s
```

O Crossplane deve restaurar o valor desejado sem novo sync do Argo CD.

## 5. Validar prune do XR

Selecionar a origem alternativa, versionada na mesma revisão, que não contém o XR. Ela contém apenas um ConfigMap marcador para garantir um diretório Git válido. Não alterar a API.

```bash
kubectl --context "${hub_arn:?}" -n argocd patch application crossplane-demo --type merge -p '{"spec":{"source":{"path":"control-plane/crossplane/demo/empty"}}}'
```

Na UI, confirmar que somente o XR será podado (o marcador pode já ter sido criado pelo auto-sync). Executar Sync manual com Prune habilitado explicitamente. Aguardar:

```bash
kubectl --context "${hub_arn:?}" -n platform-system wait --for=delete labmessage/lab03-demo --timeout=180s
kubectl --context "${hub_arn:?}" -n platform-system wait --for=delete "configmap/$cm" --timeout=180s
kubectl --context "${hub_arn:?}" -n argocd get applications crossplane-core crossplane-demo-api
```

O Core e a API permanecem disponíveis. O exercício não exige excluir a Composition nem o XRD.

## Limpar o exercício

```bash
kubectl --context "${hub_arn:?}" -n argocd delete application crossplane-demo --ignore-not-found --wait=true --timeout=120s
kubectl --context "${hub_arn:?}" -n platform-system delete configmap crossplane-demo-prune-marker --ignore-not-found
git switch main
```

Confirmar ausência do XR e do ConfigMap composto. A branch de ensaio pode ser preservada para evidências ou excluída após revisão. Para repetir o exercício, registrar novamente a Application canônica. Para desmontar o Core e a API, seguir o [teardown](../../control-plane/crossplane/teardown.md).

## O que observar

XR Ready, atualização com UID preservado, rejeição da mensagem vazia, correção de drift e remoção por prune do XR e do composto.

## Evidências de aceite

### Aceite do XR no Hub EKS

Em 28/11/2026, o Argo CD gerenciado sincronizou a Application `crossplane-demo` a partir de `main`, com operação `Succeeded`. O `LabMessage` ficou `Ready`, e o Crossplane criou o ConfigMap e restaurou seu conteúdo após uma alteração externa. O dry-run rejeitou mensagem vazia. A exclusão do XR pela API removeu o ConfigMap composto, e um novo sync recriou o XR em `Ready`. A remoção por prune no Argo CD segue pendente.

### Ensaio inicial

Em 27/11/2026, sincronizamos o Core 2.4.3 no cluster do ensaio inicial. A Function `v0.8.2` ficou saudável e o CRD foi estabelecido. Com os AppProjects da etapa e manifests locais fornecidos ao Argo CD, a criação e a atualização do XR passaram. O ConfigMap manteve o UID no re-sync e o Crossplane corrigiu o desvio sem outro sync. O dry-run recusou a mensagem vazia e o AppProject recusou o ConfigMap proposto como recurso da Application naquele modelo restritivo. Esse bloqueio não é esperado com os quatro projetos organizacionais atuais.

O Argo CD também sincronizou o XR a partir do commit `1b48874` de `main`. Para exercitar o prune com essa mesma revisão, excluímos temporariamente `xr.yaml` pelo filtro da Application. O XR e o ConfigMap desapareceram e o Core permaneceu `Synced` e `Healthy`. O roteiro usa commits publicados para a atualização e a remoção. A instalação da API pelo catálogo e a sequência completa de commits ainda precisam de aceite no EKS.

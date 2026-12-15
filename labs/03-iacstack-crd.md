# Etapa 03 — API do IaCStack

[← Argo Workflows](02-argo-workflows.md) · [Runtime →](04-iacstack-runtime.md)

## Objetivo

Publicar a API do IaCStack no Hub pelo Argo CD e validar seu contrato declarativo sem executar Terraform.

## O que será feito

Registrar a Application no projeto `control-plane`, sincronizar o CRD canônico, conferir a API discovery e testar aceitação, rejeição e defaults usando dry-run no servidor.

## 1. Conectar e registrar a Application

Na raiz do monorepo, com a sessão SSO do Hub ativa e as etapas anteriores concluídas:

<!-- make:up -->
```bash
bash labs/preflight.sh --before 03
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
revision="$(git rev-parse HEAD)"
stack_crd_uid="$(kubectl --context "${hub_arn:?}" get crd iacstacks.iacstack.io --ignore-not-found -o jsonpath='{.metadata.uid}')"
kubectl --context "${hub_arn:?}" -n argocd get appproject control-plane
source labs/hub.sh
hub_check_iacstack_owner
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/iacstack/iacstack-crd.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/iacstack-crd --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/iacstack-crd --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/iacstack-crd --timeout=10m
```

Abrir `iacstack-crd` no Argo CD, conferir o projeto, destino por ARN, revisão Git e diff. A [Application](../workflow-plane/argocd/hub/catalog/iacstack/iacstack-crd.yaml) aponta para um overlay pequeno que usa os schemas oficiais de stack e aprovação da release `v0.1.0`. O overlay só acrescenta as proteções de remoção do Argo CD. O chart do controller na Etapa 05 pula a instalação de CRDs para manter um único dono da API. A sincronização ocorre automaticamente ao registrar a Application.

Os dois CRDs têm as anotações `Prune=false,Delete=false` em `argocd.argoproj.io/sync-options`. A Application não tem finalizer de cascata. Essas proteções preservam a API quando o manifesto deixa de ser desejado ou a Application é removida pelo Argo CD. Não protegem contra uma exclusão explícita por um operador Kubernetes.

## 2. Conferir a API

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get application iacstack-crd
kubectl --context "${hub_arn:?}" wait --for=condition=Established --timeout=120s \
  crd/iacstacks.iacstack.io crd/iacstackapprovals.iacstack.io
if [[ -n "$stack_crd_uid" ]]; then
  test "$stack_crd_uid" = "$(kubectl --context "${hub_arn:?}" get crd iacstacks.iacstack.io -o jsonpath='{.metadata.uid}')"
fi
kubectl --context "${hub_arn:?}" api-resources --api-group=iacstack.io
kubectl --context "${hub_arn:?}" explain iacstack.spec --api-version=iacstack.io/v1alpha1
```

A Application deve ficar `Synced` e `Healthy`. Conferir o tipo namespaced e a versão `v1alpha1`. Se a sincronização falhar, revisar `kubectl --context "${hub_arn:?}" -n argocd describe application iacstack-crd` e a operação na UI. Não aplicar o CRD em paralelo por outro reconciliador.

## Apoio

- [Validar a API manualmente](apoio/testes-eks.md#iac-stack)
- [Contrato, evidências e desmontagem](apoio/iacstack-api.md)

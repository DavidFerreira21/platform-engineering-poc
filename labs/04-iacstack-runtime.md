# Etapa 04 — Runtime do IaCStack

[← API do IaC Stack](03-iacstack-crd.md) · [Spoke Foundation →](13-uat-spoke-foundation.md) · [Simulator opcional](apoio/iacstack-simulator.md)

## Objetivo

Instalar o controller e a integração de execução pelo Argo CD, sem iniciar solicitações de infraestrutura.

## O que será feito

Instalar o chart oficial do IaC Stack Controller e sincronizar o WorkflowTemplate da POC com um runner derivado das imagens oficiais.

## 1. Conectar e verificar dependências

Na raiz do monorepo, com o profile platform-hub autenticado:

<!-- make:up -->
```bash
bash labs/preflight.sh --before 04
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
revision="$(git rev-parse HEAD)"
kubectl --context "${hub_arn:?}" wait crd/iacstacks.iacstack.io crd/iacstackapprovals.iacstack.io crd/workflows.argoproj.io --for=condition=Established --timeout=120s
kubectl --context "${hub_arn:?}" -n argocd get appprojects control-plane workflow-plane
# Não substituir o runtime com solicitações existentes; drenagem/migração é manual.
if [[ "$(kubectl --context "$hub_arn" get iacstacks -A -o json | jq '.items | length')" != 0 ]]; then
  kubectl --context "$hub_arn" -n argocd get applications iacstack-pipeline iacstack-controller -o json |
    jq -e --arg sha "$revision" '(.items | length == 2) and all(.items[];
      .status.sync.revisions[1] == $sha and .status.sync.status == "Synced" and .status.health.status == "Healthy")' ||
    { echo 'Há IaCStacks existentes. Drene as execuções antes de atualizar o runtime.' >&2; exit 1; }
  echo 'Runtime saudável nesta revisão. Preservando as execuções existentes.'
  exit 0
fi
legacy="$(kubectl --context "${hub_arn:?}" -n platform-system get deployment iacstack-controller --ignore-not-found -o json)"
if [[ -n "$legacy" ]] && ! jq -e '.spec.selector.matchLabels["app.kubernetes.io/instance"] == "iacstack-controller"' <<< "$legacy" >/dev/null; then
  echo 'Deployment legado detectado; siga a seção de migração antes de continuar.' >&2
  exit 1
fi
```

Confirmar que Argo Workflows e API IaCStack estão sincronizados. Não migrar automaticamente uma instalação anterior com solicitações ativas.

A [Application](../workflow-plane/argocd/hub/catalog/iacstack/iacstack-pipeline.yaml) fixa a imagem do repositório da POC por digest. Os forks consomem a mesma imagem. O EKS faz o pull diretamente do GHCR, sem build ou publicação pelo operador. Em caso de `ImagePullBackOff`, confira os eventos do Pod, a leitura pública do pacote e a saída HTTPS dos nós.

O [Dockerfile da POC](../workflow-plane/terraform-executor/Dockerfile) parte dos runners oficiais da mesma release. Reutiliza a CLI já publicada e acrescenta Python, PyYAML, AWS CLI e kubectl porque a pipeline da POC usa essas ferramentas. Não copia nem recompila o código Go do controller. [CLI de execução](../docs/flows/iacstack-execution-cli.md)

## 2. Configurar backend e Artifact Repository

Na raiz do monorepo, conferir a associação Pod Identity criada pela Foundation e o bucket central. O nome deriva do mesmo common.yaml consumido pela Foundation. Usar o output do Terraform, não um bucket informado pelo CR.

<!-- make:up -->
```bash
hub_account="$(aws --profile platform-hub --region "$region" sts get-caller-identity --query Account --output text)"
stack_bucket="$(terraform -chdir=foundation/stacks/platform-hub output -raw terraformstack_bucket)"
test "$stack_bucket" = "terraformstack-tfstate-$hub_account-$region"
aws --profile platform-hub --region "$region" --no-cli-pager s3api head-bucket --bucket "$stack_bucket" --expected-bucket-owner "$hub_account"
aws --profile platform-hub --region "$region" --no-cli-pager eks list-pod-identity-associations --cluster-name platform-hub --namespace argo-workflows --service-account iacstack-executor
```

Após conferir os valores, registrar os ConfigMaps de bootstrap do repositório de artifacts e da identidade da plataforma:

<!-- make:up -->
```bash
argocd_role="$(aws --profile platform-hub --region "$region" eks describe-capability --cluster-name platform-hub --capability-name argocd --query capability.roleArn --output text)"
sed -e "s|STATE_BUCKET|${stack_bucket:?}|g" \
    -e "s|ARGOCD_ROLE_ARN|${argocd_role:?}|g" \
    -e "s|STATE_ACCOUNT|${hub_account:?}|g" \
    -e "s|STATE_REGION|$region|g" \
    workflow-plane/argo-workflows/iacstack/artifact-repository.yaml | kubectl --context "${hub_arn:?}" apply -f -
```

A Application da pipeline também entrega o ConfigMap iacstack-common a partir de foundation/config/common.yaml, por uma segunda fonte Kustomize. Alterar o cadastro, o repositório de artifacts ou a identidade somente com execuções drenadas. Nenhuma credencial estática é criada.

## 3. Sincronizar a pipeline

<!-- make:up -->
```bash
pipeline=workflow-plane/argocd/hub/catalog/iacstack/iacstack-pipeline.yaml
runner_image="$(sed -n 's/^ *- iacstack-runner=//p' "$pipeline")"
[[ "$runner_image" =~ @sha256:[0-9a-f]{64}$ ]]
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  "$pipeline" | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revisions[1]}=$revision" \
  application/iacstack-pipeline --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revisions[0]}=$revision" \
  application/iacstack-pipeline --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/iacstack-pipeline --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/iacstack-pipeline --timeout=10m
```

O auto-sync inicia no cadastro. A espera confirma Synced/Healthy; conferir a imagem por digest.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argo-workflows wait \
  --for='jsonpath={.spec.templates[?(@.name=="resolve")].container.image}'="$runner_image" \
  workflowtemplate/iacstack --timeout=240s
kubectl --context "${hub_arn:?}" -n argo-workflows get workflowtemplate iacstack
kubectl --context "${hub_arn:?}" -n argo-workflows get serviceaccount iacstack-executor
kubectl --context "${hub_arn:?}" -n argo-workflows get configmaps
kubectl --context "${hub_arn:?}" -n argo-workflows get workflowtemplate iacstack -o jsonpath='{range .spec.templates[*]}{.container.image}{"\n"}{end}'
test "$(kubectl --context "${hub_arn:?}" -n argo-workflows get workflowtemplate iacstack -o json | jq --arg image "$runner_image" '[.spec.templates[] | select(.container and .container.image != "openpolicyagent/opa:1.11.0-static" and .container.image != $image)] | length')" = 0
```

Conferir que todos os steps do runner usam o digest resolvido; a imagem OPA mantém sua própria versão. Se não corresponder, interromper antes de instalar o controller.

## 4. Sincronizar controller

<!-- make:up -->
```bash
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/iacstack/iacstack-controller.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revisions[1]}=$revision" \
  application/iacstack-controller --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/iacstack-controller --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/iacstack-controller --timeout=10m
```

O auto-sync inicia após a pipeline ficar pronta. A Application usa o chart OCI oficial e os valores e o overlay deste repositório. O overlay só fornece a admissão e o RBAC do executor; a Etapa 03 continua sendo dona do CRD. Não habilite prune automático nem instale um segundo controller com Helm CLI sobre a mesma Application.

## 5. Aguardar a prontidão do runtime

<!-- make:up -->
```bash
controller_image=ghcr.io/iacstack/iacstack-controller:v0.1.0
kubectl --context "${hub_arn:?}" -n argocd get applications iacstack-controller iacstack-pipeline
kubectl --context "${hub_arn:?}" -n platform-system wait \
  --for="jsonpath={.spec.template.spec.containers[0].image}=$controller_image" \
  deployment/iacstack-controller --timeout=240s
kubectl --context "${hub_arn:?}" -n platform-system rollout status deployment/iacstack-controller --timeout=240s

```

## Apoio

- [Testes manuais do IaC Stack](apoio/testes-eks.md#iac-stack) e [Simulator](apoio/iacstack-simulator.md)
- [Diagnóstico, migração e relatórios](apoio/iacstack-runtime.md)
- [Desmontar runtime e API](../control-plane/iacstack/teardown.md)

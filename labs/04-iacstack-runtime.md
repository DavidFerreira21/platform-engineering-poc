# Etapa 04 — Runtime do IaCStack

[← API do IaC Stack](03-iacstack-crd.md) · [IAM da Spoke →](13-uat-iam.md) · [Simulator opcional](apoio/iacstack-simulator.md)

## Objetivo

Instalar os controllers e a integração de execução pelo Argo CD, sem iniciar solicitações de infraestrutura.

## O que será feito

Vamos preparar onde a esteira guarda state e relatórios, sincronizar o WorkflowTemplate e depois instalar o controller. Assim, a esteira já existe quando o controller começa a observar solicitações.

## 1. Conectar e verificar dependências

O bloco confirma Hub, revisão, CRDs e projetos. Se houver stacks em uso ou um Deployment legado, ele evita substituir o runtime sem revisão.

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
# Impede duas intenções sobre o mesmo state, inclusive em um Hub antigo.
kubectl --context "${hub_arn:?}" -n platform-system get iacstacks -o json |
  jq -e 'all(.items[]; (.metadata.name | startswith("entity-a-uat-")) | not)' >/dev/null ||
  { echo 'Há stacks UAT no namespace antigo; conclua a migração revisada antes de instalar.' >&2; exit 1; }
# Não substituir o runtime com solicitações existentes; drenagem/migração é manual.
if [[ "$(kubectl --context "$hub_arn" get iacstacks -A -o json | jq '.items | length')" != 0 ]]; then
  kubectl --context "$hub_arn" -n argocd get applications iacstack-pipeline iacstack-controller -o json |
    jq -e --arg sha "$revision" '(.items | length == 3) and all(.items[];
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

`terraform output` lê o bucket central criado para o IaC Stack. As consultas confirmam conta, bucket e Pod Identity. A intenção do usuário não escolhe o backend.

<!-- make:up -->
```bash
hub_account="$(aws --profile platform-hub --region "$region" sts get-caller-identity --query Account --output text)"
stack_bucket="$(terraform -chdir=foundation/stacks/platform-hub output -raw terraformstack_bucket)"
test "$stack_bucket" = "terraformstack-tfstate-$hub_account-$region"
aws --profile platform-hub --region "$region" --no-cli-pager s3api head-bucket --bucket "$stack_bucket" --expected-bucket-owner "$hub_account"
aws --profile platform-hub --region "$region" --no-cli-pager eks list-pod-identity-associations --cluster-name platform-hub --namespace argo-workflows --service-account iacstack-executor
```

O `sed` insere bucket, conta, região e role nos ConfigMaps que informam à esteira onde gravar seus relatórios. O `apply` registra essa configuração no Hub.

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

O bloco lê a imagem fixa do runner, registra a Application e aguarda as duas fontes Git na revisão publicada.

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

Depois do sync, o segundo bloco confere WorkflowTemplate, ServiceAccount e ConfigMaps. Ele exige o mesmo digest nos passos do runner e mantém a imagem do OPA separada.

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

## 4. Sincronizar os controllers

Com a pipeline pronta, preparamos o namespace e o AppProject do Contoso Bank. Sincronizamos os dois controllers na mesma revisão: o original cuida de `platform-system`; o da UAT observa só `contoso-bank-uat`. O namespace de PRD está reservado no cadastro, ainda sem instalação.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" apply -f control-plane/iacstack/overlays/contoso-uat/namespace.yaml
repository="$(PYTHONPATH=labs python3 -Bc 'from check_config import origin_url; print(origin_url())')"
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|GIT_REPOSITORY|$repository|g" \
  workflow-plane/argocd/hub/bootstrap/contoso-bank-uat-stacks.yaml | kubectl --context "${hub_arn:?}" apply -f -
for controller in iacstack-controller iacstack-controller-contoso-uat; do
  sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
    "workflow-plane/argocd/hub/catalog/iacstack/$controller.yaml" | kubectl --context "${hub_arn:?}" apply -f -
  kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revisions[1]}=$revision" \
    "application/$controller" --timeout=10m
  kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
    "application/$controller" --timeout=10m
  kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
    "application/$controller" --timeout=10m
done
```

O auto-sync inicia após a pipeline ficar pronta. As Applications usam o mesmo chart OCI oficial com valores separados. O CRD continua sob responsabilidade exclusiva da Etapa 03. Cada controller tem RBAC no seu namespace e usa o mesmo Argo Workflows no Hub. Não instale releases adicionais por fora do GitOps.

## 5. Aguardar a prontidão do runtime

O primeiro `wait` confere a imagem esperada; o `rollout status` confirma que o Deployment terminou de subir.

<!-- make:up -->
```bash
controller_image=ghcr.io/iacstack/iacstack-controller:v0.1.0
kubectl --context "${hub_arn:?}" -n argocd get applications iacstack-controller iacstack-controller-contoso-uat iacstack-pipeline
kubectl --context "${hub_arn:?}" -n platform-system wait \
  --for="jsonpath={.spec.template.spec.containers[0].image}=$controller_image" \
  deployment/iacstack-controller --timeout=240s
kubectl --context "${hub_arn:?}" -n platform-system rollout status deployment/iacstack-controller --timeout=240s
kubectl --context "${hub_arn:?}" -n contoso-bank-uat rollout status deployment/iacstack-controller-contoso-uat --timeout=240s

```

## Resultado esperado

O Hub tem controller, workflow e runner prontos, sem iniciar uma solicitação. A [fundação da Spoke](13-uat-iam.md) começa pelo IAM: o Hub vai gerar o primeiro plano da UAT.

## Atualizar um Hub existente

Se houver CRs UAT antigos em `platform-system`, não crie o mesmo conjunto de stacks no namespace novo. A trilha é para a próxima montagem limpa do lab. Para um Hub em uso, drene as execuções e revise com o operador como retirar as intenções antigas sem disparar destroy nem deixar dois reconciliadores sobre o mesmo state. Não apague state, binding ou finalizers para contornar essa proteção.

## Apoio

- [Testes manuais do IaC Stack](apoio/testes-eks.md#iac-stack) e [Simulator](apoio/iacstack-simulator.md)
- [Diagnóstico, migração e relatórios](apoio/iacstack-runtime.md)
- [Desmontar runtime e API](../control-plane/iacstack/teardown.md)

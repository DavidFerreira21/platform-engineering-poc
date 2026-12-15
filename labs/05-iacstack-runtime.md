# Etapa 05 — Runtime do IaCStack

[← Etapa 04](04-iacstack-crd.md) · [Etapa 07 →](07-crossplane-core.md) · [Simulator opcional](06-iacstack-simulator.md)

## Objetivo

Instalar o controller e a integração de execução pelo Argo CD, sem iniciar solicitações de infraestrutura.

## O que será feito

Instalar o chart oficial do IaC Stack Controller e sincronizar o WorkflowTemplate da POC com um runner derivado das imagens oficiais.

## Por que fizemos assim

O controller pertence ao Control Plane; o WorkflowTemplate, runner e políticas ao Workflow Plane. Cada Application tem lifecycle próprio. A Application do controller fixa o chart OCI `0.1.0` e usa a imagem pública da [release oficial](https://github.com/iacstack/iac-stack-controller/releases/tag/v0.1.0). O GitHub Actions publica o runner da POC no GHCR. O WorkflowTemplate usa a imagem por digest. A ServiceAccount do runner usa Pod Identity com a TerraformClient da Plataforma para state e artifacts. A pipeline assume a TerraformExecution local ou passa pela Client da conta de destino. O RBAC de claim é instalado uma vez em `platform-system`, junto com as políticas de admissão no overlay da POC. Os recursos específicos do Simulator são preparados na Etapa 06. A integração de referência ainda contém seu perfil e políticas. O operador usa a identidade administrativa existente para aprovar; OPA, hash do plano, claim e controles das identidades técnicas continuam ativos.

## 1. Conectar e verificar dependências

Na raiz do monorepo, com o profile platform-hub autenticado:

<!-- make:up -->
```bash
bash labs/preflight.sh --before 05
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

O auto-sync inicia após a pipeline ficar pronta. A Application usa o chart OCI oficial e os valores e o overlay deste repositório. O overlay só fornece a admissão e o RBAC do executor; a Etapa 04 continua sendo dona do CRD. Não habilite prune automático nem instale um segundo controller com Helm CLI sobre a mesma Application.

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

Para inspeção detalhada ou para executar o Simulator, use os [testes manuais do IaC Stack](testes-eks.md#iac-stack).

## Atualizar um Hub com a alpha.2 instalada

Antes de iniciar a demo, com o Hub descartável sem IaCStacks nem execuções ativas, atualize o checkout da `main` com `git pull --ff-only` e execute `make up-04` seguido de `make up-05`. O Argo CD preserva o CRD de stacks, instala o CRD de aprovação e substitui a imagem do controller no lugar. Não desinstale a alpha, não use Helm direto no runtime gerenciado pelo Argo CD e não remova o state. Para um Hub com stacks ou workflows ativos, siga o [guia de upgrade](https://iacstack.io/docs/operations/troubleshooting/#upgrade-from-alpha2-to-v010) e não use este roteiro de Hub vazio.

## Migrar um Hub que ainda usa o controller antigo

Não troque o Deployment enquanto houver workflows ativos, inclusive gates de aprovação. Drene as execuções e coordene uma janela de manutenção. Preserve os CRs, o CRD, o state e o bucket de artifacts.

O chart usa um selector de Deployment diferente, que o Kubernetes não deixa alterar em um objeto existente. Em um **Hub descartável sem IaCStacks nem execuções ativas**, desabilite o auto-sync da Application legada, confira que ela não tem finalizer de cascata e remova apenas essa Application sem cascata e o Deployment antigo. Então rode os Labs 04 e 05. Não apague o CRD, o namespace nem o state para trocar o controller. Em um Hub com stacks existentes, o make bloqueia por segurança: planeje migração e rollback antes de trocar a Application.

## Acompanhar plan e apply no Argo Workflows

No nó `plan`, abrir **Logs → main** para acompanhar o refresh e ler o plano completo com os valores sensíveis ocultos. O artifact `plan-review` preserva a revisão. Após a aprovação, o nó `apply` repete o refresh para conferir o plano. Só depois da verificação e do claim começa a aplicação. Acompanhar ações, tempo decorrido e resumo no mesmo log, com atualização automática da tela habilitada.

O log público omite IDs, chaves de índices, outputs e diagnósticos brutos. Em caso de erro, o arquivo `apply.log` fica no artifact privado do workspace para investigação autorizada. A execução usa `pipefail` para propagar falhas mesmo quando o filtro de progresso termina com sucesso.

## Abrir relatórios do workflow no Argo

A Foundation associa a ServiceAccount `argo-workflows-server` a uma role
separada. Ela só lê `plan-review.txt`, `plan-review.html` e
`policy-review.html` sob o prefixo de artifacts. O runner continua com sua
identidade própria. A UI não ganha permissão para ler state, workspace,
entrada bruta de política ou para gravar no S3.

Em um Hub já instalado, confira a conta e rode `make up-01` com a revisão
publicada. Revise o plano: para acrescentar apenas esse acesso, não espere
substituições ou destruição. Depois da associação, reinicie **só** o Argo
Server, para os Pods receberem a identidade na criação; o rollout do servidor
não reinicia os pods dos Workflows. Abra um novo port-forward se o anterior
tiver fechado. No contexto do Hub:

```bash
kubectl -n argo-workflows rollout restart deployment/argo-workflows-server
kubectl -n argo-workflows rollout status deployment/argo-workflows-server --timeout=180s
```

Abra um relatório já existente e confirme que funciona; não é necessário
reexecutar o apply só para testar a leitura. O workspace bruto permanece
inacessível pela UI. Se o relatório não abrir, compare o `head-object` com a
identidade do operador e o log do Deployment do Argo Server.

## Limpar o exercício

Não há solicitação criada nesta etapa. Para desmontar o runtime, seguir o [teardown](../control-plane/iacstack/teardown.md) antes da remoção da API. Preservar o backend para o próximo ciclo.

## Evidências

O runtime anterior foi exercitado no EKS. A instalação do chart OCI, o sync das proteções locais e a execução do Simulator com as imagens desta release precisam de aceite no Hub. A validação em Kind não substitui a verificação de Pod Identity, S3 e Argo CD no EKS.

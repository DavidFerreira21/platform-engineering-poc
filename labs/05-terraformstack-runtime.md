# Etapa 05 — Runtime do TerraformStack

[← Etapa 04](04-terraformstack-crd.md) · [Etapa 06 →](06-terraformstack-simulator.md)

## Objetivo

Instalar o controller e a integração de execução pelo Argo CD, sem iniciar solicitações de infraestrutura.

## O que será feito

Preparar o ECR, publicar as imagens, resolver os digests de latest, sincronizar a pipeline e o controller e validar o runtime.

## Por que fizemos assim

O controller pertence ao Control Plane; o WorkflowTemplate, runner e políticas ao Workflow Plane. Cada Application tem lifecycle próprio. As imagens são publicadas com a tag latest nesta POC, mas cada instalação fixa o digest para que uma tentativa não misture versões. O backend e os artifacts usam o bucket central da Etapa 01 via Pod Identity. Os recursos específicos do Simulator são preparados na Etapa 06. A integração de referência ainda contém seu perfil e políticas. O operador usa a identidade administrativa existente para aprovar; OPA, hash do plano, claim e controles das identidades técnicas continuam ativos.

## 1. Conectar e verificar dependências

Na raiz do monorepo, com o profile platform-hub autenticado:

<!-- make:up -->
```bash
bash labs/preflight.sh --before 05
source labs/hub.sh
hub_connect
hub wait crd/terraformstacks.platform.example.io crd/workflows.argoproj.io --for=condition=Established --timeout=120s
hub -n argocd get appprojects control-plane workflow-plane
# Não substituir o runtime com solicitações existentes; drenagem/migração é manual.
test "$(hub get terraformstacks -A -o json | jq '.items | length')" = 0
```

Confirmar que Argo Workflows e API TerraformStack estão sincronizados. Não migrar automaticamente uma instalação anterior com solicitações ativas.

## 2. Preparar ECR

Conferir conta e região antes de criar repositórios. Reutilizar os existentes entre ciclos. Se a consulta falhar por autorização ou conectividade, corrigir antes de continuar.

<!-- make:up -->
```bash
(
  set -euo pipefail
  for repository in platform-hub/terraformstack-controller platform-hub/terraformstack-runner; do
    if result="$(aws_hub ecr describe-repositories --repository-names "$repository" 2>&1)"; then
      printf '%s\n' "$result"
    elif [[ "$result" == *RepositoryNotFoundException* ]]; then
      aws_hub ecr create-repository --repository-name "$repository" --image-tag-mutability MUTABLE
    else
      printf '%s\n' "$result" >&2
      exit 1
    fi
  done
)
```

Os repositórios precisam permitir a atualização de latest. Não alterar automaticamente a política de um repositório existente.

## 3. Publicar imagens

Usar um checkout limpo da revisão aprovada. A tag por commit permite reutilizar builds existentes; latest aponta para a publicação selecionada. Não atualizar o runtime enquanto houver execução ativa ou aguardando aprovação.

<!-- make:up -->
```bash
registry="${hub_account:?Execute hub_connect}.dkr.ecr.${HUB_REGION:-us-east-1}.amazonaws.com"
revision="$(git rev-parse --short=12 HEAD)"
```

O token do ECR fica em uma configuração temporária do Docker durante a publicação. Isso evita depender do gerenciador de credenciais do Docker Desktop no WSL e preserva o contexto e o builder selecionados. Se a imagem da revisão já existir, reutilizar o manifesto.

<!-- make:up -->
```bash
(
  set -euo pipefail
  test -z "$(git status --porcelain)"
  umask 077
  docker_config="$(realpath -m "${DOCKER_CONFIG:-$HOME/.docker}")"
  ecr_docker_config="$(mktemp -d "${TMPDIR:-/tmp}/lab05-docker.XXXXXX")"
  trap 'rm -rf -- "$ecr_docker_config"' EXIT
  for directory in contexts buildx cli-plugins; do
    if [[ -d "$docker_config/$directory" ]]; then
      ln -s "$docker_config/$directory" "$ecr_docker_config/$directory"
    fi
  done
  config_file="$docker_config/config.json"
  if [[ ! -f "$config_file" ]]; then
    config_file=/dev/null
  fi
  aws_hub ecr get-login-password |
    jq -e -Rn --arg registry "$registry" --slurpfile config "$config_file" '
      input | select(length > 0) | ("AWS:" + . | @base64) as $auth |
      ($config[0] // {}) | del(.credsStore, .credHelpers) |
      .auths = {($registry): {auth: $auth}}
    ' > "$ecr_docker_config/config.json"
  export DOCKER_CONFIG="$ecr_docker_config"

  for component in controller runner; do
    repository="platform-hub/terraformstack-$component"
    case "$component" in
      controller) context=control-plane/terraformstack/controller ;;
      runner) context=workflow-plane/terraform-executor ;;
    esac
    if result="$(aws_hub ecr describe-images --repository-name "$repository" --image-ids "imageTag=lab-$revision" 2>&1)"; then
      printf 'Reutilizando %s:lab-%s\n' "$repository" "$revision"
    elif [[ "$result" == *ImageNotFoundException* ]]; then
      docker buildx build --platform linux/amd64 --provenance=false --sbom=false --push --tag "$registry/$repository:lab-$revision" "$context"
    else
      printf '%s\n' "$result" >&2
      exit 1
    fi
    manifest="$(aws_hub ecr batch-get-image --repository-name "$repository" --image-ids "imageTag=lab-$revision" --query 'images[0].imageManifest' --output text)"
    test -n "$manifest" && test "$manifest" != None || exit 1
    digest="$(aws_hub ecr describe-images --repository-name "$repository" --image-ids "imageTag=lab-$revision" --query 'imageDetails[0].imageDigest' --output text)"
    current="$(aws_hub ecr list-images --repository-name "$repository" --filter tagStatus=TAGGED --query "imageIds[?imageTag=='latest'].imageDigest | [0]" --output text)"
    if [[ "$current" != "$digest" ]]; then
      aws_hub ecr put-image --repository-name "$repository" --image-tag latest --image-manifest "$manifest"
    fi
  done
)
```

## 4. Configurar backend e Artifact Repository

Na raiz do monorepo, conferir a associação Pod Identity criada pela Foundation e o bucket central. O nome deriva do mesmo common.yaml consumido pela Foundation. Usar o output do Terraform, não um bucket informado pelo CR.

<!-- make:up -->
```bash
stack_bucket="$(terraform -chdir=foundation/stacks/platform-hub output -raw terraformstack_bucket)"
test "$stack_bucket" = "terraformstack-tfstate-$hub_account-${HUB_REGION:-us-east-1}"
aws_hub s3api head-bucket --bucket "$stack_bucket" --expected-bucket-owner "$hub_account"
aws_hub eks list-pod-identity-associations --cluster-name platform-hub --namespace argo-workflows --service-account terraformstack-executor
```

Após conferir os valores, registrar os ConfigMaps de bootstrap do repositório de artifacts e da identidade da plataforma:

<!-- make:up -->
```bash
sed -e "s|STATE_BUCKET|${stack_bucket:?}|g" \
    -e "s|STATE_ACCOUNT|${hub_account:?}|g" \
    -e "s|STATE_REGION|${HUB_REGION:-us-east-1}|g" \
    workflow-plane/argo-workflows/terraformstack/artifact-repository.yaml | hub apply -f -
```

A Application da pipeline também entrega o ConfigMap terraformstack-common a partir de foundation/config/common.yaml, por uma segunda fonte Kustomize. Alterar o cadastro, o repositório de artifacts ou a identidade somente com execuções drenadas. Nenhuma credencial estática é criada.

## 5. Resolver imagens e sincronizar pipeline

<!-- make:up -->
```bash
runner_image="$(hub_image terraformstack-runner latest)"
controller_image="$(hub_image terraformstack-controller latest)"
printf '%s\n' "$runner_image" "$controller_image"
```

Confirmar que ambos os digests pertencem à revisão publicada. A Application usa o override de imagem Kustomize; não versionar o ARN ou o registry da conta.

<!-- make:up -->
```bash
hub_render_app workflow-plane/argocd/hub/catalog/terraformstack/terraformstack-pipeline.yaml |
  sed "s|RUNNER_IMAGE|${runner_image:?}|g" | hub apply -f -
hub_wait_app terraformstack-pipeline
```

O auto-sync inicia no cadastro. A espera confirma Synced/Healthy; conferir a imagem por digest.

<!-- make:up -->
```bash
hub -n argo-workflows get workflowtemplate terraformstack
hub -n argo-workflows get serviceaccount terraformstack-executor
hub -n argo-workflows get configmaps
hub -n argo-workflows get workflowtemplate terraformstack -o jsonpath='{range .spec.templates[*]}{.container.image}{"\n"}{end}'
test "$(hub -n argo-workflows get workflowtemplate terraformstack -o json | jq --arg image "$runner_image" '[.spec.templates[] | select(.container and .container.image != "openpolicyagent/opa:1.11.0-static" and .container.image != $image)] | length')" = 0
```

Conferir que todos os steps do runner usam o digest resolvido; a imagem OPA mantém sua própria versão. Se não corresponder, interromper antes de instalar o controller.

## 6. Sincronizar controller

<!-- make:up -->
```bash
hub_render_app workflow-plane/argocd/hub/catalog/terraformstack/terraformstack-controller.yaml |
  sed "s|CONTROLLER_IMAGE|${controller_image:?}|g" | hub apply -f -
hub_wait_app terraformstack-controller
```

O auto-sync inicia após a pipeline ficar pronta. Não habilitar prune automático. O overlay instala o controller e as proteções de execução e claim, sem recursos auxiliares do Simulator.

## 7. Validar runtime

<!-- make:up -->
```bash
hub -n argocd get applications terraformstack-controller terraformstack-pipeline
hub -n platform-system rollout status deployment/terraformstack-controller --timeout=240s
hub -n platform-system get deployment terraformstack-controller -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
hub -n platform-system get pods -l app=terraformstack-controller
hub -n platform-system get lease terraformstack-controller.platform.example.io
hub -n platform-system get serviceaccount terraformstack-controller
hub get validatingadmissionpolicies terraformstack-execution terraformstack-claim
hub get validatingadmissionpolicybindings terraformstack-execution terraformstack-claim
hub get terraformstacks -A
test "$(hub -n platform-system get deployment terraformstack-controller -o jsonpath='{.spec.template.spec.containers[0].image}')" = "$controller_image"
```

Conferir duas réplicas prontas, Lease ativa, imagens por digest e Applications Synced/Healthy. Nenhuma solicitação deve existir em um Hub limpo. O namespace e as permissões específicas do Simulator entram na Etapa 06. Não há PVC nem StorageClass do Simulator. Conferir o ConfigMap terraformstack-common e terraformstack-artifact-repository sem imprimir tokens. O acesso humano permanece pelo modo client do Argo Workflows com a identidade administrativa; não criar grupo ou token administrativo adicional.

## Limpar o exercício

Não há solicitação criada nesta etapa. Para desmontar o runtime, seguir o [teardown](../control-plane/terraformstack/teardown.md) antes da remoção da API. Preservar ECR e backend para o próximo ciclo.

## Evidências

A instalação anterior por Kustomize foi validada no EKS com duas réplicas, Lease e execução do Simulator. A instalação GitOps com resolução de latest por digest e o teardown ainda precisam de aceite.

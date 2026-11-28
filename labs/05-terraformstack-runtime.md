# Etapa 05 — Runtime do TerraformStack

[← Etapa 04](04-terraformstack-crd.md) · [Etapa 06 →](06-terraformstack-simulator.md)

## Objetivo

Instalar o WorkflowTemplate e o controller que executam as solicitações do TerraformStack.

## O que será feito

Resolver as imagens pelo digest no ECR, aplicar os manifests e conferir o rollout e a Lease.

## Por que fizemos assim

O controller agenda a tentativa. O WorkflowTemplate executa Terraform e OPA com a identidade e o armazenamento do Simulator. O digest garante que o EKS baixe a imagem revisada. [Contrato de execução](../docs/flows/terraformstack-execution-contract.md)

## 1. Instalar o runtime

Usar a tag dos dois repositórios privados do Hub. O bloco usa a tag validada no lab por padrão e aceita `HUB_IMAGE_TAG` de outra publicação. A resolução usa a conta e a região de `hub_connect`.

```bash
(
  set -euo pipefail
  image_tag="${HUB_IMAGE_TAG:-lab-7fc2e31cc920}"
  controller_image="$(hub_image terraformstack-controller "$image_tag")"
  runner_image="$(hub_image terraformstack-runner "$image_tag")"
  kubectl kustomize workflow-plane/argo-workflows/terraformstack |
    sed "s|terraformstack-runner:local|$runner_image|g" | hub apply -f -
  kubectl kustomize control-plane/terraformstack/overlays/eks |
    sed "s|terraformstack-controller:local|$controller_image|g" | hub apply -f -
)
```

Se os repositórios ainda não existirem, criar os dois no ECR privado do Hub antes da primeira publicação. Executar depois de revisar a conta e autorizar a criação.

```bash
aws_hub ecr create-repository --repository-name platform-hub/terraformstack-controller
aws_hub ecr create-repository --repository-name platform-hub/terraformstack-runner
```

Para publicar o seu checkout, o bloco abaixo autentica no registry, gera a tag a partir do commit e faz os dois builds. Depois executar o bloco de instalação nesta mesma sessão.

```bash
registry="${hub_account:?Execute hub_connect}.dkr.ecr.${HUB_REGION:-us-east-1}.amazonaws.com"
export HUB_IMAGE_TAG="lab-$(git rev-parse --short=12 HEAD)"
aws_hub ecr get-login-password | docker login --username AWS --password-stdin "$registry" &&
docker buildx build --platform linux/amd64 --push \
  --tag "$registry/platform-hub/terraformstack-controller:$HUB_IMAGE_TAG" control-plane/terraformstack/controller &&
docker buildx build --platform linux/amd64 --push \
  --tag "$registry/platform-hub/terraformstack-runner:$HUB_IMAGE_TAG" workflow-plane/terraform-executor
```

## O que observar

```bash
hub -n platform-system rollout status deployment/terraformstack-controller --timeout=240s
hub -n platform-system get lease terraformstack-controller.platform.example.io
hub -n argo-workflows get workflowtemplate terraformstack
```

O controller fica com duas réplicas prontas. Os PVCs gp3 aguardam o primeiro Pod consumidor.

## Instalação pela Application

Para entregar o runtime pelo Argo CD, preparar o RBAC com a identidade do operador. O overlay da Application entrega o controller, a configuração, as políticas de admissão e o armazenamento do Simulator.

```bash
hub create namespace terraformstack-simulator --dry-run=client -o yaml | hub apply -f -
hub apply -f control-plane/terraformstack/controller/rbac.yaml \
  -f control-plane/terraformstack/overlays/eks/simulator-rbac.yaml
```

Atualizar o AppProject e cadastrar `terraformstack-controller` pelo catálogo. Conferir a revisão e o diff no Argo CD antes do sync. Em uma instalação existente, manter prune desabilitado durante a transição de ownership. [Catálogo do Hub](../workflow-plane/argocd/hub/README.md#ciclo-das-applications)

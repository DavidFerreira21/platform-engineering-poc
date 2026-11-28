# Etapa 05 — Runtime do TerraformStack

[← Etapa 04](04-terraformstack-crd.md) · [Etapa 06 →](06-terraformstack-simulator.md)

## Objetivo

Instalar o WorkflowTemplate e o controller que executam as solicitações do TerraformStack.

## O que será feito

Resolver as imagens pelo digest no ECR, aplicar os manifests e conferir o rollout e a Lease.

## Por que fizemos assim

O controller agenda a tentativa. O WorkflowTemplate executa Terraform e OPA com a identidade e o armazenamento do Simulator. O digest garante que o EKS baixe a imagem revisada. [Contrato de execução](../docs/flows/terraformstack-execution-contract.md)

## 1. Instalar o runtime

Na raiz do repositório, com a sessão SSO ativa, executar:

```bash
bash labs/install-terraformstack.sh
```

O instalador resolve os digests no ECR, aplica o WorkflowTemplate e o overlay `eks` com Kustomize e aguarda o rollout. A tag do ensaio é `lab-7fc2e31cc920`. Definir `HUB_IMAGE_TAG` para usar outra publicação. [Instalador](install-terraformstack.sh)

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

# Etapa 01 — Bootstrap do Hub EKS Auto Mode na conta de plataforma

[← Guias das etapas](README.md) · [Arquitetura](../docs/architecture.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

Criar o Hub que vai executar os próximos labs. Este bootstrap roda fora do GitOps porque o cluster e o Argo CD ainda não existem.

## Requisitos

Concluir a [preparação da estação e do ambiente](apoio/pre-requisitos.md) antes de iniciar. O preflight verifica as ferramentas e o cadastro antes de qualquer criação AWS.

- Uma conta AWS para a plataforma e acesso administrativo autorizado para o bootstrap. Use uma role via IAM Identity Center com as permissões necessárias para provisionar a stack e acessar o cluster.
- Uma instância do IAM Identity Center configurada, com a região primária e o ID do grupo autorizado a entrar no Argo CD.
- Checkout do repositório e **Terraform 1.10 ou superior**, **AWS CLI v2**, Bash, Python 3 com PyYAML, jq e **kubectl** instalados na máquina.
- Conectividade à API do Hub a partir do terminal.

## O que será feito

1. **Conferir o destino.** Validar a conta, a região, os buckets preparados no [guia de pré-requisitos](apoio/pre-requisitos.md) e o acesso do operador.
2. **Provisionar a base da plataforma.** A stack [`platform-hub`](../foundation/stacks/platform-hub/main.tf) é o código Terraform que combina a rede padronizada, o cluster EKS em Auto Mode e a EKS Capability for Argo CD. Gerar o plano, revisar as alterações e aplicar depois da aprovação.
3. **Verificar a infraestrutura criada.** Atualizar o kubeconfig, testar o acesso à API Kubernetes e conferir o estado dos NodePools e da capability Argo CD.
4. **Configurar o Argo CD central.** Registrar o Hub por ARN e criar os quatro AppProjects e namespaces compartilhados.

## 1. Conferir a sessão e os buckets

Na raiz do repositório, o preflight confere a configuração, o SSO abre a sessão e o STS confirma a conta. As consultas S3 confirmam dono e versionamento dos [dois buckets](apoio/pre-requisitos.md#4-preparar-os-buckets-uma-única-vez). Preserve `HUB_STATE_BUCKET` se personalizou o nome.

<!-- make:up -->
```bash
bash labs/preflight.sh --before 01
export AWS_PROFILE=platform-hub
export AWS_REGION=us-east-1
aws sso login
bash labs/preflight.sh --identity
account_id="$(aws sts get-caller-identity --query Account --output text)"
region="$AWS_REGION"
state_bucket="${HUB_STATE_BUCKET:-platform-hub-tfstate-${account_id}-${region}}"
stack_bucket="terraformstack-tfstate-${account_id}-${region}"
printf 'Conta %s | Região %s | Backend %s\n' "$account_id" "$region" "$state_bucket"
for bucket in "$state_bucket" "$stack_bucket"; do
  aws s3api head-bucket --bucket "$bucket" --expected-bucket-owner "$account_id"
  aws s3api get-bucket-versioning --bucket "$bucket" --expected-bucket-owner "$account_id" \
    --query Status --output text | grep -x Enabled
done
```

Espere duas respostas `Enabled`. Se uma consulta falhar, confira a conta, o nome e as permissões antes de continuar. Preserve o backend de instalações anteriores. [Migração de state](../foundation/stacks/README.md#migrar-um-hub-existente-com-state-local)

## 2. Provisionar a base do Hub

`init` conecta o [backend S3](../foundation/stacks/platform-hub/backend.tf) e carrega os providers fixados; `validate` confere a configuração; `plan` mostra o que será criado antes de alterar a AWS.

<!-- make:up -->
```bash
cd foundation/stacks/platform-hub
terraform init -lockfile=readonly -backend-config="bucket=$state_bucket"
terraform validate
terraform plan
```

Revisar conta, região, custo e alterações. O plano inicial deve incluir seis subnets privadas, três subnets públicas para o ALB opcional, NAT Gateway regional, Internet Gateway, endpoint gateway S3, EKS Auto Mode, capability Argo CD e associação `AmazonEKSClusterAdminPolicy` quando a capability estiver habilitada. Conferir que `compute_config` inclui os NodePools e a role IAM dos nós. Confira o endpoint privado ativo e o CIDR público escolhido para o lab.

`apply` recalcula e apresenta o plano para confirmação. Só confirme se ele corresponder ao revisado. O `cd` volta à raiz para os próximos comandos.

<!-- make:up -->
```bash
terraform apply
cd ../../..
```

Revisar o plano apresentado pelo `apply` e confirmar apenas se as alterações corresponderem ao que foi aprovado. Aguardar a mensagem `Apply complete!` antes de verificar o EKS e o Argo CD.

Em caso de falha parcial, corrigir a causa e gerar um novo plano a partir do mesmo backend. Se o S3 retornar `NoSuchKey` logo após habilitar o versionamento, aguardar a propagação antes de repetir a operação. [Versionamento do S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)

## 3. Verificar EKS e Argo CD

**Retomada após o apply.** Se o Terraform exibiu `Apply complete!`, comece aqui na raiz do monorepo com a sessão SSO ativa. Para completar o registro, siga também a seção 4. `update-kubeconfig` registra o contexto local, `describe-cluster` mostra ARN e acesso de rede e `/readyz` confirma que o terminal alcança a API.

<!-- make:up -->
```bash
export AWS_PROFILE=platform-hub
export AWS_REGION=us-east-1
bash labs/preflight.sh --identity
aws eks update-kubeconfig --name platform-hub --profile platform-hub
hub_arn="$(aws eks describe-cluster --name platform-hub --query cluster.arn --output text)"
aws eks describe-cluster --name platform-hub \
  --query 'cluster.resourcesVpcConfig.{Publico:endpointPublicAccess,Privado:endpointPrivateAccess,CIDRs:publicAccessCidrs}'
kubectl --context "$hub_arn" get --raw=/readyz --request-timeout=15s || (
  echo 'Confira a conectividade e os CIDRs na seção 3 da Etapa 01. Retome aqui após corrigir o acesso.' >&2
  exit 1
)
```

Aguarde a resposta `ok` antes de continuar. Se houver timeout, confira o diagnóstico abaixo. Com a API acessível, o loop espera a capability ficar `ACTIVE`; as consultas seguintes mostram NodePools, nós e a URL do Argo CD.

<!-- make:up -->
```bash
for attempt in {1..60}; do
  capability_status="$(aws eks describe-capability --cluster-name platform-hub --capability-name argocd --query capability.status --output text)"
  [[ "$capability_status" == ACTIVE ]] && break
  sleep 10
done
test "$capability_status" = ACTIVE
kubectl --context "${hub_arn:?}" get nodepools
kubectl --context "${hub_arn:?}" get nodes
aws eks describe-capability \
  --cluster-name platform-hub --capability-name argocd \
  --query 'capability.{Status:status,Issues:health.issues,URL:configuration.argoCd.serverUrl}'
```

A API deve responder ao `kubectl`. Os NodePools podem aparecer com zero nós até haver Pods para agendar. A capability deve ficar `ACTIVE`. Em caso de `i/o timeout`, confira os endpoints e CIDRs exibidos acima, eventuais overrides em `hub.auto.tfvars`, VPN, DNS, proxy e saída TCP 443. Para `Unauthorized`, confira SSO e Access Entry. [Diagnóstico do EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-troubleshoot.html)

## 4. Configurar o Argo CD central

Com a capability em `ACTIVE`, conferir a autorização da identidade gerenciada. A Access Entry é criada pela AWS; o Terraform associa a política administrativa exclusivamente ao Hub descartável.

<!-- make:up -->
```bash
argo_role_arn="$(aws eks describe-capability \
  --cluster-name platform-hub --capability-name argocd \
  --query 'capability.roleArn' --output text)"
aws eks list-associated-access-policies \
  --cluster-name platform-hub --principal-arn "$argo_role_arn"
test "$(aws eks list-associated-access-policies --cluster-name platform-hub --principal-arn "$argo_role_arn" --query 'length(associatedAccessPolicies[?ends_with(policyArn, `/AmazonEKSClusterAdminPolicy`) && accessScope.type==`cluster`])' --output text)" = 1
```

Confirmar a presença de `AmazonEKSClusterAdminPolicy` com escopo cluster antes de continuar. O grupo ADMIN do IAM Identity Center controla o acesso humano; não criar RBAC Kubernetes adicional para a capability.

**Registrar o Hub.** O [manifest de registro](../workflow-plane/argocd/hub/bootstrap/cluster.yaml) declara um Secret de cluster do Argo CD. O `sed` preenche o marcador `HUB_EKS_ARN` com o ARN descoberto na seção anterior. Conferir os cadastros existentes antes de aplicar; o nome canônico é `platform-hub`. Se houver outro Secret para o mesmo ARN, interromper e revisar a migração do cadastro antes de continuar. Não duplicar o destino.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get secrets -l argocd.argoproj.io/secret-type=cluster
duplicates="$(kubectl --context "${hub_arn:?}" -n argocd get secrets -l argocd.argoproj.io/secret-type=cluster -o json | jq -r --arg arn "$hub_arn" '[.items[] | select(.metadata.name != "platform-hub" and ((.data.server // "") | @base64d) == $arn)] | length')"
test "$duplicates" = 0
sed "s|HUB_EKS_ARN|${hub_arn:?}|g" workflow-plane/argocd/hub/bootstrap/cluster.yaml | kubectl --context "${hub_arn:?}" apply -f -
```

**Criar os projetos e namespaces.** Os manifests de [namespaces](../workflow-plane/argocd/hub/bootstrap/namespaces.yaml) e [projetos](../workflow-plane/argocd/hub/bootstrap/projects.yaml) declaram os quatro AppProjects organizacionais restritos ao destino do Hub, além do namespace `platform-system`. O destino usa o ARN do Hub verificado.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" apply -f workflow-plane/argocd/hub/bootstrap/namespaces.yaml
sed "s|HUB_EKS_ARN|${hub_arn:?}|g" workflow-plane/argocd/hub/bootstrap/projects.yaml | kubectl --context "$hub_arn" apply -f -
```

**Configurar a saúde do IaCStack e o cache do Argo CD.** O modo `resource.respectRBAC: normal` evita que tipos sem permissão de leitura bloqueiem o cache do Management na Etapa 16. Este Hub usa a capability gerenciada de Argo CD do EKS, não Helm. O [ConfigMap](../workflow-plane/argocd/hub/bootstrap/argocd-cm.yaml) declara a regra que o Argo CD usa para exibir drift pendente. O label identifica o ConfigMap para a capability. O apply do lado do servidor usa um gerenciador próprio para não reescrever outras chaves; se houver conflito, revise o dono da chave sem forçar a substituição. Nenhum ajuste no controller é necessário. [Configuração oficial da capability](https://docs.aws.amazon.com/eks/latest/userguide/argocd-configure-settings.html)

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" apply --server-side --field-manager=platform-poc-bootstrap \
  -f workflow-plane/argocd/hub/bootstrap/argocd-cm.yaml
```

**Conferir a configuração.** O último bloco lê o ARN registrado, lista os projetos e confirma que o namespace existe.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get secret platform-hub -o jsonpath='{.data.server}' | base64 --decode
printf '\n'
kubectl --context "${hub_arn:?}" -n argocd get appprojects
kubectl --context "${hub_arn:?}" get namespace platform-system
```

O ARN exibido deve corresponder a `$hub_arn`. Conferir os projetos `control-plane`, `workflow-plane`, `data-plane` e `observability-plane`. Abrir a URL da capability, entrar com IAM Identity Center e confirmar o Hub em **Settings → Clusters**.

## Resultado esperado

O Hub existe, a API responde e o Argo CD central está ativo com o próprio Hub registrado como destino. Ainda não instalamos Argo Workflows nem criamos a Spoke. O [Lab 02](02-argo-workflows.md) usa esse destino para instalar o motor de workflows.

## Desmontar o Hub

Para desmontar apenas o ambiente construído na Etapa 01, seguir o [teardown do Hub](../workflow-plane/argocd/hub/teardown.md) antes de destruir a Foundation. Se etapas posteriores já foram executadas, limpar seus recursos e finalizar suas reconciliações primeiro. Preservar o backend S3 para a próxima montagem.

## O que observar

Para validar o Argo CD manualmente, siga o [procedimento de primeiro sync](apoio/primeiro-sync-argo-cd.md). Veja também [contexto e diagnóstico do Hub](apoio/hub.md).

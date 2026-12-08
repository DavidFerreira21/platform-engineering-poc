# Etapa 01 — Bootstrap do Hub EKS Auto Mode na conta de plataforma

[← Guias das etapas](README.md) · [Arquitetura](../docs/architecture.md) · [Roteiro](../docs/learning-roadmap.md)

## Requisitos

Concluir a [preparação da estação e do ambiente](00-prerequisites.md) antes de iniciar. O preflight verifica as ferramentas e o cadastro antes de qualquer criação AWS.

- Uma conta AWS para a plataforma e acesso administrativo autorizado para o bootstrap. Use uma role via IAM Identity Center com as permissões necessárias para provisionar a stack e acessar o cluster.
- Uma instância do IAM Identity Center configurada, com a região primária e o ID do grupo autorizado a entrar no Argo CD.
- Checkout do repositório e **Terraform 1.10 ou superior**, **AWS CLI v2**, Bash, Python 3 com PyYAML, jq e **kubectl** instalados na máquina.
- Conectividade à API do Hub a partir do terminal.

## Objetivo

Provisionar a base do Hub `platform-hub` na conta de plataforma, configurar o Argo CD central e confirmar que o operador consegue acessar a API Kubernetes. A Etapa 02 usa essa base para validar a entrega pelo Argo CD.

## O que será feito

1. **Preparar o Platform Hub.** Configurar o perfil AWS `platform-hub` com IAM Identity Center, conferir a conta com STS e preparar o bucket S3 dedicado a state antes de inicializar o Terraform e informar o bucket ao backend.
2. **Provisionar a base da plataforma.** A stack [`platform-hub`](../foundation/stacks/platform-hub/main.tf) é o código Terraform que combina a rede padronizada, o cluster EKS em Auto Mode e a EKS Capability for Argo CD. Gerar o plano, revisar as alterações e aplicar depois da aprovação.
3. **Verificar a infraestrutura criada.** Atualizar o kubeconfig, testar o acesso à API Kubernetes e conferir o estado dos NodePools e da capability Argo CD.
4. **Configurar o Argo CD central.** Registrar o Hub por ARN e criar os quatro AppProjects e namespaces compartilhados.
5. **Exercitar o cluster.** Rodar um workload descartável para verificar o agendamento do Pod, o download da imagem, a resolução DNS e a saída HTTP. Remover o Pod de teste ao terminar.

## Por que fizemos assim

Como este é o primeiro cluster da POC, executamos o Terraform na máquina do operador com a sessão temporária do IAM Identity Center. O bucket S3 guarda o state da rede, do EKS e da capability desde o primeiro apply. O versionamento preserva o histórico e o lockfile protege contra gravações concorrentes. Depois do bootstrap, os componentes da plataforma rodam na AWS. As execuções do IaCStack terão um bucket central separado, na conta de plataforma, com chaves segregadas por destino e stack. [Roteiro da Etapa 12](../docs/learning-roadmap.md#etapa-12--identidade-do-executor-e-state)

A VPC do Hub tem três subnets privadas de aplicação e três de database, uma de cada por AZ. O NAT Gateway regional dá saída às subnets de aplicação pelo Internet Gateway. As subnets de database mantêm a rota local. Há também três subnets públicas, uma por AZ, dedicadas ao NLB do Lab 03 e marcadas para descoberta pelo EKS Auto Mode. Elas têm rota direta ao Internet Gateway, mas não atribuem IP público automaticamente. Os nós e endpoints do EKS continuam nas subnets privadas de aplicação. O EKS Auto Mode usa as subnets de aplicação e os NodePools gerenciados `system` e `general-purpose`. [Módulo Network](../foundation/modules/network/main.tf) · [Módulo EKS](../foundation/modules/eks/main.tf)

Durante o bootstrap, o operador pode usar o endpoint público da API, restrito ao IP de saída do seu terminal. O endpoint privado atende ao tráfego interno. A Access Entry dá à role SSO autorizada as permissões Kubernetes. O Argo CD gerenciado tem URL própria e usa o IAM Identity Center da organização para o login.

## 1. Preparar a sessão e o bucket de state

Configurar o perfil uma vez com `aws configure sso --profile platform-hub`, selecionando a conta da plataforma e a role autorizada. Para cada sessão, fazer login e manter os comandos do guia no mesmo terminal. O lab usa `us-east-1` por padrão.

<!-- make:up -->
```bash
bash labs/preflight.sh --before 01
aws sso login --profile platform-hub
bash labs/preflight.sh --identity || exit 1

region="${HUB_REGION:-us-east-1}"
account_id="$(aws --profile platform-hub --region "$region" --no-cli-pager sts get-caller-identity --query Account --output text)"
state_bucket="platform-hub-tfstate-${account_id}-${region}"
test -f foundation/stacks/platform-hub/hub.auto.tfvars || { echo "Prepare hub.auto.tfvars conforme o guia." >&2; exit 1; }

printf 'Conta: %s\nRegião: %s\nBucket: %s\n' "$account_id" "$region" "$state_bucket"
aws --profile platform-hub --region "$region" --no-cli-pager ec2 describe-availability-zones \
  --filters Name=state,Values=available Name=zone-type,Values=availability-zone \
  --query 'AvailabilityZones[].ZoneName' --output table
```

Conferir a conta, a região e o custo antes de criar o bucket. O bloco abaixo reutiliza o bucket existente após conferir o proprietário; falhas de acesso interrompem a instalação. Se o Hub já tiver state local, seguir a [migração](../foundation/stacks/README.md#migrar-um-hub-existente-com-state-local) antes de substituir a configuração anterior.

<!-- make:up -->
```bash
(
  set -e
  [[ "$account_id" =~ ^[0-9]{12}$ ]]
  create_region=()
  if [[ "$region" != us-east-1 ]]; then
    create_region=(--create-bucket-configuration "LocationConstraint=$region")
  fi
  if result="$(aws --profile platform-hub --region "$region" --no-cli-pager s3api head-bucket --bucket "$state_bucket" --expected-bucket-owner "$account_id" 2>&1)"; then
    printf "Reutilizando %s\n" "$state_bucket"
  elif [[ "$result" == *"(404)"* || "$result" == *NotFound* ]]; then
    aws --profile platform-hub --region "$region" --no-cli-pager s3api create-bucket --bucket "$state_bucket" \
      --object-ownership BucketOwnerEnforced "${create_region[@]}"
  else
    printf "%s\n" "$result" >&2; exit 1
  fi
)
```

Configurar os controles do bucket recém-criado. Se a sessão expirar antes de terminar, renovar o login e repetir este bloco.

<!-- make:up -->
```bash
(
  set -e
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-public-access-block --bucket "$state_bucket" \
    --expected-bucket-owner "$account_id" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-bucket-versioning --bucket "$state_bucket" \
    --expected-bucket-owner "$account_id" --versioning-configuration Status=Enabled
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-bucket-policy --bucket "$state_bucket" \
    --expected-bucket-owner "$account_id" --policy "$(cat <<EOF_POLICY
{"Version":"2012-10-17","Statement":[{"Sid":"DenyInsecureTransport","Effect":"Deny","Principal":"*","Action":"s3:*","Resource":["arn:aws:s3:::$state_bucket","arn:aws:s3:::$state_bucket/*"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}}]}
EOF_POLICY
)"
)
```

O backend versionado já define o profile `platform-hub`, a chave do state, a criptografia e o locking. O Account ID é obtido automaticamente via STS apenas para identificar a conta e derivar o nome globalmente único do bucket. Não é necessário informá-lo ao Terraform.

A partir da raiz do repositório, verificar o bucket e entrar na stack:

<!-- make:up -->
```bash
aws --profile platform-hub --region "$region" --no-cli-pager s3api head-bucket --bucket "$state_bucket" --expected-bucket-owner "$account_id" &&
cd foundation/stacks/platform-hub &&
export TF_VAR_region="$region"
test ! -f backend_override.tf || { echo "Siga a migração de backend antes de continuar." >&2; exit 1; }
```

Se existir um `backend_override.tf` de uma instalação anterior, seguir o procedimento de [migração ou reconfiguração](../foundation/stacks/README.md#migrar-um-hub-existente-com-state-local) antes de inicializar. Não trocar o backend de um Hub existente sem conferir seu state.

Reutilizar o `hub.auto.tfvars` com o IAM Identity Center e, se necessário, o CIDR autorizado para a API. O provider restringe a conta ao cadastro common.yaml; account_id é opcional para conferência adicional. A região deve coincidir com o cadastro. Remover valores antigos de conta ou região caso não correspondam à sessão atual. Em um checkout novo, usar o [exemplo de entradas](../foundation/stacks/platform-hub/hub.tfvars.example). O arquivo local hub.auto.tfvars deve estar preparado antes de começar. A stack já tem defaults de rede e AZs para `us-east-1`. Para outra região, atualizar o cadastro comum e ajustar também as AZs.

## 2. Provisionar a base do Hub

Na pasta `foundation/stacks/platform-hub`, inicializar o Terraform, validar a configuração e gerar o plano.

<!-- make:up -->
```bash
terraform init -lockfile=readonly -backend-config="bucket=$state_bucket" -backend-config="region=$region"
terraform validate
terraform plan
```

Revisar conta, região, custo e alterações. O plano inicial deve incluir seis subnets privadas, três subnets públicas para o NLB, NAT Gateway regional, Internet Gateway, endpoint gateway S3, EKS Auto Mode, capability Argo CD e associação `AmazonEKSClusterAdminPolicy` quando a capability estiver habilitada. Conferir que `compute_config` inclui os NodePools e a role IAM dos nós. Se habilitado, o acesso público deve mostrar apenas os CIDRs autorizados.

Após aprovar a operação, executar na mesma pasta.

<!-- make:up -->
```bash
terraform apply
```

Revisar o plano apresentado pelo `apply` e confirmar apenas se as alterações corresponderem ao que foi aprovado. Aguardar a mensagem `Apply complete!` antes de verificar o EKS e o Argo CD.

Em caso de falha parcial, corrigir a causa e gerar um novo plano a partir do mesmo backend. Se o S3 retornar `NoSuchKey` logo após habilitar o versionamento, aguardar a propagação antes de repetir a operação. [Versionamento do S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)

## 2.1 Preparar o bucket central do IaCStack

Ainda no diretório da stack do Hub, conferir a conta e região e resolver o bucket e a retenção pelo cadastro comum. O bucket fica fora do lifecycle da Foundation; a stack cria as roles TerraformClient e TerraformExecution-platform-hub e a associação EKS Pod Identity para a ServiceAccount iacstack-executor em argo-workflows.

<!-- make:up -->
```bash
(
  set -euo pipefail
  test "$(aws --profile platform-hub --region "$region" --no-cli-pager sts get-caller-identity --query Account --output text)" = "$account_id"
  stack_bucket="$(terraform output -raw terraformstack_bucket)"
  retention="$(terraform output -raw terraformstack_artifact_retention_days)"
  [[ "$stack_bucket" == "terraformstack-tfstate-$account_id-$region" ]]
  [[ "$retention" =~ ^[0-9]+$ && "$retention" -ge 7 ]]
  if result="$(aws --profile platform-hub --region "$region" --no-cli-pager s3api head-bucket --bucket "$stack_bucket" --expected-bucket-owner "$account_id" 2>&1)"; then
    printf 'Reutilizando %s\n' "$stack_bucket"
  elif [[ "$result" == *"(404)"* || "$result" == *NotFound* ]]; then
    args=()
    if [[ "$region" != us-east-1 ]]; then
      args=(--create-bucket-configuration "LocationConstraint=$region")
    fi
    aws --profile platform-hub --region "$region" --no-cli-pager s3api create-bucket --bucket "$stack_bucket" --object-ownership BucketOwnerEnforced "${args[@]}"
  else
    printf '%s\n' "$result" >&2
    exit 1
  fi
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-bucket-ownership-controls --bucket "$stack_bucket" --expected-bucket-owner "$account_id" --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-public-access-block --bucket "$stack_bucket" --expected-bucket-owner "$account_id" --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-bucket-versioning --bucket "$stack_bucket" --expected-bucket-owner "$account_id" --versioning-configuration Status=Enabled
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-bucket-encryption --bucket "$stack_bucket" --expected-bucket-owner "$account_id" --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-bucket-policy --bucket "$stack_bucket" --expected-bucket-owner "$account_id" --policy "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"DenyInsecureTransport\",\"Effect\":\"Deny\",\"Principal\":\"*\",\"Action\":\"s3:*\",\"Resource\":[\"arn:aws:s3:::$stack_bucket\",\"arn:aws:s3:::$stack_bucket/*\"],\"Condition\":{\"Bool\":{\"aws:SecureTransport\":\"false\"}}}]}"
  aws --profile platform-hub --region "$region" --no-cli-pager s3api put-bucket-lifecycle-configuration --bucket "$stack_bucket" --expected-bucket-owner "$account_id" --lifecycle-configuration "{\"Rules\":[{\"ID\":\"expire-artifacts\",\"Status\":\"Enabled\",\"Filter\":{\"Prefix\":\"artifacts/\"},\"Expiration\":{\"Days\":$retention},\"NoncurrentVersionExpiration\":{\"NoncurrentDays\":$retention},\"AbortIncompleteMultipartUpload\":{\"DaysAfterInitiation\":1}},{\"ID\":\"remove-artifact-delete-markers\",\"Status\":\"Enabled\",\"Filter\":{\"Prefix\":\"artifacts/\"},\"Expiration\":{\"ExpiredObjectDeleteMarker\":true}}]}"
  aws --profile platform-hub --region "$region" --no-cli-pager s3api get-bucket-versioning --bucket "$stack_bucket" --expected-bucket-owner "$account_id"
  aws --profile platform-hub --region "$region" --no-cli-pager s3api get-bucket-lifecycle-configuration --bucket "$stack_bucket" --expected-bucket-owner "$account_id"
)
```

Usar este procedimento somente para o bucket dedicado da POC, após revisar eventuais políticas existentes. A expiração é restrita a artifacts/; nunca aplicar expiração ao prefixo backend/. Não armazenar credenciais no Git. Preservar ambos os buckets no teardown normal. O bucket central é preparado antes do Lab 05; não é necessário instalar um CSI para o Simulator.

## 3. Verificar EKS e Argo CD

Atualizar o kubeconfig e consultar a API do Hub, os NodePools e a capability:

A partir do diretório da stack usado na seção anterior, retornar à raiz do monorepo. O profile `platform-hub` atualiza o kubeconfig e fornece o ARN usado no contexto do `kubectl`.

<!-- make:up -->
```bash
cd ../../..
aws --profile platform-hub --region "$region" --no-cli-pager eks update-kubeconfig --name platform-hub
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
for attempt in {1..60}; do
  capability_status="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-capability --cluster-name platform-hub --capability-name argocd --query capability.status --output text)"
  [[ "$capability_status" == ACTIVE ]] && break
  sleep 10
done
test "$capability_status" = ACTIVE
kubectl --context "${hub_arn:?}" get nodepools
kubectl --context "${hub_arn:?}" get nodes
aws --profile platform-hub --region "$region" --no-cli-pager eks describe-capability \
  --cluster-name platform-hub --capability-name argocd \
  --query 'capability.{Status:status,Issues:health.issues,URL:configuration.argoCd.serverUrl}'
```

A API deve responder ao `kubectl`. Os NodePools podem aparecer com zero nós até haver Pods para agendar. A capability deve ficar `ACTIVE`. Se o `kubectl` expirar pelo WSL, verificar o IP de saída e a lista `api_public_access_cidrs`; se retornar `Unauthorized`, conferir a sessão SSO e a Access Entry. [Diagnóstico do EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-troubleshoot.html)

## 4. Configurar o Argo CD central

Com a capability em `ACTIVE`, conferir a autorização da identidade gerenciada. A Access Entry é criada pela AWS; o Terraform associa a política administrativa exclusivamente ao Hub descartável.

<!-- make:up -->
```bash
argo_role_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-capability \
  --cluster-name platform-hub --capability-name argocd \
  --query 'capability.roleArn' --output text)"
aws --profile platform-hub --region "$region" --no-cli-pager eks list-associated-access-policies \
  --cluster-name platform-hub --principal-arn "$argo_role_arn"
test "$(aws --profile platform-hub --region "$region" --no-cli-pager eks list-associated-access-policies --cluster-name platform-hub --principal-arn "$argo_role_arn" --query 'length(associatedAccessPolicies[?ends_with(policyArn, `/AmazonEKSClusterAdminPolicy`) && accessScope.type==`cluster`])' --output text)" = 1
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

**Criar os projetos e namespaces.** Os manifests de [namespaces](../workflow-plane/argocd/hub/bootstrap/namespaces.yaml) e [projetos](../workflow-plane/argocd/hub/bootstrap/projects.yaml) declaram os quatro AppProjects organizacionais com permissões abertas para esta POC, além dos namespaces `platform-system` e `crossplane-system`. Não há parâmetros específicos da conta nesses manifests.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" apply -f workflow-plane/argocd/hub/bootstrap/namespaces.yaml
kubectl --context "${hub_arn:?}" apply -f workflow-plane/argocd/hub/bootstrap/projects.yaml
```

**Configurar a saúde do IaCStack.** Este Hub usa a capability gerenciada de Argo CD do EKS, não Helm. O [ConfigMap](../workflow-plane/argocd/hub/bootstrap/argocd-cm.yaml) declara a regra que o Argo CD usa para exibir drift pendente. O label identifica o ConfigMap para a capability. O apply do lado do servidor usa um gerenciador próprio para não reescrever outras chaves; se houver conflito, revise o dono da chave sem forçar a substituição. Nenhum ajuste no controller é necessário. [Configuração oficial da capability](https://docs.aws.amazon.com/eks/latest/userguide/argocd-configure-settings.html)

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" apply --server-side --field-manager=platform-poc-bootstrap \
  -f workflow-plane/argocd/hub/bootstrap/argocd-cm.yaml
```

**Conferir a configuração.**

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get secret platform-hub -o jsonpath='{.data.server}' | base64 --decode
printf '\n'
kubectl --context "${hub_arn:?}" -n argocd get appprojects
kubectl --context "${hub_arn:?}" get namespace platform-system crossplane-system
```

O ARN exibido deve corresponder a `$hub_arn`. Conferir os projetos `control-plane`, `workflow-plane`, `data-plane` e `observability-plane`. Abrir a URL da capability, entrar com IAM Identity Center e confirmar o Hub em **Settings → Clusters**. A Etapa 02 exercita o primeiro sync sem modificar essa base compartilhada.

## 5. Exercitar o primeiro workload

Com o Hub e o contexto conferidos, criar um Pod descartável para testar que a imagem é baixada, que o Pod é agendado e que o DNS do cluster e a saída HTTP funcionam:

```bash
kubectl --context "${hub_arn:?}" -n default run hub-network-smoke --image=busybox:1.37.0 --restart=Never --command -- \
  sh -ec 'nslookup kubernetes.default.svc.cluster.local; wget -q -O /dev/null http://example.com'
kubectl --context "${hub_arn:?}" -n default wait --for=jsonpath='{.status.phase}'=Succeeded pod/hub-network-smoke --timeout=8m
kubectl --context "${hub_arn:?}" -n default logs hub-network-smoke
kubectl --context "${hub_arn:?}" get nodes
```

Se o Pod ficar em `Pending`, consultar `kubectl --context "${hub_arn:?}" -n default describe pod hub-network-smoke` e `kubectl --context "${hub_arn:?}" get nodeclaims`. Se o teste falhar depois de agendado, conferir os logs do Pod. Ao terminar, remover apenas o Pod de teste:

```bash
kubectl --context "${hub_arn:?}" -n default delete pod hub-network-smoke --ignore-not-found
```

## Desmontar o Hub

Para desmontar apenas o ambiente construído nas Etapas 01–02, seguir o [teardown do Hub](../workflow-plane/argocd/hub/teardown.md) antes de destruir a Foundation. Se etapas posteriores já foram executadas, limpar seus recursos e finalizar suas reconciliações primeiro. Preservar o backend S3 para a próxima montagem.

## O que observar

- A stack registra a infraestrutura na chave do Hub no S3 e usa locking entre execuções.
- O operador consulta a API Kubernetes a partir do WSL. Os dois NodePools aparecem em `Ready`.
- O workload de teste provoca a criação de um nó e termina com sucesso após as consultas de DNS e HTTP.
- A capability Argo CD aparece `ACTIVE`, tem a política administrativa associada e fornece a URL de acesso.
- O Hub está registrado por ARN e os quatro AppProjects e namespaces compartilhados estão disponíveis.

Com o backend anterior, foram confirmados o acesso pelo WSL, os dois NodePools em `Ready` e a capability `ACTIVE` sem alertas. Em 28/11/2026, repetimos o bootstrap e o Pod de teste terminou em `Succeeded`, confirmando provisionamento do nó, download da imagem, DNS e saída HTTP. A primeira consulta ao log retornou erro TLS do kubelet. As consultas de log funcionaram durante o [smoke test de Argo Workflows](03-argo-workflows.md#evidência-no-hub-eks). [Etapa 02 — Primeiro sync no Argo CD](02-argocd-central.md)

O procedimento atual prepara o bucket antes do bootstrap. A migração de um state existente para o S3 tem verificação própria.

O bootstrap declarativo do Argo CD e a política administrativa precisam de novo aceite em um Hub limpo; as evidências anteriores não comprovam esta revisão.

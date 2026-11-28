# Etapa 01 — Bootstrap do Hub EKS Auto Mode na conta de plataforma

[← Guias das etapas](README.md) · [Arquitetura](../docs/architecture.md) · [Roteiro](../docs/learning-roadmap.md)

## Requisitos

- Uma conta AWS para a plataforma e acesso administrativo autorizado para o bootstrap. Use uma role via IAM Identity Center com as permissões necessárias para provisionar a stack e acessar o cluster.
- Uma instância do IAM Identity Center configurada, com a região primária e o ID do grupo autorizado a entrar no Argo CD.
- Checkout do repositório e **Terraform 1.10 ou superior**, **AWS CLI v2**, Bash e **kubectl** instalados na máquina.
- Conectividade à API do Hub a partir do terminal.

## Objetivo

Provisionar a base do Hub `platform-hub` na conta de plataforma e confirmar que o operador consegue acessar a API Kubernetes. A Etapa 02 usa essa base para validar a entrega pelo Argo CD.

## O que será feito

1. **Preparar o Platform Hub.** Configurar o perfil AWS `platform-hub` com IAM Identity Center, conferir a conta com STS e preparar o bucket S3 dedicado a state antes de inicializar o Terraform e gerar a configuração local do backend.
2. **Provisionar a base da plataforma.** A stack [`platform-hub`](../foundation/stacks/platform-hub/main.tf) é o código Terraform que combina a rede padronizada, o cluster EKS em Auto Mode e a EKS Capability for Argo CD. Gerar o plano, revisar as alterações e aplicar depois da aprovação.
3. **Verificar a infraestrutura criada.** Atualizar o kubeconfig, testar o acesso à API Kubernetes e conferir o estado dos NodePools e da capability Argo CD.
4. **Exercitar o cluster.** Rodar um workload descartável para verificar o agendamento do Pod, o download da imagem, a resolução DNS e a saída HTTP. Remover o Pod de teste ao terminar.

## Por que fizemos assim

Como este é o primeiro cluster da POC, executamos o Terraform na máquina do operador com a sessão temporária do IAM Identity Center. O bucket S3 guarda o state da rede, do EKS e da capability desde o primeiro apply. O versionamento preserva o histórico e o lockfile protege contra gravações concorrentes. Depois do bootstrap, os componentes da plataforma rodam na AWS. As execuções do TerraformStack terão backends próprios por destino, com chaves segregadas por stack. [Roteiro da Etapa 12](../docs/learning-roadmap.md#etapa-12--identidade-do-executor-e-state)

A VPC do Hub tem três subnets privadas de aplicação e três de database, uma de cada por AZ. O NAT Gateway regional dá saída às subnets de aplicação pelo Internet Gateway. As subnets de database mantêm a rota local. O EKS Auto Mode usa as subnets de aplicação e os NodePools gerenciados `system` e `general-purpose`. [Módulo Network](../foundation/modules/network/main.tf) · [Módulo EKS](../foundation/modules/eks/main.tf)

Durante o bootstrap, o operador pode usar o endpoint público da API, restrito ao IP de saída do seu terminal. O endpoint privado atende ao tráfego interno. A Access Entry dá à role SSO autorizada as permissões Kubernetes. O Argo CD gerenciado tem URL própria e usa o IAM Identity Center da organização para o login.

## 1. Preparar a sessão e o bucket de state

Configurar o perfil uma vez com `aws configure sso --profile platform-hub`, selecionando a conta da plataforma e a role autorizada. Para cada sessão, fazer login e manter os comandos do guia no mesmo terminal. O lab usa `us-east-1` por padrão.

```bash
aws sso login --profile platform-hub

region=us-east-1
aws_hub() { aws --profile platform-hub --region "$region" --no-cli-pager "$@"; }
account_id="$(aws_hub sts get-caller-identity --query Account --output text)"
state_bucket="platform-hub-tfstate-${account_id}-${region}"

printf 'Conta: %s\nRegião: %s\nBucket: %s\n' "$account_id" "$region" "$state_bucket"
aws_hub ec2 describe-availability-zones \
  --filters Name=state,Values=available Name=zone-type,Values=availability-zone \
  --query 'AvailabilityZones[].ZoneName' --output table
```

Conferir a conta, a região e o custo antes de criar o bucket. Para reutilizar um bucket já preparado, seguir para a configuração do backend. Se o Hub já tiver state local, seguir a [migração](../foundation/stacks/README.md#migrar-um-hub-existente-com-state-local) antes de substituir a configuração anterior.

```bash
(
  set -e
  [[ "$account_id" =~ ^[0-9]{12}$ ]]
  create_region=()
  if [[ "$region" != us-east-1 ]]; then
    create_region=(--create-bucket-configuration "LocationConstraint=$region")
  fi
  aws_hub s3api create-bucket --bucket "$state_bucket" \
    --object-ownership BucketOwnerEnforced "${create_region[@]}"
)
```

Configurar os controles do bucket recém-criado. Se a sessão expirar antes de terminar, renovar o login e repetir este bloco.

```bash
(
  set -e
  aws_hub s3api put-public-access-block --bucket "$state_bucket" \
    --expected-bucket-owner "$account_id" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  aws_hub s3api put-bucket-versioning --bucket "$state_bucket" \
    --expected-bucket-owner "$account_id" --versioning-configuration Status=Enabled
  aws_hub s3api put-bucket-policy --bucket "$state_bucket" \
    --expected-bucket-owner "$account_id" --policy "$(cat <<EOF_POLICY
{"Version":"2012-10-17","Statement":[{"Sid":"DenyInsecureTransport","Effect":"Deny","Principal":"*","Action":"s3:*","Resource":["arn:aws:s3:::$state_bucket","arn:aws:s3:::$state_bucket/*"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}}]}
EOF_POLICY
)"
)
```

A configuração versionada define o backend S3. A partir da raiz do repositório, gerar o `backend_override.tf`, ignorado pelo Git, com a conta e o bucket da sessão. O Terraform carrega o arquivo automaticamente. Prosseguir depois que o comando concluir com sucesso.

```bash
cd foundation/stacks/platform-hub &&
aws_hub s3api head-bucket --bucket "$state_bucket" --expected-bucket-owner "$account_id" &&
cat > backend_override.tf <<EOF_BACKEND && export TF_VAR_region="$region" TF_VAR_account_id="$account_id"
terraform {
  backend "s3" {
    bucket              = "$state_bucket"
    region              = "$region"
    profile             = "platform-hub"
    key                 = "platform/hub/terraform.tfstate"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = ["$account_id"]
  }
}
EOF_BACKEND
```

Reutilizar o `hub.auto.tfvars` com o IAM Identity Center e, se necessário, o CIDR autorizado para a API. Se houver `account_id` ou `region` de uma configuração anterior, remover essas entradas para usar os valores obtidos no terminal. Em um checkout novo, usar o [exemplo de entradas](../foundation/stacks/platform-hub/hub.tfvars.example). A stack já tem defaults de rede e AZs para `us-east-1`. Para outra região, ajustar também as AZs.

## 2. Provisionar a base do Hub

Na pasta `foundation/stacks/platform-hub`, inicializar o Terraform, validar a configuração e gerar o plano.

```bash
terraform init
terraform validate
terraform plan
```

Revisar conta, região, custo e alterações. O plano inicial deve incluir seis subnets privadas, NAT Gateway regional, Internet Gateway, endpoint gateway S3, EKS Auto Mode e capability Argo CD. Conferir que `compute_config` inclui os NodePools e a role IAM dos nós. Se habilitado, o acesso público deve mostrar apenas os CIDRs autorizados.

Após aprovar a operação, executar na mesma pasta.

```bash
terraform apply
```

Revisar o plano apresentado pelo `apply` e confirmar apenas se as alterações corresponderem ao que foi aprovado. Aguardar a mensagem `Apply complete!` antes de verificar o EKS e o Argo CD.

Em caso de falha parcial, corrigir a causa e gerar um novo plano a partir do mesmo backend. Se o S3 retornar `NoSuchKey` logo após habilitar o versionamento, aguardar a propagação antes de repetir a operação. [Versionamento do S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)

## 3. Verificar EKS e Argo CD

Atualizar o kubeconfig e consultar a API do Hub, os NodePools e a capability:

```bash
aws_hub eks update-kubeconfig --name platform-hub
hub_context="$(aws_hub eks describe-cluster \
  --name platform-hub --query 'cluster.arn' --output text)"
hub() { kubectl --context "$hub_context" "$@"; }

hub get --raw=/readyz
hub get nodepools
hub get nodes
aws_hub eks describe-capability \
  --cluster-name platform-hub --capability-name argocd \
  --query 'capability.{Status:status,Issues:health.issues,URL:configuration.argoCd.serverUrl}'
```

A API deve responder ao `kubectl`. Os NodePools podem aparecer com zero nós até haver Pods para agendar. A capability deve ficar `ACTIVE`. Se o `kubectl` expirar pelo WSL, verificar o IP de saída e a lista `api_public_access_cidrs`; se retornar `Unauthorized`, conferir a sessão SSO e a Access Entry. [Diagnóstico do EKS Auto Mode](https://docs.aws.amazon.com/eks/latest/userguide/auto-troubleshoot.html)

## 4. Exercitar o primeiro workload

Com o Hub e o contexto conferidos, criar um Pod descartável para testar que a imagem é baixada, que o Pod é agendado e que o DNS do cluster e a saída HTTP funcionam:

```bash
hub -n default run hub-network-smoke --image=busybox:1.37.0 --restart=Never --command -- \
  sh -ec 'nslookup kubernetes.default.svc.cluster.local; wget -q -O /dev/null http://example.com'
hub -n default wait --for=jsonpath='{.status.phase}'=Succeeded pod/hub-network-smoke --timeout=8m
hub -n default logs hub-network-smoke
hub get nodes
```

Se o Pod ficar em `Pending`, consultar `hub -n default describe pod hub-network-smoke` e `hub get nodeclaims`. Se o teste falhar depois de agendado, conferir os logs do Pod. Ao terminar, remover apenas o Pod de teste:

```bash
hub -n default delete pod hub-network-smoke --ignore-not-found
```

### Capacidade opcional com Graviton

O bootstrap usa os NodePools gerenciados. Para testar Graviton, o manifesto `lab-graviton` define um NodePool com `t4g.medium` On-Demand, arquitetura `arm64`, limite de 4 vCPUs e consolidação dos nós vazios. Manter pelo menos um NodePool gerenciado para que o EKS preserve a NodeClass `default` usada pelo perfil. O control plane, o NAT Gateway e o armazenamento têm cobranças próprias. [Manifesto do NodePool](../foundation/stacks/platform-hub/compute/lab-graviton.yaml) · [Instâncias suportadas](https://docs.aws.amazon.com/eks/latest/userguide/automode-learn-instances.html) · [NodePools gerenciados](https://docs.aws.amazon.com/eks/latest/userguide/set-builtin-node-pools.html)

No aceite desse perfil, usar um Pod descartável com imagem ARM64, seletor `karpenter.sh/nodepool: lab-graviton` e toleration `platform.example.io/lab-graviton=true:NoSchedule`. Conferir arquitetura e tipo do nó alocado. Antes de migrar componentes do Hub, confirmar suporte a ARM64 nas imagens, nos init containers e nos providers usados pelo Workflow. O primeiro ensaio do TerraformStack usou imagens `linux/amd64`. [Imagens do TerraformStack](05-terraformstack-runtime.md#imagens-e-armazenamento-no-hub-eks)

## O que observar

- A stack registra a infraestrutura na chave do Hub no S3 e usa locking entre execuções.
- O operador consulta a API Kubernetes a partir do WSL. Os dois NodePools aparecem em `Ready`.
- O workload de teste provoca a criação de um nó e termina com sucesso após as consultas de DNS e HTTP.
- A capability Argo CD aparece `ACTIVE` e fornece a URL de acesso.

Com o backend anterior, foram confirmados o acesso pelo WSL, os dois NodePools em `Ready` e a capability `ACTIVE` sem alertas. Em 28/11/2026, repetimos o bootstrap e o Pod de teste terminou em `Succeeded`, confirmando provisionamento do nó, download da imagem, DNS e saída HTTP. A primeira consulta ao log retornou erro TLS do kubelet. As consultas de log funcionaram durante o [smoke test de Argo Workflows](03-argo-workflows.md#evidência-no-hub-eks). [Etapa 02 — Primeiro sync no Argo CD](02-argocd-central.md)

O procedimento atual prepara o bucket antes do bootstrap. A migração de um state existente para o S3 tem verificação própria.

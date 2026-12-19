# Preparação da estação e do ambiente — antes do Lab 01

## Objetivo

Deixar a estação pronta para executar o Lab 01 na conta certa.

## O que será feito

No Ubuntu em WSL2, vamos instalar as ferramentas, configurar Git e AWS SSO e identificar os dois buckets de state. Só crie buckets se ainda não existirem. O Hub EKS fica para o Lab 01.

## 1. Preparar WSL2 e ferramentas

No PowerShell do Windows, se necessário:

```powershell
wsl --install -d Ubuntu
wsl --list --verbose
```

Confirmar versão 2 da distribuição. Reiniciar se solicitado. No Ubuntu, instalar as ferramentas de base:

```bash
sudo apt update
sudo apt install -y ca-certificates curl unzip gnupg jq git make python3 python3-yaml
```

AWS CLI v2: escolher o pacote Linux conforme a arquitetura, conferir a assinatura conforme a [documentação AWS](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) antes de executar o instalador.

```bash
case "$(uname -m)" in
  x86_64) aws_arch=x86_64 ;;
  aarch64) aws_arch=aarch64 ;;
  *) echo "Arquitetura não suportada"; exit 1 ;;
esac
tmp="$(mktemp -d)"
curl -fL "https://awscli.amazonaws.com/awscli-exe-linux-$aws_arch.zip" -o "$tmp/awscliv2.zip"
unzip -q "$tmp/awscliv2.zip" -d "$tmp"
# Após conferir a assinatura:
sudo "$tmp/aws/install"
rm -rf "$tmp"
aws --version
```

Para uma instalação existente, usar o procedimento de atualização da AWS CLI. Terraform 1.10+ da série 1.x, via repositório oficial [HashiCorp](https://developer.hashicorp.com/terraform/install):

```bash
curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
. /etc/os-release
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com ${UBUNTU_CODENAME:-$VERSION_CODENAME} main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update
sudo apt install -y terraform
terraform version
```

kubectl: instalar uma versão compatível com a versão Kubernetes selecionada para o Hub (diferença de no máximo uma versão minor). Exemplo para um Hub 1.35, usando o [repositório Kubernetes](https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/):

```bash
KUBECTL_MINOR=v1.35
sudo mkdir -p /etc/apt/keyrings
curl -fsSL "https://pkgs.k8s.io/core:/stable:/$KUBECTL_MINOR/deb/Release.key" | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/$KUBECTL_MINOR/deb/ /" | sudo tee /etc/apt/sources.list.d/kubernetes.list
sudo apt update
sudo apt install -y kubectl
kubectl version --client
```

**Helm** permite validar e renderizar localmente os charts de aplicação do [Lab 22](../22-uat-faturas.md). Siga as [instruções oficiais](https://helm.sh/docs/intro/install/) e confira com `helm version`. No deploy, quem renderiza é o Argo CD do Management; não instale os mesmos workloads diretamente por Helm.

## 2. Preparar o repositório para reprodução

O Argo CD e o IaCStack precisam ler a mesma revisão Git publicada. Para reproduzir a POC em outras contas, criar um fork do repositório pelo GitHub e cloná-lo. O origin deve apontar para a origem própria, não para o upstream. Usar main. O fork deve ser acessível ao Argo CD e ao executor; autenticação de repositórios privados ainda não faz parte destas etapas.

O assistente detecta origin automaticamente, incluindo remotes HTTPS e SSH no formato git@github.com. Não é necessário editar cada manifesto à mão, nem criar o fork por Makefile.

## 3. Configurar o ambiente

`preflight --tools` confere o que está instalado. `make configure` prepara o cadastro e as referências do lab; não provisiona o EKS.

```bash
bash labs/preflight.sh --tools
make configure
```

O assistente prepara o profile `platform-hub` com `aws configure sso` se necessário e usa STS para descobrir a conta de plataforma. Registra o nome e a região da sessão do Hub e solicita os IDs das contas e os permission sets de UAT e PROD. Solicita também o ARN do IAM Identity Center, o ID do grupo ADMIN do Argo CD. Se `hub.auto.tfvars` já existir, é possível preservar seus valores.

O cadastro [common.yaml](../../foundation/config/common.yaml) conserva os padrões de backend S3, retenção e roles. As três contas devem ser distintas e reais; os Labs 01–04 montam apenas o Hub. O Hub continua em us-east-1. Configurações de outras regiões requerem adaptação da rede, AZs e backend, fora do aceite atual.

O ARN da instância, a região e o grupo usados pelo Argo CD ficam no `hub.auto.tfvars` local. A URL do portal e os tokens SSO ficam na configuração local da AWS CLI. O Hub descartável usa `0.0.0.0/0` por padrão para evitar alterações a cada troca de IP. A API fica acessível pela internet e exige autenticação e autorização. Para adotar esse padrão em instalações antigas, remova o override `api_public_access_cidrs` do arquivo local. Para acesso somente privado, use `api_public_access_cidrs = []` e prepare a rede de gestão.

Com a sessão local cadastrada, `make profiles` prepara `platform-hub`, `contoso-bank-uat` e `contoso-bank-prod` a partir do `common.yaml`. Use `make profiles PROFILE=contoso-bank-uat` para preparar só UAT. Em outra máquina, cadastre a sessão uma vez com `aws configure sso-session`, usando o nome e a região do cadastro. O login da sessão pode ser compartilhado pelos três profiles. [Configuração de SSO da AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sso.html)

O assistente também atualiza as fontes Git do lab e grava os IDs do Hub e da UAT nos JSONs de trust e permissão, incluindo o [JSON da trust da Execution](../../foundation/iam/executor/target-trust.json). Antes de publicar, revisar:

```bash
git status --short
git diff
```

Confirmar que apenas os arquivos esperados foram alterados, que hub.auto.tfvars não está rastreado e que não há segredos ou dados corporativos. Publicar as alterações aprovadas na main do próprio repositório antes da instalação. A instalação exige checkout limpo e SHA publicado. O preflight verifica novamente a consistência das referências.

Também é possível configurar manualmente `common.yaml`, o profile, os ARNs das trusts e da policy da Client, as referências Git e o `hub.auto.tfvars`. [Exemplo de tfvars](../../foundation/stacks/platform-hub/hub.tfvars.example)

A instalação consulta o ARN do EKS. A imagem do runner já está fixada no catálogo do Hub.

### Preparar o acesso à UAT

Antes da próxima montagem limpa, prepare, na conta UAT cadastrada, `TerraformClient`, `TerraformExecution-contoso-bank-uat` e `contoso-bank-uat-eso` conforme [IAM do executor e da Spoke](../../foundation/iam/executor/README.md). A trust da Client permite ao executor do Hub assumir a Execution canônica; a ESO lê somente os parâmetros autorizados em `/platform/contoso-bank/uat/`. Essas roles de pré-requisito não são criadas nem excluídas pelo `make all` ou teardown da Spoke. Não reutilize roles, backends ou parâmetros de uma montagem com outra identidade. Se necessário, preparar apenas o profile local com `make profiles PROFILE=contoso-bank-uat` e renovar a sessão SSO. [Pré-requisitos da UAT](../13-uat-iam.md#pré-requisitos).

## 4. Preparar os buckets uma única vez

Na raiz, abra a sessão do Hub em `us-east-1`. STS confirma a conta, e a listagem do S3 mostra se os dois buckets calculados já existem. Confira a conta no [cadastro](../../foundation/config/common.yaml) e o custo de armazenamento, versões e requisições. Os dois buckets sobrevivem ao teardown do Hub.

```bash
export AWS_PROFILE=platform-hub
export AWS_REGION=us-east-1
aws sso login
aws sts get-caller-identity
bash labs/preflight.sh --identity

account_id="$(aws sts get-caller-identity --query Account --output text)"
state_bucket="${HUB_STATE_BUCKET:-platform-hub-tfstate-${account_id}-${AWS_REGION}}"
stack_bucket="terraformstack-tfstate-${account_id}-${AWS_REGION}"
aws s3api list-buckets --query 'Buckets[].Name' --output table
```

| Bucket | Uso |
|---|---|
| `$state_bucket` | State do Terraform do Hub na chave `platform/hub/terraform.tfstate` |
| `$stack_bucket` | Execuções do IaCStack com state em `backend/` e artifacts em `artifacts/` |

Para personalizar o primeiro nome em uma instalação nova, exporte `HUB_STATE_BUCKET` antes do bloco e mantenha o mesmo valor nas próximas sessões. O segundo nome segue o padrão do cadastro comum. Se já houver state, preserve o destino ou siga a [migração de backend](../../foundation/stacks/README.md#migrar-um-hub-existente-com-state-local).

**Se os dois buckets já estiverem preparados**, siga para a Etapa 01. Se a listagem falhar, confira a sessão e as permissões antes de prosseguir. Em `us-east-1`, repetir [CreateBucket](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html) para um bucket próprio pode redefinir suas ACLs.

### Criar somente o que falta

Execute cada comando apenas para o respectivo bucket ausente. Interrompa em caso de erro. Um nome ocupado por outra conta exige revisão.

```bash
aws s3api create-bucket --bucket "$state_bucket" --object-ownership BucketOwnerEnforced
aws s3api create-bucket --bucket "$stack_bucket" --object-ownership BucketOwnerEnforced
```

### Proteger os buckets novos

Use o bloco para os dois buckets novos. Se apenas um foi criado, deixe somente o nome dele na linha do `for`. A política exige HTTPS e substitui qualquer política anterior. Preserve políticas e regras existentes em buckets reutilizados.

```bash
(
  set -eu
  for bucket in "$state_bucket" "$stack_bucket"; do
    aws s3api head-bucket --bucket "$bucket" --expected-bucket-owner "$account_id"
    aws s3api put-public-access-block --bucket "$bucket" --expected-bucket-owner "$account_id" \
      --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
    aws s3api put-bucket-versioning --bucket "$bucket" --expected-bucket-owner "$account_id" \
      --versioning-configuration Status=Enabled
    aws s3api put-bucket-encryption --bucket "$bucket" --expected-bucket-owner "$account_id" \
      --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
    aws s3api put-bucket-policy --bucket "$bucket" --expected-bucket-owner "$account_id" \
      --policy "$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "DenyInsecureTransport",
    "Effect": "Deny",
    "Principal": "*",
    "Action": "s3:*",
    "Resource": ["arn:aws:s3:::$bucket", "arn:aws:s3:::$bucket/*"],
    "Condition": {"Bool": {"aws:SecureTransport": "false"}}
  }]
}
EOF
)"
  done
)
```

Aplique a [retenção de sete dias](../../foundation/config/iacstack-artifact-lifecycle.json) somente no bucket novo do IaCStack. As duas regras atingem apenas `artifacts/`. Nunca expire o state em `backend/`.

```bash
aws s3api put-bucket-lifecycle-configuration --bucket "$stack_bucket" \
  --expected-bucket-owner "$account_id" \
  --lifecycle-configuration file://foundation/config/iacstack-artifact-lifecycle.json
aws s3api get-bucket-lifecycle-configuration --bucket "$stack_bucket" --query 'Rules[].Filter'
```

## 5. Conferir a preparação

Com o SSO ativo, `make preflight` verifica as ferramentas, a configuração e a conta. Se falhar, corrija a indicação antes de avançar.

```bash
make preflight
```

## Resultado esperado

Você tem um checkout limpo na revisão publicada, ferramentas instaladas, sessão AWS válida e os buckets que guardarão o state. Nenhum EKS foi criado. Siga para o [bootstrap do Hub](../01-platform-management-cluster.md), onde você revisará o primeiro plano Terraform.

[Guias](../README.md) · [Lab 01](../01-platform-management-cluster.md)

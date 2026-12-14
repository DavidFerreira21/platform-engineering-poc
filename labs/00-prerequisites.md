# Preparação da estação e do ambiente — antes do Lab 01

O ambiente de referência é Ubuntu em WSL2. As verificações não instalam ferramentas, não criam recursos AWS e não persistem marcadores locais de conclusão. O custo e a autorização para provisionar continuam sob responsabilidade do operador.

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

No Windows, instalar e iniciar [Docker Desktop](https://docs.docker.com/desktop/features/wsl/), habilitar o backend WSL2 e Settings > Resources > WSL Integration para o Ubuntu. Não instalar outro daemon em paralelo. Conferir:

```bash
docker info
docker buildx version
```

## 2. Preparar o repositório para reprodução

O Argo CD e o IaCStack precisam ler a mesma revisão Git publicada. Para reproduzir a POC em outras contas, criar um fork do repositório pelo GitHub e cloná-lo. O origin deve apontar para a origem própria, não para o upstream. Usar main. O fork deve ser acessível ao Argo CD e ao executor; autenticação de repositórios privados ainda não faz parte destas etapas.

O assistente detecta origin automaticamente, incluindo remotes HTTPS e SSH no formato git@github.com. Não é necessário editar cada manifesto à mão, nem criar o fork por Makefile.

## 3. Configurar o ambiente

Após instalar as ferramentas, executar:

```bash
bash labs/preflight.sh --tools
make configure
```

O assistente prepara o profile `platform-hub` com `aws configure sso` se necessário e usa STS para descobrir a conta de plataforma. Registra o nome e a região da sessão do Hub e solicita os IDs das contas e os permission sets de UAT e PROD. Solicita também o ARN do IAM Identity Center, o ID do grupo ADMIN do Argo CD e os CIDRs públicos da API. Se `hub.auto.tfvars` já existir, é possível preservar seus valores.

O cadastro [common.yaml](../foundation/config/common.yaml) conserva os padrões de backend S3, retenção e roles. As três contas devem ser distintas e reais; os Labs 01–08 não provisionam UAT/PROD. O Hub continua em us-east-1. Configurações de outras regiões requerem adaptação da rede, AZs e backend, fora do aceite atual.

O ARN da instância, a região e o grupo usados pelo Argo CD e os CIDRs ficam no `hub.auto.tfvars` local. A URL do portal e os tokens SSO ficam na configuração local da AWS CLI. Para acesso privado, informar CIDRs públicos vazios e preparar a rede de gestão. Para acesso pelo WSL via endpoint público, informar o IP de saída autorizado, normalmente `/32`.

Com a sessão local cadastrada, `make profiles` prepara `platform-hub`, `entity-a-uat` e `entity-a-prod` a partir do `common.yaml`. Use `make profiles PROFILE=entity-a-uat` para preparar só UAT. Em outra máquina, cadastre a sessão uma vez com `aws configure sso-session`, usando o nome e a região do cadastro. O login da sessão pode ser compartilhado pelos três profiles. [Configuração de SSO da AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sso.html)

O assistente também atualiza as fontes Git do lab e grava os IDs do Hub e da UAT nos JSONs de trust e permissão, incluindo o [JSON da trust da Execution](../foundation/iam/executor/target-trust.json). Antes de publicar, revisar:

```bash
git status --short
git diff
```

Confirmar que apenas os arquivos esperados foram alterados, que hub.auto.tfvars não está rastreado e que não há segredos ou dados corporativos. Publicar as alterações aprovadas na main do próprio repositório antes da instalação. A instalação exige checkout limpo e SHA publicado. O preflight verifica novamente a consistência das referências.

Também é possível configurar manualmente `common.yaml`, o profile, os ARNs das trusts e da policy da Client, as referências Git e o `hub.auto.tfvars`. [Exemplo de tfvars](../foundation/stacks/platform-hub/hub.tfvars.example)

Buckets, ARN EKS, registry ECR, role do executor e digests são derivados ou descobertos durante a instalação.

### Preparar o acesso à UAT

A Spoke Foundation reutiliza as roles Client e Execution já provisionadas na conta UAT. Elas não fazem parte da subida nem do teardown do lab. Em outra conta, preparar IAM previamente (por exemplo, via CloudFormation). Se necessário, preparar apenas o profile local com `make profiles PROFILE=entity-a-uat` e renovar a sessão SSO. [Pré-requisitos da Spoke Foundation](09-14-uat-spoke-foundation.md#pré-requisitos-para-a-spoke-foundation).

## 4. Verificar e instalar

```bash
bash labs/preflight.sh --tools
bash labs/preflight.sh --config
bash labs/preflight.sh --identity
make preflight
make status
make up-01
```

O comando Bash de ferramentas funciona mesmo sem Make ou Python. O preflight mostra o que falta e aponta para as instruções acima. Corrigir tudo antes de provisionar. O Lab 01 verifica ferramentas e configuração antes do login, confere STS após o login e mantém o plan/apply interativo. Os Labs 02–08 verificam os recursos reais das etapas anteriores; se faltar uma dependência, a execução é interrompida, sem reinstalar ou destruir automaticamente. make status indica presença/prontidão, não certifica que os testes foram executados. Após limpeza de uma demo, sua etapa pode aparecer pendente; reinstalar somente se desejar retomar a montagem cumulativa.

[Guias](README.md) · [Lab 01](01-platform-management-cluster.md)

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

## 2. Preparar o repositório do aluno

O Argo CD e o TerraformStack precisam ler a mesma revisão Git publicada. Para uma conta diferente da referência, criar um fork público destinado exclusivamente ao laboratório (ou repositório acessível aos componentes; autenticação privada ainda não faz parte destes labs). Não publicar segredos nem informações corporativas. Clonar o fork, usar a branch main e manter origin apontando para ele. Revisar o diff antes de publicar.

No checkout, editar [common.yaml](../foundation/config/common.yaml): substituir os três Account IDs pelos IDs de contas autorizadas do próprio ambiente, preservando aspas, nomes entity-a/uat/prod, padrão das roles, backend e retenção. Os exemplos de UAT e PROD são cadastrados para as fases seguintes; Labs 01–08 não provisionam essas contas. O modelo atual exige IDs distintos e válidos para as três contas; não usar IDs de terceiros nem inventar valores. O Hub usa us-east-1; outra região requer adaptação da rede, AZs e backend, fora do aceite inicial.

Atualizar repoURL das fontes Git nas Applications em workflow-plane/argocd/demo/application.yaml e workflow-plane/argocd/hub/catalog, repository e gitOpsRepository no [perfil do Simulator](../workflow-plane/argo-workflows/terraformstack/simulator.json), e sourceRef.repository nas [solicitações do Simulator](../control-plane/terraformstack/examples/simulator/stacks.yaml). Usar a URL HTTPS do próprio fork com sufixo .git. Não alterar URLs dos charts Helm. Publicar os ajustes na main do próprio fork; a instalação exige checkout limpo e SHA publicado. O preflight confere a consistência da origem, sem reescrever arquivos. Não apontar Applications para a main do autor quando o common.yaml do aluno estiver em outra origem.

## 3. Configurar acesso e entradas locais

Configurar o perfil local com a URL de acesso SSO, região do Identity Center, conta de plataforma e permission set autorizados:

```bash
aws configure sso --profile platform-hub
aws sso login --profile platform-hub
aws sts get-caller-identity --profile platform-hub --region us-east-1
```

A conta retornada deve corresponder a platform.aws.accountId. As credenciais temporárias ficam fora do repositório. O administrador deve fornecer o ARN da instância Identity Center, sua região primária e o ID do grupo ADMIN autorizado para a capability Argo CD; não são necessariamente os mesmos valores da conta e região do cluster.

Na raiz do checkout:

```bash
cp -n foundation/stacks/platform-hub/hub.tfvars.example foundation/stacks/platform-hub/hub.auto.tfvars
```

Editar o arquivo local ignorado pelo Git. Exemplo de estrutura (substituir os placeholders pelos valores reais, não copiar literalmente):

```hcl
identity_center = {
  instance_arn = "ARN_DA_INSTANCIA"
  region = "REGIAO_DO_IDENTITY_CENTER"
  groups = {
    ADMIN = ["ID_DO_GRUPO"]
  }
}
# Exemplo documental: substituir pelo IP público real /32.
api_public_access_cidrs = ["203.0.113.10/32"]
```

Para acesso privado já disponível, deixar a lista pública vazia e configurar a rede de gestão conforme o guia do Hub. Nunca liberar 0.0.0.0/0. Revisar VPC CIDR, AZs, versão Kubernetes suportada e IP de saída atual. A role administrativa é derivada da sessão SSO por padrão; usar admin_role_arn apenas se houver role autorizada diferente. Não duplicar Account ID ou região no tfvars.

Buckets, ARN do EKS, registry ECR, role do executor e digests são derivados ou descobertos durante a instalação. Não fornecer tokens, senhas, kubeconfigs ou chaves AWS ao Makefile.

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

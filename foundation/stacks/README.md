# Preparação do Hub e das spokes

Na spoke UAT, [IAM](iam/README.md) cria as roles de runtime, [Network](network/README.md) provisiona a VPC e [EKS](eks/README.md) cria os três clusters. Cada raiz tem state próprio. A antiga raiz [spoke-foundation](spoke-foundation/README.md) permanece apenas como referência da revisão anterior. O Hub mantém sua raiz de bootstrap.

- A UAT usa [ObjectStorage](object-storage/README.md) e [Database](database/README.md) para Faturas e uma raiz de [observabilidade](observability/README.md) para AMP, buckets e regras do Gateway.
- O [Simulator](simulator/README.md) e a [demonstração EC2](iacstack-demo-ec2/README.md) são exercícios independentes.

## Bootstrap manual do Hub

O Platform Team prepara o bucket S3 dedicado ao state antes do primeiro `terraform init`. A raiz [`platform-hub`](platform-hub/README.md) provisiona Network e EKS e ativa o Argo CD gerenciado quando recebe a configuração do IAM Identity Center. O operador executa o bootstrap pelo terminal, com state no S3 e locking por arquivo desde o primeiro apply. As raízes das spokes carregam YAML via Configuration e usam seus backends autorizados.

A [guia de pré-requisitos](../../labs/apoio/pre-requisitos.md#4-preparar-os-buckets-uma-única-vez) prepara os dois buckets uma única vez com AWS CLI. A Etapa 01 confere a conta via STS e reutiliza os buckets. O perfil `platform-hub` é usado pelo provider e pelo backend. A configuração versionada em `backend.tf` contém o profile, a chave, a criptografia e o locking. O operador informa apenas o bucket com `terraform init -backend-config`. Não é necessário gerar um override nem fornecer o Account ID ao backend ou ao provider. O state usa a chave `platform/hub/terraform.tfstate`. A configuração do IAM Identity Center fica no `hub.auto.tfvars` local e pode ser reutilizada nos próximos ciclos. [Etapa 01](../../labs/01-platform-management-cluster.md) · [Backend S3](https://developer.hashicorp.com/terraform/language/backend/s3)

### Migrar um Hub existente com state local

Fazer a migração no mesmo diretório que já foi inicializado com o backend local e reservar uma janela sem outras operações Terraform. Confirmar o state local e guardar uma cópia protegida antes de alterar a configuração. Em uma instalação anterior, usar o bucket dedicado já criado, após conferir sua conta, região e controles de acesso. Confirmar que a chave de destino está vazia. Se a chave já contiver state, comparar sua origem e interromper a cópia até esclarecer qual state é o válido.

1. Conferir o inventário no backend antigo com `terraform state list` e guardar a cópia do state fora do checkout. Preservar a configuração do backend antigo na cópia de segurança.
2. Mover o `backend_override.tf` anterior, se existir, para o diretório de backup. Preparar o bucket e obter as variáveis `state_bucket` e `region` com os comandos da [Etapa 01](../../labs/01-platform-management-cluster.md#1-conferir-a-sessão-e-os-buckets), mantendo a conta e a região do Hub existente.
3. Executar `terraform init -migrate-state -backend-config="bucket=$state_bucket" -backend-config="region=$region"` e conferir o destino antes de confirmar a cópia. Manter os metadados de inicialização antigos em `.terraform/` até finalizar a migração.
4. Consultar `terraform state list` no backend S3 e comparar com o inventário anterior. Gerar um plano. Os blocos [`removed`](platform-hub/state-migration.tf) devem indicar apenas que as associações de S3 deixam de ser gerenciadas pela stack, com `destroy = false`. Interromper se o plano propuser criar, substituir ou excluir recursos do Hub. Aplicar a atualização do state somente após revisar o plano e aprovar a operação.
5. Conferir que a VPC, o cluster, o Argo CD e o bucket foram preservados. Manter o backup protegido até concluir as verificações. [Migração de backends](https://developer.hashicorp.com/terraform/cli/commands/init) · [Remoção sem destruição](https://developer.hashicorp.com/terraform/language/state/remove)

Se o Hub já usa S3, conferir bucket, chave, região, conta e workspace na configuração anterior, executar `terraform state list` e guardar uma cópia protegida do state antes de mudar a configuração. Preparar as variáveis `state_bucket` e `region` como na Etapa 01. Se o destino continuar exatamente o mesmo, mover o antigo `backend_override.tf` (se existir) para o backup e executar:

```bash
terraform init -reconfigure -backend-config="bucket=$state_bucket" -backend-config="region=$region"
terraform state list
```

Comparar o inventário com o anterior e revisar o plano antes de aplicar. Se houver troca de bucket, chave ou região, não usar `-reconfigure` para substituir o destino: fazer backup, conferir que o destino está vazio e usar `terraform init -migrate-state -backend-config="bucket=$state_bucket" -backend-config="region=$region"` para transportar o state. Manter os metadados de inicialização antigos até concluir a migração.

### Desmontar o Hub e remover o bucket

Usar o mesmo perfil, região e backend do provisionamento. Renovar o SSO se necessário e conferir a conta com os comandos da [Etapa 01](../../labs/01-platform-management-cluster.md#1-conferir-a-sessão-e-os-buckets). Com o cluster ainda acessível, seguir o [teardown do Argo CD e Hub](../../workflow-plane/argocd/hub/teardown.md), incluindo a limpeza dos recursos de etapas posteriores, volumes persistentes e load balancers gerenciados pelo Kubernetes. Preservar o bucket central do IaCStack separado do bucket do Hub.

Na pasta `foundation/stacks/platform-hub`, confirmar que o backend inicializado corresponde ao bucket, à região e à chave usados no provisionamento. Caso precise inicializar novamente, usar `terraform init -backend-config="bucket=$state_bucket" -backend-config="region=$region"`. Revisar os recursos e o destino do plano de destruição.

```bash
terraform plan -destroy
```

Após aprovar, confirmar o plano que o Terraform apresentar.

```bash
terraform destroy
```

Depois de `Destroy complete!`, o ciclo normal termina: preservar o bucket de state para a próxima montagem. Somente para uma exclusão definitiva e autorizada do backend, confirmar que não há outras execuções usando o backend. O bloco abaixo confere que o state do Hub está vazio, apaga o histórico de versões de `terraform.tfstate` e `.tflock` e exclui o bucket. A exclusão do histórico é definitiva. Se quiser guardá-lo, exportar o state antes do `destroy`. [Exclusão de buckets no S3](https://docs.aws.amazon.com/cli/latest/reference/s3api/delete-bucket.html)

```bash
(
  set -euo pipefail
  [[ "$account_id" =~ ^[0-9]{12}$ ]]
  test "$(aws_hub sts get-caller-identity --query Account --output text)" = "$account_id"
  test "$state_bucket" = "platform-hub-tfstate-$account_id-$region"
  test "$(terraform workspace show)" = default
  remaining="$(terraform state list)"
  if [[ -n "$remaining" ]]; then
    printf 'O state ainda contém recursos. Conclua o destroy antes de remover o bucket.\n' >&2
    exit 1
  fi
  aws_hub s3api head-bucket --bucket "$state_bucket" --expected-bucket-owner "$account_id"

  state_key=platform/hub/terraform.tfstate
  for collection in Versions DeleteMarkers; do
    entries="$(aws_hub s3api list-object-versions --bucket "$state_bucket" \
      --expected-bucket-owner "$account_id" --prefix "$state_key" \
      --query "$collection[?Key=='$state_key' || Key=='$state_key.tflock'].[Key,VersionId]" \
      --output text)"
    while IFS=$'\t' read -r key version; do
      [[ -z "$key" || "$key" == None ]] && continue
      aws_hub s3api delete-object --bucket "$state_bucket" \
        --expected-bucket-owner "$account_id" --key "$key" --version-id "$version"
    done <<< "$entries"
  done
  aws_hub s3api delete-bucket --bucket "$state_bucket" --expected-bucket-owner "$account_id"
)
```

Se a última chamada falhar depois de esvaziar o bucket, repetir `aws_hub s3api delete-bucket --bucket "$state_bucket" --expected-bucket-owner "$account_id"`. Se houver objetos de outras stacks, o S3 mantém o bucket. Revisar o conteúdo antes de decidir sobre esses objetos. Para recriar o Hub, repetir a Etapa 01 com o `hub.auto.tfvars` existente.

### Backend das execuções do IaCStack

O cadastro confiável de cada destino fornece bucket, região, chave e configuração de locking ao executor. Todas as stacks do IaCStack usam um bucket central na conta da plataforma, separado do backend do Hub. As chaves e lockfiles são segregados; a configuração comum está em common.yaml. Os buckets de state usam versionamento, criptografia, bloqueio de acesso público, propriedade dos objetos pelo dono do bucket e HTTPS obrigatório. As versões armazenadas e as requisições do backend compõem o custo do bucket. Para acompanhar uso e acesso ao state, usar as métricas do CloudWatch e avaliar eventos de dados do CloudTrail e logs de acesso do S3 conforme o escopo e o custo do laboratório. [Monitoramento do S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/monitoring-overview.html) · [Preços do S3](https://aws.amazon.com/s3/pricing/)

Antes do primeiro plan da [stack IAM da UAT](../../labs/13-uat-iam.md#pré-requisitos), conferir a identidade temporária e o vínculo de backend do executor. Conceder `s3:ListBucket` no prefixo necessário, `s3:GetObject` e `s3:PutObject` na chave de state e essas mesmas permissões mais `s3:DeleteObject` no arquivo `.tflock`. As permissões de infraestrutura têm escopo próprio. [Backend S3 do Terraform](https://developer.hashicorp.com/terraform/language/backend/s3) · [Contrato de execução](../../docs/flows/iacstack-execution-contract.md)

## Ordem de execução nas spokes

1. Conferir as roles preexistentes e os templates do [bootstrap IAM](../iam/executor/README.md). O [Lab 13](../../labs/13-uat-iam.md) cria somente roles de runtime; o [Lab 14](../../labs/14-uat-network.md) cria a rede.
2. O [Lab 15](../../labs/15-uat-eks.md) usa os ARNs e IDs do Parameter Store para criar EKS Management, PCI e Non-PCI, em state separado. As Etapas 16–17 instalam o Argo CD local e o ESO e conferem o Bridge.
3. [ObjectStorage](../../labs/20-uat-object-storage.md) e [Database](../../labs/21-uat-database.md) têm seus próprios states e são opcionais. Não implantar a aplicação nesses labs.

O [teardown da UAT](../../labs/apoio/teardown-uat.md) segue a ordem inversa. Não sobrepor a trilha atual a uma instalação legada com recursos vivos ou mover/apagar state para contornar o teardown.

# Preparação do Hub e das spokes

As raízes `network` e `eks` usam o módulo `configuration` para compor os YAMLs de `foundation/config` (global, entidade e ambiente). Executar a partir do checkout completo da revisão fixada. O profile `platform/hub` habilita apenas o Hub. Em `entity-a/uat`, Management e Non-PCI são independentes e PCI começa desligado. O override inicial de UAT habilita Management e mantém Non-PCI desligado até a Etapa 15. Desligar a flag de um cluster já gerenciado propõe sua remoção no próximo plano.

## Bootstrap manual do Hub

O Platform Team prepara o bucket S3 dedicado ao state antes do primeiro `terraform init`. A raiz [`platform-hub`](platform-hub/main.tf) provisiona Network e EKS e ativa o Argo CD gerenciado quando recebe a configuração do IAM Identity Center. O operador executa o bootstrap pelo terminal, com state no S3 e locking por arquivo desde o primeiro apply. As raízes das spokes carregam YAML via Configuration e usam seus backends autorizados.

A Etapa 01 obtém a conta via STS, deriva o nome do bucket e prepara o backend com AWS CLI. O perfil `platform-hub` é usado pelo provider e pelo backend. A configuração versionada em `backend.tf` contém o profile, a chave, a criptografia e o locking. O operador informa apenas o bucket derivado via STS e a região com `terraform init -backend-config`. Não é necessário gerar um override nem fornecer o Account ID ao backend ou ao provider. O state usa a chave `platform/hub/terraform.tfstate`. A configuração do IAM Identity Center fica no `hub.auto.tfvars` local e pode ser reutilizada nos próximos ciclos. [Etapa 01](../../labs/01-platform-management-cluster.md) · [Backend S3](https://developer.hashicorp.com/terraform/language/backend/s3)

### Migrar um Hub existente com state local

Fazer a migração no mesmo diretório que já foi inicializado com o backend local e reservar uma janela sem outras operações Terraform. Confirmar o state local e guardar uma cópia protegida antes de alterar a configuração. Em uma instalação anterior, usar o bucket dedicado já criado, após conferir sua conta, região e controles de acesso. Confirmar que a chave de destino está vazia. Se a chave já contiver state, comparar sua origem e interromper a cópia até esclarecer qual state é o válido.

1. Conferir o inventário no backend antigo com `terraform state list` e guardar a cópia do state fora do checkout. Preservar a configuração do backend antigo na cópia de segurança.
2. Mover o `backend_override.tf` anterior, se existir, para o diretório de backup. Preparar o bucket e obter as variáveis `state_bucket` e `region` com os comandos da [Etapa 01](../../labs/01-platform-management-cluster.md#1-preparar-a-sessão-e-o-bucket-de-state), mantendo a conta e a região do Hub existente.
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

Usar o mesmo perfil, região e backend do provisionamento. Renovar o SSO se necessário e conferir a conta com os comandos da [Etapa 01](../../labs/01-platform-management-cluster.md#1-preparar-a-sessão-e-o-bucket-de-state). Com o cluster ainda acessível, seguir o [teardown do Argo CD e Hub](../../workflow-plane/argocd/hub/teardown.md), incluindo a limpeza dos recursos de etapas posteriores, volumes persistentes e load balancers gerenciados pelo Kubernetes. Preservar o bucket central do TerraformStack separado do bucket do Hub.

Na pasta `foundation/stacks/platform-hub`, confirmar que o backend inicializado corresponde ao bucket, à região e à chave usados no provisionamento. Caso precise inicializar novamente, usar `terraform init -backend-config="bucket=$state_bucket" -backend-config="region=$region"`. Revisar os recursos e o destino do plano de destruição.

```bash
terraform plan -destroy
```

Após aprovar, confirmar o plano que o Terraform apresentar.

```bash
terraform destroy
```

Depois de `Destroy complete!`, o ciclo normal termina: preservar o bucket de state e os repositórios ECR para a próxima montagem. Somente para uma exclusão definitiva e autorizada do backend, confirmar que não há outras execuções usando o backend. O bloco abaixo confere que o state do Hub está vazio, apaga o histórico de versões de `terraform.tfstate` e `.tflock` e exclui o bucket. A exclusão do histórico é definitiva. Se quiser guardá-lo, exportar o state antes do `destroy`. [Exclusão de buckets no S3](https://docs.aws.amazon.com/cli/latest/reference/s3api/delete-bucket.html)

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

### Backend das execuções do TerraformStack

O cadastro confiável de cada destino fornece bucket, região, chave e configuração de locking ao executor. Todas as stacks do TerraformStack usam um bucket central na conta da plataforma, separado do backend do Hub. As chaves e lockfiles são segregados; a configuração comum está em common.yaml. Os buckets de state usam versionamento, criptografia, bloqueio de acesso público, propriedade dos objetos pelo dono do bucket e HTTPS obrigatório. As versões armazenadas e as requisições do backend compõem o custo do bucket. Para acompanhar uso e acesso ao state, usar as métricas do CloudWatch e avaliar eventos de dados do CloudTrail e logs de acesso do S3 conforme o escopo e o custo do laboratório. [Monitoramento do S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/monitoring-overview.html) · [Preços do S3](https://aws.amazon.com/s3/pricing/)

Na Etapa 12, validar a identidade temporária e o vínculo de backend do executor. Conceder `s3:ListBucket` no prefixo necessário, `s3:GetObject` e `s3:PutObject` na chave de state e essas mesmas permissões mais `s3:DeleteObject` no arquivo `.tflock`. As permissões de infraestrutura têm escopo próprio. [Backend S3 do Terraform](https://developer.hashicorp.com/terraform/language/backend/s3) · [Contrato de execução](../../docs/flows/terraformstack-execution-contract.md)

## Ordem de execução nas spokes

1. Usar a raiz `network` em cada spoke com os valores da Entity e do Environment. Selecionar CIDRs sem sobreposição quando houver conectividade entre VPCs. Informar `entity`, `environment`, `region` e `account_id` conforme o registro confiável, e três AZs em ordem estável. O backend usa Pod Identity na plataforma; o provider assume execution_role_arn e confere o account ID da conta de destino.
2. Inicializar cada raiz com seu próprio backend S3 (`bucket`, `region`, `key` por entidade/ambiente/stack e `use_lockfile=true`). Executar a raiz da rede da spoke pelo fluxo de plan, revisão e apply aprovado. Ela divide a VPC IPv4 em blocos iguais para web PCI, web Non-PCI, database PCI e database Non-PCI. Cada grupo recebe três subnets privadas, uma por AZ.
3. Com `network.nat.enabled: true`, uma 13ª subnet, pública, na primeira AZ hospeda o NAT zonal com EIP e rota para o Internet Gateway. Apenas as duas tabelas web usam rota padrão para o NAT. Um NAT compartilhado reduz o número de gateways e concentra a saída numa AZ. NAT, IPv4 público e tráfego entre AZs podem gerar custos. As tabelas de database mantêm a rota local. As quatro classes de subnet identificam destinos para os controles de acesso e testes de isolamento da Etapa 30.
4. A raiz EKS lê `vpc_id` e `subnets` do Parameter Store na UAT; a versão e os CIDRs privados podem ser definidos no YAML. A role administrativa vem da tag da role de execução criada no bootstrap (ou de override explícito para testes locais). O plano cria EKS Auto Mode no grupo de subnets do perfil habilitado. Preparar acesso ao endpoint privado desde o ambiente de bootstrap/onboarding. Em UAT o Hub coordena a execução pelo TerraformStack, reutilizando as raízes e os valores versionados.
5. Nas Etapas 13–14, a pipeline AWS integra o publicador abaixo após `verify`, com os parâmetros do destino confiável. O consumo via ESO será comprovado na Etapa 17. A flag YAML `publishParameterStore` de cada stack controla o conteúdo de `bridge_parameters`. O padrão é desligado para o Hub e o override UAT habilita a publicação na spoke. Os outputs Terraform continuam disponíveis em ambos. O publicador usa AWS CLI com identidade temporária restrita ao prefixo do destino. Repetir a etapa após uma falha parcial atualiza os mesmos caminhos. Desabilitar a flag interrompe novas escritas e preserva os valores já publicados. A limpeza dos parâmetros obsoletos é explícita.

```bash
set -o pipefail
terraform output -json bridge_parameters | python3 ../../scripts/publish-bridge-outputs.py \
  --entity "$ENTITY" --environment "$ENVIRONMENT" --region "$AWS_REGION" --account-id "$ACCOUNT_ID" --stack "$STACK"
```

O comando acima ilustra o publicador interno ao Workflow, não um apply local da spoke. Ver [Etapas 09–14](../../labs/09-14-uat-spoke-foundation.md).

O contrato exporta ID da VPC, listas de subnets por classe em CSV, nome e endpoint de cada cluster habilitado. ESO no Management EKS é o consumidor previsto na Etapa 17. Identidades específicas de add-ons, instalação de ESO e regras de acesso de aplicações entram nos respectivos labs. [Fluxo do Bridge](../../docs/flows/gitops-bridge.md)

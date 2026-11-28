# Preparação do Hub e das spokes

As raízes `network` e `eks` usam o módulo `configuration` para compor os YAMLs de `foundation/config` (global, entidade e ambiente). Executar a partir do checkout completo da revisão fixada. O profile `platform/hub` habilita apenas o Hub. Em `entity-a/uat`, Management e Non-PCI são independentes e PCI começa desligado. O override inicial de UAT habilita Management e mantém Non-PCI desligado até a Etapa 15. Desligar a flag de um cluster já gerenciado propõe sua remoção no próximo plano.

## Bootstrap manual do Hub

O Platform Team prepara o bucket S3 dedicado ao state antes do primeiro `terraform init`. A raiz [`platform-hub`](platform-hub/main.tf) provisiona Network e EKS e ativa o Argo CD gerenciado quando recebe a configuração do IAM Identity Center. O operador executa o bootstrap pelo terminal, com state no S3 e locking por arquivo desde o primeiro apply. As raízes das spokes carregam YAML via Configuration e usam seus backends autorizados.

### Preparar o acesso e as entradas

1. Configurar o perfil `platform-hub` com `aws configure sso --profile platform-hub`, selecionando a conta de plataforma, a role autorizada e `us-east-1` como região padrão. O provider do Hub seleciona esse perfil. UAT e PROD usam perfis próprios.
2. Para personalizar as entradas, copiar o [modelo](platform-hub/hub.tfvars.example) para `hub.auto.tfvars` no diretório da stack. O Terraform carrega esse arquivo automaticamente, e o Git o ignora. Usar `account_id` para fixar a conta esperada. Por padrão, o Hub usa as AZs `us-east-1a/b/c`, o CIDR `10.80.0.0/16` e a versão Kubernetes mais recente em suporte padrão. Para ativar o Argo CD, configurar a instância e o grupo autorizado em `identity_center`.
3. Preparar o bucket na conta e região confirmadas com o [utilitário de state](../scripts/prepare-state-backend.py). A [Etapa 01](../../labs/01-platform-management-cluster.md) descreve a revisão e a execução dessa operação.
4. Copiar o [modelo de backend](platform-hub/hub.s3.tfbackend.example) para `hub.s3.tfbackend`, preencher bucket, região e conta, e inicializar a stack. Esse arquivo local é ignorado pelo Git. O primeiro state do Hub usa a chave `platform/hub/terraform.tfstate`. [Backend S3](https://developer.hashicorp.com/terraform/language/backend/s3)

```bash
terraform init -backend-config=hub.s3.tfbackend
```

### Migrar um Hub existente com state local

Fazer a migração no mesmo diretório que já foi inicializado com o backend local e reservar uma janela sem outras operações Terraform. Confirmar o state local e guardar uma cópia protegida antes de alterar a configuração. Em uma instalação anterior, usar o bucket dedicado já criado, após conferir sua conta, região e controles de acesso. Confirmar que a chave de destino está vazia. Se a chave já contiver state, comparar sua origem e interromper a cópia até esclarecer qual state é o válido.

1. Conferir o inventário no backend antigo com `terraform state list` e guardar a cópia do state fora do checkout. Preservar a configuração do backend antigo na cópia de segurança.
2. Preparar `hub.s3.tfbackend` e mover o antigo `backend_override.tf` para o diretório de backup. Esse override local prevaleceria sobre o backend S3.
3. Executar `terraform init -migrate-state -backend-config=hub.s3.tfbackend` e conferir o destino antes de confirmar a cópia. Manter os metadados de inicialização antigos em `.terraform/` até finalizar a migração.
4. Consultar `terraform state list` no backend S3 e comparar com o inventário anterior. Gerar um plano. Os blocos [`removed`](platform-hub/state-migration.tf) devem indicar apenas que as associações de S3 deixam de ser gerenciadas pela stack, com `destroy = false`. Interromper se o plano propuser criar, substituir ou excluir recursos do Hub. Aplicar a atualização do state somente após revisar o plano e aprovar a operação.
5. Conferir que a VPC, o cluster, o Argo CD e o bucket foram preservados. Manter o backup protegido até concluir as verificações. [Migração de backends](https://developer.hashicorp.com/terraform/cli/commands/init) · [Remoção sem destruição](https://developer.hashicorp.com/terraform/language/state/remove)

### Planejar e aplicar

Com o SSO ativo, conferir a conta e rodar da raiz do repositório:

```bash
aws sts get-caller-identity --profile platform-hub --no-cli-pager

cd foundation/stacks/platform-hub
terraform validate
terraform plan
terraform apply
```

Conferir conta, região, alterações e custo. O output `aws_target` identifica o destino. O `apply` gera seu próprio plano e pede confirmação. Conferir esse plano antes de autorizar a operação. Em uma retomada, verificar se a VPC e o NAT existentes são preservados.

Para operar o Hub pelo terminal local durante o bootstrap, definir `api_public_access_cidrs` em `hub.auto.tfvars` com o IP público de saída do operador no formato `/32`. O endpoint privado continua disponível para o tráfego interno, e o `kubectl` usa a Access Entry da role. Restaurar a lista vazia quando houver conectividade privada para a operação. [Acesso aos endpoints do EKS](https://docs.aws.amazon.com/eks/latest/userguide/config-cluster-endpoint.html)

Verificar o cluster e, quando configurada, a capability em estado `ACTIVE`. Usar o output `argocd.server_url` para validar o login. O registro do Hub por ARN, as permissões de deploy e o primeiro sync seguem na [Etapa 02](../../labs/02-argocd-central.md). [Criação da capability Argo CD](https://docs.aws.amazon.com/eks/latest/userguide/create-argocd-capability.html)

### Backend das execuções do TerraformStack

O cadastro confiável de cada destino fornece bucket, região, chave e configuração de locking ao executor. Manter as chaves das stacks das spokes separadas da chave do Hub. O bucket de state usa versionamento, criptografia, bloqueio de acesso público, propriedade dos objetos pelo dono do bucket e HTTPS obrigatório. As versões armazenadas e as requisições do backend compõem o custo do bucket. Para acompanhar uso e acesso ao state, usar as métricas do CloudWatch e avaliar eventos de dados do CloudTrail e logs de acesso do S3 conforme o escopo e o custo do laboratório. [Monitoramento do S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/monitoring-overview.html) · [Preços do S3](https://aws.amazon.com/s3/pricing/)

Na Etapa 12, validar a identidade temporária e o vínculo de backend do executor. Conceder `s3:ListBucket` no prefixo necessário, `s3:GetObject` e `s3:PutObject` na chave de state e essas mesmas permissões mais `s3:DeleteObject` no arquivo `.tflock`. As permissões de infraestrutura têm escopo próprio. [Backend S3 do Terraform](https://developer.hashicorp.com/terraform/language/backend/s3) · [Contrato de execução](../../docs/flows/terraformstack-execution-contract.md)

## Ordem de execução nas spokes

1. Usar a raiz `network` em cada spoke com os valores da Entity e do Environment. Selecionar CIDRs sem sobreposição quando houver conectividade entre VPCs. Informar `entity`, `environment`, `region` e `account_id` conforme o registro confiável, e três AZs em ordem estável. A identidade temporária do executor precisa estar assumida na conta de destino. O provider confere o account ID.
2. Inicializar cada raiz com seu próprio backend S3 (`bucket`, `region`, `key` por entidade/ambiente/stack e `use_lockfile=true`). Executar a raiz da rede da spoke pelo fluxo de plan, revisão e apply aprovado. Ela divide a VPC IPv4 em blocos iguais para web PCI, web Non-PCI, database PCI e database Non-PCI. Cada grupo recebe três subnets privadas, uma por AZ.
3. Com `network.nat.enabled: true`, uma 13ª subnet, pública, na primeira AZ hospeda o NAT zonal com EIP e rota para o Internet Gateway. Apenas as duas tabelas web usam rota padrão para o NAT. Um NAT compartilhado reduz o número de gateways e concentra a saída numa AZ. NAT, IPv4 público e tráfego entre AZs podem gerar custos. As tabelas de database mantêm a rota local. As quatro classes de subnet identificam destinos para os controles de acesso e testes de isolamento da Etapa 30.
4. Para a raiz EKS, passar os outputs Network `vpc_id` e `subnets`, uma versão Kubernetes suportada, os CIDRs privados de gestão em `api_client_cidrs` e a role administrativa autorizada em `admin_role_arn`. O plano cria EKS Auto Mode no grupo de subnets do perfil habilitado. Preparar acesso ao endpoint privado desde o ambiente de bootstrap/onboarding. Em UAT o Hub coordena a execução pelo TerraformStack, reutilizando as raízes e os valores versionados.
5. Na Etapa 17, a pipeline AWS integra o publicador abaixo após `verify`, com os parâmetros do destino confiável. A flag YAML `publishParameterStore` de cada stack controla o conteúdo de `bridge_parameters`. O padrão é desligado para o Hub e o override UAT habilita a publicação na spoke. Os outputs Terraform continuam disponíveis em ambos. O publicador usa AWS CLI com identidade temporária restrita ao prefixo do destino. Repetir a etapa após uma falha parcial atualiza os mesmos caminhos. Desabilitar a flag interrompe novas escritas e preserva os valores já publicados. A limpeza dos parâmetros obsoletos é explícita.

```bash
set -o pipefail
terraform output -json bridge_parameters | python3 ../../scripts/publish-bridge-outputs.py \
  --entity "$ENTITY" --environment "$ENVIRONMENT" --region "$AWS_REGION" --account-id "$ACCOUNT_ID"
```

O contrato exporta ID da VPC, listas de subnets por classe em CSV, nome e endpoint de cada cluster habilitado. ESO no Management EKS é o consumidor previsto na Etapa 17. Identidades específicas de add-ons, instalação de ESO e regras de acesso de aplicações entram nos respectivos labs. [Fluxo do Bridge](../../docs/flows/gitops-bridge.md)

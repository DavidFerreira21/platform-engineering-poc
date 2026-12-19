# shellcheck shell=bash
# Source após labs/uat.sh e uat_connect. Não executa ações ao ser carregado.

faturas_deploy_identity() {
  local bucket expected_bucket secret_arn bridge_secret_arn secret_name prefix
  if [[ ! "${uat_account:-}" =~ ^[0-9]{12}$ ]]; then
    printf '%s\n' 'Execute uat_connect e confira o profile UAT antes de configurar Pod Identity.' >&2
    return 1
  fi
  expected_bucket="contoso-bank-uat-${uat_account}-cartoes-faturas"
  bucket="$(uat ssm get-parameter \
    --name /platform/contoso-bank/uat/faturas-s3/bucket-name \
    --query Parameter.Value --output text)" || return 1
  if [[ "$bucket" != "$expected_bucket" ]]; then
    printf '%s\n' 'O nome do bucket no Bridge não corresponde ao destino UAT esperado.' >&2
    return 1
  fi

  # O ARN é metadado do cluster. Este comando não lê a credencial.
  prefix="arn:aws:secretsmanager:us-east-1:${uat_account}:secret:"
  secret_arn="$(uat rds describe-db-clusters \
    --db-cluster-identifier contoso-bank-uat-cartoes-faturas \
    --query 'DBClusters[0].MasterUserSecret.SecretArn' --output text)" || return 1
  secret_name="${secret_arn#"$prefix"}"
  if [[ "$secret_name" == "$secret_arn" ||
        ! "$secret_name" =~ ^rds\!cluster-[a-fA-F0-9-]{36}-[A-Za-z0-9]{6}$ ]]; then
    printf '%s\n' 'O ARN do segredo gerenciado do Aurora não corresponde à conta e à região esperadas.' >&2
    return 1
  fi

  bridge_secret_arn="$(uat ssm get-parameter \
    --name /platform/contoso-bank/uat/faturas-database/credentials-secret-arn \
    --query Parameter.Value --output text)" || return 1
  if [[ "$bridge_secret_arn" != "$secret_arn" ]]; then
    printf '%s\n' 'O ARN do Bridge não corresponde ao segredo gerenciado pelo cluster Aurora.' >&2
    return 1
  fi

  uat cloudformation deploy \
    --stack-name contoso-bank-uat-faturas-identity \
    --template-file foundation/iam/faturas/pod-identity.yaml \
    --parameter-overrides "AuroraManagedSecretName=$secret_name" \
    --capabilities CAPABILITY_NAMED_IAM --no-fail-on-empty-changeset || return 1

  # Exposto para comparações de metadados; não é a senha nem vai para o Git.
  faturas_database_secret_arn="$secret_arn"
}

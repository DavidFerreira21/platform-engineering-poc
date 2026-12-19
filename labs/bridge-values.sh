# Checagem opcional de metadados; carregue depois de labs/uat.sh.
# Nunca imprime os valores nem consulta Secrets Manager ou parâmetros por prefixo.
uat_bridge_check_metadata() (
  set +x
  set -euo pipefail
  local secret="$1" stem="/platform/contoso-bank/uat" group tuple key parameter
  local template='{' mapping='{}' ssm materialized mismatches
  local -a fields=() paths=()

  case "$secret" in
    uat-vpc)
      group=network
      fields=(vpc-id management-subnet-ids web-pci-subnet-ids web-nonpci-subnet-ids database-subnet-ids)
      ;;
    uat-iam)
      group=iam
      fields=(eks-cluster-role-arn eks-node-role-arn)
      ;;
    uat-eks)
      group=eks
      fields=(management-cluster-name=management/cluster-name
        management-cluster-endpoint=management/cluster-endpoint
        pci-cluster-name=pci/cluster-name pci-cluster-endpoint=pci/cluster-endpoint
        nonpci-cluster-name=nonpci/cluster-name nonpci-cluster-endpoint=nonpci/cluster-endpoint)
      ;;
    faturas-s3)
      group=faturas-s3
      fields=(bucket-name region)
      ;;
    faturas-database)
      group=faturas-database
      fields=(host port database region credentials-secret-arn)
      ;;
    *) echo 'Secret fora da lista de metadados verificáveis.' >&2; exit 1 ;;
  esac

  for tuple in "${fields[@]}"; do
    key="${tuple%%=*}"
    parameter="$stem/$group/${tuple#*=}"
    paths+=("$parameter")
    mapping="$(jq -c --arg key "$key" --arg parameter "$parameter" '. + {($key):$parameter}' <<<"$mapping")"
    [[ "$template" == '{' ]] || template+=','
    template+="\"$key\":\"{{ with index .data \"$key\" }}{{ . }}{{ end }}\""
  done
  template+='}'

  ssm="$(uat ssm get-parameters --names "${paths[@]}" --no-with-decryption --output json 2>/dev/null)" ||
    { echo "$secret: falha ao consultar os parâmetros SSM permitidos." >&2; exit 1; }
  materialized="$(uat_management -n external-secrets get secret "$secret" -o "go-template=$template" 2>/dev/null)" ||
    { echo "$secret: falha ao ler os campos permitidos do Secret no Management." >&2; exit 1; }

  # Os campos selecionados do Secret chegam como base64. Compare com o texto
  # do SSM codificado, sem imprimir valores e sem decodificar outros campos.
  mismatches="$(jq -ers --argjson mapping "$mapping" '
    . as [$ssm, $secret]
    | ($ssm.Parameters // []) as $params
    | if ($ssm.InvalidParameters // [] | length) != 0 or ($params | length) != ($mapping | length)
      then error("SSM não retornou todos os parâmetros permitidos")
      else
        ($mapping | to_entries) as $fields
        | [$fields[] as $field
            | [$params[] | select(.Name == $field.value and .Type == "String" and
                (.Value | type == "string" and length > 0)) | .Value] as $values
            | select(($values | length) != 1 or ($values[0] | @base64) != $secret[$field.key])
            | $field.key]
        | join(", ")
      end
  ' <(printf '%s\n' "$ssm") <(printf '%s\n' "$materialized") 2>/dev/null)" ||
    { echo "$secret: resposta inválida; confira se há parâmetros SSM String e Secret do ESO." >&2; exit 1; }

  if [[ -n "$mismatches" ]]; then
    printf '%s: faltando ou divergente: %s\n' "$secret" "$mismatches" >&2
    exit 1
  fi
  printf '%s: %s campos de metadados conferidos.\n' "$secret" "${#fields[@]}"
)

uat_bridge_check_core_values() (
  set +x
  set -euo pipefail
  local secret
  for secret in uat-iam uat-vpc uat-eks; do
    uat_bridge_check_metadata "$secret"
  done
  # Os IDs públicos são consumidos pelo lab de publicação, não pelo ESO.
  spoke_alb_subnets >/dev/null 2>&1 ||
    { echo 'ALB: as três sub-redes públicas do SSM não passaram na conferência de rede.' >&2; exit 1; }
  echo 'ALB: três sub-redes públicas conferidas no SSM e na VPC UAT.'
)

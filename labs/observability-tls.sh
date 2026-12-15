# Bootstrap de identidades efêmeras para o OTLP entre clusters, fora do Git.
# Os secrets são montados diretamente pelo kubelet; não entram no SSM.
obs_tls_target() {
  local cluster="$1"
  shift
  case "$cluster" in management) uat_management -n observability "$@";;
    nonpci) uat_workload_kubectl nonpci -n observability "$@";;
    *) return 1;;
  esac
}

obs_tls_bootstrap() (
  set +x
  set -euo pipefail
  command -v openssl >/dev/null
  local dir cluster secret ca current present expected="" exists=0 slot
  local -a slots=(management/otel-gateway-tls management/otel-agent-tls nonpci/otel-agent-tls)
  for slot in "${slots[@]}"; do
    cluster="${slot%%/*}"; secret="${slot#*/}"
    present="$(obs_tls_target "$cluster" get secret "$secret" --ignore-not-found -o name)" ||
      { echo 'Falha ao verificar o inventário mTLS. Nenhuma chave nova foi criada.' >&2; exit 1; }
    if [[ -n "$present" ]]; then
      ((exists+=1))
      current="$(obs_tls_target "$cluster" get secret "$secret" -o jsonpath='{.data.ca\.crt}' | base64 -d |
        openssl x509 -noout -fingerprint -sha256)"
      [[ -z "$expected" || "$expected" == "$current" ]] ||
        { echo 'CAs divergentes. Não substituir certificados automaticamente.' >&2; exit 1; }
      expected="$current"
      obs_tls_target "$cluster" get secret "$secret" -o jsonpath='{.data.tls\.crt}' | base64 -d |
        openssl x509 -checkend 3600 -noout >/dev/null
    fi
  done
  if ((exists == 3)); then
    echo 'Identidades mTLS da UAT reaproveitadas.'
    exit 0
  elif ((exists != 0)); then
    echo 'Bootstrap mTLS parcial. Revise e remova apenas os Secrets do lab antes de repetir.' >&2
    exit 1
  fi

  umask 077
  dir="$(mktemp -d)"
  trap 'rm -rf -- "$dir"' EXIT
  openssl req -new -x509 -nodes -newkey rsa:2048 -days 7 -sha256     -subj /CN=contoso-uat-otel-ca -addext 'basicConstraints=critical,CA:TRUE,pathlen:0'     -addext 'keyUsage=critical,keyCertSign,cRLSign' -out "$dir/ca.crt" -keyout "$dir/ca.key" 2>/dev/null
  for ca in gateway management nonpci; do
    openssl req -new -nodes -newkey rsa:2048 -subj "/CN=contoso-uat-otel-$ca"       -keyout "$dir/$ca.key" -out "$dir/$ca.csr" 2>/dev/null
    if [[ "$ca" == gateway ]]; then
      printf 'keyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:otel-gateway.observability.svc\n' >"$dir/extensions"
    else
      printf 'keyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\n' >"$dir/extensions"
    fi
    openssl x509 -req -days 7 -sha256 -in "$dir/$ca.csr" -CA "$dir/ca.crt" -CAkey "$dir/ca.key"       -CAcreateserial -extfile "$dir/extensions" -out "$dir/$ca.crt" 2>/dev/null
  done
  for slot in "${slots[@]}"; do
    cluster="${slot%%/*}"; secret="${slot#*/}"; ca="$cluster"
    [[ "$secret" != otel-gateway-tls ]] || ca=gateway
    obs_tls_target "$cluster" create secret generic "$secret"       --from-file="ca.crt=$dir/ca.crt" --from-file="tls.crt=$dir/$ca.crt"       --from-file="tls.key=$dir/$ca.key"
  done
)

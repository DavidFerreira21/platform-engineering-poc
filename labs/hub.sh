# Carregar com source labs/hub.sh a partir da raiz do repositório.
aws_hub() {
  aws --profile platform-hub --region "${HUB_REGION:-us-east-1}" --no-cli-pager "$@"
}

hub_connect() {
  hub_account="$(aws_hub sts get-caller-identity --query Account --output text)" || return
  hub_check_account "$hub_account" "${HUB_REGION:-us-east-1}" || return
  hub_arn="$(aws_hub eks describe-cluster --name platform-hub --query cluster.arn --output text)" || return
  if [[ "$hub_arn" != "arn:aws:eks:${HUB_REGION:-us-east-1}:$hub_account:cluster/platform-hub" ]]; then
    printf 'O destino retornado pela AWS diverge do Hub esperado.\n' >&2
    return 1
  fi
  kubectl --context "$hub_arn" get --raw=/readyz || return
  printf '\n'
}

hub() {
  kubectl --context "${hub_arn:?Execute hub_connect}" "$@"
}

hub_render() {
  sed "s|HUB_EKS_ARN|${hub_arn:?Execute hub_connect}|g" "$1"
}

hub_image() {
  local repository="platform-hub/$1" tag="$2" digest
  digest="$(aws_hub ecr describe-images --repository-name "$repository" \
    --image-ids "imageTag=$tag" --query 'imageDetails[0].imageDigest' --output text)" || return
  if [[ ! "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]; then
    printf 'Tag %s sem digest válido em %s.\n' "$tag" "$repository" >&2
    return 1
  fi
  printf '%s.dkr.ecr.%s.amazonaws.com/%s@%s\n' "${hub_account:?Execute hub_connect}" "${HUB_REGION:-us-east-1}" "$repository" "$digest"
}

# Verificação comum para o bootstrap e para qualquer acesso ao Hub.
hub_check_account() {
  local expected
  expected="$(python3 -c 'import yaml; c=yaml.safe_load(open("foundation/config/common.yaml"))["platform"]["aws"]; print(c["accountId"], c["region"])')" || return
  if [[ "$1 $2" != "$expected" ]]; then
    printf 'Conta/região AWS divergem do common.yaml.\n' >&2
    return 1
  fi
}

# Fixar fontes Git na revisão publicada do checkout, sem alterar versões Helm.
# Atualizações deliberadas são feitas reaplicando a Application na nova revisão.
hub_release_revision() {
  local revision remote
  revision="$(git rev-parse HEAD)" || return
  remote="$(git ls-remote --exit-code origin refs/heads/main | cut -f1)" || return
  if [[ "$revision" != "$remote" ]] || [[ -n "$(git status --porcelain)" ]]; then
    printf 'Use checkout limpo da main publicada para registrar Applications.\n' >&2
    return 1
  fi
  printf '%s\n' "$revision"
}

hub_render_app() {
  local revision
  revision="$(hub_release_revision)" || return
  hub_render "$1" | sed "s|targetRevision: main$|targetRevision: $revision|g"
}

# Esperar comparação/sync e saúde; não disparar uma sincronização manual.
hub_wait_app() {
  local app="$1" seconds="${2:-600}" mode="${3:-healthy}" start=$SECONDS document
  while (( SECONDS - start < seconds )); do
    document="$(hub -n argocd get application "$app" -o json --request-timeout=20s)" || return
    if jq -e --arg mode "$mode" '
      .spec as $spec |
      (.status.sync.comparedTo.destination.server == $spec.destination.server) and
      (.status.sync.comparedTo.destination.namespace == $spec.destination.namespace) and
      (if $spec.sources then .status.sync.comparedTo.sources == $spec.sources
       else .status.sync.comparedTo.source == $spec.source end) and
      (.status.sync.status == "Synced") and
      (if $spec.sources then
         ([ $spec.sources[].targetRevision ] == .status.sync.revisions)
       else $spec.source.targetRevision == .status.sync.revision end) and
      ($mode == "synced" or .status.health.status == "Healthy") and
      (.status.operationState.phase != "Running") and
      ((.status.conditions // []) | all(.type != "ComparisonError" and .type != "SyncError"))
    ' <<<"$document" >/dev/null; then
      return 0
    fi
    sleep 5
  done
  hub -n argocd get application "$app" -o wide >&2
  printf 'Timeout aguardando Application %s. Consultar status no Argo CD.\n' "$app" >&2
  return 1
}

# Carregar com source labs/hub.sh a partir da raiz do repositório.
aws_hub() {
  aws --profile platform-hub --region "${HUB_REGION:-us-east-1}" --no-cli-pager "$@"
}

hub_connect() {
  hub_account="$(aws_hub sts get-caller-identity --query Account --output text)" || return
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

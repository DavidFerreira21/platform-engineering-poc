# Release selection shared by Labs 04–06. Source from the repo root.
rc_prefix=platform-hub/iacstack-candidate
rc_marker=iacstack-candidate
rc_error() { printf '%s\n' "$*" >&2; return 1; }

rc_validate() {
  case "${ECR:-0}" in
    0) [[ -z "${VERSION:-}" ]] || rc_error 'VERSION só é usado com ECR=1.' ;;
    1) [[ "${VERSION:-}" =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)-(alpha|beta|rc)\.(0|[1-9][0-9]*)$ ]] ||
      rc_error 'Use ECR=1 VERSION=vX.Y.Z-alpha.N, beta.N ou rc.N.' ;;
    *) rc_error 'Use ECR=0 ou ECR=1.' ;;
  esac
}

rc_account() {
  rc_region="${HUB_REGION:-us-east-1}"
  rc_account_id="$(aws_hub sts get-caller-identity --query Account --output text)" || return
  hub_check_account "$rc_account_id" "$rc_region" || return
  rc_registry="$rc_account_id.dkr.ecr.$rc_region.amazonaws.com"
}

rc_digest() {
  local value
  value="$(aws_hub ecr describe-images --repository-name "$1" --image-ids "imageTag=$2" \
    --query 'imageDetails[0].imageDigest' --output text)" || return
  [[ "$value" =~ ^sha256:[a-f0-9]{64}$ ]] || { rc_error "Digest inválido para $1:$2"; return 1; }
  printf '%s\n' "$value"
}

rc_resolve() {
  rc_validate && rc_account || return
  rc_chart_digest="$(rc_digest "$rc_prefix/charts/iacstack-controller" "${VERSION#v}")" || return
  local d
  d="$(rc_digest "$rc_prefix/controller" "$VERSION")" || return
  rc_controller="$rc_registry/$rc_prefix/controller@$d"
  d="$(rc_digest "$rc_prefix/runner-opentofu" "$VERSION")" || return
  rc_base_tofu="$rc_registry/$rc_prefix/runner-opentofu@$d"
  d="$(rc_digest "$rc_prefix/runner-terraform" "$VERSION")" || return
  rc_base_tf="$rc_registry/$rc_prefix/runner-terraform@$d"
}

rc_pull_chart() (
  set -euo pipefail
  local dest="$1"
  export HELM_REGISTRY_CONFIG="$dest/helm-registry.json"
  trap 'rm -f -- "$HELM_REGISTRY_CONFIG"' EXIT
  aws_hub ecr get-login-password |
    helm registry login "$rc_registry" --username AWS --password-stdin >/dev/null
  local chart="$dest/iacstack-controller-${VERSION#v}.tgz"
  helm pull "oci://$rc_registry/$rc_prefix/charts/iacstack-controller" --version "${VERSION#v}" \
    --destination "$dest" >"$dest/pull.log" 2>&1 || { cat "$dest/pull.log" >&2; exit 1; }
  grep -Fxq "Digest: $rc_chart_digest" "$dest/pull.log" ||
    { rc_error 'O digest do chart baixado mudou ou não foi confirmado.'; exit 1; }
  helm show chart "$chart" | python3 -c 'import sys, yaml; c=yaml.safe_load(sys.stdin); v=sys.argv[1]; sys.exit(not(c["name"]=="iacstack-controller" and str(c["version"])==v[1:] and str(c["appVersion"])==v))' "$VERSION"
)

rc_assert_official() {
  local found
  found="$(hub -n platform-system get configmap "$rc_marker" --ignore-not-found -o name)" || return
  [[ -z "$found" ]] || rc_error 'O Hub está no modo ECR. Não instale a release oficial por cima.'
}

rc_expected() {
  hub -n platform-system get configmap "$rc_marker" -o json |
    jq -er --arg version "$VERSION" '.data | select(.version == $version) | .controller |
      select(test("@sha256:[a-f0-9]{64}$"))'
}

rc_require_marker() {
  hub -n platform-system get configmap "$rc_marker" -o json |
    jq -e --arg v "$VERSION" --arg chart "$rc_chart_digest" --arg image "$rc_controller" \
      --arg tofu "$rc_base_tofu" --arg tf "$rc_base_tf" \
      '.data == {version:$v,chart:$chart,controller:$image,tofu:$tofu,terraform:$tf}' >/dev/null
}

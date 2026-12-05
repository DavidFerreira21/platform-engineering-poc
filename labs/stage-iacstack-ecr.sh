#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
source labs/hub.sh
source labs/iacstack-release-mode.sh
rc_validate
[[ "${ECR:-0}" == 1 ]] || { rc_error 'O staging requer ECR=1 VERSION=...'; exit 1; }
for tool in aws jq oras; do command -v "$tool" >/dev/null; done
rc_account
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
umask 077
if [[ -n "${IACSTACK_BUNDLE:-}" && -n "${IACSTACK_SOURCE:-}" ]]; then
  rc_error 'Forneça IACSTACK_BUNDLE ou IACSTACK_SOURCE, não os dois.'
fi
if [[ -n "${IACSTACK_SOURCE:-}" ]]; then
  src="$(realpath -- "$IACSTACK_SOURCE")"
  [[ "${SOURCE_SHA:-}" =~ ^[a-f0-9]{40}$ ]]
  [[ "$(git -C "$src" rev-parse HEAD)" == "$SOURCE_SHA" && -z "$(git -C "$src" status --porcelain)" ]]
  # The product release packager is pinned independently of the candidate source.
  bundle="$(realpath -m -- "${IACSTACK_OUTPUT:-$HOME/.cache/iacstack-candidates/$VERSION-$SOURCE_SHA}")"
  printf 'Bundle local: %s\n' "$bundle"
  [[ ! -e "$bundle" ]] || { rc_error 'Bundle já existe. Use IACSTACK_BUNDLE para retomar sem reconstruir.'; exit 1; }
  mkdir -p -- "$bundle"
  curl -fsSL 'https://raw.githubusercontent.com/iacstack/iac-stack-controller/b95834a759acee7e2299a69b39f659e4a7550c51/.github/ci/release-bundle.sh' -o "$work/packager.sh"
  (
    cd "$src"
    export VERSION BUNDLE="$bundle" GITHUB_SHA="$SOURCE_SHA" GITHUB_SERVER_URL=https://github.com
    export GITHUB_REPOSITORY=iacstack/iac-stack-controller EVIDENCE_RUN_ID=local GITHUB_STEP_SUMMARY="$work/package-summary"
    bash "$work/packager.sh" package
  )
else
  bundle="$(realpath -- "${IACSTACK_BUNDLE:?Informe IACSTACK_BUNDLE ou IACSTACK_SOURCE e SOURCE_SHA}")"
fi
meta="$bundle/manifest.json"
jq -e --arg v "$VERSION" '.version == $v and (.source_sha | test("^[a-f0-9]{40}$")) and
  (.digests | keys == ["chart","controller","runner-opentofu","runner-terraform"]) and
  all(.digests[]; test("^sha256:[a-f0-9]{64}$"))' "$meta" >/dev/null
for part in controller runner-opentofu runner-terraform chart; do
  wanted="$(jq -er --arg part "$part" '.digests[$part]' "$meta")"
  [[ "$(jq -er '.manifests | select(length == 1) | .[0].digest' "$bundle/$part/index.json")" == "$wanted" ]]
  echo "${wanted#sha256:}  $bundle/$part/blobs/sha256/${wanted#sha256:}" | sha256sum -c --status
done

auth="$work/registry.json"
aws_hub ecr get-login-password |
  oras login --registry-config "$auth" --username AWS --password-stdin "$rc_registry" >/dev/null
copy_part() {
  local part="$1" repository="$2" tag="$3" attrs wanted result
  wanted="$(jq -er --arg part "$part" '.digests[$part]' "$meta")"
  if ! attrs="$(aws_hub ecr describe-repositories --repository-names "$repository" 2>&1)"; then
    if [[ "$attrs" != *RepositoryNotFoundException* ]]; then
      printf '%s\n' "$attrs" >&2
      return 1
    fi
    attrs="$(aws_hub ecr create-repository --repository-name "$repository" --image-tag-mutability IMMUTABLE |
      jq '{repositories:[.repository]}')"
  fi
  jq -e --arg account "$rc_account_id" '.repositories[0] | .registryId == $account and .imageTagMutability == "IMMUTABLE"' <<<"$attrs" >/dev/null
  if result="$(aws_hub ecr describe-images --repository-name "$repository" --image-ids "imageTag=$tag" 2>&1)"; then
    [[ "$(jq -er '.imageDetails[0].imageDigest' <<<"$result")" == "$wanted" ]] ||
      { rc_error "Tag $repository:$tag já aponta para outro digest."; return 1; }
  elif [[ "$result" == *ImageNotFoundException* ]]; then
    oras cp --from-oci-layout --to-registry-config "$auth" \
      "$bundle/$part@$wanted" "$rc_registry/$repository:$tag"
  else
    printf '%s\n' "$result" >&2
    return 1
  fi
  [[ "$(rc_digest "$repository" "$tag")" == "$wanted" ]]
}
for part in controller runner-opentofu runner-terraform; do
  copy_part "$part" "$rc_prefix/$part" "$VERSION"
done
# Publish the chart last: the installer will never find a chart without its three images.
copy_part chart "$rc_prefix/charts/iacstack-controller" "${VERSION#v}"
printf 'Candidata %s disponível no ECR privado. Instale com make up ECR=1 VERSION=%s\n' "$VERSION" "$VERSION"

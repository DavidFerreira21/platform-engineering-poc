#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
source labs/hub.sh
source labs/iacstack-release-mode.sh
rc_validate
[[ "${ECR:-0}" == 1 ]]
hub_connect
rc_resolve
namespace=platform-system
for name in iacstack-crd iacstack-controller; do
  found="$(hub -n argocd get application "$name" --ignore-not-found -o name)"
  [[ -z "$found" ]] || { rc_error "Application oficial $name já existe. Use um Hub limpo."; exit 1; }
done
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
umask 077
rc_pull_chart "$tmp"
chart="$tmp/iacstack-controller-${VERSION#v}.tgz"

case "${1:-}" in
  crds)
    found="$(hub -n "$namespace" get configmap "$rc_marker" --ignore-not-found -o name)"
    if [[ -n "$found" ]]; then
      rc_require_marker || { rc_error 'O Hub já está vinculado a outra candidata.'; exit 1; }
    else
      for kind in iacstacks.iacstack.io iacstackapprovals.iacstack.io; do
        found="$(hub get crd "$kind" --ignore-not-found -o name)"
        [[ -z "$found" ]] || { rc_error 'Já existem CRDs IaCStack. Este é um teste de instalação limpa.'; exit 1; }
      done
      hub -n "$namespace" create configmap "$rc_marker" --from-literal="version=$VERSION" \
        --from-literal="chart=$rc_chart_digest" --from-literal="controller=$rc_controller" \
        --from-literal="tofu=$rc_base_tofu" --from-literal="terraform=$rc_base_tf"
    fi
    helm show crds "$chart" > "$tmp/crds.yaml"
    python3 - "$tmp/crds.yaml" <<'PY'
import sys
import yaml
with open(sys.argv[1]) as f:
    names = {obj["metadata"]["name"] for obj in yaml.safe_load_all(f) if obj and obj["kind"] == "CustomResourceDefinition"}
if names != {"iacstacks.iacstack.io", "iacstackapprovals.iacstack.io"}:
    raise SystemExit("Chart candidato sem as duas CRDs esperadas.")
PY
    hub apply --server-side --dry-run=server --field-manager=iacstack-candidate -f "$tmp/crds.yaml"
    hub apply --server-side --field-manager=iacstack-candidate -f "$tmp/crds.yaml"
    hub wait --for=condition=Established crd/iacstacks.iacstack.io crd/iacstackapprovals.iacstack.io --timeout=120s
    ;;
  controller)
    rc_require_marker
    [[ "$(hub get iacstacks,iacstackapprovals -A -o json | jq '.items|length')" == 0 ]] ||
      { rc_error 'Há stacks ou aprovações no Hub; não instale a candidata por cima.'; exit 1; }
    hub apply -k control-plane/iacstack/overlays/eks
    helm --kube-context "$hub_arn" upgrade --install iacstack-controller "$chart" --skip-crds \
      -n "$namespace" --values control-plane/iacstack/values.yaml \
      --set-string "image.repository=${rc_controller%@*}" \
      --set-string "image.digest=${rc_controller#*@}" --wait --timeout 5m
    hub -n "$namespace" rollout status deployment/iacstack-controller --timeout=240s
    observed="$(hub -n "$namespace" get deployment iacstack-controller -o jsonpath='{.spec.template.spec.containers[0].image}')"
    [[ "$observed" == "$rc_controller" ]] || { rc_error 'O controller não está no digest candidato.'; exit 1; }
    printf 'IaC Stack candidata instalada: %s (%s). Chart: %s\n' "$VERSION" "$observed" "$rc_chart_digest"
    ;;
  *) rc_error 'Uso: bash labs/install-iacstack-ecr.sh crds|controller'; exit 2 ;;
esac

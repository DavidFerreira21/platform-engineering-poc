# O operador consulta a UAT. Somente o Workflow assume a Execution.
source labs/hub.sh

uat() {
  aws --profile entity-a-uat --region us-east-1 --no-cli-pager "$@"
}

uat_connect() {
  bash labs/preflight.sh --before "$1"
  hub_connect
  revision="$(git rev-parse HEAD)"
  uat_account="$(uat sts get-caller-identity --query Account --output text)"
  expected="$(python3 -c 'import yaml; c=yaml.safe_load(open("foundation/config/common.yaml"))["entities"]["entity-a"]["environments"]["uat"]; print(c["accountId"], c["region"])')"
  [[ "$uat_account us-east-1" == "$expected" ]] || { echo 'Conta ou região UAT incorreta.' >&2; return 1; }
  management_arn="arn:aws:eks:us-east-1:$uat_account:cluster/entity-a-uat-management"
  # Os add-ons têm revisão própria. A infraestrutura continua fixada no SHA publicado pela sua Application.
  if [[ "$1" == 16 || "$1" == 17 ]]; then
    infra_revision="$(hub -n argocd get application entity-a-uat-eks -o json | jq -er '
      select(.status.sync.status == "Synced" and .spec.source.targetRevision == .status.sync.revision)
      | .status.sync.revision | select(test("^[a-f0-9]{40}$"))')"
  else
    infra_revision="$revision"
  fi
  hub -n argocd get application iacstack-pipeline -o json |
    jq -e --arg sha "$infra_revision" '.status.sync.revisions == [$sha, $sha]' >/dev/null ||
    { echo 'Confira a revisão da pipeline. Para atualizar, drene as execuções e siga o Lab 05.' >&2; return 1; }
}

uat_application() {
  local name="$1"
  sed -e "s|HUB_EKS_ARN|$hub_arn|g" -e "s|MANAGEMENT_EKS_ARN|$management_arn|g" \
      -e "s|targetRevision: main$|targetRevision: $revision|" \
      "workflow-plane/argocd/hub/catalog/spoke-uat/$name.yaml" | hub apply -f -
  hub -n argocd wait "application/$name" --for="jsonpath={.status.sync.revision}=${2:-$revision}" --timeout=15m
  hub -n argocd wait "application/$name" --for="jsonpath={.status.sync.status}=Synced" --timeout=15m
}

uat_ready() {
  hub -n platform-system get iacstack "$1" -o json | jq -e --arg sha "$infra_revision" '
    .metadata.annotations["iacstack.io/revision"] == $sha and
    .status.observedGeneration == .metadata.generation and .status.resolvedSource.reference == $sha and
    any(.status.conditions[]?; .type == "Ready" and .status == "True")' >/dev/null
}

uat_wait() {
  echo "Revise o plano de $1 no Argo Workflows. Para continuar, aprove o nó approval."
  hub -n platform-system wait "iacstack/$1" --for="jsonpath={.status.resolvedSource.reference}=$revision" --timeout=15m
  hub -n platform-system wait "iacstack/$1" --for=condition=Ready --timeout=90m
  uat_ready "$1"
}

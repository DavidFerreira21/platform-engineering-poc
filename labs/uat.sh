# O operador consulta a UAT. Somente o Workflow assume a Execution.
UAT_STACK_NAMESPACE=contoso-bank-uat
source labs/hub.sh

uat() {
  aws --profile contoso-bank-uat --region us-east-1 --no-cli-pager "$@"
}

uat_connect() {
  bash labs/preflight.sh --before "$1" || return 1
  hub_connect || return 1
  hub_check_contoso_cutover || return 1
  revision="$(git rev-parse HEAD)" || return 1
  uat_account="$(uat sts get-caller-identity --query Account --output text)" || return 1
  expected="$(python3 -c 'import yaml; c=yaml.safe_load(open("foundation/config/common.yaml"))["entities"]["contoso-bank"]["environments"]["uat"]; print(c["accountId"], c["region"])')" || return 1
  [[ "$uat_account us-east-1" == "$expected" ]] || { echo 'Conta ou região UAT incorreta.' >&2; return 1; }
  management_arn="arn:aws:eks:us-east-1:$uat_account:cluster/contoso-bank-uat-management"
  hub -n argocd get application iacstack-pipeline -o json |
    jq -e --arg sha "$revision" '.status.sync.revisions == [$sha, $sha]' >/dev/null ||
    { echo 'Confira a revisão da pipeline. Para atualizar, drene as execuções e siga o Lab 04.' >&2; return 1; }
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
  hub -n "$UAT_STACK_NAMESPACE" get iacstack "$1" -o json | jq -e --arg sha "$revision" '
    .metadata.annotations["iacstack.io/revision"] == $sha and
    .status.observedGeneration == .metadata.generation and .status.resolvedSource.reference == $sha and
    any(.status.conditions[]?; .type == "Ready" and .status == "True")' >/dev/null
}

uat_wait() {
  echo "Contoso Bank (UAT) — Acompanhe $1 no Argo Workflows. NoChanges dispensa aprovação. Se o nó approval aguardar, revise o plano antes de aprovar. Em caso de Deny, confira a política."
  hub -n "$UAT_STACK_NAMESPACE" wait "iacstack/$1" --for="jsonpath={.status.resolvedSource.reference}=$revision" --timeout=15m
  hub -n "$UAT_STACK_NAMESPACE" wait "iacstack/$1" --for=condition=Ready --timeout=90m
  uat_ready "$1"
}

# Usa o contexto Management apenas neste subprocesso; não muda o kubeconfig padrão.
uat_management() (
  set -euo pipefail
  local temporary
  temporary="$(mktemp -d)"
  trap 'rm -f "$temporary/config" "$temporary/config.tmp" && rmdir "$temporary"' EXIT
  uat eks update-kubeconfig --name contoso-bank-uat-management --dry-run \
    --kubeconfig "$temporary/config" > "$temporary/config.tmp"
  mv "$temporary/config.tmp" "$temporary/config"
  kubectl --kubeconfig "$temporary/config" --context "$management_arn" "$@"
)

uat_wait_bridge() {
  local wait_for=(secretstore/uat-ssm) item
  for item in "$@"; do wait_for+=("externalsecret/$item"); done
  uat_management -n external-secrets wait "${wait_for[@]}" --for=condition=Ready --timeout=5m
}

# O Lab 26 amplia o cadastro somente após instalar o RBAC de observabilidade.
uat_register_management() {
  local repository="${1:?}" binding extra=""
  binding="$(uat_management -n observability get rolebinding uat-observability-gitops --ignore-not-found -o json)" || return
  if [[ -n "$binding" ]]; then
    jq -e '.roleRef.kind == "Role" and .roleRef.name == "uat-observability-gitops" and
      any(.subjects[]; .kind == "Group" and .name == "platform:management-addons")' <<< "$binding" >/dev/null ||
      { echo 'Confira o RoleBinding de observabilidade do Management.' >&2; return 1; }
    extra=",observability"
  fi
  sed -e "s|MANAGEMENT_EKS_ARN|${management_arn:?}|g" -e "s|GIT_REPOSITORY|$repository|g" \
      -e "/^  namespaces: /s/$/$extra/" workflow-plane/argocd/hub/bootstrap/uat.yaml | hub apply -f -
}

# Applications de workloads existem no Argo local, não na capability do Hub.
uat_local_application() {
  local name="$1" repository="$2" expected="${3:-$revision}"
  case "$name" in uat-faturas|uat-faturas-eso|uat-ping|uat-faturas-ui|uat-ping-ui) ;; *) return 1;; esac
  sed -e "s|repoURL: https://github.com/DavidFerreira21/platform-engineering-poc.git$|repoURL: $repository|" \
      -e "s|targetRevision: main$|targetRevision: $revision|" \
      "workflow-plane/argocd/management/uat/workloads/$name.yaml" | uat_management apply -f -
  uat_management -n argocd wait "application/$name" --for="jsonpath={.status.sync.revision}=$expected" --timeout=15m
  uat_management -n argocd wait "application/$name" --for="jsonpath={.status.sync.status}=Synced" --timeout=15m
  uat_management -n argocd wait "application/$name" --for="jsonpath={.status.health.status}=Healthy" --timeout=15m
}

uat_local_workload_projects() {
  local repository="$1" pci_endpoint nonpci_endpoint endpoint
  pci_endpoint="$(uat_management -n argocd get secret contoso-bank-uat-pci -o jsonpath='{.data.server}' | base64 --decode)"
  nonpci_endpoint="$(uat_management -n argocd get secret contoso-bank-uat-nonpci -o jsonpath='{.data.server}' | base64 --decode)"
  for endpoint in "$pci_endpoint" "$nonpci_endpoint"; do
    [[ "$endpoint" =~ ^https://[A-Za-z0-9.-]+[.](eks[.]amazonaws[.]com|api[.]aws)$ ]] || return 1
  done
  sed -e "s|GIT_REPOSITORY|$repository|g" -e "s|NONPCI_EKS_ENDPOINT|$nonpci_endpoint|g" \
    -e "s|PCI_EKS_ENDPOINT|$pci_endpoint|g" workflow-plane/argocd/management/uat/workloads/projects.yaml |
    uat_management apply -f -
}

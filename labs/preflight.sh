#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source labs/hub.sh
source labs/iacstack-release-mode.sh

ok() { printf '[OK] %s\n' "$*"; }
fail() { printf '[ERRO] %s\n' "$*" >&2; return 1; }
guide='Consulte labs/00-prerequisites.md'
tools() {
  local errors=0 tool version
  if ! grep -qi 'microsoft.*wsl2\|wsl2' /proc/sys/kernel/osrelease 2>/dev/null ||
     ! grep -q '^ID=ubuntu$' /etc/os-release 2>/dev/null; then
    printf '[AVISO] Ambiente de referência: Ubuntu no WSL2. Outros Linux não foram homologados.\n'
  fi
  for tool in aws terraform kubectl jq make git python3 docker curl unzip gpg; do
    if command -v "$tool" >/dev/null; then ok "$tool"; else
      printf '[ERRO] Falta %s. %s\n' "$tool" "$guide" >&2; errors=1
    fi
  done
  if command -v aws >/dev/null && ! aws --version 2>&1 | grep -q '^aws-cli/2\.'; then
    printf '[ERRO] AWS CLI v2 obrigatória. %s\n' "$guide" >&2; errors=1
  fi
  if command -v terraform >/dev/null && command -v python3 >/dev/null; then
    if ! version="$(terraform version -json)" || ! python3 -c 'import json,sys,re; v=json.load(sys.stdin)["terraform_version"]; sys.exit(not bool(re.fullmatch(r"1[.][0-9]+[.][0-9]+", v)) or tuple(map(int,v.split("."))) < (1,10,0))' <<<"$version"; then
      printf '[ERRO] Terraform 1.10+ da série 1.x. %s\n' "$guide" >&2; errors=1
    fi
  fi
  if command -v python3 >/dev/null && ! python3 -c 'import yaml'; then
    printf '[ERRO] PyYAML ausente: sudo apt install python3-yaml\n' >&2; errors=1
  fi
  if command -v kubectl >/dev/null && ! kubectl version --client >/dev/null; then
    printf '[ERRO] kubectl não executável. %s\n' "$guide" >&2; errors=1
  fi
  if command -v docker >/dev/null; then
    if ! docker info >/dev/null 2>&1; then
      printf '[ERRO] Docker indisponível. Inicie Docker Desktop e habilite a integração WSL.\n' >&2; errors=1
    fi
    if ! docker buildx version >/dev/null 2>&1; then
      printf '[ERRO] Docker Buildx indisponível. %s\n' "$guide" >&2; errors=1
    fi
  fi
  (( errors == 0 )) || return 1
}

config() {
  python3 labs/check_config.py || return 1
  local root=foundation/stacks/platform-hub temporary result
  [[ -f "$root/hub.auto.tfvars" ]] || { fail "Prepare $root/hub.auto.tfvars conforme $guide"; return 1; }
  [[ ! -f "$root/backend_override.tf" ]] || { fail 'Migração do backend pendente; consulte foundation/stacks/README.md.'; return 1; }
  git check-ignore -q "$root/hub.auto.tfvars" || { fail 'hub.auto.tfvars precisa estar ignorado pelo Git.'; return 1; }
  # Avaliar as entradas tipadas isoladamente, sem provider, backend ou AWS.
  temporary="$(mktemp -d)" || return 1
  if ! cp "$root/variables.tf" "$temporary/variables.tf"; then rm -rf "$temporary"; return 1; fi
  if ! result="$(terraform -chdir="$temporary" console -var-file="$PWD/$root/hub.auto.tfvars" <<'HCL'
var.identity_center == null ? false : (var.region == "us-east-1" && var.account_id == null && length(lookup(var.identity_center.groups, "ADMIN", toset([]))) > 0 && can(regex("^arn:aws:sso:::instance/(ssoins|ins)-[a-zA-Z0-9]+$", var.identity_center.instance_arn)) && length(trimspace(var.identity_center.region)) > 0 && alltrue([for role, ids in var.identity_center.groups : contains(["ADMIN", "EDITOR", "VIEWER"], role) && length(ids) > 0 && alltrue([for id in ids : length(trimspace(id)) > 0])]) && alltrue([for cidr in var.api_public_access_cidrs : can(cidrnetmask(cidr)) && cidr != "0.0.0.0/0"]))
HCL
)"; then rm -rf "$temporary"; return 1; fi
  rm -rf "$temporary"
  [[ "$result" == true ]] || { fail 'Informe Identity Center, grupo ADMIN e CIDRs válidos em hub.auto.tfvars, sem account_id duplicado e com região us-east-1.'; return 1; }
  aws configure list-profiles | grep -Fxq platform-hub || { fail 'Configure: aws configure sso --profile platform-hub'; return 1; }
  ok 'Cadastro, origem Git, tfvars e profile AWS'
}

identity() {
  local account
  account="$(aws_hub sts get-caller-identity --query Account --output text)" ||
    { fail 'Sessão AWS indisponível. Execute aws sso login --profile platform-hub'; return 1; }
  hub_check_account "$account" "${HUB_REGION:-us-east-1}" || return 1
  ok 'Identidade AWS corresponde ao cadastro'
}

app() {
  local name="$1" mode="${2:-healthy}"
  hub -n argocd get application "$name" -o json --request-timeout=20s |
    jq -e --arg arn "$hub_arn" --arg mode "$mode" '
      .spec.destination.server == $arn and .status.sync.status == "Synced" and
      ($mode == "synced" or .status.health.status == "Healthy") and
      (.status.operationState.phase != "Running") and
      ((.status.conditions // []) | all(.type != "ComparisonError" and .type != "SyncError"))
    ' >/dev/null
}
established() {
  hub get crd "$1" -o json --request-timeout=20s |
    jq -e 'any(.status.conditions[]?; .type == "Established" and .status == "True")' >/dev/null
}
healthy_deployment() {
  hub -n "$1" get deployment "$2" -o json --request-timeout=20s |
    jq -e '(.status.observedGeneration >= .metadata.generation) and ((.status.availableReplicas // 0) >= (.spec.replicas // 1))' >/dev/null
}
lab_ready() {
  case "$1" in
    01)
      hub_connect >/dev/null &&
      [[ "$(aws_hub eks describe-capability --cluster-name platform-hub --capability-name argocd --query capability.status --output text)" == ACTIVE ]] &&
      hub -n argocd get appprojects control-plane workflow-plane data-plane observability-plane >/dev/null &&
      hub -n argocd get secret platform-hub -o json | jq -e --arg arn "$hub_arn" '(.data.server | @base64d) == $arn' >/dev/null &&
      hub get namespace platform-system crossplane-system >/dev/null ;;
    02) app lab02-gitops-demo && hub -n platform-system get configmap lab02-gitops-demo >/dev/null ;;
    03) app argo-workflows && established workflows.argoproj.io && established workflowtemplates.argoproj.io &&
        hub -n argo-workflows get serviceaccount argo-workflow >/dev/null ;;
    04)
        if [[ "${ECR:-0}" == 1 ]]; then
          rc_expected >/dev/null && established iacstacks.iacstack.io && established iacstackapprovals.iacstack.io
        else
          rc_assert_official && app iacstack-crd && established iacstacks.iacstack.io && established iacstackapprovals.iacstack.io
        fi ;;
    05) app iacstack-pipeline &&
        { if [[ "${ECR:-0}" == 1 ]]; then
            local expected
            expected="$(rc_expected)" &&
            hub -n platform-system get deployment iacstack-controller -o json |
              jq -e --arg image "$expected" '.metadata.annotations["meta.helm.sh/release-name"] == "iacstack-controller" and .spec.template.spec.containers[0].image == $image' >/dev/null
          else
            rc_assert_official && app iacstack-controller &&
            hub -n platform-system get deployment iacstack-controller -o json |
              jq -e '.spec.template.spec.containers[0].image == "ghcr.io/iacstack/iacstack-controller:v0.1.0"' >/dev/null
          fi; } &&
        healthy_deployment platform-system iacstack-controller &&
        hub -n argo-workflows get workflowtemplate iacstack >/dev/null &&
        hub -n argo-workflows get serviceaccount iacstack-executor >/dev/null &&
        hub -n argo-workflows get configmap iacstack-common iacstack-platform iacstack-artifact-repository >/dev/null ;;
    06) app iacstack-simulator-runtime && app iacstack-simulator synced &&
        hub -n platform-system get iacstack simulator-network simulator-dependent >/dev/null ;;
    07) app crossplane-core && established functions.pkg.crossplane.io &&
        established compositeresourcedefinitions.apiextensions.crossplane.io ;;
    08) app crossplane-demo synced && hub -n platform-system get labmessage lab03-demo >/dev/null ;;
    *) return 1 ;;
  esac
}
before() {
  local step="$1" previous
  [[ "$step" =~ ^0[1-8]$ ]] || { fail 'Etapa inválida'; return 1; }
  tools || return 1
  config || return 1
  hub_release_revision >/dev/null || return 1
  [[ "$step" == 01 ]] && return 0
  identity || return 1
  local dependencies=(01)
  case "$step" in
    02|03) ;;
    04) dependencies+=(03) ;;
    05) dependencies+=(03 04) ;;
    06|07) dependencies+=(03 04 05) ;;
    08) dependencies+=(03 04 05 07) ;;
  esac
  for previous in "${dependencies[@]}"; do
    if lab_ready "$previous"; then ok "Lab $previous instalado"; else
      fail "Lab $previous ausente, incompleto ou inacessível. Confira o diagnóstico e execute make up-$previous."
      return 1
    fi
  done
}
status() {
  local step
  tools || return 1
  config || return 1
  identity || return 1
  if ! lab_ready 01; then printf '[PENDENTE] Lab 01; demais dependem do Hub.\n'; return 0; fi
  ok 'Lab 01 instalado'
  for step in 03 04 05 07; do
    if lab_ready "$step"; then ok "Lab $step instalado"; else printf '[PENDENTE] Lab %s ausente ou não pronto.\n' "$step"; fi
  done
}

case "${1:---tools}" in
  --tools) tools ;;
  --config) config ;;
  --identity) identity ;;
  --before) before "${2:?Informe a etapa}" ;;
  --status) status ;;
  *) fail 'Uso: bash labs/preflight.sh --tools | --config | --identity | --before 01..08 | --status' ;;
esac

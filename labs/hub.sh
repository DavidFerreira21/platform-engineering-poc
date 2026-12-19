# Funções usadas pelo preflight e pelos procedimentos de desmontagem.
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
  local revision remote branch="${POC_LAB_BRANCH:-$(git branch --show-current)}"
  case "$branch" in main|demo/iacstack-ec2|refactor/iacstack-ghcr|feat/argo-workflows-alb|feat/uat-gitops) ;; *) printf 'Branch de laboratório não suportada.\n' >&2; return 1 ;; esac
  revision="$(git rev-parse HEAD)" || return
  remote="$(git ls-remote --exit-code origin "refs/heads/$branch" | cut -f1)" || return
  if [[ "$revision" != "$remote" ]] || [[ -n "$(git status --porcelain)" ]]; then
    printf 'Use checkout limpo da branch publicada %s para registrar Applications.\n' "$branch" >&2
    return 1
  fi
  printf '%s\n' "$revision"
}

# Não adotar uma instalação legada que ainda pertence ao Helm.
hub_check_iacstack_owner() {
  local marker
  marker="$(hub -n platform-system get configmap iacstack-candidate --ignore-not-found -o name)" || return 1
  if [[ -n "$marker" ]]; then
    printf 'Instalação legada via Helm detectada. Revise o ownership antes de instalar pelo Argo CD.\n' >&2
    return 1
  fi
}

# Antes de instalar o novo reconciliador UAT, impeça que a origem antiga possa
# recriar os CRs ou concluir um apply sobre o mesmo backend em paralelo.
hub_check_contoso_cutover() (
  set -euo pipefail
  hub -n platform-system get iacstacks -o json |
    jq -e 'all(.items[]; (.metadata.name | startswith("contoso-bank-uat-")) | not)' >/dev/null ||
    { echo 'Há IaCStacks UAT no namespace antigo, ou o inventário não pôde ser verificado.' >&2; exit 1; }
  hub -n argocd get applications -o json |
    jq -e 'all(.items[]; ((.metadata.name | startswith("contoso-bank-uat-")) and
      (.spec.destination.namespace == "platform-system")) | not)' >/dev/null ||
    { echo 'Remova o vínculo das Applications UAT com o namespace antigo antes da troca.' >&2; exit 1; }
  hub -n argo-workflows get workflows -l iacstack.io/workflow=iacstack -o json |
    jq -e 'all(.items[];
      if ((.metadata.labels["iacstack.io/stack-name"] //
           .metadata.annotations["iacstack.io/stack-name"] // .metadata.name) | startswith("contoso-bank-uat-"))
         and ((.status.phase // "") | IN("Succeeded", "Failed", "Error") | not)
      then any(.spec.arguments.parameters[]?;
        .name == "intent" and ((try (.value | fromjson | .intent.namespace) catch "") == "contoso-bank-uat"))
      else true end)' >/dev/null ||
    { echo 'Drene os Workflows UAT antigos ou confirme o estado antes de reutilizar o backend.' >&2; exit 1; }
)

# O pipeline e os dois controllers precisam estar sincronizados na mesma
# revisão publicada antes de reutilizar um Hub com solicitações existentes.
hub_iacstack_runtime_at_revision() (
  set -euo pipefail
  local revision="$1"
  local -a apps=(iacstack-pipeline iacstack-controller iacstack-controller-contoso-uat)
  hub -n argocd get applications "${apps[@]}" -o json |
    jq -e --arg sha "$revision" --arg names "${apps[*]}" '
      ([.items[].metadata.name] | sort) == ($names | split(" ") | sort) and
      all(.items[];
        .spec.sources[1].targetRevision == $sha and
        .status.sync.revisions[1] == $sha and
        .status.sync.status == "Synced" and .status.health.status == "Healthy"
      )' >/dev/null
)

#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source labs/hub.sh

name=iacstack-ec2-demo
profile_name=iacstack-ec2-demo-profile
role=TerraformExecution-platform-hub
policy=IaCStackEC2VideoDemo
repo=https://github.com/DavidFerreira21/platform-engineering-poc.git
branch="${POC_LAB_BRANCH:-main}"
base_path=control-plane/iacstack/examples/demo-ec2
health_key=resource.customizations.health.iacstack.io_IaCStack
export POC_LAB_BRANCH="$branch"
command="${1:-}"
[[ "$command" =~ ^(prepare|repair-iam|up|status|down)$ ]] || {
  echo "Uso: $0 prepare VPC_ID SUBNET_ID AMI_ID | repair-iam | up | status | down" >&2; exit 2;
}
region="${HUB_REGION:-us-east-1}"
hub_connect >/dev/null
K=(kubectl --context "$hub_arn")
w=("${K[@]}" -n argo-workflows)
a=("${K[@]}" -n argocd)
p=("${K[@]}" -n platform-system)
a_get() { "${a[@]}" get application "$name" -o json --ignore-not-found; }
stack_get() { "${p[@]}" get iacstack "$name" -o json --ignore-not-found; }
profile_get() { "${w[@]}" get configmap "$profile_name" -o json | jq -er '.data["profile.json"]'; }
ready_runtime() {
  "${w[@]}" get workflowtemplate/iacstack -o json |
    jq -e '.spec.volumes[] | select(.name=="ec2-demo-profile")' >/dev/null ||
    { echo 'Atualize o runtime com make up-05 nesta revisão publicada.' >&2; return 1; }
  "${p[@]}" rollout status deployment/iacstack-controller --timeout=60s
}
app_apply() {
  local rev="$1" mode="$2"
  [[ "$rev" =~ ^[0-9a-f]{40}$ && "$mode" =~ ^(active|destroy)$ ]]
  sed -e "s|HUB_EKS_ARN|$hub_arn|g" -e "s|DEMO_REVISION|$rev|g" -e "s|DEMO_MODE|$mode|g" \
    workflow-plane/argocd/hub/examples/iacstack-ec2-demo.yaml |
    "${a[@]}" apply -f -
}
replace_health() {
  local current patch
  current=$("${a[@]}" get configmap argocd-cm --ignore-not-found -o json)
  patch=$(python3 - <<'PY'
import json, yaml
with open("workflow-plane/argocd/hub/examples/iacstack-ec2-demo-health.yaml") as f:
    source = yaml.safe_load(f)
print(json.dumps({k: source[k] for k in ("metadata", "data")}))
PY
)
  # Merge apenas uma chave de health; não substitui a configuração do Argo CD.
  if [[ -z "$current" ]]; then
    "${a[@]}" apply -f workflow-plane/argocd/hub/examples/iacstack-ec2-demo-health.yaml
  else
    if jq -e --arg k "$health_key" '.data[$k] != null' <<<"$current" >/dev/null; then
      echo 'Health check IaCStack existente preservado; confirme o badge durante o ensaio.'
    else
      "${a[@]}" patch configmap argocd-cm --type=merge -p "$patch"
    fi
  fi
}
status() {
  local stack
  "${a[@]}" get application "$name" --ignore-not-found
  stack=$(stack_get)
  if [[ -n "$stack" ]]; then
    jq '{generation:.metadata.generation,observedGeneration:.status.observedGeneration,
         destroy:.spec.lifecycle.destroy,phase:.status.phase,driftPending:.status.driftPending,
         lastExecution:.status.lastExecution.name,
         conditions:[.status.conditions[]? | {type,status,reason}]}' <<<"$stack"
  fi
  echo "Argo CD: $(aws_hub eks describe-capability --cluster-name platform-hub --capability-name argocd --query capability.configuration.argoCd.serverUrl --output text)"
  echo 'Argo Workflows local: https://localhost:2746 (veja o port-forward no roteiro).'
}
case "$command" in
  prepare)
    [[ $# -eq 4 ]] || { echo "Informe VPC, subnet privada e AMI." >&2; exit 2; }
    [[ "$(git remote get-url origin)" == "$repo" || "$(git remote get-url origin)" == "${repo%.git}" ]] ||
      { echo "Use origin do repositório oficial desta POC." >&2; exit 1; }
    rev="$(hub_release_revision)"
    ready_runtime
    existing_stack=$(stack_get)
    existing_app=$(a_get)
    [[ -z "$existing_stack" && -z "$existing_app" ]] || { echo 'Demo já presente; não altere o perfil de uma stack ativa.' >&2; exit 1; }
    iam=$(python3 labs/iacstack-ec2-iam.py "$hub_account" "$region" "$2" "$3" "$4")
    aws_hub ec2 describe-subnets --subnet-ids "$3" --output json |
      jq -e --arg vpc "$2" --arg account "$hub_account" '.Subnets | length==1 and (.[0] | .VpcId==$vpc and .OwnerId==$account and .State=="available" and .MapPublicIpOnLaunch==false)' >/dev/null ||
      { echo "A subnet não corresponde à VPC privada da conta Hub." >&2; exit 1; }
    routes=$(aws_hub ec2 describe-route-tables --filters "Name=association.subnet-id,Values=$3" --output json)
    if jq -e '.RouteTables | length==0' <<<"$routes" >/dev/null; then
      routes=$(aws_hub ec2 describe-route-tables --filters "Name=vpc-id,Values=$2" 'Name=association.main,Values=true' --output json)
    fi
    jq -e '.RouteTables | length==1 and all(.[0].Routes[]?; ((.GatewayId // "") | startswith("igw-") | not))' <<<"$routes" >/dev/null ||
      { echo 'A route table efetiva não é privada.' >&2; exit 1; }
    aws_hub ec2 describe-images --owners amazon --image-ids "$4" --output json |
      jq -e '.Images | length==1 and (.[0] | .State=="available" and (.Name | startswith("al2023-ami-")) and .Architecture=="x86_64" and .RootDeviceType=="ebs" and .VirtualizationType=="hvm")' >/dev/null ||
      { echo "A AMI não corresponde ao perfil x86_64/HVM/EBS." >&2; exit 1; }
    desired=$(jq -cn --arg repo "$repo" --arg rev "$rev" --arg vpc "$2" --arg subnet "$3" --arg ami "$4" '
      {repository:$repo,gitOpsRepository:$repo,configurationPath:"foundation/config",
       path:"foundation/stacks/iacstack-demo-ec2", revision:$rev, iac:"terraform",
       context:{entity:"platform",environment:"hub"}, stackNamespace:"platform-system",
       slots:["iacstack-ec2-demo"],policyProfile:"demo-ec2",
       variables:{vpc_id:$vpc,subnet_id:$subnet,ami_id:$ami}}')
    # Não sobrescrever configuração prévia; trocar parâmetros exige limpeza explícita.
    existing=$("${w[@]}" get configmap "$profile_name" --ignore-not-found -o json)
    if [[ -n "$existing" ]] && ! jq -e --argjson wanted "$desired" '(.data["profile.json"] | fromjson) == $wanted' <<<"$existing" >/dev/null; then
      echo 'Perfil existente diverge da revisão ou entradas; não sobrescrito.' >&2; exit 1
    fi
    aws_hub iam put-role-policy --role-name "$role" --policy-name "$policy" --policy-document "$iam"
    if [[ -z "$existing" ]]; then
      jq -cn --arg name "$profile_name" --arg content "$desired" '{apiVersion:"v1",kind:"ConfigMap",metadata:{name:$name},immutable:true,data:{"profile.json":$content}}' |
        "${w[@]}" create -f -
    fi
    replace_health
    echo "Preparo concluído, sem EC2. Rode $0 up para criar a intenção GitOps."
    ;;
  repair-iam)
    [[ $# -eq 1 ]] || { echo 'repair-iam não recebe argumentos.' >&2; exit 2; }
    hub_release_revision >/dev/null
    profile="$(profile_get)"
    revision="$(jq -er '.revision' <<<"$profile")"
    app="$(a_get)"
    jq -e --arg revision "$revision" --arg path "$base_path/active" \
      '.spec.source.targetRevision==$revision and .spec.source.path==$path' <<<"$app" >/dev/null ||
      { echo 'Application ativa não corresponde ao perfil preparado; não alterei IAM.' >&2; exit 1; }
    workflow="$(stack_get | jq -er '.status.execution.workflow | select(type=="string" and startswith("iacstack-ec2-demo-"))')"
    phase="$("${w[@]}" get workflow "$workflow" -o jsonpath='{.status.phase}')"
    [[ "$phase" == Failed || "$phase" == Error ]] ||
      { echo "A execução $workflow não está em falha terminal; não alterei IAM." >&2; exit 1; }
    iam="$(python3 labs/iacstack-ec2-iam.py "$hub_account" "$region" \
      "$(jq -er .variables.vpc_id <<<"$profile")" "$(jq -er .variables.subnet_id <<<"$profile")" \
      "$(jq -er .variables.ami_id <<<"$profile")")"
    aws_hub iam put-role-policy --role-name "$role" --policy-name "$policy" --policy-document "$iam"
    echo "Policy da demo atualizada para $workflow; nenhum workflow foi reiniciado."
    ;;
  up)
    ready_runtime
    revision=$(profile_get | jq -er .revision)
    [[ "$revision" == "$(hub_release_revision)" ]] || { echo 'Checkout e perfil preparado divergem.' >&2; exit 1; }
    existing_app=$(a_get)
    if [[ -n "$existing_app" ]] && jq -e --arg p "$base_path/destroy" '.spec.source.path==$p' <<<"$existing_app" >/dev/null; then
      echo 'Um teardown está em andamento; up não irá revertê-lo.' >&2; exit 1
    fi
    app_apply "$revision" active
    status
    ;;
  status) status ;;
  down)
    app=$(a_get)
    stack=$(stack_get)
    if [[ -z "$stack" ]]; then
      echo 'Stack ausente. Não remova policy/state se ela já existiu: verifique AWS e artefatos antes de limpar.' >&2
      exit 1
    fi
    revision=$(profile_get | jq -er .revision)
    if ! jq -e '.spec.lifecycle.destroy == true and .metadata.generation == .status.observedGeneration and
        any(.status.conditions[]?; .type == "Destroyed" and .status == "True")' <<<"$stack" >/dev/null; then
      if [[ -z "$app" ]]; then echo 'Application ausente; restaure-a antes de solicitar destroy.' >&2; exit 1; fi
      app_apply "$revision" destroy
      echo 'Destroy solicitado. Revise e aprove somente o plano de destroy no Argo Workflows. Depois rode down novamente.'
      exit 0
    fi
    # Verificação independente antes de remover a intenção ou IAM.
    instances=$(aws_hub ec2 describe-instances --filters Name=tag:IacStackDemo,Values="$name" \
      Name=instance-state-name,Values=pending,running,shutting-down,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output json)
    groups=$(aws_hub ec2 describe-security-groups --filters Name=tag:IacStackDemo,Values="$name" --query 'SecurityGroups[].GroupId' --output json)
    volumes=$(aws_hub ec2 describe-volumes --filters Name=tag:IacStackDemo,Values="$name" --query 'Volumes[].VolumeId' --output json)
    jq -e 'length==0' <<<"$instances" >/dev/null && jq -e 'length==0' <<<"$groups" >/dev/null &&
      jq -e 'length==0' <<<"$volumes" >/dev/null || { echo 'Ainda há recursos AWS com a tag da demo.' >&2; exit 1; }
    "${a[@]}" delete application "$name" --ignore-not-found
    "${p[@]}" delete iacstack "$name"
    "${w[@]}" delete configmap "$profile_name"
    aws_hub iam delete-role-policy --role-name "$role" --policy-name "$policy"
    echo 'Demo removida. State e artifacts foram preservados. O Hub continua ativo.'
    ;;
esac

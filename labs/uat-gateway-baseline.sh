# Prepara somente a Gateway API e a classe compartilhada, sem criar Gateways ou ALBs.
uat_gateway_install() (
  set -euo pipefail
  local target="${1:?}" name arn mode managed existing update_id status crd class
  local -a crds=(
    gatewayclasses.gateway.networking.k8s.io gateways.gateway.networking.k8s.io
    httproutes.gateway.networking.k8s.io loadbalancerconfigurations.gateway.k8s.aws
    targetgroupconfigurations.gateway.k8s.aws
  )
  case "$target" in
    management)
      gateway_kubectl() { uat_management "$@"; }
      ;;
    pci|nonpci)
      trap uat_workload_close EXIT
      uat_workload_open "$target"
      gateway_kubectl() {
        kubectl --kubeconfig "$workload_dir/workload" --context "$workload_cluster_arn" "$@"
      }
      ;;
    *) echo 'Cluster UAT inválido.' >&2; return 1 ;;
  esac

  name="contoso-bank-uat-$target"
  arn="arn:aws:eks:us-east-1:${uat_account:?}:cluster/$name"
  mode="$(uat eks describe-cluster --name "$name" --output json |
    jq -er --arg arn "$arn" '.cluster |
      select(.arn == $arn and .status == "ACTIVE" and .kubernetesNetworkConfig.elasticLoadBalancing.enabled) |
      .kubernetesNetworkConfig.elasticLoadBalancing.gatewayApi.crds.managed | tostring')"
  case "$mode" in
    null)
      managed=true
      existing="$(gateway_kubectl get crd "${crds[@]:0:3}" --ignore-not-found -o name)"
      if [[ -n "$existing" ]]; then
        managed=false
      fi
      update_id="$(uat eks update-cluster-config --name "$name" \
        --kubernetes-network-config "{\"elasticLoadBalancing\":{\"enabled\":true,\"gatewayApi\":{\"crds\":{\"managed\":$managed}}}}" \
        --query update.id --output text)" ||
        { echo "Confira eks:UpdateClusterConfig no cluster $name com o operador UAT existente." >&2; return 1; }
      status=InProgress
      for _ in {1..60}; do
        status="$(uat eks describe-update --name "$name" --update-id "$update_id" --query update.status --output text)"
        [[ "$status" == InProgress ]] || break
        sleep 10
      done
      [[ "$status" == Successful ]] || { echo "$name: atualização Gateway API em $status." >&2; return 1; }
      ;;
    true|false) ;; # Não transfere a propriedade dos CRDs já configurados.
    *) echo "$name: estado inesperado da Gateway API." >&2; return 1 ;;
  esac

  for _ in {1..60}; do
    if gateway_kubectl get crd "${crds[@]}" -o json 2>/dev/null |
      jq -e --argjson count "${#crds[@]}" '(.items | length) == $count and
        all(.items[]; any(.spec.versions[]; .name == "v1" and .served))' >/dev/null; then
      break
    fi
    sleep 5
  done
  for crd in "${crds[@]}"; do
    gateway_kubectl get crd "$crd" -o json |
      jq -e 'any(.spec.versions[]; .name == "v1" and .served)' >/dev/null ||
      { echo "$name: confira a instalação v1 do CRD $crd e seu owner." >&2; return 1; }
  done
  gateway_kubectl wait --for=condition=Established --timeout=90s "${crds[@]/#/crd/}"

  class="$(gateway_kubectl get gatewayclass eks-auto-alb --ignore-not-found -o json)"
  if [[ -z "$class" ]]; then
    gateway_kubectl apply -f observability-plane/gateway/eks-auto-alb.yaml
  else
    jq -e '.spec.controllerName == "eks.amazonaws.com/gateway-alb" and .spec.parametersRef == null' <<< "$class" >/dev/null ||
      { echo "$name: a GatewayClass existente diverge do padrão; o lab não a substitui." >&2; return 1; }
  fi
  gateway_kubectl wait --for=condition=Accepted --timeout=3m gatewayclass/eks-auto-alb
)

# shellcheck shell=bash
# Carregado depois de uat.sh e workload-private.sh. O Management só transporta TLS.
LAB22_CROSSPLANE_VERSION=2.4.3
LAB22_CROSSPLANE_REPO=https://charts.crossplane.io/stable
LAB22_XR=microservices.apps.platform.example

# Uma Application anterior pode voltar a criar objetos mesmo com o destino vazio.
# Detecte o source antigo antes de alterar qualquer Application.
uat_crossplane_guard_application() {
  local domain="$1" actual
  actual="$(uat_management -n argocd get "application/uat-$domain" --ignore-not-found -o json)" || return 1
  [[ -z "$actual" ]] && return 0
  jq -e '.spec.source.directory.include | type == "string" and contains("microservice.yaml")' <<< "$actual" >/dev/null || {
    echo "A Application anterior uat-$domain ainda está ativa. Desmonte a entrega na revisão que a instalou." >&2
    return 1
  }
}

# Nunca adote um objeto da trilha antiga automaticamente. A retomada só é
# permitida quando o UID do proprietário corresponde ao pedido deste namespace.
uat_crossplane_guard() {
  local tier="$1" domain="$2" inventory expected=(deployment/"$2" service/"$2") uid
  if [[ "$tier/$domain" == pci/faturas ]]; then
    expected+=(serviceaccount/"$domain")
  elif [[ "$tier/$domain" != nonpci/ping ]]; then
    return 1
  fi
  inventory="$(uat_workload_kubectl "$tier" -n "$domain" get "${expected[@]}" --ignore-not-found -o json)" || return 1
  [[ -z "$inventory" ]] && return 0
  # kubectl pode devolver um objeto ou uma List, conforme a cardinalidade.
  inventory="$(jq -ce '
    if .kind == "List" then (.items | select(type == "array"))
    elif (.apiVersion | type) == "string" and (.kind | type) == "string" then [.]
    else error("inventário de workloads inesperado") end
  ' <<< "$inventory")" || return 1
  jq -e 'length == 0' <<< "$inventory" >/dev/null && return 0

  uid="$(uat_workload_kubectl "$tier" -n "$domain" get "$LAB22_XR/$domain" -o jsonpath='{.metadata.uid}')" || {
    echo 'Objetos do caminho anterior existem. Use a revisão anterior para desmontar antes de migrar.' >&2
    return 1
  }
  [[ -n "$uid" ]] && jq -e --arg uid "$uid" --arg domain "$domain" '
    all(.[];
      (.metadata.annotations["argocd.argoproj.io/tracking-id"] == null) and
      any(.metadata.ownerReferences[]?; .apiVersion == "apps.platform.example/v1alpha1" and
        .kind == "Microservice" and .name == $domain and .uid == $uid and .controller == true)
    )' <<< "$inventory" >/dev/null || {
      echo 'Ownership antigo ou incompatível: não iniciar um segundo reconciliador.' >&2
      return 1
    }
}

uat_crossplane_install() (
  set -euo pipefail
  local tier="$1" chart_path="control-plane/crossplane/lab22"
  [[ "$tier" == pci || "$tier" == nonpci ]] || exit 1
  trap uat_workload_close EXIT
  uat_workload_open "$tier"
  local k=(kubectl --kubeconfig "$workload_dir/workload" --context "$workload_cluster_arn")
  # Helm instala o runtime; ele não gera nem entrega os objetos do microsserviço.
  helm --kubeconfig "$workload_dir/workload" --kube-context "$workload_cluster_arn" upgrade --install crossplane crossplane \
    --repo "$LAB22_CROSSPLANE_REPO" --version "$LAB22_CROSSPLANE_VERSION" \
    --namespace crossplane-system --create-namespace --wait --timeout 8m
  "${k[@]}" apply -f "$chart_path/composed-rbac.yaml" -f "$chart_path/function.yaml"
  "${k[@]}" wait --for=condition=Healthy function.pkg.crossplane.io/lab22-patch-and-transform --timeout=5m
  "${k[@]}" apply -f "$chart_path/$tier/xrd.yaml" -f "$chart_path/$tier/composition.yaml"
  "${k[@]}" wait --for=condition=Established "crd/$LAB22_XR" --timeout=3m
)

# shellcheck shell=bash
# Carregue depois de uat.sh e workload-private.sh.

uat_helm_guard() {
  local tier="$1" domain="$2" app="uat-$2" actual crd xr inventory
  local expected=(deployment/"$2" service/"$2")
  [[ "$tier/$domain" == pci/faturas || "$tier/$domain" == nonpci/ping ]] || return 1
  [[ "$domain" != faturas ]] || expected+=(serviceaccount/faturas)

  actual="$(uat_management -n argocd get "application/$app" --ignore-not-found -o json)" || return 1
  if [[ -n "$actual" ]]; then
    jq -e --arg path "data-plane/contoso-bank/domains/$domain/uat/application/chart" '
      .spec.source.path == $path and (.spec.source.helm | type) == "object" and
      .spec.sources == null and .spec.source.directory == null and .spec.source.kustomize == null
    ' <<< "$actual" >/dev/null || {
      echo "Application $app usa a entrega anterior. Não trocar o reconciliador em uso; veja o Lab 22." >&2
      return 1
    }
  fi

  crd="$(uat_workload_kubectl "$tier" get crd microservices.apps.platform.example --ignore-not-found -o name)" || return 1
  if [[ -n "$crd" ]]; then
    xr="$(uat_workload_kubectl "$tier" -n "$domain" get "microservices.apps.platform.example/$domain" --ignore-not-found -o name)" || return 1
    [[ -z "$xr" ]] || { echo "Pedido legado $xr ainda ativo; o Lab 22 não assume ownership." >&2; return 1; }
  fi

  if [[ "$domain" == faturas ]]; then
    crd="$(uat_workload_kubectl "$tier" get crd externalsecrets.external-secrets.io --ignore-not-found -o name)" || return 1
    [[ -z "$crd" ]] || expected+=(secretstore.external-secrets.io/faturas-ssm externalsecret.external-secrets.io/faturas-runtime)
  fi
  inventory="$(uat_workload_kubectl "$tier" -n "$domain" get "${expected[@]}" --ignore-not-found -o json)" || return 1
  [[ -z "$inventory" ]] && return 0
  jq -e --arg app "$app" --arg domain "$domain" --arg oldApp "$actual" '
    if .kind == "List" then (.items | select(type == "array"))
    elif ((.apiVersion | type) == "string" and (.kind | type) == "string") then [.]
    else error("inventário de workloads inesperado") end |
    all(.[];
      (.apiVersion | split("/") | if length > 1 then .[0] else "" end) as $group |
      $oldApp != "" and ((.metadata.ownerReferences // []) | length) == 0 and
      .metadata.annotations["argocd.argoproj.io/tracking-id"] ==
        ($app + ":" + $group + "/" + .kind + ":" + $domain + "/" + .metadata.name)
    )
  ' <<< "$inventory" >/dev/null || {
    echo "Objetos anteriores ou de outro owner em $tier/$domain. Nenhum recurso foi adotado ou excluído." >&2
    return 1
  }
}

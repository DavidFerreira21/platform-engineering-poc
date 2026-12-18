#!/usr/bin/env bash
# Teste Kubernetes local e descartável; não lê credenciais nem usa a AWS.
set -euo pipefail
context="${1:-kind-lab22}"
[[ "$context" == kind-* ]] || { echo 'Use exclusivamente um cluster kind.' >&2; exit 1; }
cd "$(dirname "$0")/.."
# shellcheck source=../labs/lab22-crossplane.sh
source labs/lab22-crossplane.sh
k=(kubectl --context "$context")
# Não permite um contexto renomeado que aponte para um destino real.
"${k[@]}" get nodes -o json | jq -e '
  (.items | length > 0) and all(.items[]; .spec.providerID | startswith("kind://"))' >/dev/null
"${k[@]}" label nodes --all karpenter.sh/nodepool=small-uat --overwrite
path=control-plane/crossplane/lab22
helm --kube-context "$context" upgrade --install crossplane crossplane --repo "$LAB22_CROSSPLANE_REPO" \
  --version "$LAB22_CROSSPLANE_VERSION" --namespace crossplane-system --create-namespace --wait --timeout 5m
"${k[@]}" apply -f "$path/composed-rbac.yaml" -f "$path/function.yaml"
"${k[@]}" wait --for=condition=Healthy function.pkg.crossplane.io/lab22-patch-and-transform --timeout=5m
"${k[@]}" apply -f "$path/nonpci/xrd.yaml" -f "$path/nonpci/composition.yaml" \
  -f workflow-plane/argocd/nonpci/bootstrap/rbac.yaml
"${k[@]}" wait --for=condition=Established "crd/$LAB22_XR" --timeout=2m
"${k[@]}" -n ping create configmap shared-sentinel --from-literal=keep=true
"${k[@]}" apply -f data-plane/entity-a/domains/ping/uat/application/microservice.yaml
"${k[@]}" -n ping wait --for=condition=Ready "$LAB22_XR/ping" --timeout=5m
uid="$("${k[@]}" -n ping get "$LAB22_XR/ping" -o jsonpath='{.metadata.uid}')"
"${k[@]}" -n ping get deployment/ping service/ping -o json |
  jq -e --arg uid "$uid" 'all(.items[]; any(.metadata.ownerReferences[]?; .uid == $uid and .controller))' >/dev/null

"${k[@]}" -n ping scale deployment/ping --replicas=0
"${k[@]}" -n ping wait '--for=jsonpath={.spec.replicas}=1' deployment/ping --timeout=5m
"${k[@]}" -n ping delete "$LAB22_XR/ping" --timeout=3m
for object in deployment/ping service/ping; do
  if "${k[@]}" -n ping get "$object" -o name --ignore-not-found | grep -q .; then
    "${k[@]}" -n ping wait --for=delete "$object" --timeout=3m
  fi
done
"${k[@]}" get namespace/ping -o name
"${k[@]}" -n ping get configmap/shared-sentinel -o name
echo 'Crossplane: pedido, reparo de drift e exclusão sem remover namespace.'

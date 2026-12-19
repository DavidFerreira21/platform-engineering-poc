#!/usr/bin/env bash
# Kind-only: sync the versioned Ping Helm chart through Argo CD without AWS.
set -euo pipefail
context="${1:-kind-lab22}"
revision="${2:-$(git rev-parse HEAD)}"
[[ "$context" == kind-* && "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 1
cd "$(dirname "$0")/.."
k=(kubectl --context "$context")
"${k[@]}" get nodes -o json | jq -e '
  (.items | length > 0) and all(.items[]; .spec.providerID | startswith("kind://"))' >/dev/null
"${k[@]}" label nodes --all karpenter.sh/nodepool=small-uat --overwrite
"${k[@]}" apply -f workflow-plane/argocd/nonpci/bootstrap/rbac.yaml
for resource in deployments.apps services; do
  "${k[@]}" auth can-i patch "$resource" -n ping --as=fixture-engine --as-group=platform:ping-gitops
  if "${k[@]}" auth can-i patch "$resource" -n default --as=fixture-engine --as-group=platform:ping-gitops; then exit 1; fi
done
"${k[@]}" -n ping create configmap shared-sentinel --from-literal=keep=true
# Usa o mesmo chart/versionamento do Argo de Management com destino local para o Kind.
helm --kube-context "$context" upgrade --install argocd argo-cd   --repo https://argoproj.github.io/argo-helm --version 10.17.0   --namespace argocd --create-namespace --wait --timeout 6m   --set dex.enabled=false --set notifications.enabled=false --set applicationSet.enabled=false   --set-string 'configs.cm.application\.resourceTrackingMethod=annotation'
debug() {
  "${k[@]}" -n argocd get application uat-ping -o yaml || true
  "${k[@]}" -n ping get deploy,svc,pods,events || true
}
trap debug ERR
sed -e "s/targetRevision: main/targetRevision: $revision/" \
    -e 's/project: ping-uat/project: default/' \
    -e 's|name: contoso-bank-uat-nonpci|server: https://kubernetes.default.svc|' \
    -e '/^  namespace: argocd$/a\  finalizers: [resources-finalizer.argocd.argoproj.io]' \
    workflow-plane/argocd/management/uat/workloads/uat-ping.yaml | "${k[@]}" apply -f -
"${k[@]}" -n argocd wait '--for=jsonpath={.status.sync.status}=Synced' application/uat-ping --timeout=5m
"${k[@]}" -n argocd wait '--for=jsonpath={.status.health.status}=Healthy' application/uat-ping --timeout=5m
"${k[@]}" -n ping get deployment/ping service/ping -o json |
  jq -e 'all(.items[]; (.metadata.annotations["argocd.argoproj.io/tracking-id"] | startswith("uat-ping:")))' >/dev/null
"${k[@]}" -n ping exec deployment/ping -- wget -qO- http://ping/healthz | grep -Fx pong
"${k[@]}" -n ping scale deployment/ping --replicas=0
"${k[@]}" -n ping wait '--for=jsonpath={.spec.replicas}=1' deployment/ping --timeout=3m
"${k[@]}" -n argocd delete application/uat-ping --timeout=3m
[[ -z "$("${k[@]}" -n ping get deployment/ping service/ping --ignore-not-found -o name)" ]]
"${k[@]}" get namespace/ping -o name
"${k[@]}" -n ping get configmap/shared-sentinel -o name

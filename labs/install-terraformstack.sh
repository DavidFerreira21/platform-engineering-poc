#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
source labs/hub.sh
hub_connect

image_tag="${HUB_IMAGE_TAG:-lab-7fc2e31cc920}"
controller_image="$(hub_image terraformstack-controller "$image_tag")"
runner_image="$(hub_image terraformstack-runner "$image_tag")"

hub wait crd/terraformstacks.platform.example.io crd/workflows.argoproj.io \
  --for=condition=Established --timeout=120s
kubectl kustomize workflow-plane/argo-workflows/terraformstack |
  sed "s|terraformstack-runner:local|$runner_image|g" | hub apply -f -
kubectl kustomize control-plane/terraformstack/overlays/eks |
  sed "s|terraformstack-controller:local|$controller_image|g" | hub apply -f -
hub -n platform-system rollout status deployment/terraformstack-controller --timeout=240s
hub -n platform-system get lease terraformstack-controller.platform.example.io
hub -n argo-workflows get workflowtemplate terraformstack

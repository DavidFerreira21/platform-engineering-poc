# Etapa 03 — Argo Workflows

[← Etapa 02](02-argocd-central.md) · [Etapa 04 →](04-terraformstack-crd.md)

## Objetivo

Executar um Workflow simples e conferir a fase e os logs no Hub EKS.

## O que será feito

Instalar o Argo Workflows com Helm, executar um Pod BusyBox e remover o Workflow de teste.

## Por que fizemos assim

O chart instala os CRDs, o controller e o Argo Server. O teste isola a execução básica antes de usar o motor com TerraformStack.

## 1. Instalar e executar

Na raiz do repositório, reutilizar a sessão AWS e o kubeconfig da Etapa 02.

```bash
source labs/hub.sh
hub_connect
helm upgrade --install argo-workflows argo-workflows \
  --repo https://argoproj.github.io/argo-helm --version 2.0.18 \
  --kube-context "$hub_arn" --namespace argo-workflows --create-namespace \
  --set crds.install=true --set crds.full=true --set singleNamespace=true \
  --set server.enabled=true --set server.secure=true \
  --set server.serviceType=ClusterIP --set 'server.authModes[0]=client' \
  --set workflow.serviceAccount.create=true --set workflow.rbac.create=true \
  --timeout 5m --wait

hub -n argo-workflows create -f - <<'EOF_WORKFLOW'
apiVersion: argoproj.io/v1alpha1
kind: Workflow
metadata:
  name: hub-workflow-smoke
spec:
  serviceAccountName: argo-workflow
  entrypoint: smoke
  templates:
    - name: smoke
      container:
        image: busybox:1.37.0
        command: [sh, -ec]
        args: ['echo "Workflow executado no Hub EKS"']
EOF_WORKFLOW
hub -n argo-workflows wait --for=jsonpath='{.status.phase}'=Succeeded \
  workflow/hub-workflow-smoke --timeout=180s
hub -n argo-workflows logs -l workflows.argoproj.io/workflow=hub-workflow-smoke -c main
hub -n argo-workflows delete workflow hub-workflow-smoke
```

## O que observar

O Workflow chega a `Succeeded` e os logs mostram `Workflow executado no Hub EKS`. A instalação Helm fica disponível para a Etapa 05.

## Evidência no Hub EKS

Em 28/11/2026, o chart 2.0.18 foi instalado no Hub limpo. O Workflow chegou a `Succeeded` e o log exibiu a mensagem esperada.

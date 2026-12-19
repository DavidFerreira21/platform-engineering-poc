# Etapa 02 — Argo Workflows

[← Bootstrap do Hub](01-platform-management-cluster.md) · [API do IaC Stack →](03-iacstack-crd.md)

## Objetivo

Instalar o Argo Workflows pelo Argo CD central no Hub EKS.

## O que será feito

Registrar a Application no projeto `workflow-plane`, sincronizar o chart Helm oficial com os values versionados e aguardar a prontidão do controller.

## 1. Conectar e preparar o namespace

O preflight confirma o Lab 01. Depois, descobrimos o ARN, verificamos a API e o AppProject e criamos o namespace onde o chart será instalado.

<!-- make:up -->
```bash
bash labs/preflight.sh --before 02
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
revision="$(git rev-parse HEAD)"
kubectl --context "${hub_arn:?}" -n argocd get appproject workflow-plane
kubectl --context "${hub_arn:?}" apply -f workflow-plane/argo-workflows/helm/namespace.yaml
```

Em um Hub que já recebeu uma instalação por Helm CLI, não executar este procedimento como migração automática. Revisar ownership e planejar a transição separadamente. O caminho principal assume um Hub limpo.

## 2. Registrar e sincronizar a Application

O `sed` preenche o ARN e o SHA publicado no [manifest](../workflow-plane/argocd/hub/catalog/argo-workflows/argo-workflows.yaml). O `apply` registra a Application; o Argo CD instala o chart e os `wait` esperam a revisão, o sync e a saúde.

<!-- make:up -->
```bash
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/argo-workflows/argo-workflows.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revisions[1]}=$revision" \
  application/argo-workflows --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/argo-workflows --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/argo-workflows --timeout=10m
```

Com a Application sincronizada, confira se as APIs de Workflow foram registradas e se os Deployments ficaram disponíveis. Prune automático permanece desligado.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get application argo-workflows
kubectl --context "${hub_arn:?}" wait --for=condition=Established crd/workflows.argoproj.io crd/workflowtemplates.argoproj.io --timeout=180s
kubectl --context "${hub_arn:?}" -n argo-workflows get deployments,pods,serviceaccounts
kubectl --context "${hub_arn:?}" -n argo-workflows wait --for=condition=Available deployment --all --timeout=300s
```

A Application deve ficar `Synced` e `Healthy`. Se a comparação ou sincronização falhar, conferir `kubectl --context "${hub_arn:?}" -n argocd describe application argo-workflows`, a associação da Access Policy e os detalhes da operação na UI. Não contornar o erro instalando em paralelo pelo Helm CLI.

## Resultado esperado

O Argo Workflows está instalado no Hub e a API já aceita Workflows e WorkflowTemplates. Nenhuma esteira do IaC Stack rodou ainda. No [Lab 03](03-iacstack-crd.md), vamos registrar a API que receberá as solicitações de infraestrutura.

## Apoio

- [Abrir a UI e diagnosticar](apoio/argo-workflows.md#3-acessar-a-interface-web)
- [Testar o Workflow manualmente](apoio/testes-eks.md#argo-workflows)
- [Publicar a UI por ALB no `make all`, com custo](apoio/argo-workflows-alb.md)

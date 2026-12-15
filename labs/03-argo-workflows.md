# Etapa 03 — Argo Workflows

[← Bootstrap do Hub](01-platform-management-cluster.md) · [Etapa 04 →](04-iacstack-crd.md)

## Objetivo

Instalar o Argo Workflows pelo Argo CD central no Hub EKS.

## O que será feito

Registrar a Application no projeto `workflow-plane`, sincronizar o chart Helm oficial com os values versionados e aguardar a prontidão do controller.

## Por que fizemos assim

O Argo CD administra o lifecycle dos add-ons da plataforma. A Application usa duas fontes: o chart Helm oficial 2.0.18 e o [values.yaml](../workflow-plane/argo-workflows/helm/values.yaml) do monorepo. O chart instala CRDs, controller, servidor e RBAC próprio. A identidade da capability possui a Access Policy administrativa do Hub; não adicionar RBAC específico ao Argo CD. O smoke test isola a execução básica antes de introduzir IaCStack. [Helm multi-source na EKS Capability](https://docs.aws.amazon.com/eks/latest/userguide/argocd-create-application.html).

## 1. Conectar e preparar o namespace

Na raiz do monorepo, usar o mesmo profile e região das etapas anteriores. O Hub deve estar registrado e o projeto `workflow-plane` disponível.

<!-- make:up -->
```bash
bash labs/preflight.sh --before 03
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

O [manifest da Application](../workflow-plane/argocd/hub/catalog/argo-workflows/argo-workflows.yaml) fixa a versão do chart, usa os values do Git e resolve o destino por ARN.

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

O auto-sync começa ao registrar a Application. Conferir projeto, ARN, chart e revisão; prune automático permanece desligado.

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get application argo-workflows
kubectl --context "${hub_arn:?}" wait --for=condition=Established crd/workflows.argoproj.io crd/workflowtemplates.argoproj.io --timeout=180s
kubectl --context "${hub_arn:?}" -n argo-workflows get deployments,pods,serviceaccounts
kubectl --context "${hub_arn:?}" -n argo-workflows wait --for=condition=Available deployment --all --timeout=300s
```

A Application deve ficar `Synced` e `Healthy`. Se a comparação ou sincronização falhar, conferir `kubectl --context "${hub_arn:?}" -n argocd describe application argo-workflows`, a associação da Access Policy e os detalhes da operação na UI. Não contornar o erro instalando em paralelo pelo Helm CLI.

## 3. Acessar a interface web

O Service permanece `ClusterIP`. Para acesso local, use o port-forward abaixo. Para publicar a UI com custo, execute [`make argo-ui`](03-argo-ui.md) separadamente. O acesso público é opcional e não faz parte de `make all`.

Em um terminal na raiz do repositório:

```bash
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
kubectl --context "${hub_arn:?}" -n argo-workflows get service argo-workflows-server
kubectl --context "${hub_arn:?}" -n argo-workflows port-forward --address 127.0.0.1 svc/argo-workflows-server 2746:2746
```

Com o port-forward ativo, abra [https://localhost:2746](https://localhost:2746). O aviso do certificado local é esperado. Se usar a URL pública do ALB, confira a impressão SHA-256 no ACM conforme o guia de publicação antes de fazer login.

Em outro terminal, na raiz do repositório, obter o token temporário da própria identidade AWS autorizada:

```bash
region="${HUB_REGION:-us-east-1}"
printf 'Bearer %s\n' "$(aws --profile platform-hub --region "$region" --no-cli-pager eks get-token --cluster-name platform-hub --query status.token --output text)"
```

Inserir o valor completo, incluindo `Bearer`, no campo de autenticação da UI. O token EKS tem validade curta (normalmente 15 minutos); gerar outro quando expirar. Não salvar, versionar ou compartilhar o token. O RBAC da identidade do operador continua valendo; não criar ServiceAccount administrativa adicional nem mudar o modo de autenticação para `server`.

Para exercitar o DAG e os logs, seguir o guia de testes manuais. Se houver erro de autenticação, conferir a validade do token, a sessão SSO e os detalhes de autorização. Se o navegador não acessar a porta pelo WSL, conferir o encaminhamento local de localhost sem expor a porta em todas as interfaces.

Ao terminar, feche o port-forward e, se tiver publicado a interface, siga o [teardown](../workflow-plane/argo-workflows/teardown.md). [Argo Server](https://argo-workflows.readthedocs.io/en/latest/argo-server/) · [Modos de autenticação](https://argo-workflows.readthedocs.io/en/latest/argo-server-auth-mode/).

O Artifact Repository S3 específico do IaCStack será configurado na Etapa 05, usando a Pod Identity preparada na Etapa 01. O smoke test desta etapa não usa artifacts.

## O que observar

Validação funcional opcional: [testes manuais no EKS](testes-eks.md#argo-workflows).

## Evidência no Hub EKS

Em 28/11/2026, o chart 2.0.18 foi instalado no Hub limpo pelo Helm CLI. O Workflow chegou a `Succeeded` e o log exibiu a mensagem esperada. Na montagem de 14/12/2026, a Application ficou `Synced` e `Healthy` e o acesso local respondeu HTTP 200. A AWS recusou o antigo NLB com `OperationNotPermitted`.

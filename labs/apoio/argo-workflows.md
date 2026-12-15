# Argo Workflows — acesso, diagnóstico e evidências

[Voltar à instalação](../02-argo-workflows.md)

## Por que fizemos assim

O Argo CD administra o lifecycle dos add-ons da plataforma. A Application usa duas fontes: o chart Helm oficial 2.0.18 e o [values.yaml](../../workflow-plane/argo-workflows/helm/values.yaml) do monorepo. O chart instala CRDs, controller, servidor e RBAC próprio. A identidade da capability possui a Access Policy administrativa do Hub; não adicionar RBAC específico ao Argo CD. O smoke test isola a execução básica antes de introduzir IaCStack. [Helm multi-source na EKS Capability](https://docs.aws.amazon.com/eks/latest/userguide/argocd-create-application.html).

## 3. Acessar a interface web

O Service permanece `ClusterIP`. Para acesso local, use o port-forward abaixo. Para publicar a UI com custo, execute [`make argo-ui`](argo-workflows-alb.md) separadamente. O acesso público é opcional e não faz parte de `make all`.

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

Ao terminar, feche o port-forward e, se tiver publicado a interface, siga o [teardown](../../workflow-plane/argo-workflows/teardown.md). [Argo Server](https://argo-workflows.readthedocs.io/en/latest/argo-server/) · [Modos de autenticação](https://argo-workflows.readthedocs.io/en/latest/argo-server-auth-mode/).

O Artifact Repository S3 específico do IaCStack será configurado na Etapa 04, usando a Pod Identity preparada na Etapa 01. O smoke test desta etapa não usa artifacts.

## Evidência no Hub EKS

Em 28/11/2026, o chart 2.0.18 foi instalado no Hub limpo pelo Helm CLI. O Workflow chegou a `Succeeded` e o log exibiu a mensagem esperada. Na montagem de 14/12/2026, a Application ficou `Synced` e `Healthy` e o acesso local respondeu HTTP 200. A AWS recusou o antigo NLB com `OperationNotPermitted`.

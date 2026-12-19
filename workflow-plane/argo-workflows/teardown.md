# Teardown — Argo Workflows (Etapa 02)

Executar antes do [teardown do Hub](../argocd/hub/teardown.md). Este procedimento pressupõe que as etapas posteriores foram limpas pelos respectivos owners. Concluir primeiro o [teardown da API IaCStack](../../control-plane/iacstack/teardown.md#etapa-03--remover-a-api), se instalada. Não remover o motor enquanto existir IaCStack que possa depender de um Workflow, inclusive para destroy.

## 1. Remover o endpoint público e conferir consumidores

Na raiz do monorepo, com o profile e região do Hub autenticados:

```bash
source labs/hub.sh
hub_connect
hub -n argocd get application argo-workflows-ui --ignore-not-found
hub -n argo-workflows get ingress argo-workflows-ui --ignore-not-found
hub -n argocd get application argo-workflows
hub -n argo-workflows get workflows,workflowtemplates
hub get crd iacstacks.iacstack.io --ignore-not-found
hub -n platform-system get deployment iacstack-controller --ignore-not-found
hub -n contoso-bank-uat get deployment iacstack-controller-contoso-uat --ignore-not-found
hub -n argo-workflows get pvc
```

Se publicou pelo Gateway, confira que a Application nova gerencia somente os quatro recursos da entrada. Remova-a em cascata com o controller ativo. Este trecho também serve de rollback sem tocar no Ingress antigo.

```bash
if hub get crd gateways.gateway.networking.k8s.io --ignore-not-found -o name | grep -q .; then
  gateway=argo-workflows-gateway-ui
  gateway_host="$(hub -n argo-workflows get gateway "$gateway" --ignore-not-found -o jsonpath='{.status.addresses[0].value}')"
  hub -n argocd delete application "$gateway" --ignore-not-found --wait=true --timeout=10m
  if [[ -n "$(hub -n argo-workflows get gateway "$gateway" --ignore-not-found -o name)" ]]; then
    echo 'Gateway ainda presente; revise a Application e o owner. Não prossiga com o teardown.' >&2
    exit 1
  fi
  if [[ -n "$gateway_host" ]]; then
    aws_hub elbv2 describe-load-balancers --output json |
      jq -e --arg dns "$gateway_host" 'all(.LoadBalancers[]; .DNSName != $dns)'
  fi
fi
```

Se o ALB continuar no inventário, pare e repita a conferência antes de desmontar a VPC. Preserve a GatewayClass compartilhada e o Service interno.

Para uma instalação **legada com Ingress**, confira o escopo da Application e autorize a remoção em cascata apenas de `argo-workflows-ui`. Espere o EKS remover o ALB antes de desmontar a VPC. Preserve o Service interno. Em uma instalação anterior, confira o seletor do Service de preview e remova somente o recurso legado do lab.

```bash
hub -n argocd delete application argo-workflows-ui --ignore-not-found --wait=true --timeout=10m
hub -n argo-workflows delete service argo-workflows-ui-preview --ignore-not-found --wait=true --timeout=8m
hub -n argo-workflows get ingress argo-workflows-ui --ignore-not-found
aws_hub elbv2 describe-load-balancers --query 'LoadBalancers[].[DNSName,State.Code]' --output table
```

Se o Ingress ou o balanceador ainda existir, interrompa e investigue. Não force finalizers. O certificado importado permanece no ACM para reutilização. Se for encerrar o lab definitivamente, confira o ARN, a tag `Name=argo-workflows-ui-lab` e a lista `InUseBy` vazia antes de autorizar separadamente a exclusão do certificado.

Se o CRD IaCStack existir, listar os CRs em todos os namespaces e concluir o destroy autorizado ou a retenção explicitamente revisada, conforme seu contrato. Interromper enquanto houver controller, CRs, templates consumidores, PVCs ou execuções ativas de etapas posteriores. Não apagar state nem remover finalizers para contornar bloqueios.

## 2. Limpar o exercício

Confirmar que a execução terminou e remover somente o Workflow de teste.

```bash
hub -n argo-workflows delete workflow hub-workflow-smoke --ignore-not-found --wait=true --timeout=120s
hub get workflows,workflowtemplates,cronworkflows -A
```

Antes de avançar, confirmar que não há outros consumidores dos CRDs do Argo Workflows em nenhum namespace. A remoção dos CRDs pode apagar CRs em todo o cluster.

## 3. Remover a Application

A Application possui finalizer de cascata para que o Argo CD remova os recursos que sincronizou. Conferir a ausência de operações ativas e revisar a lista de recursos gerenciados na UI antes da exclusão. Não executar Helm uninstall: a instalação é gerenciada pelo Argo CD, não por uma release Helm CLI.

```bash
hub -n argocd delete application argo-workflows --ignore-not-found --wait=true --timeout=300s
hub -n argo-workflows get deployments,pods,services,pvc
hub get crd workflows.argoproj.io workflowtemplates.argoproj.io --ignore-not-found
```

Se houver recursos restantes, investigar a operação e eventuais políticas de retenção do chart. Não retirar o finalizer à força. Conferir que não há workloads, armazenamento ou recursos de outros owners antes de excluir o namespace.

```bash
hub delete -f workflow-plane/argo-workflows/helm/namespace.yaml --ignore-not-found --wait=true --timeout=180s
```

Preservar os quatro AppProjects, o registro do Hub e a capability para as demais etapas. O aceite deste teardown no EKS permanece pendente.

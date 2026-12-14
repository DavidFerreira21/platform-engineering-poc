# Exercício 02 — Primeiro sync GitOps no Hub EKS

[← Etapa 01](01-platform-management-cluster.md) · [Guias das etapas](README.md)

A subida padrão não depende deste exercício de primeiro sync.

## Objetivo

Validar que o Argo CD gerenciado consegue ler o Git e sincronizar um recurso no próprio Hub EKS.

## O que será feito

- Validar o login no Argo CD com o IAM Identity Center.
- Conferir o Hub registrado e os quatro AppProjects criados na Etapa 01.
- Sincronizar automaticamente o ConfigMap de demonstração a partir de `main` e conferir a revisão e o valor aplicado.

## Por que fizemos assim

A Etapa 01 já provisiona a capability e configura o registro do Hub e os AppProjects. Nesta etapa, comprovamos a entrega de ponta a ponta. O registro por ARN permite que o Argo CD reconheça o EKS como destino. Os quatro AppProjects organizam as Applications por plano arquitetural, com permissões abertas no laboratório. O Terraform associa `AmazonEKSClusterAdminPolicy` à Access Entry automática da capability exclusivamente no Hub descartável. Os AppProjects não constituem isolamento de segurança nesta etapa; a identidade do Argo CD tem acesso administrativo ao Hub. Não replicar essa política nas spokes. [Registro de clusters](https://docs.aws.amazon.com/eks/latest/userguide/argocd-register-clusters.html) · [Permissões do Argo CD](https://docs.aws.amazon.com/eks/latest/userguide/argocd-permissions.html)

## 1. Conferir a capability e o destino

Execute da raiz do repositório com o perfil `platform-hub` autenticado. Confira a conta e o destino antes dos comandos que alteram o cluster.

<!-- make:up -->
```bash
bash labs/preflight.sh --before 02
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
kubectl --context "${hub_arn:?}" get --raw=/readyz
revision="$(git rev-parse HEAD)"
aws --profile platform-hub --region "$region" --no-cli-pager eks describe-capability \
  --cluster-name platform-hub --capability-name argocd \
  --query 'capability.{Status:status,Issues:health.issues,URL:configuration.argoCd.serverUrl}'
kubectl --context "${hub_arn:?}" -n argocd get applications
```

Com a capability em `ACTIVE`, abra a URL retornada, autentique-se pelo IAM Identity Center e confirme que o grupo autorizado consegue abrir a interface. Se houver falha no login, confira o mapeamento do grupo e o estado retornado em `Issues`.

## 2. Conferir os projetos e o registro

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get appprojects
kubectl --context "${hub_arn:?}" -n argocd get secret platform-hub -o jsonpath='{.data.server}' | base64 --decode
printf '\n'
```

Confirmar os quatro projetos e o ARN do Hub. Se estiverem ausentes, concluir o bootstrap da [Etapa 01](01-platform-management-cluster.md#4-configurar-o-argo-cd-central) antes de continuar.

## 3. Sincronizar o ConfigMap

Registrar a [Application](../workflow-plane/argocd/demo/application.yaml) no projeto `workflow-plane`, resolvendo o ARN do destino na sessão atual. A Application lê `workflow-plane/argocd/demo/manifests` na branch `main`.

<!-- make:up -->
```bash
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/demo/application.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/lab02-gitops-demo --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/lab02-gitops-demo --timeout=10m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
  application/lab02-gitops-demo --timeout=10m
```

O cadastro dispara o auto-sync; a espera acima confirma Synced/Healthy. Confira o commit e o ConfigMap:

<!-- make:up -->
```bash
kubectl --context "${hub_arn:?}" -n argocd get application lab02-gitops-demo \
  -o 'custom-columns=SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision'
kubectl --context "${hub_arn:?}" -n platform-system get configmap lab02-gitops-demo \
  -o 'jsonpath={.data.mensagem}{"\n"}'
```

Se a Application não resolver o Git ou o destino, confira `kubectl --context "${hub_arn:?}" -n argocd describe application lab02-gitops-demo`. Em caso de `Forbidden`, verifique a associação da Access Policy na Etapa 01 e o projeto indicado na Application.

## Evidência no Hub EKS

Em 28/11/2026, o Argo CD concluiu o sync manual com `Synced`, `Healthy` e operação `Succeeded`. O ConfigMap continha `definido-no-git`. Antes do ajuste, a comparação falhou por falta de permissões de leitura no cache. O grupo explícito na Access Entry, os bindings e o ConfigMap de configuração com o rótulo exigido resolveram o bloqueio naquela revisão. O modelo simplificado com Access Policy ainda precisa de aceite em um Hub limpo. [Configuração do Argo CD gerenciado](https://docs.aws.amazon.com/eks/latest/userguide/argocd-configure-settings.html)

## O que observar

- A interface abre com o login SSO. Em **Settings → Clusters**, o Hub aparece registrado pelo ARN.
- A Application fica `Synced` e `Healthy`. A revisão corresponde ao commit de `main`.
- O ConfigMap no namespace `platform-system` contém `definido-no-git`.

## Limpar o exercício

Remover somente a Application e o ConfigMap de teste. Preservar os quatro AppProjects compartilhados, o cadastro do Hub e os namespaces.

```bash
kubectl --context "${hub_arn:?}" -n argocd delete application lab02-gitops-demo --ignore-not-found --wait=true --timeout=120s
kubectl --context "${hub_arn:?}" -n platform-system delete configmap lab02-gitops-demo --ignore-not-found --wait=true --timeout=120s
```

Para desmontar também o Hub, seguir o [teardown](../workflow-plane/argocd/hub/teardown.md). Para continuar, registrar as Applications de cada componente conforme o [ciclo das Applications no Hub](../workflow-plane/argocd/hub/README.md#ciclo-das-applications). A [Etapa 03](03-argo-workflows.md) acompanha a instalação e o aceite do primeiro add-on.

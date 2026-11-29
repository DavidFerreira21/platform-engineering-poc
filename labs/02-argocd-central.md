# Etapa 02 — Primeiro sync GitOps no Hub EKS

[← Etapa 01](01-platform-management-cluster.md) · [Guias das etapas](README.md)

## Objetivo

Validar que o Argo CD gerenciado consegue ler o Git e sincronizar um recurso no próprio Hub EKS.

## O que será feito

- Validar o login no Argo CD com o IAM Identity Center.
- Registrar o Hub por ARN e verificar a autorização criada pelo Terraform.
- Sincronizar manualmente o ConfigMap de demonstração a partir de `main` e conferir a revisão e o valor aplicado.

## Por que fizemos assim

A stack da Etapa 01 já cria a capability. Nesta etapa, comprovamos a entrega de ponta a ponta. O registro por ARN permite que o Argo CD reconheça o EKS como destino. O AppProject limita o repositório, o namespace e o tipo de recurso permitidos. O Terraform associa `AmazonEKSClusterAdminPolicy` à Access Entry automática da capability exclusivamente no Hub descartável. Os AppProjects continuam limitando as Applications; a identidade do Argo CD tem acesso administrativo ao Hub. Não replicar essa política nas spokes. [Registro de clusters](https://docs.aws.amazon.com/eks/latest/userguide/argocd-register-clusters.html) · [Permissões do Argo CD](https://docs.aws.amazon.com/eks/latest/userguide/argocd-permissions.html)

## 1. Conferir a capability e o destino

Execute da raiz do repositório com o perfil `platform-hub` autenticado. Confira a conta e o destino antes dos comandos que alteram o cluster.

```bash
aws sts get-caller-identity --profile platform-hub --no-cli-pager
hub_arn="$(aws eks describe-cluster --profile platform-hub --region us-east-1 \
  --name platform-hub --query 'cluster.arn' --output text)"
argo_role_arn="$(aws eks describe-capability --profile platform-hub --region us-east-1 \
  --cluster-name platform-hub --capability-name argocd --query 'capability.roleArn' --output text)"
hub() { kubectl --context "$hub_arn" "$@"; }

aws eks describe-capability --profile platform-hub --region us-east-1 \
  --cluster-name platform-hub --capability-name argocd \
  --query 'capability.{Status:status,Issues:health.issues,URL:configuration.argoCd.serverUrl}'
hub -n argocd get applications,appprojects
```

Com a capability em `ACTIVE`, abra a URL retornada, autentique-se pelo IAM Identity Center e confirme que o grupo autorizado consegue abrir a interface. Se houver falha no login, confira o mapeamento do grupo e o estado retornado em `Issues`.

## 2. Registrar o Hub

A Etapa 01 já associa a política de acesso. Não criar Roles ou ClusterRoles adicionais para o Argo CD.

```bash
aws eks list-associated-access-policies --profile platform-hub --region us-east-1 \
  --cluster-name platform-hub --principal-arn "$argo_role_arn"
hub create namespace platform-system --dry-run=client -o yaml | hub apply -f -
hub apply -f - <<EOF_HUB
apiVersion: v1
kind: Secret
metadata:
  name: platform-hub
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
stringData:
  name: platform-hub
  server: "$hub_arn"
EOF_HUB
```

Confirmar a presença de `AmazonEKSClusterAdminPolicy` com escopo cluster. Se o Hub já estiver registrado, reutilizar o cadastro. Conferir **Settings → Clusters** na interface. [Registro do destino local](https://docs.aws.amazon.com/eks/latest/userguide/argocd-register-clusters.html#argocd-register-local).

## 3. Sincronizar o ConfigMap

Usar os manifests canônicos do [AppProject](../workflow-plane/argocd/bootstrap/project.yaml) e da [Application](../workflow-plane/argocd/bootstrap/application.yaml), resolvendo o ARN do destino na sessão atual. A Application lê `workflow-plane/argocd/demo` na branch `main`.

```bash
source labs/hub.sh
hub_connect
hub_render workflow-plane/argocd/bootstrap/project.yaml | hub apply -f -
hub_render workflow-plane/argocd/bootstrap/application.yaml | hub apply -f -
```

Abra `lab02-gitops-demo` na UI. Confira o commit, o destino `platform-system` e o diff do ConfigMap. Selecione **Sync → Synchronize** e consulte o resultado:

```bash
hub -n argocd get application lab02-gitops-demo \
  -o 'custom-columns=SYNC:.status.sync.status,HEALTH:.status.health.status,REVISION:.status.sync.revision'
hub -n platform-system get configmap lab02-gitops-demo \
  -o 'jsonpath={.data.mensagem}{"\n"}'
```

Se a Application não resolver o Git ou o destino, confira `hub -n argocd describe application lab02-gitops-demo`. Em caso de `Forbidden`, verifique o ARN da role, a associação da Access Policy e as restrições do AppProject.

## Evidência no Hub EKS

Em 28/11/2026, o Argo CD concluiu o sync manual com `Synced`, `Healthy` e operação `Succeeded`. O ConfigMap continha `definido-no-git`. Antes do ajuste, a comparação falhou por falta de permissões de leitura no cache. O grupo explícito na Access Entry, os bindings e o ConfigMap de configuração com o rótulo exigido resolveram o bloqueio naquela revisão. O modelo simplificado com Access Policy ainda precisa de aceite em um Hub limpo. [Configuração do Argo CD gerenciado](https://docs.aws.amazon.com/eks/latest/userguide/argocd-configure-settings.html)

## O que observar

- A interface abre com o login SSO. Em **Settings → Clusters**, o Hub aparece registrado pelo ARN.
- A Application fica `Synced` e `Healthy`. A revisão corresponde ao commit de `main`.
- O ConfigMap no namespace `platform-system` contém `definido-no-git`.

## Limpar o exercício

Remover a Application, o ConfigMap, o AppProject. Preservar o cadastro do Hub e o namespace para os próximos componentes.

```bash
hub -n argocd delete application lab02-gitops-demo --ignore-not-found
hub -n platform-system delete configmap lab02-gitops-demo --ignore-not-found
hub -n argocd delete appproject lab02 --ignore-not-found
```

Depois do primeiro sync, registrar os AppProjects e as Applications de cada componente conforme o [ciclo das Applications no Hub](../workflow-plane/argocd/hub/README.md#ciclo-das-applications). A [Etapa 03](03-argo-workflows.md) acompanha a instalação e o aceite do primeiro add-on.

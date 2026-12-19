# Teardown do Hub — Etapas 01–02

Se o Lab 26e foi executado, siga primeiro a [desmontagem de leitura do Hub](../../../labs/26e-hub-private-observability.md#desmontar): remova o consumidor, a configuração compartilhada e o Gateway privado antes de remover a VPC ou o cluster Management. A etapa não faz parte do `make all`.

Este procedimento desmonta o Hub construído na Etapa 01, preservando o bucket de state. Não é um destroy genérico das spokes nem dos recursos das Etapas 03–35. Se etapas posteriores foram executadas, concluir seus procedimentos de limpeza antes de remover a base, incluindo o [teardown do Argo Workflows](../../argo-workflows/teardown.md) da Etapa 02. A capability usa `RETAIN`: excluir a capability não equivale a excluir os workloads que ela gerencia.

Após limpar as [stacks da Spoke](../../../labs/apoio/teardown-uat.md) enquanto o Hub ainda está ativo, seguir o [teardown IaCStack](../../../control-plane/iacstack/teardown.md) (Simulator opcional, 04 e 03), o [teardown Argo Workflows](../../argo-workflows/teardown.md) (02) e finalmente este procedimento (01). O [teardown Crossplane](../../../control-plane/crossplane/teardown.md) é necessário somente se o ensaio histórico tiver sido instalado. Pular somente componentes nunca instalados.

## 1. Conectar e inventariar

A partir da raiz do monorepo, selecionar a mesma região e o mesmo profile usados na instalação. Renovar a sessão, conferir a identidade e o ARN, e interromper se o destino divergir.

```bash
aws sso login --profile platform-hub
source labs/hub.sh
aws_hub sts get-caller-identity
hub_connect
printf '%s\n' "$hub_arn"
hub get applications,applicationsets -A
hub get namespaces
hub get pvc -A
hub get pv
hub get services -A
hub get ingress -A
hub get nodeclaims
```

Confirmar que o ambiente corresponde à Etapa 01. Se houver Applications de outros componentes, ApplicationSets, IaCStacks, XRs, workflows, PVCs, load balancers ou recursos de etapas posteriores, interromper e concluir seu teardown específico. Não remover finalizers à força nem excluir namespaces para contornar reconciliação ou destroy pendente. Recursos externos devem ser destruídos pelos respectivos owners enquanto os controllers ainda estiverem ativos.

## 2. Remover o exercício GitOps

Confirmar que não há sync ativo nem automação recriando a Application. Remover apenas os objetos conhecidos do primeiro sync manual. Aguardar cada exclusão antes de continuar.

```bash
hub -n argocd delete application lab02-gitops-demo --ignore-not-found --wait=true --timeout=120s
hub -n platform-system delete configmap lab02-gitops-demo --ignore-not-found --wait=true --timeout=120s
hub -n default delete pod hub-network-smoke --ignore-not-found --wait=true --timeout=120s
hub get applications,applicationsets -A
```

Se ainda houver Applications ou ApplicationSets, não avançar. A exclusão de uma Application sem finalizer de cascata não garante a remoção dos recursos sincronizados; por isso o ConfigMap do exercício é removido explicitamente.

## 3. Remover o bootstrap

Remover os projetos, o registro do cluster e os namespaces somente depois de confirmar que não há consumidores. Conferir os recursos namespaced, inclusive custom resources, com a API discovery antes de excluir os namespaces.

```bash
hub -n argocd get appprojects
hub get all,configmaps,secrets,pvc -n platform-system
```

O namespace deve conter apenas objetos automáticos do Kubernetes, sem workloads ou recursos de etapas posteriores. Após revisão, executar:

```bash
argo_cm="$(hub -n argocd get configmap argocd-cm --ignore-not-found -o name)"
if [[ -n "$argo_cm" ]]; then
  hub -n argocd patch configmap argocd-cm --type=merge \
    -p '{"data":{"resource.customizations.health.iacstack.io_IaCStack":null,"resource.respectRBAC":null}}'
fi
hub delete -f workflow-plane/argocd/hub/bootstrap/projects.yaml --ignore-not-found --wait=true --timeout=120s
hub -n argocd delete secret platform-hub --ignore-not-found --wait=true --timeout=120s
hub delete -f workflow-plane/argocd/hub/bootstrap/namespaces.yaml --ignore-not-found --wait=true --timeout=180s
```

A remoção acima retira as chaves de saúde e de respeito ao RBAC da POC, sem apagar outras configurações do ConfigMap. Não excluir o namespace gerenciado `argocd` manualmente; a capability e sua associação de acesso pertencem à stack Terraform.

## 4. Destruir Foundation

Com a API ainda acessível, verificar novamente se não há PVCs, PVs ou serviços LoadBalancer/Ingress criados pelo laboratório. Capturar o ID da VPC para conferência após o destroy.

```bash
hub get pvc -A
hub get pv
hub get services,ingress -A
vpc_id="$(aws_hub eks describe-cluster --name platform-hub --query 'cluster.resourcesVpcConfig.vpcId' --output text)"
printf '%s\n' "$vpc_id"
remaining_nlbs="$(aws_hub elbv2 describe-load-balancers \
  --query "length(LoadBalancers[?VpcId=='$vpc_id'])" --output text)" &&
  test "$remaining_nlbs" = 0 || {
    printf 'Ainda há balanceadores na VPC ou a consulta falhou. Não destrua a Foundation.\n' >&2
    exit 1
  }
```

Preparar o mesmo backend da Etapa 01 e conferir o inventário do Terraform. Não reconfigurar para outro bucket durante a desmontagem.

```bash
region="${HUB_REGION:-us-east-1}"
account_id="$(aws_hub sts get-caller-identity --query Account --output text)"
state_bucket="${HUB_STATE_BUCKET:-platform-hub-tfstate-${account_id}-${region}}"
aws_hub s3api head-bucket --bucket "$state_bucket" --expected-bucket-owner "$account_id"
cd foundation/stacks/platform-hub
export TF_VAR_region="$region"
terraform init -backend-config="bucket=$state_bucket" -backend-config="region=$region"
terraform state list
terraform plan -destroy
```

Revisar o plano, conta, região, VPC e recursos. Após aprovar explicitamente a destruição:

```bash
terraform destroy
terraform state list
```

Conferir que o plano apresentado pelo destroy corresponde ao revisado. O state deve ficar sem recursos gerenciados. Se houver falha parcial, corrigir a causa e repetir o plan de destroy no mesmo backend; não remover recursos do state para ocultar falhas.

## 5. Conferir recursos residuais

```bash
aws_hub eks list-clusters
aws_hub ec2 describe-vpcs --filters "Name=vpc-id,Values=$vpc_id"
aws_hub ec2 describe-network-interfaces --filters "Name=vpc-id,Values=$vpc_id"
aws_hub ec2 describe-instances --filters "Name=vpc-id,Values=$vpc_id" "Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down"
aws_hub ec2 describe-nat-gateways --filter "Name=vpc-id,Values=$vpc_id"
aws_hub elbv2 describe-load-balancers --query "LoadBalancers[?VpcId=='$vpc_id']"
aws_hub ec2 describe-volumes --filters "Name=status,Values=available"
```

Confirmar ausência do Hub e da VPC, interfaces, instâncias e load balancers associados. NATs excluídos podem aparecer temporariamente com estado `deleted`. A listagem de volumes disponíveis é regional: verificar tags e origem antes de qualquer remoção; não excluir volumes de outros ambientes. A revisão de custos e recursos residuais faz parte do aceite.

Preservar o bucket de state e o profile SSO. A remoção definitiva do bucket é uma operação separada descrita em [Foundation](../../../foundation/stacks/README.md#desmontar-o-hub-e-remover-o-bucket).

O procedimento está documentado; a execução completa em um Hub limpo e o aceite de teardown ainda estão pendentes.

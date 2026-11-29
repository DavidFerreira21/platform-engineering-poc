# Etapas 09–14 — Foundation da spoke UAT via GitOps

[← Etapa 08](08-crossplane-gitops.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

Criar somente a role de execução como bootstrap manual na conta UAT. Depois disso, a intenção de infraestrutura vem exclusivamente do Git: Argo CD sincroniza o TerraformStack no Hub, o controller dispara o Argo Workflows e o executor assume a role de destino. Não executar terraform apply local nas spokes.

## Etapas 09–10 — Preparação e aceite do Hub

Antes de qualquer criação na spoke, concluir os aceites dos Labs 01–08, inclusive primeiro apply, aprovação, destroy controlado e recuperação do Simulator; XRD e reconciliação Crossplane; imagens por digest, autenticação do Pod Identity, transporte de artifacts e state no S3.

Usar a main publicada que inclui esta integração. Para um Hub novo, make up instala a versão atual da pipeline. Em um Hub já instalado com versão anterior, não misturar o WorkflowTemplate com os ConfigMaps de outra revisão: concluir e drenar os Workflows do Simulator, suspender as solicitações por GitOps e sincronizar a Application da pipeline do Lab 05 para a mesma revisão aprovada. Não reinstalar o Hub, nem remover CRs ou state para fazer upgrade. Conferir os digests e a revisão antes de reativar as solicitações. O upgrade de um Hub em execução precisa de aceite próprio.

Revisar os parâmetros:

| Arquivo | Responsabilidade |
| --- | --- |
| [common.yaml](../foundation/config/common.yaml) | Contas, regiões, sessão SSO, permission sets, bucket central e padrão das roles |
| [network.yaml](../foundation/config/entity-a/uat/network.yaml) | CIDR e AZs da UAT; sobrescritas de Network |
| [eks.yaml](../foundation/config/entity-a/uat/eks.yaml) | Perfis EKS habilitados, versão Kubernetes e acesso privado |
| [Perfil AWS](../workflow-plane/argo-workflows/terraformstack/aws-spoke.json) | Repositório, paths, contexto, nomes das stacks e políticas autorizadas |

O padrão continua usando os módulos Configuration, Network e EKS. Cada raiz seleciona os outputs e chama o módulo [GitOps Bridge](../foundation/modules/gitops-bridge/README.md); os módulos de infraestrutura continuam independentes e o Workflow permanece genérico. A primeira instalação habilita Management; Non-PCI fica para a Etapa 15 e PCI para a Etapa 30. O perfil inicial da spoke usa criptografia padrão do EKS, Pod Identity, sem chave KMS dedicada ou IRSA. O Hub mantém seu perfil existente. Validar versões, permissões, cotas e custos de NAT, EKS, nodes e logs antes do apply.

## Etapa 11 — Bootstrap da role em UAT

Na raiz do repositório, criar o profile de UAT a partir do cadastro. Se a sessão SSO expirou, renovar com `aws sso login --profile entity-a-uat`. [Cadastro do lab](../foundation/config/common.yaml)

```bash
make profiles PROFILE=entity-a-uat
```

Criar a role na UAT. O JSON de trust autoriza o executor do Hub. A tag aponta para a role SSO que receberá a Access Entry do EKS Management. Se a role de execução já foi criada, seguir para o anexo da policy. [JSON de trust](../foundation/iam/executor/target-trust.json)

```bash
(
  set -euo pipefail
  platform_account="$(aws configure get sso_account_id --profile platform-hub)"
  permission_set="$(aws configure get sso_role_name --profile entity-a-uat)"
  admin_arn="$(aws iam list-roles --profile entity-a-uat --path-prefix /aws-reserved/sso.amazonaws.com/ \
    --query "Roles[?starts_with(RoleName, 'AWSReservedSSO_${permission_set}_')].Arn" --output json |
    jq -er 'if length == 1 then .[0] else error("Confira a role SSO do permission set na UAT.") end')"

  aws iam create-role --profile entity-a-uat --role-name TerraformExecution-entity-a-uat \
    --assume-role-policy-document "$(sed "s/PLATFORM_ACCOUNT_ID/$platform_account/g" foundation/iam/executor/target-trust.json)" \
    --tags Key=Project,Value=platform-engineering-poc Key=Entity,Value=entity-a \
    Key=Environment,Value=uat "Key=PlatformAdminRoleArn,Value=$admin_arn"
)
```

Na conta UAT dedicada à POC, anexar a policy gerenciada e conferir se ela aparece na lista. [AdministratorAccess](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AdministratorAccess.html)

```bash
aws iam attach-role-policy --profile entity-a-uat --role-name TerraformExecution-entity-a-uat --policy-arn arn:aws:iam::aws:policy/AdministratorAccess
aws iam list-attached-role-policies --profile entity-a-uat --role-name TerraformExecution-entity-a-uat --output table
```

## Etapa 12 — Identidade e runtime da spoke

Na `main` publicada, com o checkout limpo, registrar a Application que prepara o runtime UAT. Reutilizar o ARN e a revisão deste bloco nas Etapas 13 e 14.

```bash
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
revision="$(git ls-remote --exit-code origin refs/heads/main | cut -f1)"
if [[ "$revision" == "$(git rev-parse HEAD)" && -z "$(git status --porcelain)" ]]; then
  (
    set -euo pipefail
    kubectl --context "${hub_arn:?}" get --raw=/readyz
    sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
      workflow-plane/argocd/hub/catalog/spoke-uat/terraformstack-uat-runtime.yaml |
      kubectl --context "${hub_arn:?}" apply -f -
    kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
      application/terraformstack-uat-runtime --timeout=10m
    kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
      application/terraformstack-uat-runtime --timeout=10m
    kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.health.status}=Healthy" \
      application/terraformstack-uat-runtime --timeout=10m
  )
else
  printf 'Use o checkout limpo da main publicada.\n' >&2
  false
fi
```

Confirmar que o WorkflowTemplate monta o ConfigMap imutável com aws-spoke.json e os perfis OPA Network/EKS. A Application acima concede à service account do executor acesso somente às duas solicitações UAT e ao patch de claim em status.

O primeiro Workflow de Network confirma a sessão do Hub e tenta assumir a role UAT ainda em resolve, antes de init e plan. O provider AWS assume a role de destino; o backend S3 e os artifacts continuam na identidade Pod Identity da plataforma. O resolvedor seleciona as chaves backend/entity-a/uat/network/terraform.tfstate e backend/entity-a/uat/eks/terraform.tfstate, com locking nativo. Não há bucket de state na UAT.

## Etapa 13 — Network

```bash
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/spoke-uat/entity-a-uat-network.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/entity-a-uat-network --timeout=15m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/entity-a-uat-network --timeout=15m
kubectl --context "${hub_arn:?}" -n platform-system get terraformstack entity-a-uat-network -o yaml
kubectl --context "${hub_arn:?}" -n argo-workflows get workflows
```

Na UI do Argo Workflows, revisar o plan, conta, região, revisão e hash; aprovar apenas o plano esperado pelo gate. O auto-sync entrega a solicitação, mas não autoriza automaticamente o apply AWS. A política inicial exige aprovação para mudanças e bloqueia recursos fora do escopo, CIDR público e delete/replacement em apply. Destroy explícito é separado e também exige aprovação.

```bash
kubectl --context "${hub_arn:?}" -n platform-system wait terraformstack/entity-a-uat-network --for=condition=Ready --timeout=60m
aws --profile entity-a-uat ssm get-parameters-by-path --path /platform/entity-a/uat/network --recursive --query 'Parameters[].Name' --output table
```

Esperado: VPC, 12 subnets privadas em quatro grupos e, quando NAT habilitado, subnet pública adicional de egress, IGW e NAT; ID da VPC e quatro listas CSV de subnets no Parameter Store UAT. A raiz Network seleciona os cinco outputs e instancia o módulo Terraform GitOps Bridge, que gerencia SSM durante o mesmo apply. Falha de SSM impede Ready; drift ou parâmetro ausente aparece no próximo plan. O verify normal verifica convergência.

## Etapa 14 — EKS Management

Somente após Network Ready e conferência dos cinco parâmetros de rede:

```bash
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/spoke-uat/entity-a-uat-eks.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/entity-a-uat-eks --timeout=15m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/entity-a-uat-eks --timeout=15m
kubectl --context "${hub_arn:?}" -n platform-system get terraformstack entity-a-uat-eks -o yaml
kubectl --context "${hub_arn:?}" -n argo-workflows get workflows
```

A stack depende de Network e lê os outputs publicados via data sources SSM com o provider da UAT. O módulo EKS usa web-nonpci para Management, endpoint privado, Auto Mode e Access Entry administrativa. Se a versão Kubernetes estiver nula, resolve a mais recente em suporte padrão na região; fixar a versão no YAML para controlar upgrades. Não habilitar Non-PCI ou PCI neste apply.

Revisar e aprovar o plan no Argo Workflows, depois:

```bash
kubectl --context "${hub_arn:?}" -n platform-system wait terraformstack/entity-a-uat-eks --for=condition=Ready --timeout=90m
aws --profile entity-a-uat eks describe-cluster --name entity-a-uat-management --query 'cluster.{status:status,version:version,private:resourcesVpcConfig.endpointPrivateAccess,public:resourcesVpcConfig.endpointPublicAccess}' --output table
```

Esperado: cluster ACTIVE, API privada e parâmetros eks/management/cluster-name e eks/management/cluster-endpoint publicados na UAT. Acesso kubectl requer conectividade privada autorizada; o onboarding multicluster e os add-ons serão entregues posteriormente, não criar exposição pública para contornar conectividade.

## Desmontagem e limitações

Antes de teardown do Hub, publicar intenções explícitas de destroy primeiro do EKS, depois de Network, revisar os planos, aprovar e comprovar ausência dos recursos. Não excluir Application, CR, role, state ou binding para substituir destroy. Parâmetros SSM gerenciados são removidos pelo destroy Terraform aprovado de cada stack. Antes da destruição, verificar consumidores e dependências. Retain preserva recursos e state. Não remover a flag ou chaves como atalho: a política inicial bloqueia deletes em apply. Preservar a role até o término. A Etapa 17 comprova o consumo do Bridge também por ESO; sua instalação não faz parte deste primeiro provisionamento.

**Aceite pendente:** nenhum apply AWS destas etapas foi realizado. Validar a role com STS e provider real, permissões efetivas, propagação IAM, planos OPA, dependência, disponibilidade, publicação SSM e teardown na conta UAT. Não executar apply fora do fluxo GitOps. O comando make up continua restrito a 01–08.

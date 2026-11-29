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

Na raiz do repositório, criar o profile `entity-a-uat` a partir do cadastro. O comando usa a sessão SSO já cadastrada no Lab 00 e grava a conta, a região e o permission set da UAT no profile. [Cadastro do lab](../foundation/config/common.yaml) · [Preparação do SSO](00-prerequisites.md)

```bash
make profiles PROFILE=entity-a-uat
```

Se a sessão compartilhada expirou, renovar com `aws sso login --profile entity-a-uat`. Conferir os IDs das duas contas antes de alterar o IAM.

```bash
source labs/hub.sh
aws_uat() { aws --profile entity-a-uat --no-cli-pager "$@"; }
aws_uat sts get-caller-identity --output table
aws_hub sts get-caller-identity --output table
```

Após conferir as contas e autorizar a alteração, executar o bloco na mesma sessão. A trust limita quem pode assumir a role à `TerraformStackExecutor` do Hub. A tag `PlatformAdminRoleArn` identifica a role do operador que receberá a Access Entry do EKS Management. [Trust policy](../foundation/iam/executor/target-trust.json)

```bash
(
  set -euo pipefail
  role_name=TerraformExecution-entity-a-uat
  platform_account="$(aws_hub sts get-caller-identity --query Account --output text)"
  caller_arn="$(aws_uat sts get-caller-identity --query Arn --output text)"
  [[ "$platform_account" =~ ^[0-9]{12}$ ]]
  [[ "$caller_arn" =~ ^arn:aws:sts::([0-9]{12}):assumed-role/([^/]+)/[^/]+$ ]]
  uat_account="${BASH_REMATCH[1]}"
  admin_role_name="${BASH_REMATCH[2]}"
  [[ "$uat_account" != "$platform_account" ]]
  admin_arn="$(aws_uat iam get-role --role-name "$admin_role_name" --query Role.Arn --output text)"

  trust_file="$(mktemp)"
  trap 'rm -f -- "$trust_file"' EXIT
  sed "s/PLATFORM_ACCOUNT_ID/$platform_account/g" foundation/iam/executor/target-trust.json > "$trust_file"
  if role="$(aws_uat iam get-role --role-name "$role_name" --output json 2>&1)"; then
    jq -e --slurpfile trust "$trust_file" --arg admin "$admin_arn" \
      --arg arn "arn:aws:iam::$uat_account:role/$role_name" '
        .Role | .Arn == $arn and .AssumeRolePolicyDocument == $trust[0] and
        any(.Tags[]?; .Key == "PlatformAdminRoleArn" and .Value == $admin)
      ' <<< "$role" >/dev/null || { echo 'Revise a trust, o ARN e a tag da role existente.' >&2; exit 1; }
  elif [[ "$role" == *'(NoSuchEntity)'* ]]; then
    aws_uat iam create-role --role-name "$role_name" --assume-role-policy-document "file://$trust_file" \
      --tags Key=Project,Value=platform-engineering-poc Key=Entity,Value=entity-a \
      Key=Environment,Value=uat "Key=PlatformAdminRoleArn,Value=$admin_arn"
    aws_uat iam wait role-exists --role-name "$role_name"
  else
    printf '%s\n' "$role" >&2
    exit 1
  fi

  admin_policy=arn:aws:iam::aws:policy/AdministratorAccess
  attached="$(aws_uat iam list-attached-role-policies --role-name "$role_name" \
    --query "length(AttachedPolicies[?PolicyArn=='$admin_policy'])" --output text)"
  if [[ "$attached" == 0 ]]; then
    aws_uat iam attach-role-policy --role-name "$role_name" --policy-arn "$admin_policy"
  fi
  aws_uat iam list-attached-role-policies --role-name "$role_name" --output table
)
```

A role recebe a policy gerenciada `AdministratorAccess` na conta UAT dedicada à POC. SCPs e permissions boundaries continuam valendo. As permissões de origem no Hub e os gates OPA das stacks continuam os mesmos. [Policy AdministratorAccess](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AdministratorAccess.html)

## Etapa 12 — Identidade e runtime da spoke

Manter a sessão da Etapa 11 para reutilizar o profile autenticado e a função `aws_uat` nas verificações de Network e EKS.

```bash
source labs/hub.sh
hub_connect
hub -n argo-workflows get workflowtemplate terraformstack
hub -n argo-workflows get configmap
hub_render_app workflow-plane/argocd/hub/catalog/spoke-uat/terraformstack-uat-runtime.yaml | hub apply -f -
hub_wait_app terraformstack-uat-runtime
```

Confirmar que o WorkflowTemplate monta o ConfigMap imutável com aws-spoke.json e os perfis OPA Network/EKS. A Application acima concede à service account do executor acesso somente às duas solicitações UAT e ao patch de claim em status.

O primeiro Workflow de Network confirma a sessão do Hub e tenta assumir a role UAT ainda em resolve, antes de init e plan. O provider AWS assume a role de destino; o backend S3 e os artifacts continuam na identidade Pod Identity da plataforma. O resolvedor seleciona as chaves backend/entity-a/uat/network/terraform.tfstate e backend/entity-a/uat/eks/terraform.tfstate, com locking nativo. Não há bucket de state na UAT.

## Etapa 13 — Network

```bash
hub_render_app workflow-plane/argocd/hub/catalog/spoke-uat/entity-a-uat-network.yaml | hub apply -f -
hub_wait_app entity-a-uat-network 900 synced
hub -n platform-system get terraformstack entity-a-uat-network -o yaml
hub -n argo-workflows get workflows
```

Na UI do Argo Workflows, revisar o plan, conta, região, revisão e hash; aprovar apenas o plano esperado pelo gate. O auto-sync entrega a solicitação, mas não autoriza automaticamente o apply AWS. A política inicial exige aprovação para mudanças e bloqueia recursos fora do escopo, CIDR público e delete/replacement em apply. Destroy explícito é separado e também exige aprovação.

```bash
hub -n platform-system wait terraformstack/entity-a-uat-network --for=condition=Ready --timeout=60m
aws_uat ssm get-parameters-by-path --path /platform/entity-a/uat/network --recursive --query 'Parameters[].Name' --output table
```

Esperado: VPC, 12 subnets privadas em quatro grupos e, quando NAT habilitado, subnet pública adicional de egress, IGW e NAT; ID da VPC e quatro listas CSV de subnets no Parameter Store UAT. A raiz Network seleciona os cinco outputs e instancia o módulo Terraform GitOps Bridge, que gerencia SSM durante o mesmo apply. Falha de SSM impede Ready; drift ou parâmetro ausente aparece no próximo plan. O verify normal verifica convergência.

## Etapa 14 — EKS Management

Somente após Network Ready e conferência dos cinco parâmetros de rede:

```bash
hub_render_app workflow-plane/argocd/hub/catalog/spoke-uat/entity-a-uat-eks.yaml | hub apply -f -
hub_wait_app entity-a-uat-eks 900 synced
hub -n platform-system get terraformstack entity-a-uat-eks -o yaml
hub -n argo-workflows get workflows
```

A stack depende de Network e lê os outputs publicados via data sources SSM com o provider da UAT. O módulo EKS usa web-nonpci para Management, endpoint privado, Auto Mode e Access Entry administrativa. Se a versão Kubernetes estiver nula, resolve a mais recente em suporte padrão na região; fixar a versão no YAML para controlar upgrades. Não habilitar Non-PCI ou PCI neste apply.

Revisar e aprovar o plan no Argo Workflows, depois:

```bash
hub -n platform-system wait terraformstack/entity-a-uat-eks --for=condition=Ready --timeout=90m
aws_uat eks describe-cluster --name entity-a-uat-management --query 'cluster.{status:status,version:version,private:resourcesVpcConfig.endpointPrivateAccess,public:resourcesVpcConfig.endpointPublicAccess}' --output table
```

Esperado: cluster ACTIVE, API privada e parâmetros eks/management/cluster-name e eks/management/cluster-endpoint publicados na UAT. Acesso kubectl requer conectividade privada autorizada; o onboarding multicluster e os add-ons serão entregues posteriormente, não criar exposição pública para contornar conectividade.

## Desmontagem e limitações

Antes de teardown do Hub, publicar intenções explícitas de destroy primeiro do EKS, depois de Network, revisar os planos, aprovar e comprovar ausência dos recursos. Não excluir Application, CR, role, state ou binding para substituir destroy. Parâmetros SSM gerenciados são removidos pelo destroy Terraform aprovado de cada stack. Antes da destruição, verificar consumidores e dependências. Retain preserva recursos e state. Não remover a flag ou chaves como atalho: a política inicial bloqueia deletes em apply. Preservar a role até o término. A Etapa 17 comprova o consumo do Bridge também por ESO; sua instalação não faz parte deste primeiro provisionamento.

**Aceite pendente:** nenhum apply AWS destas etapas foi realizado. Validar a role com STS e provider real, permissões efetivas, propagação IAM, planos OPA, dependência, disponibilidade, publicação SSM e teardown na conta UAT. Não executar apply fora do fluxo GitOps. O comando make up continua restrito a 01–08.

# Identidade temporária e backend do Terraform Executor

A Etapa 01 associa a role `TerraformClient` da Plataforma à ServiceAccount `argo-workflows/iacstack-executor` por EKS Pod Identity. A Client lê e grava state, lockfile e artifacts no S3 da Plataforma e pode assumir as roles `TerraformClient` dos destinos e a `TerraformExecution-platform-hub` local. O bucket central é preparado fora do lifecycle da Foundation.

## Caminho da execução

| Destino | Credenciais do provider AWS |
| --- | --- |
| Plataforma | Client da Plataforma → Execution da Plataforma |
| UAT | Client da Plataforma → Client da UAT → Execution da UAT |

A Client do destino pode assumir apenas a Execution da própria conta. As trusts permitem `sts:TagSession` nos saltos para propagar as tags transitivas da Pod Identity. As raízes AWS usam o profile temporário da pipeline com renovação pelo SDK. Backend e artifacts continuam com as credenciais de origem. O Simulator usa o provider Kubernetes. [Resolvedor](../../../workflow-plane/argo-workflows/iacstack/resolve-target.py) · [Perfis IAM com AssumeRole](https://docs.aws.amazon.com/sdkref/latest/guide/feature-assume-role-credentials.html) · [Tags da Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-id-abac.html)

A Execution da Plataforma nasce com trust na Client local. Antes de cadastrar um workload AWS para a própria Plataforma, preparar a policy de execução conforme os recursos autorizados. A trilha base cria o Hub com a sessão do operador; o Simulator é um exercício opcional.

## Onboarding de uma conta

Reutilizar as roles de destino e declarar conta, região, contexto e stacks permitidas no cadastro da pipeline. Em contas novas, preparar IAM fora do ciclo do lab. O Lab 04 instala o RBAC de claim uma vez, em `platform-system` e `contoso-bank-uat`, com Roles e RoleBindings locais para a ServiceAccount do executor. A admissão continua restringindo a gravação ao claim autorizado e vigente. Os Pods que compartilham a ServiceAccount compartilham a leitura dos IaCStacks dos namespaces explicitamente autorizados; esse executor compartilhado não é uma fronteira de segurança entre tenants. [Cadastro](../../config/common.yaml) · [Perfil AWS](../../../workflow-plane/argo-workflows/iacstack/aws-spoke.json) · [Pré-requisitos UAT](../../../labs/13-uat-iam.md#pré-requisitos)

O primeiro apply da spoke depende de identidade, binding, política e aprovação verificados. O primeiro Workflow de IAM da UAT confere a identidade efetiva da Execution antes do plan. IAM, Network, EKS, ObjectStorage e Database publicam seus metadados no SSM da conta escolhida. [Contrato de execução](../../../docs/flows/iacstack-execution-contract.md)

## Bootstrap único da UAT pela AWS CLI

A próxima montagem limpa da UAT exige as três roles abaixo, já com o escopo canônico. São pré-requisitos do lab: não são criadas pelo `make all` e sobrevivem ao teardown. A sessão SSO do operador não entra na trust da Execution.

| Role na UAT | Permissão |
| --- | --- |
| TerraformClient | Assume somente TerraformExecution-contoso-bank-uat, com propagação de tags. |
| TerraformExecution-contoso-bank-uat | PowerUserAccess e o complemento [UatEksRoles](uat-eks-policy.json) para consultar a própria role e a do ESO, gerenciar as duas roles EKS da Etapa 13 e passar as roles previstas. PowerUserAccess é ampla e exclusiva deste lab. |
| contoso-bank-uat-eso | Pod Identity do Management, namespace e ServiceAccount external-secrets. A policy `ReadVpcId` lê os metadados explícitos do Bridge no SSM. |

Para uma conta autorizada, confira os IDs nos JSONs de trust, prepare as tags com `make prepare-uat-role` e revise o ARN administrativo. Os comandos abaixo partem da raiz e criam **somente roles ausentes**. `TerraformClient` conserva o nome e pode ter sobrevivido ao teardown: se já existir, não a recrie; revise `uat-client-trust.json` e a policy inline `AssumeUatExecution` contra `uat-client-policy.json`. Atualize o vínculo para a Execution canônica apenas pelo bootstrap autorizado e após conferir o escopo; não acrescente papéis legados nem amplie permissões. Confira também trust e policy da Execution e da ESO. Não use policy administrativa irrestrita.

```bash
set -euo pipefail
uat() { aws --profile contoso-bank-uat --region us-east-1 --no-cli-pager "$@"; }
account="$(uat sts get-caller-identity --query Account --output text)"
test "$account us-east-1" = "$(python3 -c 'import yaml; c=yaml.safe_load(open("foundation/config/common.yaml"))["entities"]["contoso-bank"]["environments"]["uat"]; print(c["accountId"], c["region"])')"
cd foundation/iam/executor
render() { sed "s/UAT_ACCOUNT/$account/g" "$1"; }
execution=TerraformExecution-contoso-bank-uat
uat iam create-role --role-name TerraformClient --assume-role-policy-document file://uat-client-trust.json
uat iam put-role-policy --role-name TerraformClient --policy-name AssumeUatExecution --policy-document file://uat-client-policy.json
uat iam create-role --role-name "$execution" --assume-role-policy-document file://target-trust.json --tags file://uat-role-tags.local.json
uat iam attach-role-policy --role-name "$execution" --policy-arn arn:aws:iam::aws:policy/PowerUserAccess
uat iam put-role-policy --role-name "$execution" --policy-name UatEksRoles --policy-document "$(render uat-eks-policy.json)"
uat iam create-role --role-name contoso-bank-uat-eso --assume-role-policy-document "$(render uat-eso-trust.json)"
uat iam put-role-policy --role-name contoso-bank-uat-eso --policy-name ReadVpcId --policy-document "$(render uat-eso-policy.json)"
```

### UAT após a separação das stacks

A Execution e os recursos da raiz Terraform IAM usam `LogicalEntity=contoso-bank`, conforme `logicalId` no cadastro comum. A tag técnica `Entity=contoso-bank` acompanha os nomes AWS, o prefixo SSM e o state.

As roles Client, Execution e ESO continuam fora dos states de aplicação. O administrador revisa os templates `uat-eks-policy.json` (nomes fixos das duas roles de runtime EKS) e `uat-eso-policy.json` (metadados explícitos do SSM) e atualiza somente as policies correspondentes na conta UAT pelo procedimento autorizado de bootstrap. O ESO não lê segredos do Aurora. Não anexar acesso ao bucket de faturas aos workers; a identidade da aplicação fica para o CD.

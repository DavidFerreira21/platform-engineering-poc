# Etapa 13 — IAM da Spoke UAT

[← Runtime do IaC Stack](04-iacstack-runtime.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

Provisionar pelo Hub as roles de runtime da UAT, em um state separado da rede e dos clusters.

## O que será feito

No Hub, o Contoso Bank usa o namespace `contoso-bank-uat`. O nome técnico da stack continua como prefixo do Workflow no Argo. A intenção [`contoso-bank-uat-iam`](../data-plane/contoso-bank/core-infrastructure/uat/iam/stack.yaml) cria as roles de serviço e de nós do EKS. A identidade de Cartões e Faturas, com acesso ao bucket e ao prefixo de faturas, fica para o CD; os nós não recebem acesso a esse bucket.

### Pré-requisitos

- A Client, a Execution e a role do ESO já existem na UAT e permanecem fora do state da POC. Revise e aplique, por procedimento autorizado de bootstrap, os [templates atualizados de IAM](../foundation/iam/executor/README.md) antes do primeiro plan. O lab não altera as roles de execução por conta própria.
- A nova trilha pressupõe a **UAT vazia** de recursos do desenho anterior. Se já rodou a raiz monolítica `spoke-foundation` ou o EKS antigo, confirme o teardown na revisão anterior com os states preservados. Não force import, não apague state e não faça apply sobre a instalação anterior.

- `uat_connect` confere identidade, destino e revisão. Em seguida, checamos as roles existentes, o RBAC de claim do Hub e se sobrou o parâmetro da fundação antiga.
- `uat_application` envia a intenção pelo Argo CD central. Revise as roles, trusts e permissões no plano e aprove explicitamente no Argo Workflows para liberar `uat_wait`.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 13
for role in TerraformClient TerraformExecution-contoso-bank-uat contoso-bank-uat-eso; do
  uat iam get-role --role-name "$role" --query Role.RoleName --output text
done
legacy="$(mktemp)"
trap 'rm -f "$legacy"' EXIT
if uat ssm get-parameter --name /platform/contoso-bank/uat/spoke-foundation/vpc-id > /dev/null 2>"$legacy"; then
  echo 'A fundação antiga ainda consta no Bridge. Confira a revisão anterior antes de criar novos states.' >&2
  exit 1
fi
grep -q 'ParameterNotFound' "$legacy" || { cat "$legacy" >&2; exit 1; }
hub -n "$UAT_STACK_NAMESPACE" get role,rolebinding iacstack-executor-claim
uat_application contoso-bank-uat-iam
uat_wait contoso-bank-uat-iam
```

## Resultado esperado

A stack de IAM fica `Ready` e publica apenas os ARNs não secretos no Parameter Store. A role do executor continua preexistente. Prossiga para [Rede da UAT](14-uat-network.md).

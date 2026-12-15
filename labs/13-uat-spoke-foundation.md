# Etapa 13 — Spoke Foundation da UAT via GitOps

[← Runtime do IaC Stack](04-iacstack-runtime.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

Provisionar a Spoke Foundation via GitOps: Argo CD sincroniza o IaCStack no Hub, o controller dispara o Argo Workflows e o executor assume a role de destino. Não executar Terraform apply local nas spokes.

## O que será feito

Vamos entregar a primeira intenção de infraestrutura ao Hub. Ela cria a rede e o EKS Management na conta UAT e publica os metadados do GitOps Bridge. Para só esta etapa, use `make up-13`; `make uat` continua pelas etapas 15–17.

## Pré-requisitos para a Spoke Foundation

As roles `TerraformClient` e `TerraformExecution-entity-a-uat`, suas policies e trusts **já existem na conta UAT** e ficam fora da reconstrução do lab. Em outra conta, a base de IAM pode ser provisionada previamente via CloudFormation ou mecanismo equivalente. Não recriar nem editar as roles no fluxo deste guia. O primeiro Workflow confere conta, região, identidade assumida e backend antes do plan.

Para um Hub novo, `make up` instala a trilha base sem os exercícios de Simulator e LabMessage. Para um Hub existente, usar a Application da pipeline do Lab 04 na mesma revisão aprovada do WorkflowTemplate e dos ConfigMaps. Drenar execuções ativas antes de atualizar o runtime; não remover CRs ou state para fazer upgrade.

Revisar os parâmetros:

| Arquivo | Responsabilidade |
| --- | --- |
| [common.yaml](../foundation/config/common.yaml) | Contas, regiões, sessão SSO, permission sets, bucket central e padrão das roles |
| [network.yaml](../foundation/config/entity-a/uat/network.yaml) | CIDR e AZs da UAT; sobrescritas de Network |
| [eks.yaml](../foundation/config/entity-a/uat/eks.yaml) | Perfis EKS habilitados, versão Kubernetes e acesso privado |
| [Perfil AWS](../workflow-plane/argo-workflows/iacstack/aws-spoke.json) | Repositório, paths, contexto, nomes das stacks e políticas autorizadas |

A [intenção IaCStack](../data-plane/entity-a/core-infrastructure/uat/spoke-foundation/stack.yaml) fica no Data Plane. A [Application que a sincroniza](../workflow-plane/argocd/hub/catalog/spoke-uat/entity-a-uat-spoke-foundation.yaml) fica no catálogo do Hub.

O padrão continua usando os módulos Configuration, Network e EKS. Cada raiz seleciona os outputs e chama o módulo [GitOps Bridge](../foundation/modules/gitops-bridge/README.md); os módulos de infraestrutura continuam independentes e o Workflow permanece genérico. A Spoke Foundation provisiona Management; PCI e Non-PCI entram juntos na Etapa 15. O perfil inicial da spoke usa criptografia padrão do EKS, Pod Identity, sem chave KMS dedicada ou IRSA. O Hub mantém seu perfil existente. Validar versões, permissões, cotas e custos de NAT, EKS, nodes e logs antes do apply.

## Por que fizemos assim

A Client do Hub mantém backend e artifacts e assume a Client da UAT. Só a Execution da UAT opera a infraestrutura. O [bootstrap IAM](../foundation/iam/executor/README.md) ocorre uma vez. Usar a mesma revisão publicada para pipeline e Applications. O Make não aprova planos nem cria roles de bootstrap.

### Exceção de acesso no laboratório

O EKS Management da UAT tem endpoint privado e endpoint público IPv4 com `0.0.0.0/0` para simplificar a montagem e a desmontagem do lab descartável. **Qualquer origem IPv4 pode alcançar essa API pública.** IAM, Access Entry e RBAC continuam exigidos. Usar apenas na conta isolada de laboratório, sem dados reais; não reutilizar essa abertura em produção. O Hub possui a mesma exceção. Os clusters de workload permanecem privados.

## Subir a Spoke Foundation

Antes de iniciar, confira se a rede ou o state anterior ainda têm recursos. Não sobreponha fundações.

- `uat_connect` confirma as contas e a revisão; as consultas IAM e RBAC conferem as identidades e o acesso de execução.
- `uat_application` sincroniza a intenção no Hub; `uat_wait` espera a stack ficar pronta. Enquanto ele espera, revise e aprove o plano na UI conforme a próxima seção.

<!-- make:up -->
```bash
source labs/uat.sh
uat_connect 13
for role in TerraformClient TerraformExecution-entity-a-uat entity-a-uat-eso; do
  uat iam get-role --role-name "$role" --query Role.RoleName --output text
done
hub -n platform-system get role,rolebinding iacstack-executor-claim
uat_application entity-a-uat-spoke-foundation
uat_wait entity-a-uat-spoke-foundation
```

## O que observar

Na UI do Argo Workflows, abrir o nó `plan` e revisar o plano nativo nos **Logs** ou no artifact `plan-review`. Conferir conta, região e revisão da execução. Abrir o nó `approval`, selecionar **Resume**, escolher `Approve` e confirmar. A pipeline vincula a decisão ao plano dessa execução. Após a decisão, o plano permanece no nó `plan` e o resultado da aplicação aparece em `apply`. A política exige aprovação para mudanças e bloqueia recursos fora do escopo, CIDR público na VPC, exposição fora da exceção do Management UAT e delete/replacement em apply. Destroy explícito é separado e também exige aprovação.

A raiz prepara a VPC, quatro grupos privados de três subnets (Management, PCI, Non-PCI e Database, uma por AZ), egress conforme o perfil de rede e apenas o EKS Management. O módulo EKS cria as roles e o Access Entry de que o cluster precisa. O catálogo de add-ons, o Argo CD local e o ESO ficam para as etapas seguintes.

O Bridge publica sete parâmetros não secretos no mesmo apply: ID da VPC, quatro listas de subnets, nome e endpoint do Management. O próprio Management usa diretamente as saídas do módulo Network, sem depender de parâmetros SSM que ainda seriam criados nesse apply.

**Reconstrução limpa:** usar uma revisão publicada que contenha a configuração, o perfil e a política OPA correspondentes. O novo slot `entity-a-uat-spoke-foundation` usa uma chave separada. Antes do primeiro apply, confirmar que o ciclo anterior foi desmontado; se houver rede ou state legado ainda com recursos, parar. Não remover o state antigo nem aplicar as duas fundações no mesmo ambiente.

## Resultado esperado

A stack fica `Ready` após o apply aprovado. A UAT fica com VPC, 12 subnets privadas, EKS Management e os sete parâmetros no SSM. PCI e Non-PCI ainda não foram criados; o [Lab 15](15-uat-eks.md) reutiliza essa rede.

## Validação opcional

Para conferir o cluster e o Bridge no EKS, use os [testes manuais da Spoke Foundation](apoio/testes-eks.md#spoke-foundation). O [teste manual de rede e Management](apoio/rede-management-uat.md) verifica o Bridge antes de iniciar os clusters privados.

## Desmontagem e limitações

Desmontar primeiro os workloads dependentes, depois a Spoke Foundation, por intenções explícitas de destroy via GitOps e com planos aprovados. O destroy da fundação abrange Management, rede e parâmetros do Bridge. Não excluir Application, CR, role, state ou binding no lugar de destruir os recursos. Conservar a identidade de execução até concluir. O consumo do Bridge via ESO continua na Etapa 17.

**Evidência:** a rede UAT foi exercitada e o operador relatou testes de drift. Na rodada de 14–15/12, o inventário AWS confirmou Management, PCI e Non-PCI antes do teardown e a ausência dos três depois. Esse inventário não substitui a evidência da execução aprovada nem do consumo pelo ESO. `make up` instala a base do Hub (01, 02, 03 e 04).

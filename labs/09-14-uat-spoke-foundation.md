# Spoke Foundation da UAT via GitOps

[← Etapa 07](07-crossplane-core.md) · [Roteiro](../docs/learning-roadmap.md)

## Objetivo

Provisionar a Spoke Foundation via GitOps: Argo CD sincroniza o IaCStack no Hub, o controller dispara o Argo Workflows e o executor assume a role de destino. Não executar Terraform apply local nas spokes.

## Pré-requisitos para a Spoke Foundation

As roles `TerraformClient` e `TerraformExecution-entity-a-uat`, suas policies e trusts **já existem na conta UAT** e ficam fora da reconstrução do lab. Em outra conta, a base de IAM pode ser provisionada previamente via CloudFormation ou mecanismo equivalente. Não recriar nem editar as roles no fluxo deste guia. O primeiro Workflow confere conta, região, identidade assumida e backend antes do plan.

Para um Hub novo, `make up` instala a trilha base sem os exercícios de Simulator e LabMessage. Para um Hub existente, usar a Application da pipeline do Lab 05 na mesma revisão aprovada do WorkflowTemplate e dos ConfigMaps. Drenar execuções ativas antes de atualizar o runtime; não remover CRs ou state para fazer upgrade.

Revisar os parâmetros:

| Arquivo | Responsabilidade |
| --- | --- |
| [common.yaml](../foundation/config/common.yaml) | Contas, regiões, sessão SSO, permission sets, bucket central e padrão das roles |
| [network.yaml](../foundation/config/entity-a/uat/network.yaml) | CIDR e AZs da UAT; sobrescritas de Network |
| [eks.yaml](../foundation/config/entity-a/uat/eks.yaml) | Perfis EKS habilitados, versão Kubernetes e acesso privado |
| [Perfil AWS](../workflow-plane/argo-workflows/iacstack/aws-spoke.json) | Repositório, paths, contexto, nomes das stacks e políticas autorizadas |

O padrão continua usando os módulos Configuration, Network e EKS. Cada raiz seleciona os outputs e chama o módulo [GitOps Bridge](../foundation/modules/gitops-bridge/README.md); os módulos de infraestrutura continuam independentes e o Workflow permanece genérico. A Spoke Foundation provisiona Management; Non-PCI fica para a Etapa 15 e PCI para a Etapa 30. O perfil inicial da spoke usa criptografia padrão do EKS, Pod Identity, sem chave KMS dedicada ou IRSA. O Hub mantém seu perfil existente. Validar versões, permissões, cotas e custos de NAT, EKS, nodes e logs antes do apply.

### Antes de sincronizar

Na `main` publicada, com o checkout limpo, preparar o contexto e a revisão usados na subida da Spoke Foundation. O RBAC de claim já vem do Lab 5. A UAT usa o mesmo runtime do Hub.

```bash
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
revision="$(git ls-remote --exit-code origin refs/heads/main | cut -f1)"
test "$revision" = "$(git rev-parse HEAD)" && test -z "$(git status --porcelain)" && \
  kubectl --context "${hub_arn:?}" -n platform-system get role,rolebinding iacstack-executor-claim
```

A pipeline confirma a cadeia de roles no primeiro Workflow da Spoke Foundation, antes de gerar o plano. O provider AWS usa a Execution da UAT. Backend S3 e artifacts usam a Client do Hub. [Identidade do executor](../foundation/iam/executor/README.md)

### Exceção de acesso no laboratório

O EKS Management da UAT tem endpoint privado e endpoint público IPv4 com `0.0.0.0/0` para simplificar a montagem e a desmontagem do lab descartável. **Qualquer origem IPv4 pode alcançar essa API pública.** IAM, Access Entry e RBAC continuam exigidos. Usar apenas na conta isolada de laboratório, sem dados reais; não reutilizar essa abertura em produção. O Hub e os clusters de workload não herdam a exceção.

## Subir a Spoke Foundation

```bash
sed -e "s|HUB_EKS_ARN|${hub_arn:?}|g" -e "s|targetRevision: main$|targetRevision: ${revision:?}|g" \
  workflow-plane/argocd/hub/catalog/spoke-uat/entity-a-uat-spoke-foundation.yaml | kubectl --context "${hub_arn:?}" apply -f -
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.revision}=$revision" \
  application/entity-a-uat-spoke-foundation --timeout=15m
kubectl --context "${hub_arn:?}" -n argocd wait --for="jsonpath={.status.sync.status}=Synced" \
  application/entity-a-uat-spoke-foundation --timeout=15m
kubectl --context "${hub_arn:?}" -n platform-system get iacstack entity-a-uat-spoke-foundation -o yaml
kubectl --context "${hub_arn:?}" -n argo-workflows get workflows
```

Na UI do Argo Workflows, abrir o nó `plan` e revisar o plano nativo nos **Logs** ou no artifact `plan-review`. Conferir conta, região e revisão da execução. Abrir o nó `approval`, selecionar **Resume**, escolher `Approve` e confirmar. A pipeline vincula a decisão ao plano dessa execução. Após a decisão, o plano permanece no nó `plan` e o resultado da aplicação aparece em `apply`. A política exige aprovação para mudanças e bloqueia recursos fora do escopo, CIDR público na VPC, exposição fora da exceção do Management UAT e delete/replacement em apply. Destroy explícito é separado e também exige aprovação.

```bash
kubectl --context "${hub_arn:?}" -n platform-system wait iacstack/entity-a-uat-spoke-foundation --for=condition=Ready --timeout=60m
aws --profile entity-a-uat ssm get-parameters-by-path --path /platform/entity-a/uat/spoke-foundation --recursive --query 'Parameters[].Name' --output table
```

A raiz prepara a VPC, quatro grupos privados de três subnets (Management, PCI, Non-PCI e Database, uma por AZ), egress conforme o perfil de rede e apenas o EKS Management. O módulo EKS cria as roles e o Access Entry de que o cluster precisa. O catálogo de add-ons, o Argo CD local e o ESO ficam para as etapas seguintes.

O Bridge publica sete parâmetros não secretos no mesmo apply: ID da VPC, quatro listas de subnets, nome e endpoint do Management. O próprio Management usa diretamente as saídas do módulo Network, sem depender de parâmetros SSM que ainda seriam criados nesse apply.

**Reconstrução limpa:** usar uma revisão publicada que contenha a configuração, o perfil e a política OPA correspondentes. O novo slot `entity-a-uat-spoke-foundation` usa uma chave separada. Antes do primeiro apply, confirmar que o ciclo anterior foi desmontado; se houver rede ou state legado ainda com recursos, parar. Não remover o state antigo nem aplicar as duas fundações no mesmo ambiente.

## Validação opcional

Para conferir o cluster e o Bridge no EKS, use os [testes manuais da Spoke Foundation](testes-eks.md#spoke-foundation). Este ciclo termina no Management EKS; não habilitar PCI nem Non-PCI.

## Desmontagem e limitações

Desmontar primeiro os workloads dependentes, depois a Spoke Foundation, por intenções explícitas de destroy via GitOps e com planos aprovados. O destroy da fundação abrange Management, rede e parâmetros do Bridge. Não excluir Application, CR, role, state ou binding no lugar de destruir os recursos. Conservar a identidade de execução até concluir. O consumo do Bridge via ESO continua na Etapa 17.

**Evidência:** no ciclo anterior, a rede UAT subiu e passou por testes de drift segundo o operador; a topologia anterior foi desmontada. O apply da nova raiz integrada e seus aceites de AWS ainda não foram executados. `make up` instala a base do Hub (01, 03, 04, 05 e 07).

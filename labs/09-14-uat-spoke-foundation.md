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

Na `main` publicada, com o checkout limpo, preparar o contexto e a revisão usados nas Etapas 13 e 14. O RBAC de claim já vem do Lab 5. A UAT usa o mesmo runtime do Hub.

```bash
region="${HUB_REGION:-us-east-1}"
hub_arn="$(aws --profile platform-hub --region "$region" --no-cli-pager eks describe-cluster \
  --name platform-hub --query cluster.arn --output text)"
revision="$(git ls-remote --exit-code origin refs/heads/main | cut -f1)"
test "$revision" = "$(git rev-parse HEAD)" && test -z "$(git status --porcelain)" && \
  kubectl --context "${hub_arn:?}" -n platform-system get role,rolebinding iacstack-executor-claim
```

A pipeline confirma a cadeia de roles no primeiro Workflow da Spoke Foundation, antes de gerar o plano. O provider AWS usa a Execution da UAT. Backend S3 e artifacts usam a Client do Hub. [Identidade do executor](../foundation/iam/executor/README.md)

### Acesso público restrito à API do Management

Antes do plan da fundação, cadastrar na conta UAT o IPv4 público de saída do operador com máscara `/32`. Esse parâmetro fica fora do Git; não usar IP privado nem abrir para a Internet inteira. Confirmar conta, perfil e região autorizados antes de cadastrar.

```bash
aws --profile entity-a-uat --region "${UAT_REGION:?}" ssm put-parameter \
  --name /platform/entity-a/uat/lab-config/management-api-public-cidr \
  --type String --value "${OPERATOR_PUBLIC_CIDR:?}" --overwrite
```

O parâmetro é uma entrada operacional, não um output do GitOps Bridge. A role de execução precisa conseguir lê-lo. Se estiver ausente ou inválido, o plan falha. O operador ainda precisa de Access Entry e permissões Kubernetes. Se o IP de saída mudar, atualizar o valor e revisar um novo plan; não alterar a API do cluster manualmente.

## Etapa 13 — Spoke Foundation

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

Na UI do Argo Workflows, abrir o nó `plan` e revisar o plano nativo nos **Logs** ou no artifact `plan-review`. Conferir conta, região e revisão da execução. Abrir o nó `approval`, selecionar **Resume**, escolher `Approve` e confirmar. A pipeline vincula a decisão ao plano dessa execução. Após a decisão, o plano permanece no nó `plan` e o resultado da aplicação aparece em `apply`. A política exige aprovação para mudanças e bloqueia recursos fora do escopo, CIDR público na VPC, endpoint público fora do /32 do Management e delete/replacement em apply. Destroy explícito é separado e também exige aprovação.

```bash
kubectl --context "${hub_arn:?}" -n platform-system wait iacstack/entity-a-uat-spoke-foundation --for=condition=Ready --timeout=60m
aws --profile entity-a-uat ssm get-parameters-by-path --path /platform/entity-a/uat/spoke-foundation --recursive --query 'Parameters[].Name' --output table
```

A raiz prepara a VPC, quatro grupos privados de três subnets (Management, PCI, Non-PCI e Database, uma por AZ), egress conforme o perfil de rede e apenas o EKS Management. O módulo EKS cria as roles e o Access Entry de que o cluster precisa. O catálogo de add-ons, o Argo CD local e o ESO ficam para as etapas seguintes.

O Bridge publica sete parâmetros não secretos no mesmo apply: ID da VPC, quatro listas de subnets, nome e endpoint do Management. O próprio Management usa diretamente as saídas do módulo Network, sem depender de parâmetros SSM que ainda seriam criados nesse apply.

**Reconstrução limpa:** usar uma revisão publicada que contenha a configuração, o perfil e a política OPA correspondentes. O novo slot `entity-a-uat-spoke-foundation` usa uma chave separada. Antes do primeiro apply, confirmar que o ciclo anterior foi desmontado; se houver rede ou state legado ainda com recursos, parar. Não remover o state antigo nem aplicar as duas fundações no mesmo ambiente.

## Etapa 14 — Aceitar o EKS Management e o Bridge

Não há um segundo apply de cluster nesta etapa. Depois do `Ready` da Spoke Foundation, conferir na conta UAT:

```bash
aws --profile entity-a-uat eks describe-cluster --name entity-a-uat-management --query 'cluster.{status:status,version:version,private:resourcesVpcConfig.endpointPrivateAccess,public:resourcesVpcConfig.endpointPublicAccess,cidrs:resourcesVpcConfig.publicAccessCidrs,subnets:resourcesVpcConfig.subnetIds}' --output table
aws --profile entity-a-uat ssm get-parameters-by-path --path /platform/entity-a/uat/spoke-foundation --recursive --query 'Parameters[].Name' --output table
```

Esperado: Management `ACTIVE`, API privada habilitada e acesso público limitado ao `/32` cadastrado, três subnets de Management e sete parâmetros no prefixo autorizado. Confirmar identidade, custos e persistência dos parâmetros antes de liberar o Non-PCI. Testar kubectl da saída autorizada. O Argo CD central registra o Management por ARN e Access Entry; não depende da entrada pública do operador. PCI e Non-PCI permanecem só privados.

## Pronto para a Etapa 15

Depois do aceite, habilitar apenas `nonPci` no [perfil EKS da UAT](../foundation/config/entity-a/uat/eks.yaml) e usar a [Application dos clusters de workload](../workflow-plane/argocd/hub/catalog/spoke-uat/entity-a-uat-eks.yaml). O IaCStack aguarda Spoke Foundation Ready; o Terraform lê VPC e subnets por SSM, em state separado. PCI permanece desligado até a Etapa 30.

## Desmontagem e limitações

Desmontar primeiro os workloads dependentes, depois a Spoke Foundation, por intenções explícitas de destroy via GitOps e com planos aprovados. O destroy da fundação abrange Management, rede e parâmetros do Bridge. Não excluir Application, CR, role, state ou binding no lugar de destruir os recursos. Conservar a identidade de execução até concluir. O consumo do Bridge via ESO continua na Etapa 17.

**Evidência:** no ciclo anterior, a rede UAT subiu e passou por testes de drift segundo o operador; a topologia anterior foi desmontada. O apply da nova raiz integrada e seus aceites de AWS ainda não foram executados. `make up` instala a base do Hub (01–05 e 07).

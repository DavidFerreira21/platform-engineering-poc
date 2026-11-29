# Identidade temporária e backend do Terraform Executor

A Etapa 01 cria a IAM Role TerraformStackExecutor na conta da plataforma e sua associação EKS Pod Identity com argo-workflows/terraformstack-executor. O bucket central é preparado fora do lifecycle da Foundation. A identidade permite state, lockfile, binding e artifacts nesse bucket; não permite excluir state. O cadastro [common.yaml](../../config/common.yaml) define contas, regiões e padrão TerraformExecution-{entity}-{environment}. A policy de STS enumera os ARNs derivados, sem wildcard de conta.

O [resolvedor](../../../workflow-plane/argo-workflows/terraformstack/resolve-target.py) retorna backend, chave e identidade de destino. O Simulator usa somente Kubernetes e a identidade de origem para S3. A integração AWS de UAT possui perfil e políticas Network/EKS, pendentes de aceite operacional; as raízes aceitam execution_role_arn para assumir a role no provider, preservando a identidade do backend.

## Etapa 12 — Trust cross-account

Em cada conta de destino, preparar TerraformExecution-entity-a-uat ou TerraformExecution-entity-a-prod com trust restrito ao ARN exato da role TerraformStackExecutor da conta de plataforma. O Platform Team deve confirmar o Account ID no cadastro e conferir a identidade do operador antes de provisionar. O [template de trust](target-trust.json) usa o principal da conta de plataforma condicionado por ArnEquals aws:PrincipalArn ao ARN exato de TerraformStackExecutor. Isso preserva o trust quando a role do Hub é recriada, sem autorizar outras roles da conta. Resolver PLATFORM_ACCOUNT_ID pela sessão autorizada do Hub; revisar a conta de destino antes de aplicar. Não conceder acesso ao bucket central à role de destino, nem permissões de infraestrutura amplas por antecipação. As permissões de Network/EKS e a negativa de destino indevido entram no aceite das etapas correspondentes.

Os parâmetros do GitOps Bridge são recursos Terraform gerenciados pelas respectivas raízes; a role de destino permite as operações SSM nos prefixos Network/EKS. Não há identidade adicional de publicação nem step específico no Workflow.

O primeiro apply da spoke depende de identidade, binding, política e aprovação verificados. Não assumir a role globalmente via variáveis de credenciais: o provider AWS assume a role de destino; backend e artifacts permanecem na Pod Identity de origem.

[Registro UAT](../../../docs/learning-roadmap.md#etapa-11--registro-de-uat) · [Identidade e state](../../../docs/learning-roadmap.md#etapa-12--identidade-do-executor-e-state) · [Contrato de execução](../../../docs/flows/terraformstack-execution-contract.md)

# Identidade temporária e backend do Terraform Executor

A Etapa 01 cria a IAM Role TerraformStackExecutor na conta da plataforma e sua associação EKS Pod Identity com argo-workflows/terraformstack-executor. O bucket central é preparado fora do lifecycle da Foundation. A identidade permite state, lockfile, binding e artifacts nesse bucket; não permite excluir state. O cadastro [common.yaml](../../config/common.yaml) define contas, regiões e padrão TerraformExecution-{environment}. A policy de STS enumera os ARNs derivados, sem wildcard de conta.

O [resolvedor](../../../workflow-plane/argo-workflows/terraformstack/resolve-target.py) retorna backend, chave e identidade de destino. O Simulator usa somente Kubernetes e a identidade de origem para S3. A integração AWS ainda precisa de perfil e políticas específicas antes de executar Network/EKS; as raízes aceitam execution_role_arn para assumir a role no provider, preservando a identidade do backend.

## Etapa 12 — Trust cross-account

Em cada conta de destino, preparar TerraformExecution-uat ou TerraformExecution-prod com trust restrito ao ARN exato da role TerraformStackExecutor da conta de plataforma. O Platform Team deve confirmar o Account ID no cadastro e conferir a identidade do operador antes de provisionar. A trust policy conceitual usa Principal AWS arn:aws:iam::<PLATFORM_ACCOUNT_ID>:role/TerraformStackExecutor, Action sts:AssumeRole e Effect Allow. Não conceder acesso ao bucket central à role de destino, nem permissões de infraestrutura amplas por antecipação. As permissões de Network/EKS e a negativa de destino indevido entram no aceite das etapas correspondentes.

O primeiro apply da spoke depende de identidade, binding, política e aprovação verificados. Não assumir a role globalmente via variáveis de credenciais: o provider AWS assume a role de destino; backend e artifacts permanecem na Pod Identity de origem.

[Registro UAT](../../../docs/learning-roadmap.md#etapa-11--registro-de-uat) · [Identidade e state](../../../docs/learning-roadmap.md#etapa-12--identidade-do-executor-e-state) · [Contrato de execução](../../../docs/flows/terraformstack-execution-contract.md)

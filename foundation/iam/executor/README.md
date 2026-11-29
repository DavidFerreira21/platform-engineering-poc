# Identidade temporária e backend do Terraform Executor

A Etapa 01 cria a IAM Role TerraformStackExecutor na conta da plataforma e sua associação EKS Pod Identity com argo-workflows/terraformstack-executor. O bucket central é preparado fora do lifecycle da Foundation. A identidade permite state, lockfile, binding e artifacts nesse bucket; não permite excluir state. O cadastro [common.yaml](../../config/common.yaml) define contas, regiões e padrão TerraformExecution-{entity}-{environment}. A policy de STS enumera os ARNs derivados, sem wildcard de conta.

O [resolvedor](../../../workflow-plane/argo-workflows/terraformstack/resolve-target.py) retorna backend, chave e identidade de destino. O Simulator usa somente Kubernetes e a identidade de origem para S3. A integração AWS de UAT possui perfil e políticas Network/EKS, pendentes de aceite operacional; as raízes aceitam execution_role_arn para assumir a role no provider, preservando a identidade do backend.

## Etapa 12 — Trust cross-account

O bootstrap cria `TerraformExecution-entity-a-uat` com o profile `entity-a-uat` e aplica a policy inline administrativa na conta dedicada à POC. A trust registra a conta de plataforma e usa `aws:PrincipalArn` para restringir a assunção à role `TerraformStackExecutor`. O `make configure` atualiza os dois ARNs quando a conta de plataforma muda. O acesso ao bucket central permanece na identidade do Hub. [Bootstrap UAT](../../../labs/09-14-uat-spoke-foundation.md#etapa-11--bootstrap-da-role-em-uat) · [Trust](target-trust.json) · [Policy administrativa](uat-admin-policy.json)

As raízes Network e EKS gerenciam os parâmetros do GitOps Bridge no SSM usando a role de destino. O Workflow mantém a mesma identidade durante a execução.

O primeiro apply da spoke depende de identidade, binding, política e aprovação verificados. Não assumir a role globalmente via variáveis de credenciais: o provider AWS assume a role de destino; backend e artifacts permanecem na Pod Identity de origem.

[Registro UAT](../../../docs/learning-roadmap.md#etapa-11--registro-de-uat) · [Identidade e state](../../../docs/learning-roadmap.md#etapa-12--identidade-do-executor-e-state) · [Contrato de execução](../../../docs/flows/terraformstack-execution-contract.md)

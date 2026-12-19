# Pod Identity de Faturas — UAT

A Etapa 22 usa o profile administrativo já autorizado da **conta UAT** para aplicar `contoso-bank-uat-faturas-identity`. A stack cria somente duas roles de runtime e a associação de cada uma ao seu ServiceAccount no `contoso-bank-uat-pci`. Não altera Hub, bootstrap das outras stacks ou permissões de `TerraformExecution`. Não é necessário criar chaves AWS.

| ServiceAccount | Permissão |
| --- | --- |
| `faturas/faturas` | `GetObject`/`PutObject` em `invoices/*` do bucket da UAT, `ListBucket` no mesmo bucket para o `HeadBucket` da prontidão, e `GetSecretValue` apenas para o segredo gerenciado deste Aurora. Não lê SSM. |
| `faturas/external-secrets` | `GetParameter` somente em `/platform/contoso-bank/uat/faturas-s3/` e `faturas-database/`, nas chaves declaradas. Não lê nem injeta o valor do segredo do Aurora. |

`GetParameter` entrega ao ESO somente nome/região do bucket, host/porta/banco/região e o **ARN** da credencial. O app consulta o Secrets Manager por Pod Identity e usa o usuário/senha retornados para autenticar no PostgreSQL via TLS. Não se trata de login IAM no PostgreSQL. O valor da credencial não é publicado no Parameter Store, no Git, no CloudFormation, nem em Secret do Kubernetes.

O helper em [labs/faturas-identity.sh](../../../labs/faturas-identity.sh), após `uat_connect`, valida o nome do bucket no Bridge e o ARN específico daquele cluster na UAT. O CloudFormation recebe só o identificador do segredo e reconstrói seu ARN usando a própria conta/região. O trust de cada role combina cluster ARN, namespace e ServiceAccount. O perfil pressupõe a chave gerenciada padrão de Secrets Manager, sem nova autorização KMS. A credencial administrativa do Aurora é exclusiva do laboratório descartável; em produção use um usuário de aplicação dedicado com privilégios mínimos.

Aplique só após EKS, S3 e Aurora prontos. No teardown, remova a aplicação, os consumidores e esta stack de identidade antes de destruir o EKS. Destruir a identidade não apaga o bucket nem o banco.

[Trust policy de EKS Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-id-role.html) · [Associação no CloudFormation](https://docs.aws.amazon.com/AWSCloudFormation/latest/TemplateReference/aws-resource-eks-podidentityassociation.html) · [Permissão para HeadBucket](https://docs.aws.amazon.com/AmazonS3/latest/API/API_HeadBucket.html)

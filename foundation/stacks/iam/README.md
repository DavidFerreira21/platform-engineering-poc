# IAM da spoke

Cria as roles de runtime do control plane EKS e dos nós do Auto Mode. A [Etapa 13](../../../labs/13-uat-iam.md) executa esta raiz com a identidade de bootstrap já existente. A raiz mantém apenas as roles de runtime e os vínculos das políticas correspondentes.

A consulta da partição AWS permite montar os ARNs das políticas gerenciadas. O [GitOps Bridge](../../modules/gitops-bridge/README.md) publica `eks-cluster-role-arn` e `eks-node-role-arn` após os vínculos. A [raiz EKS](../eks/README.md) lê esses parâmetros no SSM.

Use `bridge_parameter_names` para conferir os nomes publicados. Preserve os nomes das roles e as chaves dos vínculos ao revisar o plano.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf) · [Testes](tests/topology.tftest.hcl)

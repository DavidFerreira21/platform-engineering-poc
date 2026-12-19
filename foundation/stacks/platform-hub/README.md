# Bootstrap do Hub

A [Etapa 01](../../../labs/01-platform-management-cluster.md) compõe os módulos [Network](../../modules/network/README.md), [EKS](../../modules/eks/README.md) e [Argo CD](../../modules/argocd/README.md). A capability gerenciada é opcional e depende do IAM Identity Center.

O bucket de state é preparado antes do bootstrap. Confira o [procedimento de inicialização e migração](../README.md) e a configuração do [backend S3](backend.tf). O arquivo local `hub.auto.tfvars` deve permanecer fora do Git.

As identidades do [executor](iacstack-identity.tf) e do [leitor de artefatos](argo-artifact-reader.tf) têm responsabilidades separadas. Preserve as declarações de [migração de state](state-migration.tf) ao atualizar instalações existentes.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf)

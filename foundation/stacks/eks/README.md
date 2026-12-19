# EKS da spoke

A [Etapa 15](../../../labs/15-uat-eks.md) lê os parâmetros de [IAM](../iam/README.md) e [Network](../network/README.md) e compõe o [módulo EKS](../../modules/eks/README.md). A raiz resolve as dependências antes de chamar o módulo, sem ler o state de outras stacks.

- [Management](management.tf) declara o cluster de gestão, o acesso do Argo CD do Hub e as associações de bootstrap.
- [Workloads](main.tf) seleciona PCI e Non-PCI conforme a configuração do ambiente e publica os metadados dos clusters pelo Bridge.

As chamadas compartilham o state desta raiz. O mapa `clusters` consolida os perfis ativos. Confira os destinos e os nomes dos parâmetros em `bridge_parameter_names` antes do onboarding.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf) · [Testes](tests/topology.tftest.hcl)

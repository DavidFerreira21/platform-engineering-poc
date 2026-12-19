# Clusters EKS em Auto Mode

Compõe o módulo `terraform-aws-modules/eks/aws` por perfil habilitado em `clusters`. O Hub usa uma composição própria. Na spoke, a [raiz EKS](../../stacks/eks/README.md) combina a chamada de Management com a dos workloads.

A raiz fornece VPC, grupos de sub-redes, versão do Kubernetes e configuração de acesso. Management usa o grupo `management`, PCI usa `web-pci` e Non-PCI usa `web-nonpci`. Na spoke, as roles do cluster e dos nós podem ser fornecidas pela raiz. O módulo não lê parâmetros do Bridge.

O endpoint privado é obrigatório. O mapa `clusters` devolve nome e endpoint por perfil. Revise o plano ao desabilitar um perfil existente, pois a remoção de uma chave de `for_each` pode excluir o cluster.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf)

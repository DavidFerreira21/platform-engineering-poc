# Core Infrastructure da UAT

O Argo CD central sincroniza as intenções na API do Hub. Cada uma tem um state Terraform independente executado pelo IaC Stack.

- [IAM](iam/stack.yaml): roles EKS e Cartões e Faturas. [Etapa 13](../../../../labs/13-uat-iam.md).
- [Network](network/stack.yaml): VPC e sub-redes. [Etapa 14](../../../../labs/14-uat-network.md).
- [EKS](eks/stack.yaml): Management, PCI e Non-PCI. Consome ARNs do IAM e IDs de rede no SSM. [Etapa 15](../../../../labs/15-uat-eks.md).

Os [perfis e raízes Terraform](../../../../foundation/stacks/README.md) não são as intenções. As Applications ficam no [catálogo do Hub](../../../../workflow-plane/argocd/hub/README.md). A raiz monolítica anterior é referência histórica e não está no catálogo ativo.

# Core Infrastructure da UAT

Este diretório guarda as **intenções IaCStack ativas** da UAT. O Argo CD central as sincroniza na API do Hub. Ele não executa Terraform.

- [`spoke-foundation/`](spoke-foundation/stack.yaml): rede, EKS Management e publicação dos metadados do Bridge. [Etapa 13](../../../../labs/13-uat-spoke-foundation.md).
- [`eks/`](eks/stack.yaml): EKS PCI e Non-PCI. Depende da intenção da Foundation e tem state separado. [Etapa 15](../../../../labs/15-uat-eks.md).

As [Applications de sincronização](../../../../workflow-plane/argocd/hub/README.md) ficam no catálogo do Hub. Os [valores Terraform](../../../../foundation/README.md) e as raízes executáveis ficam em Foundation. Mover uma intenção no Git não muda o nome do objeto, seu namespace nem sua chave de state.

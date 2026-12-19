# Fundação da spoke — referência histórica

Esta raiz reúne rede e Management no mesmo state. A trilha atual usa as raízes independentes de [IAM](../iam/README.md), [Network](../network/README.md) e [EKS](../eks/README.md). Não execute esta referência sobre os recursos da trilha atual.

A composição de rede permanece em [main.tf](main.tf). A [configuração histórica de Management](spoke-foundation.tf) consome a rede diretamente, cria acessos de bootstrap e associa a identidade do ESO. Os outputs documentam o contrato dessa versão para consulta e testes.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf) · [Testes](tests/topology.tftest.hcl)

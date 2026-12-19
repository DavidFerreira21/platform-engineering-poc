# Simulator do IaCStack

Exercício opcional que grava a configuração de rede em um ConfigMap Kubernetes. O módulo [Configuration](../../modules/configuration/README.md) lê o perfil de dados `contoso-bank/uat` (ID técnico `entity-a`). A execução usa o namespace e o nome de ConfigMap informados em `namespace` e `slot`.

O campo `network.json` e o output `network` representam a configuração consolidada. A raiz não provisiona uma VPC. Use as versões exatas do Terraform e do provider Kubernetes declaradas em [versions.tf](versions.tf).

Consulte o [fluxo do IaCStack](../../../docs/flows/iacstack.md) e a [verificação do exercício](verify.sh).

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Versões](versions.tf) · [Testes](tests/configuration.tftest.hcl)

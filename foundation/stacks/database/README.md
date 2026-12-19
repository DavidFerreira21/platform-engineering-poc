# Raiz de implantação: Database

Provisiona somente Aurora PostgreSQL da aplicação Cartões e Faturas na UAT, com state próprio. Não instala nada no EKS.

Consome pelo Bridge de Network os parâmetros `vpc-id`, `database-subnet-ids` e `web-pci-subnet-ids`. Os IDs das sub-redes PCI são resolvidos para CIDRs antes do plan. O Security Group permite PostgreSQL na porta 5432 apenas desses CIDRs, com validação de pertencimento à VPC.

Publica apenas `host`, `port`, `database`, `region` e `credentials-secret-arn` como Strings no caminho `/platform/contoso-bank/uat/faturas-database/`. Credenciais, DSN e configuração do ServiceAccount ficam fora do Bridge e da raiz.

Siga o [Lab 21](../../../labs/21-uat-database.md) para usar o IaC Stack central, com plan, OPA e aprovação. Não execute apply local. O [módulo Database](../../modules/database/README.md) descreve os limites do perfil descartável.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf) · [Testes](tests/database_bridge.tftest.hcl)

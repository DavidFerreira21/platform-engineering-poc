# Database: Aurora PostgreSQL do laboratório

Cria um cluster Aurora 17.11, um writer privado `db.t3.medium`, um subnet group e um security group. A porta PostgreSQL 5432 aceita conexões somente dos CIDRs privados fornecidos pela raiz. A configuração padrão do Aurora PostgreSQL 17 exige TLS; configure o cliente para validar a CA e o hostname.

O Aurora mantém a senha administrativa no Secrets Manager. O módulo não recebe nem retorna senha ou DSN. Não use a conta administrativa para o pod; o usuário da aplicação, entrega de credenciais e teste de conexão fazem parte do CD futuro.

O perfil é exclusivamente descartável. Não cria réplica, não mantém snapshot final e não oferece disponibilidade ou retenção para produção. O destroy exige aprovação na esteira.

- [Raiz Terraform da oferta](../../stacks/database/README.md)
- [Classes de instância do Aurora](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/Concepts.DBInstanceClass.SupportAurora.html)
- [TLS no Aurora PostgreSQL](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/AuroraPostgreSQL.Security.html)

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Versões](versions.tf) · [Testes](tests/database.tftest.hcl)

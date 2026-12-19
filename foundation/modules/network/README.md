# Rede AWS

Cria a VPC e distribui sub-redes por função em três zonas de disponibilidade. A configuração do perfil seleciona os grupos privados, as rotas, o NAT e os endpoints. A ordem de `azs` determina a posição dos blocos CIDR e dos IDs nas listas de saída.

| Perfil | Grupos privados | Sub-redes públicas para balanceadores |
| --- | --- | --- |
| Hub | `app`, `database` | [Regras do Hub](hub-public-lb.tf) |
| Spoke | `management`, `web-pci`, `web-nonpci`, `database` | [Regras da spoke](spoke-public-lb.tf) |

A [raiz Network](../../stacks/network/main.tf) fornece a configuração já consolidada e escolhe os valores publicados no SSM. O [Hub](../../stacks/platform-hub/main.tf) consome a rede no próprio grafo. Confira o impacto nos CIDRs antes de alterar o layout ou reordenar zonas.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf) · [Testes](tests/public-lb.tftest.hcl)

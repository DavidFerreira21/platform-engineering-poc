# Rede da spoke

A [Etapa 14](../../../labs/14-uat-network.md) combina os valores de [Configuration](../../modules/configuration/README.md) e chama o [módulo Network](../../modules/network/README.md). A raiz resolve as zonas e controla a habilitação das sub-redes de ALB na UAT.

O GitOps Bridge publica o ID da VPC e os IDs das sub-redes por grupo em `/platform/<entity>/<environment>/network`. Os consumidores usam os parâmetros do SSM com state próprio. A criação das sub-redes de balanceamento não cria um ALB.

Confira `subnets` e `public_lb_subnet_ids` ao mudar a distribuição por zona. Mudanças de ordem podem substituir recursos usados pelos clusters.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Versões](versions.tf) · [Testes](tests/topology.tftest.hcl)

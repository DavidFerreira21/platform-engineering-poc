# ☁️ PROD · AWS Runtime

Inventário **conceitual** de recursos AWS no Environment. **Foundation** (por exemplo VPC/rede) é central; **Core** contém recursos comuns; **Domain Infrastructure** possui Capabilities como S3/RDS. Depois do bootstrap inicial do Hub, infraestrutura é solicitada por GitOps e executada por Terraform via IaC Stack central. Os perfis de Domain Infrastructure ainda são planejados.

| Atributo | Definição |
| :--- | :--- |
| Ambiente | **PROD** — conta AWS independente |
| Situação | **Conta cadastrada; execução PROD não habilitada na esteira** |
| Tecnologia | Serviços AWS gerenciados |
| Validação pendente | Políticas, ownership, custos, exclusão e drift |

Nenhuma execução AWS é autorizada apenas por este documento. Recursos devem ser provisionados com conta/região confirmadas, aprovação e plano de limpeza.

---

[← PROD](../README.md) · [Data Plane](../../README.md) · [Arquitetura](../../../docs/architecture.md)

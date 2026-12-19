# Demonstração de EC2 via IaCStack

Cria uma instância `t3.micro`, um security group exclusivo e uma regra de saída para a rede de documentação `192.0.2.0/24`. A demonstração usa uma VPC e uma sub-rede existentes e pode gerar custos.

Informe a região, a conta, os IDs de rede e uma AMI Amazon Linux 2023 x86_64 autorizada. As consultas conferem a AMI e a associação da sub-rede à VPC. Os outputs identificam a instância, o grupo e a regra.

Use o fluxo de aprovação do IaCStack para criar e remover a demonstração. A rede permanece sob responsabilidade de quem a provisionou.

[Implementação](main.tf) · [Entradas](variables.tf) · [Saídas](outputs.tf) · [Consultas](data.tf) · [Versões](versions.tf) · [Testes](tests/demo.tftest.hcl)

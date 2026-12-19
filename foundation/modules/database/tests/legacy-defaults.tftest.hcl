mock_provider "aws" {}

variables {
  name                = "contoso-bank-uat-cartoes-faturas"
  vpc_id              = "vpc-dd0"
  database_subnet_ids = ["subnet-01", "subnet-02"]
  client_subnet_cidrs = {
    "0" = "10.81.96.0/20"
  }
}

run "preserve_historical_database_and_group" {
  command = plan

  assert {
    condition = (
      aws_rds_cluster.this.database_name == "cartoes" &&
      aws_rds_cluster.this.cluster_identifier == "contoso-bank-uat-cartoes-faturas" &&
      aws_rds_cluster_instance.writer.identifier == "contoso-bank-uat-cartoes-faturas-writer" &&
      aws_security_group.this.description == "Aurora PostgreSQL do lab Cartoes e Faturas" &&
      aws_vpc_security_group_ingress_rule.postgresql["0"].cidr_ipv4 == "10.81.96.0/20"
    )
    error_message = "Os novos inputs opcionais não podem alterar nomes, regra nem descrição do Aurora legado."
  }
}

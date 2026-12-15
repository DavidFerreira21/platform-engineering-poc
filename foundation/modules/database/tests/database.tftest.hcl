mock_provider "aws" {}

variables {
  name                = "entity-a-uat-cartoes-faturas"
  database_subnet_ids = ["subnet-001", "subnet-002", "subnet-003"]
  vpc_id              = "vpc-001"
  client_subnet_cidrs = {
    "0" = "10.20.16.0/24"
    "1" = "10.20.17.0/24"
    "2" = "10.20.18.0/24"
  }
}

run "private_disposable_aurora" {
  command = plan

  assert {
    condition     = aws_rds_cluster_instance.writer.instance_class == "db.t3.medium" && !aws_rds_cluster_instance.writer.publicly_accessible
    error_message = "O writer deve ser db.t3.medium e privado."
  }

  assert {
    condition     = aws_rds_cluster.this.engine == "aurora-postgresql" && aws_rds_cluster.this.engine_version == "17.11" && aws_rds_cluster.this.storage_encrypted && aws_rds_cluster.this.manage_master_user_password && aws_rds_cluster.this.master_password == null
    error_message = "Use Aurora PostgreSQL 17, criptografia e senha gerenciada no Secrets Manager."
  }

  assert {
    condition     = length(aws_db_subnet_group.this.subnet_ids) == 3 && length(aws_vpc_security_group_ingress_rule.postgresql) == 3
    error_message = "Aurora deve usar as três sub-redes de banco e permitir apenas os três CIDRs Non-PCI fornecidos."
  }

  assert {
    condition = alltrue([
      for key, rule in aws_vpc_security_group_ingress_rule.postgresql :
      rule.cidr_ipv4 == var.client_subnet_cidrs[key] && rule.ip_protocol == "tcp" && rule.from_port == 5432 && rule.to_port == 5432
    ])
    error_message = "Cada regra deve refletir seu CIDR Non-PCI na porta TCP 5432."
  }

  assert {
    condition     = aws_rds_cluster.this.skip_final_snapshot && aws_rds_cluster.this.delete_automated_backups && !aws_rds_cluster.this.deletion_protection
    error_message = "O perfil descartável não deve reter snapshot final nem backups automáticos."
  }
}

run "reject_open_ingress" {
  command = plan

  variables {
    client_subnet_cidrs = { "0" = "0.0.0.0/0" }
  }

  expect_failures = [var.client_subnet_cidrs]
}

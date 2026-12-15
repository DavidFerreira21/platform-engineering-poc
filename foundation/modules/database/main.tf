terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = ">= 6.40, < 7.0" }
  }
}

resource "aws_db_subnet_group" "this" {
  name       = var.name
  subnet_ids = var.database_subnet_ids
}

resource "aws_security_group" "this" {
  name        = var.name
  description = "Aurora PostgreSQL do lab Cartoes e Faturas"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "postgresql" {
  for_each          = var.client_subnet_cidrs
  security_group_id = aws_security_group.this.id
  description       = "PostgreSQL a partir da sub-rede cliente autorizada"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 5432
  to_port           = 5432
}

resource "aws_rds_cluster" "this" {
  cluster_identifier          = var.name
  engine                      = "aurora-postgresql"
  engine_version              = "17.11"
  engine_mode                 = "provisioned"
  database_name               = "cartoes"
  port                        = 5432
  master_username             = "lab_admin"
  manage_master_user_password = true

  db_subnet_group_name    = aws_db_subnet_group.this.name
  vpc_security_group_ids  = [aws_security_group.this.id]
  storage_encrypted       = true
  backup_retention_period = 1

  # Perfil exclusivamente descartável. Nenhum snapshot final é retido.
  deletion_protection      = false
  delete_automated_backups = true
  skip_final_snapshot      = true
}

resource "aws_rds_cluster_instance" "writer" {
  identifier           = "${var.name}-writer"
  cluster_identifier   = aws_rds_cluster.this.id
  engine               = aws_rds_cluster.this.engine
  engine_version       = aws_rds_cluster.this.engine_version
  instance_class       = "db.t3.medium"
  db_subnet_group_name = aws_db_subnet_group.this.name
  publicly_accessible  = false
}

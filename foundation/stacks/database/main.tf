terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = ">= 6.40, < 7.0" }
  }
  backend "s3" {}
}
variable "entity" { type = string }
variable "environment" { type = string }
variable "region" { type = string }
variable "account_id" { type = string }
variable "execution_role_arn" {
  description = "Role de destino resolvida pelo executor; null mantém a identidade ativa para testes/bootstrap manual."
  type        = string
  default     = null
}
variable "execution_profile" {
  description = "Profile temporário preparado pela pipeline com a cadeia IAM do destino."
  type        = string
  default     = null
}
provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]
  profile             = var.execution_profile

  dynamic "assume_role" {
    for_each = var.execution_profile == null && var.execution_role_arn != null ? [var.execution_role_arn] : []
    content {
      role_arn = assume_role.value
    }
  }

  default_tags {
    tags = {
      Project     = "platform-engineering-poc"
      ManagedBy   = "terraform"
      Entity      = var.entity
      Environment = var.environment
    }
  }
}
locals {
  name             = "${var.entity}-${var.environment}-cartoes-faturas"
  network_prefix   = "/platform/${var.entity}/${var.environment}/network"
  database_subnets = split(",", nonsensitive(data.aws_ssm_parameter.database_subnets.value))
  nonpci_subnets   = split(",", nonsensitive(data.aws_ssm_parameter.nonpci_subnets.value))
}

data "aws_ssm_parameter" "vpc" {
  name = "${local.network_prefix}/vpc-id"
}

data "aws_ssm_parameter" "database_subnets" {
  name = "${local.network_prefix}/database-subnet-ids"
}

data "aws_ssm_parameter" "nonpci_subnets" {
  name = "${local.network_prefix}/web-nonpci-subnet-ids"
}

data "aws_subnet" "nonpci" {
  for_each = { for index, id in local.nonpci_subnets : tostring(index) => id }
  id       = each.value

  lifecycle {
    postcondition {
      condition     = self.vpc_id == nonsensitive(data.aws_ssm_parameter.vpc.value)
      error_message = "A sub-rede Non-PCI publicada não pertence à VPC do ambiente."
    }
  }
}

module "database" {
  source              = "../../modules/database"
  name                = local.name
  vpc_id              = nonsensitive(data.aws_ssm_parameter.vpc.value)
  database_subnet_ids = local.database_subnets
  client_subnet_cidrs = {
    for index, subnet in data.aws_subnet.nonpci : index => subnet.cidr_block
  }
}

# A senha é gerenciada pelo RDS no Secrets Manager e nunca entra no Bridge.
module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = true
  prefix  = "/platform/${var.entity}/${var.environment}/faturas-database"
  parameters = {
    host                     = module.database.host
    port                     = tostring(module.database.port)
    database                 = module.database.database_name
    region                   = var.region
    "credentials-secret-arn" = module.database.credentials_secret_arn
  }
}

output "bridge_parameter_names" {
  value = module.gitops_bridge.parameter_names
}

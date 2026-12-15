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
module "configuration" {
  source      = "../../modules/configuration"
  config_root = abspath("${path.module}/../../config")
  entity      = var.entity
  environment = var.environment
  stack       = "network"
}
locals {
  config = module.configuration.values.network
  name   = "${var.entity}-${var.environment}"
}
variable "azs" {
  type    = list(string)
  default = null
}
module "network" {
  source = "../../modules/network"
  name   = local.name
  azs    = var.azs != null ? var.azs : local.config.azs
  config = merge(local.config, {
    publicLoadBalancerSubnets = var.entity == "entity-a" && var.environment == "uat" && try(local.config.publicLoadBalancerSubnets, false)
  })
}
output "vpc_id" { value = module.network.vpc_id }
output "subnets" { value = module.network.subnets }
output "public_lb_subnet_ids" { value = module.network.public_lb_subnet_ids }
module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = true
  prefix  = "/platform/${var.entity}/${var.environment}/network"
  parameters = merge({
    "vpc-id"                = module.network.vpc_id
    "management-subnet-ids" = join(",", module.network.subnets.management)
    "web-nonpci-subnet-ids" = join(",", module.network.subnets["web-nonpci"])
    "web-pci-subnet-ids"    = join(",", module.network.subnets["web-pci"])
    "database-subnet-ids"   = join(",", module.network.subnets.database)
    }, length(module.network.public_lb_subnet_ids) > 0 ? {
    "public-lb-subnet-ids" = join(",", module.network.public_lb_subnet_ids)
  } : {})
}
output "bridge_parameter_names" { value = module.gitops_bridge.parameter_names }

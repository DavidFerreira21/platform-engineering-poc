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

module "network" {
  source = "../../modules/network"
  name   = local.name
  azs    = var.azs != null ? var.azs : local.config.azs
  config = local.config
}

module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = true
  prefix  = "/platform/${var.entity}/${var.environment}/spoke-foundation"
  parameters = {
    "vpc-id"                      = module.network.vpc_id
    "management-subnet-ids"       = join(",", module.network.subnets.management)
    "web-nonpci-subnet-ids"       = join(",", module.network.subnets["web-nonpci"])
    "web-pci-subnet-ids"          = join(",", module.network.subnets["web-pci"])
    "database-subnet-ids"         = join(",", module.network.subnets.database)
    "management/cluster-name"     = module.management.clusters.management.name
    "management/cluster-endpoint" = module.management.clusters.management.endpoint
  }
}

locals {
  name             = "${var.entity}-${var.environment}-cartoes-faturas"
  network_prefix   = "/platform/${var.entity}/${var.environment}/network"
  database_subnets = split(",", nonsensitive(data.aws_ssm_parameter.database_subnets.value))
  pci_subnets      = split(",", nonsensitive(data.aws_ssm_parameter.pci_subnets.value))
}

module "database" {
  source              = "../../modules/database"
  name                = local.name
  vpc_id              = nonsensitive(data.aws_ssm_parameter.vpc.value)
  database_subnet_ids = local.database_subnets
  client_subnet_cidrs = {
    for index, subnet in data.aws_subnet.pci : index => subnet.cidr_block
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

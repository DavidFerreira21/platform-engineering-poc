module "domain_capabilities" {
  source      = "../../modules/domain-capabilities"
  entity      = var.entity
  environment = var.environment
  domain      = var.domain
  account_id  = var.account_id
  region      = var.region
}

module "identity" {
  source      = "../../modules/domain-identity"
  entity      = var.entity
  environment = var.environment
  domain      = var.domain
  part        = var.part
  kind        = "database"
  reference   = var.reference
  account_id  = var.account_id
}

locals {
  network_prefix = "/platform/${var.entity}/${var.environment}/network"
  database_ids = {
    for part, parameter in data.aws_ssm_parameter.database :
    part => split(",", nonsensitive(parameter.value))
  }
  client_ids = {
    for part, parameter in data.aws_ssm_parameter.client :
    part => split(",", nonsensitive(parameter.value))
  }
  labels = {
    for part in ["pci", "non-pci"] : part => {
      database = toset(local.database_ids[part])
      client   = toset(local.client_ids[part])
    }
  }
  all_subnets = toset(flatten([
    for part in ["pci", "non-pci"] :
    concat(local.database_ids[part], local.client_ids[part])
  ]))
}

resource "terraform_data" "part_isolation" {
  input = var.part

  lifecycle {
    precondition {
      condition = alltrue([
        for part in ["pci", "non-pci"] :
        length(local.labels[part].database) >= 2 && length(local.labels[part].client) >= 1 &&
        length(local.labels[part].database) == length(local.database_ids[part]) &&
        length(local.labels[part].client) == length(local.client_ids[part]) &&
        alltrue([for id in setunion(local.labels[part].database, local.labels[part].client) : can(regex("^subnet-[0-9a-f]+$", id))])
      ])
      error_message = "Cadastre pools de banco e cliente não vazios, com pelo menos duas sub-redes distintas para cada parte de banco."
    }

    precondition {
      condition = alltrue([
        for part in ["pci", "non-pci"] :
        length(setintersection(local.labels[part].database, local.labels[part].client)) == 0
        ]) && length(setintersection(
        setunion(local.labels.pci.database, local.labels.pci.client),
        setunion(local.labels["non-pci"].database, local.labels["non-pci"].client)
      )) == 0
      error_message = "As sub-redes de cliente/banco e de PCI/Non-PCI não podem se sobrepor."
    }

    precondition {
      condition = alltrue([
        for part in ["pci", "non-pci"] :
        length(distinct([
          for id in local.database_ids[part] : data.aws_subnet.registered[id].availability_zone_id
        ])) >= 2
      ])
      error_message = "Os pools de banco PCI e Non-PCI precisam cobrir pelo menos duas AZs cada."
    }
  }
}

module "database" {
  source                     = "../../modules/database"
  name                       = module.identity.db_cluster_name
  database_name              = module.identity.db_logical_name
  security_group_description = "Aurora PostgreSQL dedicado do dominio"
  vpc_id                     = nonsensitive(data.aws_ssm_parameter.vpc.value)
  database_subnet_ids        = local.database_ids[var.part]
  client_subnet_cidrs = {
    for index, id in local.client_ids[var.part] : tostring(index) => data.aws_subnet.registered[id].cidr_block
  }

  depends_on = [terraform_data.part_isolation]
}

module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = true
  prefix  = module.identity.bridge_prefix
  parameters = {
    host                     = module.database.host
    port                     = tostring(module.database.port)
    database                 = module.database.database_name
    region                   = var.region
    "credentials-secret-arn" = module.database.credentials_secret_arn
  }
}

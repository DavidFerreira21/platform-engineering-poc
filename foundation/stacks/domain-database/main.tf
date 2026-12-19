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

data "aws_ssm_parameter" "vpc" {
  name = "${local.network_prefix}/vpc-id"
}

# Intentionally no compatibility fallback to the single legacy DB subnet pool.
data "aws_ssm_parameter" "database" {
  for_each = toset(["pci", "non-pci"])
  name     = "${local.network_prefix}/database-${each.key}-subnet-ids"
}

data "aws_ssm_parameter" "client" {
  # The existing Network Bridge uses nonpci (without the hyphen) for workers.
  for_each = { pci = "web-pci-subnet-ids", non-pci = "web-nonpci-subnet-ids" }
  name     = "${local.network_prefix}/${each.value}"
}

data "aws_subnet" "registered" {
  for_each = local.all_subnets
  id       = each.key

  lifecycle {
    postcondition {
      condition     = self.vpc_id == nonsensitive(data.aws_ssm_parameter.vpc.value)
      error_message = "Sub-rede registrada fora da VPC da Spoke."
    }
    postcondition {
      condition     = !self.map_public_ip_on_launch
      error_message = "Sub-rede pública não é elegível para esta capability."
    }
  }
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

output "cluster_identifier" {
  description = "Identificador do cluster Aurora dedicado."
  value       = module.identity.db_cluster_name
}

output "database_name" {
  description = "Nome da base inicial, sem credenciais."
  value       = module.identity.db_logical_name
}

output "database_subnets" {
  description = "Sub-redes de banco selecionadas para a parte do pedido."
  value       = local.database_ids[var.part]
}

output "client_subnets" {
  description = "Sub-redes clientes selecionadas para a parte do pedido."
  value       = local.client_ids[var.part]
}

output "bridge_parameter_names" {
  description = "Metadados publicados pelo Bridge, sem valores de segredos."
  value       = module.gitops_bridge.parameter_names
}

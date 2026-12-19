terraform {
  required_version = ">= 1.10"
}

locals {
  part_fields = {
    pci     = { core = "eksPci", cluster = "pci" }
    non-pci = { core = "eksNonPci", cluster = "nonPci" }
  }
  capabilities = toset(["objectStorage", "database"])
  part_keys    = toset(["pci", "nonPci"])
  safe_path = local.safe_directory && alltrue([
    for value in [var.entity, var.environment, var.domain] :
    length(value) <= 40 && can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", value))
  ])
  config_root    = "${path.module}/../../config"
  common         = try(yamldecode(file("${local.config_root}/common.yaml")), {})
  directory      = try(local.common.entities[var.entity].configDirectory, var.entity)
  safe_directory = can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", local.directory)) && try(local.directory == tostring(local.directory), false)
  env_root       = "${local.config_root}/${local.directory}/${var.environment}"
  baseline       = try(yamldecode(file("${local.config_root}/eks.yaml")), {})
  environment    = try(yamldecode(local.safe_path ? file("${local.env_root}/environment.yaml") : "{}"), {})
  entity_eks     = "${local.config_root}/${local.directory}/eks.yaml"
  env_eks        = "${local.env_root}/eks.yaml"
  overrides = [
    for path in [local.entity_eks, local.env_eks] :
    try(yamldecode(local.safe_path ? (fileexists(path) ? file(path) : "eks: {}") : "eks: {}"), {})
  ]
  flags = try(yamldecode(local.safe_path ? file("${local.env_root}/domains/${var.domain}.yaml") : "{}"), {})

  registration_matches = try(
    local.common.entities[var.entity].logicalId == local.environment.entity &&
    local.environment.environment == var.environment &&
    local.common.entities[var.entity].environments[var.environment].accountId == var.account_id &&
    local.common.entities[var.entity].environments[var.environment].region == var.region,
    false
  )
  core_ok    = try(local.environment.core.eksManagement == true, false)
  eks_layers = concat([local.baseline], local.overrides)
  cluster_keys_ok = alltrue([
    for layer in local.eks_layers : try(
      can(keys(layer.eks)) && length(setsubtract(toset(keys(try(layer.eks.clusters, {}))), local.part_keys)) == 0,
      false
    )
  ])
  clusters = try(merge([for layer in local.eks_layers : try(layer.eks.clusters, {})]...), {})
  parts = {
    for part, fields in local.part_fields : part => {
      declared = try(local.environment.core[fields.core], null)
      concrete = try(local.clusters[fields.cluster], null)
    }
  }
  parts_ok = alltrue([
    for cfg in values(local.parts) : contains(["true", "false"], jsonencode(cfg.declared)) &&
    contains(["true", "false"], jsonencode(cfg.concrete)) && cfg.declared == cfg.concrete
  ])
  flags_ok = try(
    toset(keys(local.flags)) == local.capabilities && alltrue([
      for capability in local.capabilities :
      toset(keys(local.flags[capability])) == local.part_keys && alltrue([
        for part, fields in local.part_fields :
        contains(["true", "false"], jsonencode(local.flags[capability][fields.cluster])) &&
        (local.flags[capability][fields.cluster] != true || local.parts[part].declared == true)
      ])
    ]),
    false
  )
  valid = local.safe_path && local.registration_matches && local.core_ok && local.cluster_keys_ok && local.parts_ok && local.flags_ok
}

module "identity" {
  source      = "../../modules/domain-identity"
  entity      = var.entity
  environment = var.environment
  domain      = var.domain
  part        = var.part
  kind        = "object-storage"
  reference   = var.reference
  account_id  = var.account_id
}

module "object_storage" {
  source      = "../../modules/object-storage"
  bucket_name = module.identity.bucket_name
}

module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = true
  prefix  = module.identity.bridge_prefix
  parameters = {
    "bucket-name" = module.object_storage.bucket_name
    "region"      = var.region
  }
}

output "bucket_name" {
  description = "Nome do bucket privado do domínio."
  value       = module.object_storage.bucket_name
}

output "region" {
  description = "Região do bucket."
  value       = var.region
}

output "bridge_parameter_names" {
  description = "Metadados publicados pelo Bridge."
  value       = module.gitops_bridge.parameter_names
}

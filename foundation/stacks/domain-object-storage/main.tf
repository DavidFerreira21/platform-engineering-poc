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

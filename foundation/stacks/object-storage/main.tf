module "object_storage" {
  source      = "../../modules/object-storage"
  bucket_name = "${var.entity}-${var.environment}-${var.account_id}-cartoes-faturas"
}

module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = true
  prefix  = "/platform/${var.entity}/${var.environment}/faturas-s3"
  parameters = {
    "bucket-name" = module.object_storage.bucket_name
    "region"      = var.region
  }
}

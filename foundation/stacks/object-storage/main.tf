terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.40, < 7.0"
    }
  }
  backend "s3" {}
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
      Domain      = "cartoes-faturas"
    }
  }
}

module "object_storage" {
  source      = "../../modules/object-storage"
  bucket_name = "${var.entity}-${var.environment}-${var.account_id}-cartoes-faturas"
}

module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = true
  prefix  = "/platform/${var.entity}/${var.environment}/object-storage"
  parameters = {
    "bucket-name" = module.object_storage.bucket_name
    "region"      = var.region
  }
}

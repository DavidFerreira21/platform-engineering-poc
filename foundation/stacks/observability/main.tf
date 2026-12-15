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
      Domain      = "observability"
    }
  }
}

data "aws_partition" "current" {}

resource "aws_prometheus_workspace" "this" {
  alias = "${var.entity}-${var.environment}-observability"
}

locals {
  buckets = {
    loki  = "${var.entity}-${var.environment}-${var.account_id}-observability-loki"
    tempo = "${var.entity}-${var.environment}-${var.account_id}-observability-tempo"
  }
  amp_remote_write_url = "https://aps-workspaces.${var.region}.${data.aws_partition.current.dns_suffix}/workspaces/${aws_prometheus_workspace.this.id}/api/v1/remote_write"
}

module "telemetry_storage" {
  source      = "../../modules/object-storage"
  for_each    = local.buckets
  bucket_name = each.value
}

module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = true
  prefix  = "/platform/${var.entity}/${var.environment}/observability"
  parameters = {
    "amp-workspace-id"     = aws_prometheus_workspace.this.id
    "amp-remote-write-url" = local.amp_remote_write_url
    "loki-bucket-name"     = module.telemetry_storage["loki"].bucket_name
    "tempo-bucket-name"    = module.telemetry_storage["tempo"].bucket_name
    "region"               = var.region
  }
}

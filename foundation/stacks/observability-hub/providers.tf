terraform {
  required_version = ">= 1.13.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.74.0"
    }
  }
  backend "s3" {
    key          = "backend/observability-hub/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region              = var.region
  profile             = var.hub.profile
  allowed_account_ids = [var.hub.account_id]
  default_tags {
    tags = { Project = "platform-engineering-poc", ManagedBy = "terraform", Lab = "26d-26e" }
  }
}

provider "aws" {
  alias               = "uat"
  region              = var.region
  profile             = var.uat.profile
  allowed_account_ids = [var.uat.account_id]
  default_tags {
    tags = { Project = "platform-engineering-poc", ManagedBy = "terraform", Lab = "26d-26e" }
  }
}

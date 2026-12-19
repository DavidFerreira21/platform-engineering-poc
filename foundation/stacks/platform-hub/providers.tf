provider "aws" {
  profile             = "platform-hub"
  region              = var.region
  allowed_account_ids = [local.terraformstack_common.platform.aws.accountId]

  default_tags {
    tags = {
      Project     = "platform-engineering-poc"
      ManagedBy   = "terraform"
      Entity      = "platform"
      Environment = "hub"
    }
  }
}

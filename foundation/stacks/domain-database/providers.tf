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
      Domain      = var.domain
      Part        = var.part
      Reference   = var.reference
    }
  }
}

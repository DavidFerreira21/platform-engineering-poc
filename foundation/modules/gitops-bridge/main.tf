terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.24, < 7.0"
    }
  }
}

# O provider da stack define identidade, conta e região. As chaves do
# mapa são declarativas e conhecidas no plan; os valores podem ser computed.
resource "aws_ssm_parameter" "this" {
  for_each    = var.enabled ? var.parameters : {}
  name        = "${var.prefix}/${each.key}"
  description = "Metadado operacional gerenciado por Terraform (GitOps Bridge)"
  type        = "String"
  tier        = "Standard"
  value       = each.value

  lifecycle {
    precondition {
      condition     = length(each.value) > 0 && length(each.value) <= 4096
      error_message = "O Bridge aceita somente metadados não vazios compatíveis com SSM Standard."
    }
  }
}

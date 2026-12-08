variable "region" {
  description = "Região AWS validada e fornecida pelo runtime autorizado."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z]{2}(-[a-z0-9]+)+-[0-9]+$", var.region))
    error_message = "Informe uma região AWS válida."
  }
}

variable "account_id" {
  description = "Conta AWS autorizada; o provider recusa credenciais de outra conta."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "A conta AWS deve conter exatamente 12 dígitos."
  }
}

variable "execution_role_arn" {
  description = "Role de destino confiável; null usa a identidade ativa quando não há profile."
  type        = string
  default     = null
}

variable "execution_profile" {
  description = "Profile temporário fornecido pela pipeline quando há cadeia IAM."
  type        = string
  default     = null
}

variable "vpc_id" {
  description = "VPC existente e autorizada para a demonstração."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^vpc-([0-9a-f]{8}|[0-9a-f]{17})$", var.vpc_id))
    error_message = "Informe o ID de uma VPC existente."
  }
}

variable "subnet_id" {
  description = "Subnet existente e autorizada na VPC da demo."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^subnet-([0-9a-f]{8}|[0-9a-f]{17})$", var.subnet_id))
    error_message = "Informe o ID de uma subnet existente."
  }
}

variable "ami_id" {
  description = "AMI pública Amazon Linux 2023 x86_64 na região da demo, fixada pelo operador."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^ami-([0-9a-f]{8}|[0-9a-f]{17})$", var.ami_id))
    error_message = "Informe o ID de uma AMI Amazon Linux 2023 existente."
  }
}

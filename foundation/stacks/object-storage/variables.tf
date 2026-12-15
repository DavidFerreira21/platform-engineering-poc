variable "entity" {
  description = "Entidade resolvida pelo executor a partir da intenção GitOps."
  type        = string
}

variable "environment" {
  description = "Ambiente resolvido pelo executor a partir da intenção GitOps."
  type        = string
}

variable "region" {
  description = "Região validada do ambiente de destino."
  type        = string
}

variable "account_id" {
  description = "Conta AWS validada pelo executor."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Informe o ID AWS de 12 dígitos da conta de destino."
  }
}

variable "execution_role_arn" {
  description = "Role de destino resolvida pelo executor para uso quando não há profile."
  type        = string
  default     = null
}

variable "execution_profile" {
  description = "Profile temporário preparado pela pipeline com a cadeia IAM do destino."
  type        = string
  default     = null
}

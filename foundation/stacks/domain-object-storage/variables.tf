variable "entity" {
  description = "Entidade técnica atribuída pelo registro da plataforma."
  type        = string
  nullable    = false

  validation {
    condition     = length(var.entity) <= 40 && can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.entity))
    error_message = "Use um slug de até 40 caracteres: entity."
  }
}

variable "environment" {
  description = "Ambiente atribuído pelo registro da plataforma."
  type        = string
  nullable    = false

  validation {
    condition     = length(var.environment) <= 40 && can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.environment))
    error_message = "Use um slug de até 40 caracteres: environment."
  }
}

variable "domain" {
  description = "Nome do domínio de negócio registrado."
  type        = string
  nullable    = false

  validation {
    condition     = length(var.domain) <= 40 && can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.domain))
    error_message = "Use um slug de até 40 caracteres: domain."
  }
}

variable "reference" {
  description = "Referência estável do recurso dentro da parte."
  type        = string
  nullable    = false

  validation {
    condition     = length(var.reference) <= 40 && can(regex("^[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.reference))
    error_message = "Use um slug de até 40 caracteres: reference."
  }
}

variable "part" {
  description = "Parte do domínio que consome o recurso."
  type        = string
  nullable    = false

  validation {
    condition     = contains(["pci", "non-pci"], var.part)
    error_message = "Informe a parte pci ou non-pci."
  }

  validation {
    condition     = !contains(["pci", "non-pci"], var.part) || try(module.domain_capabilities.allowed.objectStorage[var.part], false)
    error_message = "Capacidade não habilitada para esta parte na configuração versionada do domínio e da Spoke."
  }
}

variable "account_id" {
  description = "Conta AWS resolvida pelo cadastro de plataforma."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "Informe a conta AWS de 12 dígitos autorizada."
  }
}

variable "region" {
  description = "Região AWS resolvida pelo cadastro de plataforma."
  type        = string
  nullable    = false
}

variable "execution_role_arn" {
  description = "Role resolvida pelo executor quando não há profile."
  type        = string
  default     = null
}

variable "execution_profile" {
  description = "Profile temporário de execução preparado pela pipeline."
  type        = string
  default     = null
}

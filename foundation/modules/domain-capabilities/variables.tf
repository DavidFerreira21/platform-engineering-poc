variable "entity" {
  description = "Entidade técnica registrada."
  type        = string
  nullable    = false
}

variable "environment" {
  description = "Ambiente registrado no cadastro da plataforma."
  type        = string
  nullable    = false
}

variable "domain" {
  description = "Domínio registrado na configuração versionada da Spoke."
  type        = string
  nullable    = false
}

variable "account_id" {
  description = "Conta derivada pela rota confiável."
  type        = string
  nullable    = false
}

variable "region" {
  description = "Região derivada pela rota confiável."
  type        = string
  nullable    = false
}

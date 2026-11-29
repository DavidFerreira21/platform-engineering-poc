variable "enabled" {
  description = "Habilita a publicação. Desabilitar propõe a remoção dos parâmetros gerenciados."
  type        = bool
  default     = false
}

variable "prefix" {
  description = "Prefixo absoluto exclusivo da stack em /platform/entity/environment/stack."
  type        = string
  validation {
    condition     = can(regex("^/platform/[a-z0-9][a-z0-9-]*/[a-z0-9][a-z0-9-]*/[a-z0-9][a-z0-9-]*$", var.prefix))
    error_message = "Use /platform/<entity>/<environment>/<stack> sem barra final."
  }
}

variable "parameters" {
  description = "Allowlist explícita de chaves relativas e valores não sensíveis selecionados pela stack."
  type        = map(string)
  validation {
    condition = alltrue([
      for key in keys(var.parameters) :
      can(regex("^[a-z0-9][a-z0-9-]*(/[a-z0-9][a-z0-9-]*)*$", key))
    ])
    error_message = "Use somente segmentos relativos alfanuméricos minúsculos com hífen."
  }
}

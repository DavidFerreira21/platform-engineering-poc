variable "enabled" {
  description = "Habilita a publicação. Desabilitar propõe a remoção dos parâmetros gerenciados."
  type        = bool
  default     = false
}

variable "prefix" {
  description = "Prefixo absoluto exclusivo da stack legada ou da capability de domínio."
  type        = string
  validation {
    condition = (
      can(regex("^/platform/[a-z0-9][a-z0-9-]*/[a-z0-9][a-z0-9-]*/[a-z0-9][a-z0-9-]*$", var.prefix)) ||
      can(regex("^/platform/[a-z][a-z0-9]*(-[a-z0-9]+)*/[a-z][a-z0-9]*(-[a-z0-9]+)*/domains/[a-z][a-z0-9]*(-[a-z0-9]+)*/(pci|non-pci)/(object-storage|database)/[a-z][a-z0-9]*(-[a-z0-9]+)*$", var.prefix))
    )
    error_message = "Use /platform/<entity>/<environment>/<stack> ou /platform/<entity>/<environment>/domains/<domain>/<part>/<kind>/<reference>, sem barra final."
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

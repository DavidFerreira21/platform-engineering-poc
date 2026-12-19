variable "entity" {
  description = "Identificador técnico da entidade usado nos nomes AWS e nos caminhos do Bridge."
  type        = string
}

variable "environment" {
  description = "Ambiente de destino da stack."
  type        = string
}

variable "region" {
  description = "Região AWS de destino."
  type        = string
}

variable "account_id" {
  description = "ID da conta AWS autorizada para o provider."
  type        = string
}

variable "execution_role_arn" {
  description = "Role de destino resolvida pelo executor; null mantém a identidade ativa para testes/bootstrap manual."
  type        = string
  default     = null
}

variable "execution_profile" {
  description = "Profile temporário preparado pela pipeline com a cadeia IAM do destino."
  type        = string
  default     = null
}

variable "azs" {
  description = "Três zonas de disponibilidade distintas em ordem estável para alocar as sub-redes."
  type        = list(string)
  default     = null
}

variable "management_kubernetes_version" {
  description = "Versão do Management; por padrão usa a configuração EKS do destino."
  type        = string
  default     = null
}

variable "management_admin_role_arn" {
  description = "Role autorizada no Access Entry; o runner obtém o padrão via tag da role de execução."
  type        = string
  default     = null
}

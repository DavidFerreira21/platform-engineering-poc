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

# A execução GitOps consome a rede verificada pelo Bridge na própria conta.
variable "vpc_id" {
  description = "ID opcional da VPC. Por padrão, usa o Bridge de rede."
  type        = string
  default     = null
}

variable "subnets" {
  description = "Sub-redes opcionais por função. Por padrão, usa o Bridge de rede."
  type        = map(list(string))
  default     = null
}

variable "kubernetes_version" {
  description = "Versão opcional do Kubernetes. Na ausência de configuração, usa a maior versão com suporte padrão."
  type        = string
  default     = null
}

variable "api_client_cidrs" {
  description = "CIDRs privados autorizados a acessar a API via HTTPS a partir da rede de gestão."
  type        = list(string)
  default     = null
}

variable "admin_role_arn" {
  description = "ARN da role administrativa do EKS."
  type        = string
  default     = null
}

variable "eks_cluster_role_arn" {
  description = "Override somente para testes; normalmente consumido do Bridge IAM."
  type        = string
  default     = null
}

variable "eks_node_role_arn" {
  description = "Override somente para testes; normalmente consumido do Bridge IAM."
  type        = string
  default     = null
}

variable "argocd_role_arn" {
  description = "ARN da role do Argo CD do Hub autorizada no Management."
  type        = string
}

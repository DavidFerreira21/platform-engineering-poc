variable "name" {
  description = "Prefixo usado para nomear os recursos."
  type        = string
}

variable "vpc_id" {
  description = "ID da VPC que recebe os clusters."
  type        = string
}

variable "subnets" {
  description = "IDs de sub-redes privadas agrupados por função e ordenados por zona de disponibilidade."
  type        = map(list(string))
}

variable "kubernetes_version" {
  description = "Versão do Kubernetes para os clusters EKS."
  type        = string
}

variable "clusters" {
  description = "Perfis de cluster a habilitar nesta composição."
  type        = object({ hub = optional(bool, false), management = bool, nonPci = bool, pci = bool })
  validation {
    condition     = !(var.clusters.hub && (var.clusters.management || var.clusters.nonPci || var.clusters.pci))
    error_message = "Use o perfil Hub ou os perfis da spoke em cada state."
  }
}

variable "private_endpoint" {
  description = "Habilita o endpoint privado da API, obrigatório neste perfil."
  type        = bool
  validation {
    condition     = var.private_endpoint
    error_message = "O perfil de laboratório requer endpoint EKS privado."
  }
}

variable "api_client_cidrs" {
  description = "CIDRs privados autorizados a acessar a API via HTTPS a partir da rede de gestão."
  type        = list(string)
}

variable "admin_role_arn" {
  description = "ARN da role administrativa do EKS."
  type        = string
}

variable "api_public_access_cidrs" {
  description = "CIDRs autorizados no endpoint público do EKS. Uma lista vazia mantém o endpoint público desabilitado."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for cidr in var.api_public_access_cidrs :
      try(cidrhost(cidr, 0) != "" && tonumber(split("/", cidr)[1]) > 0, false) ||
      (cidr == "0.0.0.0/0" && var.allow_open_public_api_for_lab && var.private_endpoint &&
      (var.clusters.hub != var.clusters.management) && !var.clusters.nonPci && !var.clusters.pci)
    ])
    error_message = "Informe CIDRs válidos e específicos para o endpoint público do EKS."
  }
}

variable "allow_open_public_api_for_lab" {
  description = "Exceção explícita para um Hub ou Management descartável e isolado, com endpoint privado preservado."
  type        = bool
  default     = false
}

variable "spoke_minimal" {
  description = "Perfil inicial da spoke sem KMS próprio, IRSA ou policy adicional de custom tags; Hub preserva defaults."
  type        = bool
  default     = false
}

variable "cluster_iam_role_arn" {
  description = "Role externa da Spoke. O Hub continua criando sua própria role."
  type        = string
  default     = null
}

variable "node_iam_role_arn" {
  description = "Role externa dos nós EKS Auto Mode. O Hub continua criando sua própria role."
  type        = string
  default     = null
}

variable "node_pools" {
  description = "NodePools integrados do EKS Auto Mode. O pool system mantém a NodeClass default disponível."
  type        = list(string)
  default     = ["system", "general-purpose"]
}

variable "workload_management_cidrs" {
  description = "Sub-redes Management autorizadas a chegar às APIs privadas PCI e Non-PCI. Hub não usa esta regra."
  type        = list(string)
  default     = []
  validation {
    condition = alltrue([
      for cidr in var.workload_management_cidrs :
      try(cidrnetmask(cidr) != "" && tonumber(split("/", cidr)[1]) >= 16, false)
    ])
    error_message = "Informe apenas CIDRs IPv4 específicos das sub-redes de gestão."
  }
}

variable "name" {
  description = "Identificador do Aurora PostgreSQL desta instalação."
  type        = string
}

variable "vpc_id" {
  description = "VPC privada do ambiente."
  type        = string
}

variable "database_subnet_ids" {
  description = "Sub-redes privadas dedicadas ao banco, em múltiplas AZs."
  type        = list(string)

  validation {
    condition     = length(distinct(var.database_subnet_ids)) >= 2
    error_message = "Aurora requer pelo menos duas sub-redes distintas de banco."
  }
}

variable "client_subnet_cidrs" {
  description = "CIDRs IPv4 das sub-redes consumidoras autorizadas da mesma VPC, indexados pela posição no Bridge."
  type        = map(string)

  validation {
    condition = length(var.client_subnet_cidrs) > 0 && alltrue([
      for cidr in values(var.client_subnet_cidrs) :
      can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) > 0, false)
    ])
    error_message = "Use CIDRs IPv4 específicos das sub-redes consumidoras autorizadas; 0.0.0.0/0 não é permitido."
  }
}

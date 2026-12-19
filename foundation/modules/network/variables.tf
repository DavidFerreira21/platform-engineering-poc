variable "name" {
  description = "Prefixo usado para nomear os recursos."
  type        = string
}

variable "azs" {
  description = "Três zonas de disponibilidade distintas em ordem estável para alocar as sub-redes."
  type        = list(string)
  validation {
    condition     = length(var.azs) == 3 && length(distinct(var.azs)) == 3
    error_message = "Informe três AZs distintas em ordem estável."
  }
}

variable "config" {
  description = "Configuração de VPC, NAT, DNS e distribuição das sub-redes."
  type = object({
    vpc                       = object({ enabled = bool, cidr = string, dnsHostnames = bool, dnsSupport = bool })
    nat                       = object({ enabled = bool, mode = optional(string, "zonal") })
    layout                    = optional(string, "spoke")
    publicLoadBalancerSubnets = optional(bool, false)
    endpoints                 = object({ s3 = object({ enabled = bool }), ecr = object({ enabled = bool }) })
  })
  validation {
    condition = (
      contains(["hub", "spoke"], var.config.layout) &&
      contains(["regional", "zonal"], var.config.nat.mode) &&
      (var.config.layout != "hub" || !var.config.nat.enabled || var.config.nat.mode == "regional") &&
      (!var.config.publicLoadBalancerSubnets || (
        var.config.layout == "spoke" && var.config.nat.enabled &&
        try(tonumber(split("/", var.config.vpc.cidr)[1]) <= 23, false)
      ))
    )
    error_message = "Use o layout hub ou spoke. O layout hub requer NAT regional quando habilitado; subnets públicas dedicadas da Spoke exigem NAT e VPC com prefixo IPv4 entre /16 e /23."
  }
}

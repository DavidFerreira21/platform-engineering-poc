variable "region" {
  type        = string
  description = "Região comum do Hub e da Spoke UAT."
}

variable "hub" {
  description = "Conta da Plataforma e sub-redes privadas em pelo menos duas AZs."
  type        = object({
    account_id = string
    profile    = string
    vpc_id     = string
    subnet_ids = set(string)
  })
}

variable "uat" {
  description = "Conta UAT, sub-redes privadas Management e ID do workspace AMP já criado no Lab 26a."
  type        = object({
    account_id = string
    profile    = string
    vpc_id     = string
    subnet_ids = set(string)
    amp_id     = string
  })
}

variable "grafana_admin_group_id" {
  type        = string
  description = "ID do grupo IAM Identity Center com acesso ADMIN ao Grafana."
}

variable "private_read" {
  description = "Só configure depois de o Gateway de leitura privado estar Programmed."
  type        = object({
    alb_dns           = string
    dns_zone          = string
    query_hostname    = string
    accept_ram_invite = bool
  })
  default = null

  validation {
    condition = var.private_read == null ? true : (
      startswith(var.private_read.alb_dns, "internal-") &&
      endswith(var.private_read.alb_dns, ".elb.amazonaws.com") &&
      endswith(var.private_read.query_hostname, ".${var.private_read.dns_zone}")
    )
    error_message = "Informe o DNS de um ALB interno e um hostname abaixo (não no apex) da zona privada do Hub."
  }
}

variable "endpoint_dns" {
  type        = string
  description = "DNS regional da associação Resource Endpoint, retornado pelo EC2 após criar o endpoint."
  default     = null
}

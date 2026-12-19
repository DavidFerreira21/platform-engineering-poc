output "vpc_id" {
  description = "ID da VPC criada."
  value       = module.network.vpc_id
}

output "subnets" {
  description = "IDs de sub-redes privadas agrupados por função e ordenados por zona de disponibilidade."
  value       = module.network.subnets
}

output "public_lb_subnet_ids" {
  description = "IDs das sub-redes públicas de ALB da spoke, em ordem de zona de disponibilidade."
  value       = module.network.public_lb_subnet_ids
}

output "bridge_parameter_names" {
  description = "Nomes dos parâmetros SSM publicados pelo GitOps Bridge."
  value       = module.gitops_bridge.parameter_names
}

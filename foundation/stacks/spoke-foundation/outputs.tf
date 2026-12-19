output "vpc_id" {
  description = "ID da VPC criada."
  value       = module.network.vpc_id
}

output "subnets" {
  description = "IDs de sub-redes privadas agrupados por função e ordenados por zona de disponibilidade."
  value       = module.network.subnets
}

output "bridge_parameter_names" {
  description = "Nomes dos parâmetros SSM publicados pelo GitOps Bridge."
  value       = module.gitops_bridge.parameter_names
}

output "management" {
  description = "Dados do cluster Management na raiz histórica da spoke."
  value       = module.management.clusters.management
}

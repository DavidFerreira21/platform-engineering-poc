output "cluster_identifier" {
  description = "Identificador do cluster Aurora dedicado."
  value       = module.identity.db_cluster_name
}

output "database_name" {
  description = "Nome da base inicial, sem credenciais."
  value       = module.identity.db_logical_name
}

output "database_subnets" {
  description = "Sub-redes de banco selecionadas para a parte do pedido."
  value       = local.database_ids[var.part]
}

output "client_subnets" {
  description = "Sub-redes clientes selecionadas para a parte do pedido."
  value       = local.client_ids[var.part]
}

output "bridge_parameter_names" {
  description = "Metadados publicados pelo Bridge, sem valores de segredos."
  value       = module.gitops_bridge.parameter_names
}

output "clusters" {
  description = "Nome e endpoint dos clusters por perfil."
  value       = local.all_clusters
}

output "bridge_parameter_names" {
  description = "Nomes dos parâmetros SSM publicados pelo GitOps Bridge."
  value       = module.gitops_bridge.parameter_names
}

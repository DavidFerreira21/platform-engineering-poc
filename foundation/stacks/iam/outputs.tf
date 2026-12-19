output "bridge_parameter_names" {
  description = "Nomes dos parâmetros SSM publicados pelo GitOps Bridge."
  value       = module.gitops_bridge.parameter_names
}

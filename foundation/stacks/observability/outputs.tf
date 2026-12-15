output "bucket_names" {
  description = "Buckets privados do Loki e do Tempo."
  value       = local.buckets
}

output "bridge_parameter_names" {
  description = "Nomes dos parâmetros não secretos de observabilidade."
  value       = module.gitops_bridge.parameter_names
}

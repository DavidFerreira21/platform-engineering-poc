output "bucket_name" {
  description = "Nome do bucket privado do domínio."
  value       = module.object_storage.bucket_name
}

output "region" {
  description = "Região do bucket."
  value       = var.region
}

output "bridge_parameter_names" {
  description = "Metadados publicados pelo Bridge."
  value       = module.gitops_bridge.parameter_names
}

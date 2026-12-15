output "bucket_name" {
  description = "Nome do bucket privado para os PDFs de Cartões e Faturas."
  value       = module.object_storage.bucket_name
}

output "region" {
  description = "Região AWS usada pelo cliente S3."
  value       = var.region
}

output "bridge_parameter_names" {
  description = "Parâmetros SSM com apenas nome do bucket e região."
  value       = module.gitops_bridge.parameter_names
}

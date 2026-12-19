output "bucket_name" {
  description = "Nome global do bucket, estável para a oferta."
  value       = "iacd-${var.account_id}-${local.digest}"
}

output "db_cluster_name" {
  description = "Nome do cluster de banco dedicado, estável para a oferta."
  value       = "iacd-${local.digest}"
}

output "db_logical_name" {
  description = "Nome da base inicial criada no cluster dedicado."
  value       = "db_${local.digest}"
}

output "bridge_prefix" {
  description = "Prefixo SSM reservado a essa referência; sem credenciais."
  value       = "/platform/${local.resource_path}"
}

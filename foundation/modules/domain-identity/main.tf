terraform {
  required_version = ">= 1.10"
}

locals {
  # Only fixed kind and validated slugs, in this exact order. Tooling and policy
  # reproduce the compact JSON array, not a string joined with delimiters.
  digest        = substr(sha256(jsonencode([var.entity, var.environment, var.domain, var.part, var.kind, var.reference])), 0, 32)
  resource_path = "${var.entity}/${var.environment}/domains/${var.domain}/${var.part}/${var.kind}/${var.reference}"
}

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

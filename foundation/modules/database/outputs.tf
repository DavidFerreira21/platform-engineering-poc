output "host" {
  description = "Endpoint DNS privado de escrita."
  value       = aws_rds_cluster.this.endpoint
  depends_on  = [aws_rds_cluster_instance.writer]
}

output "port" {
  description = "Porta PostgreSQL."
  value       = aws_rds_cluster.this.port
}

output "database_name" {
  description = "Nome lógico da base sem credenciais."
  value       = aws_rds_cluster.this.database_name
}

output "credentials_secret_arn" {
  description = "ARN da credencial do Aurora no Secrets Manager; não é o valor do segredo."
  value       = try(aws_rds_cluster.this.master_user_secret[0].secret_arn, null)
}

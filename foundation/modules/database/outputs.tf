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

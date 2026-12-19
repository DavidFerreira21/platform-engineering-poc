output "values" {
  description = "Configuração composta da stack; não usar para dados secretos."
  value       = local.merged

  precondition {
    condition     = local.safe_directory
    error_message = "configDirectory deve ser um segmento simples no cadastro comum."
  }
}

output "source_paths" {
  description = "Arquivos de configuração encontrados, na ordem de precedência."
  value       = local.source_paths
}

output "parameter_names" {
  description = "Nomes dos parâmetros gerenciados; não retorna seus valores."
  value       = { for key, parameter in aws_ssm_parameter.this : key => parameter.name }
}

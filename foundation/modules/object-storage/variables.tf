variable "bucket_name" {
  description = "Nome do bucket privado para armazenar artefatos do domínio."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "O nome do bucket deve ter de 3 a 63 caracteres, usando letras minúsculas, dígitos e hífens."
  }
}

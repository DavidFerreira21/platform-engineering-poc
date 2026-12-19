variable "slot" {
  description = "Nome do ConfigMap usado nesta execução do Simulator."
  type        = string
}

variable "namespace" {
  description = "Namespace Kubernetes do ConfigMap do Simulator."
  type        = string
}

variable "config_root" {
  description = "Diretório base dos arquivos YAML de configuração."
  type        = string
}

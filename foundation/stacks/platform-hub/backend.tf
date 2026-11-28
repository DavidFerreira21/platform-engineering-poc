terraform {
  # A Etapa 01 gera o bloco completo em backend_override.tf com o destino da sessão SSO.
  backend "s3" {
    profile      = "platform-hub"
    region       = "us-east-1"
    key          = "platform/hub/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

terraform {
  # A Etapa 01 informa somente o bucket via terraform init -backend-config.
  backend "s3" {
    profile      = "platform-hub"
    region       = "us-east-1"
    key          = "platform/hub/terraform.tfstate"
    encrypt      = true
    use_lockfile = true
  }
}

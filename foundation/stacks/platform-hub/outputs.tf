output "aws_target" {
  description = "Conta e região efetivas do provider AWS."
  value = {
    account_id = data.aws_caller_identity.current.account_id
    region     = data.aws_region.current.region
  }
}

output "vpc_id" {
  description = "ID da VPC criada."
  value       = module.network.vpc_id
}

output "subnets" {
  description = "IDs de sub-redes privadas agrupados por função e ordenados por zona de disponibilidade."
  value       = module.network.subnets
}

output "cluster" {
  description = "Nome, endpoint e versão do Kubernetes do Hub."
  value       = merge(module.eks.clusters["hub"], { kubernetes_version = local.kubernetes_version })
}

output "argocd" {
  description = "ARNs e URL da capability Argo CD ou null quando desabilitada."
  value = var.identity_center == null ? null : {
    capability_arn      = module.argocd[0].capability_arn
    capability_role_arn = module.argocd[0].capability_role_arn
    server_url          = module.argocd[0].server_url
  }
}

output "terraformstack_bucket" {
  description = "Nome do bucket existente para state e artefatos do Hub."
  value       = local.terraformstack_bucket
}

output "terraformstack_artifact_retention_days" {
  description = "Retenção configurada para os artefatos da pipeline, em dias."
  value       = local.terraformstack_common.terraform.artifacts.retentionDays
}

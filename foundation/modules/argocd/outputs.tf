output "capability_arn" {
  description = "ARN da EKS Capability for Argo CD."
  value       = aws_eks_capability.argocd.arn
}

output "capability_role_arn" {
  description = "ARN da role usada pela EKS Capability for Argo CD."
  value       = aws_iam_role.capability.arn
}

output "server_url" {
  description = "URL do servidor Argo CD gerenciado."
  value       = aws_eks_capability.argocd.configuration[0].argo_cd[0].server_url
}

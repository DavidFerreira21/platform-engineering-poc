data "aws_partition" "argo_artifacts" {}

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_iam_session_context" "current" {
  count = var.admin_role_arn == null ? 1 : 0
  arn   = data.aws_caller_identity.current.arn
}

data "aws_eks_cluster_versions" "standard" {
  count          = var.kubernetes_version == null ? 1 : 0
  cluster_type   = "eks"
  version_status = "STANDARD_SUPPORT"
}

data "aws_eks_cluster_versions" "management" {
  count          = local.management_version == null ? 1 : 0
  version_status = "STANDARD_SUPPORT"
}

data "aws_iam_role" "management_execution" {
  count = var.management_admin_role_arn == null && var.execution_role_arn != null ? 1 : 0
  name  = element(reverse(split("/", var.execution_role_arn)), 0)
}

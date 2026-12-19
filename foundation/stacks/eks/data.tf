data "aws_ssm_parameter" "vpc" {
  count = var.vpc_id == null ? 1 : 0
  name  = "${local.bridge_prefix}/vpc-id"
}

data "aws_ssm_parameter" "subnets" {
  for_each = var.subnets == null ? local.subnet_groups : toset([])
  name     = "${local.bridge_prefix}/${each.key}-subnet-ids"
}

data "aws_eks_cluster_versions" "standard" {
  count          = local.configured_version == null ? 1 : 0
  version_status = "STANDARD_SUPPORT"
}

data "aws_iam_role" "execution" {
  count = var.admin_role_arn == null && var.execution_role_arn != null ? 1 : 0
  name  = local.role_name
}

data "aws_ssm_parameter" "eks_cluster_role" {
  count = var.eks_cluster_role_arn == null ? 1 : 0
  name  = "/platform/${var.entity}/${var.environment}/iam/eks-cluster-role-arn"
}

data "aws_ssm_parameter" "eks_node_role" {
  count = var.eks_node_role_arn == null ? 1 : 0
  name  = "/platform/${var.entity}/${var.environment}/iam/eks-node-role-arn"
}

data "aws_subnet" "workload_management" {
  for_each = local.uat_lab && (local.config.clusters.nonPci || local.config.clusters.pci) ? toset(local.network_subnets.management) : toset([])
  id       = each.key

  lifecycle {
    postcondition {
      condition     = self.vpc_id == local.network_vpc_id && self.tags["Tier"] == "management"
      error_message = "As APIs de workload só aceitam as sub-redes Management da VPC registrada."
    }
  }
}

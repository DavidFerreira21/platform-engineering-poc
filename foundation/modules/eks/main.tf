locals {
  enabled = { for k, v in { hub = var.clusters.hub, management = var.clusters.management, nonpci = var.clusters.nonPci, pci = var.clusters.pci } : k => v if v }
  subnet_group = {
    hub        = contains(keys(var.subnets), "app") ? "app" : "web-nonpci"
    management = "management"
    nonpci     = "web-nonpci"
    pci        = "web-pci"
  }
}

module "cluster" {
  for_each                     = local.enabled
  source                       = "terraform-aws-modules/eks/aws"
  version                      = "21.1.0"
  name                         = "${var.name}-${each.key}"
  kubernetes_version           = var.kubernetes_version
  vpc_id                       = var.vpc_id
  subnet_ids                   = var.subnets[local.subnet_group[each.key]]
  endpoint_private_access      = var.private_endpoint
  endpoint_public_access       = length(var.api_public_access_cidrs) > 0
  endpoint_public_access_cidrs = length(var.api_public_access_cidrs) > 0 ? var.api_public_access_cidrs : null
  create_iam_role              = var.cluster_iam_role_arn == null
  iam_role_arn                 = var.cluster_iam_role_arn
  create_node_iam_role         = var.node_iam_role_arn == null
  compute_config = {
    enabled       = true
    node_pools    = var.node_pools
    node_role_arn = var.node_iam_role_arn
  }
  # Spokes iniciais usam criptografia padrão EKS e Pod Identity; Hub inalterado.
  encryption_config                        = var.spoke_minimal ? null : {}
  create_kms_key                           = !var.spoke_minimal
  enable_irsa                              = !var.spoke_minimal
  enable_auto_mode_custom_tags             = !var.spoke_minimal
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = false
  enabled_log_types = each.key == "hub" ? [
    "api", "audit", "authenticator", "controllerManager", "scheduler"
  ] : ["audit", "api", "authenticator"]
  security_group_additional_rules = merge(
    length(var.api_client_cidrs) == 0 ? {} : {
      management = {
        description = "HTTPS a partir da rede de gestao"
        protocol    = "tcp"
        from_port   = 443
        to_port     = 443
        type        = "ingress"
        cidr_blocks = var.api_client_cidrs
      }
    },
    !contains(["pci", "nonpci"], each.key) || length(var.workload_management_cidrs) == 0 ? {} : {
      argocd_management_api = {
        description = "HTTPS somente das sub-redes Management da UAT"
        protocol    = "tcp"
        from_port   = 443
        to_port     = 443
        type        = "ingress"
        cidr_blocks = var.workload_management_cidrs
      }
    },
  )
  access_entries = {
    platform = {
      principal_arn = var.admin_role_arn
      policy_associations = {
        admin = {
          policy_arn   = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }
}

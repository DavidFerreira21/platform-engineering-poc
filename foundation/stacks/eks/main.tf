module "configuration" {
  source      = "../../modules/configuration"
  config_root = abspath("${path.module}/../../config")
  entity      = var.entity
  environment = var.environment
  stack       = "eks"
}

locals {
  config = module.configuration.values.eks
  name   = "${var.entity}-${var.environment}"
}

locals {
  bridge_prefix      = "/platform/${var.entity}/${var.environment}/network"
  subnet_groups      = toset(["management", "web-nonpci", "web-pci"])
  role_name          = var.execution_role_arn == null ? "" : element(reverse(split("/", var.execution_role_arn)), 0)
  configured_version = var.kubernetes_version != null ? var.kubernetes_version : try(local.config.kubernetesVersion, null)
  version            = local.configured_version != null ? local.configured_version : format("1.%d", max([for version in data.aws_eks_cluster_versions.standard[0].cluster_versions : tonumber(split(".", version.cluster_version)[1])]...))
}

locals {
  network_vpc_id   = var.vpc_id != null ? var.vpc_id : nonsensitive(data.aws_ssm_parameter.vpc[0].value)
  network_subnets  = var.subnets != null ? var.subnets : { for group, parameter in data.aws_ssm_parameter.subnets : group => split(",", nonsensitive(parameter.value)) }
  cluster_role_arn = var.eks_cluster_role_arn != null ? var.eks_cluster_role_arn : nonsensitive(data.aws_ssm_parameter.eks_cluster_role[0].value)
  node_role_arn    = var.eks_node_role_arn != null ? var.eks_node_role_arn : nonsensitive(data.aws_ssm_parameter.eks_node_role[0].value)
  admin_role_arn   = var.admin_role_arn != null ? var.admin_role_arn : data.aws_iam_role.execution[0].tags["PlatformAdminRoleArn"]
  node_pools       = try(local.config.nodePools, ["system", "general-purpose"])
}

module "eks" {
  source                    = "../../modules/eks"
  name                      = local.name
  api_client_cidrs          = var.api_client_cidrs != null ? var.api_client_cidrs : try(local.config.networking.apiClientCidrs, [])
  workload_management_cidrs = [for subnet in data.aws_subnet.workload_management : subnet.cidr_block]
  clusters                  = { management = false, nonPci = local.config.clusters.nonPci, pci = local.config.clusters.pci }
  private_endpoint          = local.config.networking.privateEndpoint
  kubernetes_version        = local.version
  admin_role_arn            = local.admin_role_arn
  spoke_minimal             = true
  vpc_id                    = local.network_vpc_id
  subnets                   = local.network_subnets
  cluster_iam_role_arn      = local.cluster_role_arn
  node_iam_role_arn         = local.node_role_arn
  node_pools                = local.node_pools
}

locals {
  all_clusters = merge(module.management.clusters, module.eks.clusters)
}

module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = local.config.publishParameterStore
  prefix  = "/platform/${var.entity}/${var.environment}/eks"
  parameters = merge({}, [for profile, cluster in local.all_clusters : {
    "${profile}/cluster-name"     = cluster.name
    "${profile}/cluster-endpoint" = cluster.endpoint
  }]...)
}

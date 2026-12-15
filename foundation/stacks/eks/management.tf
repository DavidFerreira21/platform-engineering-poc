# Mesmo perfil Management da fundação anterior; apenas mudou de estado Terraform.
# A API AWS cria Access Entries; os objetos RBAC vêm no Lab 16.
variable "argocd_role_arn" { type = string }

locals {
  hub_account = yamldecode(file("${path.module}/../../config/common.yaml")).platform.aws.accountId
  addons      = "platform:management-addons"
}

locals {
  uat_lab = var.entity == "entity-a" && var.environment == "uat"
}

module "management" {
  source                        = "../../modules/eks"
  name                          = local.name
  clusters                      = { management = true, nonPci = false, pci = false }
  vpc_id                        = local.network_vpc_id
  subnets                       = local.network_subnets
  private_endpoint              = local.config.networking.privateEndpoint
  api_client_cidrs              = try(local.config.networking.apiClientCidrs, [])
  admin_role_arn                = local.admin_role_arn
  spoke_minimal                 = true
  api_public_access_cidrs       = local.uat_lab ? ["0.0.0.0/0"] : []
  allow_open_public_api_for_lab = local.uat_lab
  kubernetes_version            = local.version
  cluster_iam_role_arn          = local.cluster_role_arn
  node_iam_role_arn             = local.node_role_arn
  node_pools                    = local.node_pools
}

resource "aws_eks_access_entry" "addons" {
  cluster_name      = module.management.clusters.management.name
  principal_arn     = var.argocd_role_arn
  kubernetes_groups = [local.addons]
  lifecycle {
    precondition {
      condition     = can(regex("^arn:aws:iam::${local.hub_account}:role/platform-hub-argocd-[a-zA-Z0-9-]+$", var.argocd_role_arn))
      error_message = "A capability precisa pertencer ao Hub cadastrado."
    }
  }
}

resource "aws_eks_access_entry" "bootstrap" {
  count         = local.uat_lab && var.execution_role_arn != null ? 1 : 0
  cluster_name  = module.management.clusters.management.name
  principal_arn = var.execution_role_arn
}

resource "aws_eks_access_policy_association" "bootstrap" {
  count         = length(aws_eks_access_entry.bootstrap)
  cluster_name  = aws_eks_access_entry.bootstrap[0].cluster_name
  principal_arn = aws_eks_access_entry.bootstrap[0].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope { type = "cluster" }
}

resource "aws_eks_pod_identity_association" "eso" {
  count           = local.uat_lab ? 1 : 0
  cluster_name    = module.management.clusters.management.name
  namespace       = "external-secrets"
  service_account = "external-secrets"
  role_arn        = "arn:aws:iam::${var.account_id}:role/entity-a-uat-eso"
}

# A capability usa conectividade gerenciada para a API privada. O Lab 22
# cria o RBAC do grupo, sem associação de política administrativa à capability.
resource "aws_eks_access_entry" "faturas_gitops" {
  count             = local.uat_lab && local.config.clusters.nonPci ? 1 : 0
  cluster_name      = module.eks.clusters.nonpci.name
  principal_arn     = var.argocd_role_arn
  kubernetes_groups = ["platform:faturas-gitops"]

  lifecycle {
    precondition {
      condition     = can(regex("^arn:aws:iam::${local.hub_account}:role/platform-hub-argocd-[a-zA-Z0-9-]+$", var.argocd_role_arn))
      error_message = "A capability precisa pertencer ao Hub cadastrado."
    }
  }
}

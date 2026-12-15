# Management usa a rede diretamente no grafo Terraform; SSM é o contrato externo.
module "eks_configuration" {
  source      = "../../modules/configuration"
  config_root = abspath("${path.module}/../../config")
  entity      = var.entity
  environment = var.environment
  stack       = "eks"
}

variable "management_kubernetes_version" {
  description = "Versão do Management; por padrão usa a configuração EKS do destino."
  type        = string
  default     = null
}

variable "management_admin_role_arn" {
  description = "Role autorizada no Access Entry; o runner obtém o padrão via tag da role de execução."
  type        = string
  default     = null
}

locals {
  uat_lab               = var.entity == "entity-a" && var.environment == "uat"
  management_config     = module.eks_configuration.values.eks
  management_version    = var.management_kubernetes_version != null ? var.management_kubernetes_version : try(local.management_config.kubernetesVersion, null)
  management_admin_role = var.management_admin_role_arn != null ? var.management_admin_role_arn : try(data.aws_iam_role.management_execution[0].tags["PlatformAdminRoleArn"], null)
}

data "aws_eks_cluster_versions" "management" {
  count          = local.management_version == null ? 1 : 0
  version_status = "STANDARD_SUPPORT"
}

data "aws_iam_role" "management_execution" {
  count = var.management_admin_role_arn == null && var.execution_role_arn != null ? 1 : 0
  name  = element(reverse(split("/", var.execution_role_arn)), 0)
}

module "management" {
  source                        = "../../modules/eks"
  name                          = local.name
  clusters                      = { management = true, nonPci = false, pci = false }
  vpc_id                        = module.network.vpc_id
  subnets                       = module.network.subnets
  private_endpoint              = local.management_config.networking.privateEndpoint
  api_client_cidrs              = try(local.management_config.networking.apiClientCidrs, [])
  admin_role_arn                = local.management_admin_role
  spoke_minimal                 = true
  api_public_access_cidrs       = local.uat_lab ? ["0.0.0.0/0"] : []
  allow_open_public_api_for_lab = local.uat_lab
  kubernetes_version = local.management_version != null ? local.management_version : format("1.%d", max([
    for version in data.aws_eks_cluster_versions.management[0].cluster_versions : tonumber(split(".", version.cluster_version)[1])
  ]...))
}

output "management" {
  value = module.management.clusters.management
}

# O segundo plano instala apenas o RBAC inicial no Management já ativo.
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

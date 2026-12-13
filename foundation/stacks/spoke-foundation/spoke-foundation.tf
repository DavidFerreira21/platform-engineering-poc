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

# Configuração operacional do lab, fora do Git e dos outputs do Bridge.
data "aws_ssm_parameter" "management_public_cidr" {
  name = "/platform/${var.entity}/${var.environment}/lab-config/management-api-public-cidr"

  lifecycle {
    postcondition {
      condition = try(
        cidrnetmask(trimspace(self.value)) == "255.255.255.255" &&
        endswith(trimspace(self.value), "/32"),
        false
      )
      error_message = "Cadastre no Parameter Store o IPv4 público de saída do operador no formato /32."
    }
  }
}
module "management" {
  source                  = "../../modules/eks"
  name                    = local.name
  clusters                = { management = true, nonPci = false, pci = false }
  vpc_id                  = module.network.vpc_id
  subnets                 = module.network.subnets
  private_endpoint        = local.management_config.networking.privateEndpoint
  api_client_cidrs        = try(local.management_config.networking.apiClientCidrs, [])
  admin_role_arn          = local.management_admin_role
  spoke_minimal           = true
  api_public_access_cidrs = [trimspace(nonsensitive(data.aws_ssm_parameter.management_public_cidr.value))]
  kubernetes_version = local.management_version != null ? local.management_version : format("1.%d", max([
    for version in data.aws_eks_cluster_versions.management[0].cluster_versions : tonumber(split(".", version.cluster_version)[1])
  ]...))
}

output "management" {
  value = module.management.clusters.management
}

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws        = { source = "hashicorp/aws", version = ">= 6.40, < 7.0" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 2.38" }
  }
  backend "s3" {}
}
variable "entity" { type = string }
variable "environment" { type = string }
variable "region" { type = string }
variable "account_id" { type = string }
variable "execution_role_arn" {
  description = "Role de destino resolvida pelo executor; null mantém a identidade ativa para testes/bootstrap manual."
  type        = string
  default     = null
}
variable "execution_profile" {
  description = "Profile temporário preparado pela pipeline com a cadeia IAM do destino."
  type        = string
  default     = null
}
provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]
  profile             = var.execution_profile

  dynamic "assume_role" {
    for_each = var.execution_profile == null && var.execution_role_arn != null ? [var.execution_role_arn] : []
    content {
      role_arn = assume_role.value
    }
  }

  default_tags {
    tags = {
      Project     = "platform-engineering-poc"
      ManagedBy   = "terraform"
      Entity      = var.entity
      Environment = var.environment
    }
  }
}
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
# A execução GitOps consome a rede verificada pelo Bridge na própria conta.
variable "vpc_id" {
  type    = string
  default = null
}
variable "subnets" {
  type    = map(list(string))
  default = null
}
variable "kubernetes_version" {
  type    = string
  default = null
}
locals {
  bridge_prefix      = "/platform/${var.entity}/${var.environment}/spoke-foundation"
  subnet_groups      = toset(["web-nonpci", "web-pci"])
  role_name          = var.execution_role_arn == null ? "" : element(reverse(split("/", var.execution_role_arn)), 0)
  configured_version = var.kubernetes_version != null ? var.kubernetes_version : try(local.config.kubernetesVersion, null)
  version            = local.configured_version != null ? local.configured_version : format("1.%d", max([for version in data.aws_eks_cluster_versions.standard[0].cluster_versions : tonumber(split(".", version.cluster_version)[1])]...))
}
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
variable "api_client_cidrs" {
  description = "CIDRs privados autorizados a acessar a API via HTTPS a partir da rede de gestão."
  type        = list(string)
  default     = null
}
variable "admin_role_arn" {
  type    = string
  default = null
}
module "eks" {
  source             = "../../modules/eks"
  name               = local.name
  api_client_cidrs   = var.api_client_cidrs != null ? var.api_client_cidrs : try(local.config.networking.apiClientCidrs, [])
  clusters           = { management = false, nonPci = local.config.clusters.nonPci, pci = local.config.clusters.pci }
  private_endpoint   = local.config.networking.privateEndpoint
  kubernetes_version = local.version
  admin_role_arn     = var.admin_role_arn != null ? var.admin_role_arn : data.aws_iam_role.execution[0].tags["PlatformAdminRoleArn"]
  spoke_minimal      = true
  vpc_id             = var.vpc_id != null ? var.vpc_id : nonsensitive(data.aws_ssm_parameter.vpc[0].value)
  subnets            = var.subnets != null ? var.subnets : { for group, parameter in data.aws_ssm_parameter.subnets : group => split(",", nonsensitive(parameter.value)) }
}
output "clusters" { value = module.eks.clusters }
module "gitops_bridge" {
  source  = "../../modules/gitops-bridge"
  enabled = local.config.publishParameterStore
  prefix  = "/platform/${var.entity}/${var.environment}/eks"
  parameters = merge({}, [for profile, cluster in module.eks.clusters : {
    "${profile}/cluster-name"     = cluster.name
    "${profile}/cluster-endpoint" = cluster.endpoint
  }]...)
}
output "bridge_parameter_names" { value = module.gitops_bridge.parameter_names }

# O Management já existe quando o IaCStack dependente começa.
variable "argocd_role_arn" { type = string }

locals {
  hub_account = yamldecode(file("${path.module}/../../config/common.yaml")).platform.aws.accountId
  addons      = "platform:management-addons"
}

data "aws_eks_cluster" "management" {
  name = "${local.name}-management"
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.management.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.management.certificate_authority[0].data)
  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", data.aws_eks_cluster.management.name, "--region", var.region, "--profile", var.execution_profile]
  }
}

resource "aws_eks_access_entry" "addons" {
  cluster_name      = data.aws_eks_cluster.management.name
  principal_arn     = var.argocd_role_arn
  kubernetes_groups = [local.addons]
  lifecycle {
    precondition {
      condition     = can(regex("^arn:aws:iam::${local.hub_account}:role/platform-hub-argocd-[a-zA-Z0-9-]+$", var.argocd_role_arn))
      error_message = "A capability precisa pertencer ao Hub cadastrado."
    }
  }
}

# Apenas os dois namespaces de add-ons. Nenhum acesso aos EKS de workload.
resource "kubernetes_namespace_v1" "addon" {
  for_each = toset(["argocd", "external-secrets"])
  metadata { name = each.key }
}

resource "kubernetes_role_binding_v1" "addon" {
  for_each = kubernetes_namespace_v1.addon
  metadata {
    name      = "management-addons"
    namespace = each.value.metadata[0].name
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = "cluster-admin"
  }
  subject {
    kind      = "Group"
    name      = local.addons
    api_group = "rbac.authorization.k8s.io"
  }
}

resource "kubernetes_cluster_role_v1" "crds" {
  metadata { name = "management-addon-crds" }
  rule {
    api_groups = ["apiextensions.k8s.io"]
    resources  = ["customresourcedefinitions"]
    verbs      = ["get", "list", "watch", "create", "patch", "update"]
  }
  # A capability mantém um cache dos tipos globais quando instala CRDs.
  dynamic "rule" {
    for_each = yamldecode(file("${path.module}/../../../workflow-plane/policy-engine/profiles/management-discovery.yaml")).managementDiscovery
    content {
      api_groups = [rule.key]
      resources  = rule.value
      verbs      = ["get", "list", "watch"]
    }
  }
}

resource "kubernetes_cluster_role_binding_v1" "crds" {
  metadata { name = "management-addon-crds" }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role_v1.crds.metadata[0].name
  }
  subject {
    kind      = "Group"
    name      = local.addons
    api_group = "rbac.authorization.k8s.io"
  }
}

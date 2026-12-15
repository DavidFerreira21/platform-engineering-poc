mock_provider "aws" {
  mock_data "aws_subnet" {
    defaults = {
      vpc_id     = "vpc-0123456789abcdef0"
      cidr_block = "10.81.0.0/20"
      tags       = { Tier = "management" }
    }
  }
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b", "us-east-1c"] }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111122223333", arn = "arn:aws:iam::111122223333:root" }
  }
}

variables {
  entity               = "entity-a"
  environment          = "uat"
  region               = "us-east-1"
  account_id           = "111122223333"
  execution_profile    = "iacstack-execution"
  execution_role_arn   = "arn:aws:iam::111122223333:role/TerraformExecution-entity-a-uat"
  eks_cluster_role_arn = "arn:aws:iam::111122223333:role/entity-a-uat-eks-cluster"
  eks_node_role_arn    = "arn:aws:iam::111122223333:role/entity-a-uat-eks-node"
  admin_role_arn       = "arn:aws:iam::111122223333:role/LabAdmin"
  kubernetes_version   = "1.35"
  vpc_id               = "vpc-0123456789abcdef0"
  subnets = {
    management = ["subnet-aaaaaaaa", "subnet-bbbbbbbb", "subnet-cccccccc"]
    web-pci    = ["subnet-11111111", "subnet-22222222", "subnet-33333333"]
    web-nonpci = ["subnet-44444444", "subnet-55555555", "subnet-66666666"]
  }
}

run "management_and_private_workloads" {
  command = plan
  variables {
    argocd_role_arn = "arn:aws:iam::${yamldecode(file("../../config/common.yaml")).platform.aws.accountId}:role/platform-hub-argocd-fixture"
  }
  assert {
    condition     = aws_eks_access_entry.faturas_gitops[0].cluster_name == "entity-a-uat-nonpci" && toset(aws_eks_access_entry.faturas_gitops[0].kubernetes_groups) == toset(["platform:faturas-gitops"])
    error_message = "A capability de Faturas recebe só o grupo RBAC no Non-PCI."
  }
  assert {
    condition     = toset(keys(output.clusters)) == toset(["management", "nonpci", "pci"]) && length(output.bridge_parameter_names) == 6
    error_message = "Management, PCI e Non-PCI devem publicar nome e endpoint."
  }
  assert {
    condition = (
      aws_eks_access_entry.bootstrap[0].principal_arn == var.execution_role_arn &&
      aws_eks_pod_identity_association.eso[0].namespace == "external-secrets" &&
      output.bridge_parameter_names["management/cluster-endpoint"] == "/platform/entity-a/uat/eks/management/cluster-endpoint"
    )
    error_message = "O Management preserva o bootstrap e o ESO com o prefixo EKS como dono do endpoint."
  }
}

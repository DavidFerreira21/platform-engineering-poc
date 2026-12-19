mock_provider "aws" {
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
  entity                        = "contoso-bank"
  environment                   = "uat"
  region                        = "us-east-1"
  account_id                    = "111122223333"
  azs                           = ["us-east-1a", "us-east-1b", "us-east-1c"]
  management_admin_role_arn     = "arn:aws:iam::111122223333:role/LabAdmin"
  management_kubernetes_version = "1.35"
}

run "uat_topology" {
  command = plan

  assert {
    condition = (
      toset(keys(output.subnets)) == toset(["management", "web-pci", "web-nonpci", "database"]) &&
      alltrue([for ids in values(output.subnets) : length(ids) == 3])
    )
    error_message = "A fundação deve ter quatro grupos distintos, com três subnets privadas cada."
  }
  assert {
    condition     = toset(keys(module.management.clusters)) == toset(["management"])
    error_message = "A fundação deve gerenciar só o EKS Management."
  }
  assert {
    condition = (
      length(keys(output.bridge_parameter_names)) == 7 &&
      output.bridge_parameter_names["vpc-id"] == "/platform/contoso-bank/uat/spoke-foundation/vpc-id" &&
      output.bridge_parameter_names["management/cluster-endpoint"] == "/platform/contoso-bank/uat/spoke-foundation/management/cluster-endpoint"
    )
    error_message = "O Bridge deve publicar somente os sete metadados previstos no prefixo da fundação."
  }
}

run "uat_gitops" {
  command = plan
  variables {
    execution_role_arn = "arn:aws:iam::111122223333:role/TerraformExecution-contoso-bank-uat"
  }
  assert {
    condition = (
      aws_eks_access_entry.bootstrap[0].principal_arn == var.execution_role_arn &&
      aws_eks_pod_identity_association.eso[0].namespace == "external-secrets" &&
      aws_eks_pod_identity_association.eso[0].service_account == "external-secrets"
    )
    error_message = "A Execution e a identidade do ESO devem estar vinculadas ao Management."
  }
}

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
mock_provider "kubernetes" {}

variables {
  entity             = "entity-a"
  environment        = "uat"
  region             = "us-east-1"
  account_id         = "111122223333"
  execution_profile  = "iacstack-execution"
  execution_role_arn = "arn:aws:iam::111122223333:role/TerraformExecution-entity-a-uat"
  admin_role_arn     = "arn:aws:iam::111122223333:role/LabAdmin"
  kubernetes_version = "1.35"
  vpc_id             = "vpc-0123456789abcdef0"
  subnets = {
    web-pci    = ["subnet-11111111", "subnet-22222222", "subnet-33333333"]
    web-nonpci = ["subnet-44444444", "subnet-55555555", "subnet-66666666"]
  }
}

run "private_workloads" {
  command = plan
  variables {
    argocd_role_arn = "arn:aws:iam::${yamldecode(file("../../config/common.yaml")).platform.aws.accountId}:role/platform-hub-argocd-fixture"
  }
  assert {
    condition     = toset(keys(output.clusters)) == toset(["nonpci", "pci"]) && length(output.bridge_parameter_names) == 4
    error_message = "Somente PCI e Non-PCI devem publicar nome e endpoint."
  }
}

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
  entity      = "contoso-bank"
  environment = "uat"
  region      = "us-east-1"
  account_id  = "111122223333"
  azs         = ["us-east-1a", "us-east-1b", "us-east-1c"]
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
    condition = (
      length(output.public_lb_subnet_ids) == 3 &&
      length(keys(output.bridge_parameter_names)) == 6 &&
      output.bridge_parameter_names["vpc-id"] == "/platform/contoso-bank/uat/network/vpc-id" &&
      output.bridge_parameter_names["database-subnet-ids"] == "/platform/contoso-bank/uat/network/database-subnet-ids" &&
      output.bridge_parameter_names["public-lb-subnet-ids"] == "/platform/contoso-bank/uat/network/public-lb-subnet-ids"
    )
    error_message = "O Bridge deve publicar somente os seis metadados de rede, incluindo as três subnets dedicadas de ALB."
  }
}

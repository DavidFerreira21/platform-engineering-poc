mock_provider "aws" {
  override_during = plan

  mock_resource "aws_rds_cluster" {
    defaults = {
      master_user_secret = [{
        secret_arn = "arn:aws:secretsmanager:us-east-1:111122223333:secret:rds!cluster-00100000-1000-2000-3000-400000000000-a1b2c3"
      }]
    }
  }
}

variables {
  account_id  = "111122223333"
  entity      = "contoso-bank"
  environment = "uat"
  region      = "us-east-1"
}

override_data {
  target = data.aws_ssm_parameter.vpc
  values = { value = "vpc-001" }
}

override_data {
  target = data.aws_ssm_parameter.database_subnets
  values = { value = "subnet-001,subnet-002,subnet-003" }
}

override_data {
  target = data.aws_ssm_parameter.pci_subnets
  values = { value = "subnet-004,subnet-005,subnet-006" }
}

override_data {
  target = data.aws_subnet.pci["0"]
  values = { vpc_id = "vpc-001", cidr_block = "10.20.16.0/24" }
}

override_data {
  target = data.aws_subnet.pci["1"]
  values = { vpc_id = "vpc-001", cidr_block = "10.20.17.0/24" }
}

override_data {
  target = data.aws_subnet.pci["2"]
  values = { vpc_id = "vpc-001", cidr_block = "10.20.18.0/24" }
}

run "non_secret_bridge_contract" {
  command = plan

  assert {
    condition = toset(values(output.bridge_parameter_names)) == toset([
      "/platform/contoso-bank/uat/faturas-database/host",
      "/platform/contoso-bank/uat/faturas-database/port",
      "/platform/contoso-bank/uat/faturas-database/database",
      "/platform/contoso-bank/uat/faturas-database/region",
      "/platform/contoso-bank/uat/faturas-database/credentials-secret-arn"
    ])
    error_message = "Database publica somente host, porta, nome, região e o identificador da credencial."
  }
}

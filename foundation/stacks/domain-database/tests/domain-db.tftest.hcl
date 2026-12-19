mock_provider "aws" {
  override_during = plan

  mock_resource "aws_rds_cluster" {
    defaults = {
      endpoint = "ignored.test.example"
      master_user_secret = [{
        kms_key_id    = "fake"
        secret_arn    = "arn:aws:secretsmanager:us-east-1:892639601999:secret:fake"
        secret_status = "active"
      }]
    }
  }
}

variables {
  entity      = "contoso-bank"
  environment = "uat"
  region      = "us-east-1"
  account_id  = "892639601999"
  domain      = "faturas"
  part        = "pci"
  reference   = "default"
}

override_data {
  target = data.aws_ssm_parameter.vpc
  values = { value = "vpc-dd0" }
}

override_data {
  target = data.aws_ssm_parameter.database["pci"]
  values = { value = "subnet-01,subnet-02" }
}

override_data {
  target = data.aws_ssm_parameter.database["non-pci"]
  values = { value = "subnet-03,subnet-04" }
}

override_data {
  target = data.aws_ssm_parameter.client["pci"]
  values = { value = "subnet-05" }
}

override_data {
  target = data.aws_ssm_parameter.client["non-pci"]
  values = { value = "subnet-06" }
}

override_data {
  target = data.aws_subnet.registered["subnet-01"]
  values = {
    vpc_id                  = "vpc-dd0"
    map_public_ip_on_launch = false
    availability_zone_id    = "use1-az1"
    cidr_block              = "10.41.0.0/24"
  }
}

override_data {
  target = data.aws_subnet.registered["subnet-02"]
  values = {
    vpc_id                  = "vpc-dd0"
    map_public_ip_on_launch = false
    availability_zone_id    = "use1-az2"
    cidr_block              = "10.41.1.0/24"
  }
}

override_data {
  target = data.aws_subnet.registered["subnet-03"]
  values = {
    vpc_id                  = "vpc-dd0"
    map_public_ip_on_launch = false
    availability_zone_id    = "use1-az1"
    cidr_block              = "10.41.2.0/24"
  }
}

override_data {
  target = data.aws_subnet.registered["subnet-04"]
  values = {
    vpc_id                  = "vpc-dd0"
    map_public_ip_on_launch = false
    availability_zone_id    = "use1-az2"
    cidr_block              = "10.41.3.0/24"
  }
}

override_data {
  target = data.aws_subnet.registered["subnet-05"]
  values = {
    vpc_id                  = "vpc-dd0"
    map_public_ip_on_launch = false
    availability_zone_id    = "use1-az1"
    cidr_block              = "10.41.4.0/24"
  }
}

override_data {
  target = data.aws_subnet.registered["subnet-06"]
  values = {
    vpc_id                  = "vpc-dd0"
    map_public_ip_on_launch = false
    availability_zone_id    = "use1-az2"
    cidr_block              = "10.41.5.0/24"
  }
}

run "faturas_pci" {
  command = plan

  assert {
    condition     = output.client_subnets == tolist(["subnet-05"]) && output.database_subnets == tolist(["subnet-01", "subnet-02"])
    error_message = "Um pedido PCI deve usar somente as sub-redes PCI."
  }

  assert {
    condition     = output.bridge_parameter_names["database"] == "/platform/contoso-bank/uat/domains/faturas/pci/database/default/database"
    error_message = "O Bridge deve isolar domínio, parte e referência."
  }
}

run "faturas_non_pci" {
  command = plan

  variables {
    domain    = "faturas"
    part      = "non-pci"
    reference = "relatorios"
  }

  assert {
    condition     = output.client_subnets == tolist(["subnet-06"]) && output.database_subnets == tolist(["subnet-03", "subnet-04"])
    error_message = "Um pedido Non-PCI não pode herdar sub-redes PCI."
  }

  assert {
    condition     = output.database_name != run.faturas_pci.database_name && output.cluster_identifier != run.faturas_pci.cluster_identifier
    error_message = "Identidades de banco diferentes não podem compartilhar o mesmo identificador."
  }
}

run "reject_overlapping_parts" {
  command = plan

  override_data {
    target = data.aws_ssm_parameter.database["non-pci"]
    values = { value = "subnet-01,subnet-04" }
  }

  expect_failures = [terraform_data.part_isolation]
}

run "reject_foreign_vpc" {
  command = plan

  override_data {
    target = data.aws_subnet.registered["subnet-01"]
    values = {
      vpc_id                  = "vpc-foreign"
      map_public_ip_on_launch = false
      availability_zone_id    = "use1-az1"
      cidr_block              = "10.41.0.0/24"
    }
  }

  expect_failures = [data.aws_subnet.registered["subnet-01"]]
}

run "reject_unregistered_domain" {
  command = plan
  variables {
    domain = "domain-unregistered"
  }
  expect_failures = [var.part]
}

run "reject_disabled_capability" {
  command = plan
  override_module {
    target = module.domain_capabilities
    outputs = {
      allowed = {
        objectStorage = { pci = false, non-pci = true }
        database      = { pci = false, non-pci = true }
      }
    }
  }
  expect_failures = [var.part]
}

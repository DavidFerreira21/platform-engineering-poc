mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_eks_cluster" {
    defaults = {
      vpc_config = [{
        vpc_id                    = "vpc-0123456789abcdef0"
        cluster_security_group_id = "sg-0123456789abcdef0"
      }]
    }
  }

  mock_data "aws_subnet" {
    defaults = {
      vpc_id                  = "vpc-0123456789abcdef0"
      owner_id                = "111122223333"
      map_public_ip_on_launch = false
      cidr_block              = "10.81.48.0/20"
      tags                    = { Tier = "web-nonpci" }
    }
  }
}

override_data {
  target = data.aws_ssm_parameter.vpc
  values = { value = "vpc-0123456789abcdef0" }
}

override_data {
  target = data.aws_ssm_parameter.nonpci
  values = { value = "subnet-0123456789abcdef0,subnet-0123456789abcdef1,subnet-0123456789abcdef2" }
}

override_data {
  target = data.aws_ssm_parameter.pci
  values = { value = "subnet-0123456789abcdef3,subnet-0123456789abcdef4,subnet-0123456789abcdef5" }
}

override_data {
  target = data.aws_subnet.pci
  values = {
    vpc_id                  = "vpc-0123456789abcdef0"
    owner_id                = "111122223333"
    map_public_ip_on_launch = false
    cidr_block              = "10.81.96.0/20"
    tags                    = { Tier = "web-pci" }
  }
}

variables {
  entity      = "contoso-bank"
  environment = "uat"
  region      = "us-east-1"
  account_id  = "111122223333"
}

run "separate_private_storage_and_bridge" {
  command = plan

  assert {
    condition = toset(keys(aws_vpc_security_group_ingress_rule.otel_nodeport)) == toset(["0", "1", "2", "pci-0", "pci-1", "pci-2"]) && alltrue([
      for rule in aws_vpc_security_group_ingress_rule.otel_nodeport :
      rule.ip_protocol == "tcp" && rule.from_port == 30417 && rule.to_port == 30417 && rule.security_group_id == "sg-0123456789abcdef0"
    ])
    error_message = "Somente o TCP 30417 deve ser liberado no security group Management."
  }

  assert {
    condition = tomap(output.bucket_names) == tomap({
      loki  = "contoso-bank-uat-111122223333-observability-loki"
      tempo = "contoso-bank-uat-111122223333-observability-tempo"
    })
    error_message = "Loki e Tempo precisam de buckets separados."
  }

  assert {
    condition = tomap(output.bridge_parameter_names) == tomap({
      for key in ["amp-workspace-id", "amp-remote-write-url", "loki-bucket-name", "tempo-bucket-name", "region"] :
      key => "/platform/contoso-bank/uat/observability/${key}"
    })
    error_message = "O Bridge deve publicar somente o contrato de observabilidade."
  }
}

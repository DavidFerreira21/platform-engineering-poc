data "aws_ssm_parameter" "vpc" {
  name = "${local.network_prefix}/vpc-id"
}

data "aws_ssm_parameter" "database_subnets" {
  name = "${local.network_prefix}/database-subnet-ids"
}

data "aws_ssm_parameter" "pci_subnets" {
  name = "${local.network_prefix}/web-pci-subnet-ids"
}

data "aws_subnet" "pci" {
  for_each = { for index, id in local.pci_subnets : tostring(index) => id }
  id       = each.value

  lifecycle {
    postcondition {
      condition     = self.vpc_id == nonsensitive(data.aws_ssm_parameter.vpc.value)
      error_message = "A sub-rede PCI publicada não pertence à VPC do ambiente."
    }
  }
}

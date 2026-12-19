data "aws_partition" "current" {}

data "aws_ssm_parameter" "vpc" {
  name = "${local.network_prefix}/vpc-id"
}

data "aws_ssm_parameter" "nonpci" {
  name = "${local.network_prefix}/web-nonpci-subnet-ids"
}

data "aws_ssm_parameter" "pci" {
  name = "${local.network_prefix}/web-pci-subnet-ids"
}

data "aws_eks_cluster" "management" {
  name = "${var.entity}-${var.environment}-management"

  lifecycle {
    postcondition {
      condition     = self.vpc_config[0].vpc_id == nonsensitive(data.aws_ssm_parameter.vpc.value)
      error_message = "O Management tem de pertencer à VPC publicada pelo Bridge."
    }
  }
}

data "aws_subnet" "nonpci" {
  for_each = { for index, id in local.nonpci_ids : tostring(index) => id }
  id       = each.value

  lifecycle {
    postcondition {
      condition = (
        self.vpc_id == nonsensitive(data.aws_ssm_parameter.vpc.value) &&
        self.owner_id == var.account_id &&
        !self.map_public_ip_on_launch &&
        try(self.tags["Tier"], "") == "web-nonpci"
      )
      error_message = "A origem deve ser uma sub-rede privada Non-PCI da conta e VPC da UAT."
    }
  }
}

data "aws_subnet" "pci" {
  for_each = { for index, id in local.pci_ids : tostring(index) => id }
  id       = each.value

  lifecycle {
    postcondition {
      condition = (
        self.vpc_id == nonsensitive(data.aws_ssm_parameter.vpc.value) &&
        self.owner_id == var.account_id &&
        !self.map_public_ip_on_launch &&
        try(self.tags["Tier"], "") == "web-pci"
      )
      error_message = "A origem deve ser uma sub-rede privada PCI da conta e VPC da UAT."
    }
  }
}

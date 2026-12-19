# O ingress do Gateway é parte da UAT e acompanha o lifecycle de observabilidade.
locals {
  network_prefix = "/platform/${var.entity}/${var.environment}/network"
  pci_ids        = split(",", nonsensitive(data.aws_ssm_parameter.pci.value))
  nonpci_ids     = split(",", nonsensitive(data.aws_ssm_parameter.nonpci.value))
}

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

resource "aws_vpc_security_group_ingress_rule" "otel_nodeport" {
  for_each          = merge(data.aws_subnet.nonpci, { for i, subnet in data.aws_subnet.pci : "pci-${i}" => subnet })
  security_group_id = data.aws_eks_cluster.management.vpc_config[0].cluster_security_group_id
  description       = startswith(each.key, "pci-") ? "OTLP privado da sub-rede PCI para o Management" : "OTLP privado da sub-rede Non-PCI para o Management"
  cidr_ipv4         = each.value.cidr_block
  ip_protocol       = "tcp"
  from_port         = 30417
  to_port           = 30417

  lifecycle {
    precondition {
      condition = (
        var.entity == "entity-a" && var.environment == "uat" &&
        length(local.nonpci_ids) == 3 && length(local.pci_ids) == 3 &&
        length(distinct(concat(local.nonpci_ids, local.pci_ids))) == 6
      )
      error_message = "O NodePort deste lab exige exatamente três sub-redes distintas por cluster de workload na UAT."
    }
  }
}

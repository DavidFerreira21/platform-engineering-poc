# O ingress do Gateway é parte da UAT e acompanha o lifecycle de observabilidade.
locals {
  network_prefix = "/platform/${var.entity}/${var.environment}/network"
  pci_ids        = split(",", nonsensitive(data.aws_ssm_parameter.pci.value))
  nonpci_ids     = split(",", nonsensitive(data.aws_ssm_parameter.nonpci.value))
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
        var.entity == "contoso-bank" && var.environment == "uat" &&
        length(local.nonpci_ids) == 3 && length(local.pci_ids) == 3 &&
        length(distinct(concat(local.nonpci_ids, local.pci_ids))) == 6
      )
      error_message = "O NodePort deste lab exige exatamente três sub-redes distintas por cluster de workload na UAT."
    }
  }
}

data "aws_ssm_parameter" "vpc" {
  name = "${local.network_prefix}/vpc-id"
}

# Intentionally no compatibility fallback to the single legacy DB subnet pool.
data "aws_ssm_parameter" "database" {
  for_each = toset(["pci", "non-pci"])
  name     = "${local.network_prefix}/database-${each.key}-subnet-ids"
}

data "aws_ssm_parameter" "client" {
  # The existing Network Bridge uses nonpci (without the hyphen) for workers.
  for_each = { pci = "web-pci-subnet-ids", non-pci = "web-nonpci-subnet-ids" }
  name     = "${local.network_prefix}/${each.value}"
}

data "aws_subnet" "registered" {
  for_each = local.all_subnets
  id       = each.key

  lifecycle {
    postcondition {
      condition     = self.vpc_id == nonsensitive(data.aws_ssm_parameter.vpc.value)
      error_message = "Sub-rede registrada fora da VPC da Spoke."
    }
    postcondition {
      condition     = !self.map_public_ip_on_launch
      error_message = "Sub-rede pública não é elegível para esta capability."
    }
  }
}

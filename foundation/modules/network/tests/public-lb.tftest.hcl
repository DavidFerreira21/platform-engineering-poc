mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b", "us-east-1c"] }
  }
}

run "dedicated_spoke_subnets_do_not_change_existing_ranges" {
  command = plan
  variables {
    name = "contoso-bank-uat"
    azs  = ["us-east-1a", "us-east-1b", "us-east-1c"]
    config = {
      layout                    = "spoke"
      vpc                       = { enabled = true, cidr = "10.81.0.0/16", dnsHostnames = true, dnsSupport = true }
      nat                       = { enabled = true, mode = "zonal" }
      publicLoadBalancerSubnets = true
      endpoints                 = { s3 = { enabled = false }, ecr = { enabled = false } }
    }
  }
  assert {
    condition = (
      toset([for subnet in aws_subnet.private : subnet.cidr_block]) ==
      toset([for i in range(12) : cidrsubnet("10.81.0.0/16", 4, i)]) &&
      aws_subnet.egress[0].cidr_block == "10.81.192.0/20" &&
      !contains(keys(aws_subnet.egress[0].tags), "kubernetes.io/role/elb")
    )
    error_message = "Não deslocar as doze subnets privadas ou a subnet do NAT, nem usar o NAT para ALB."
  }
  assert {
    condition = (
      [for az in var.azs : aws_subnet.spoke_public_lb[az].cidr_block] ==
      ["10.81.208.0/20", "10.81.224.0/20", "10.81.240.0/20"] &&
      alltrue([for subnet in aws_subnet.spoke_public_lb :
        !subnet.map_public_ip_on_launch &&
        subnet.tags.Tier == "public-lb" && subnet.tags["kubernetes.io/role/elb"] == "1"
      ]) &&
      length(aws_route_table_association.spoke_public_lb) == 3 &&
      one(aws_route_table.spoke_public_lb[0].route).cidr_block == "0.0.0.0/0"
    )
    error_message = "O ALB usa três subnets dedicadas, com tag EKS e rota pública, sem IP público automático para instâncias."
  }
}

run "hub_keeps_its_own_public_load_balancer_subnets" {
  command = plan
  variables {
    name = "platform-hub"
    azs  = ["us-east-1a", "us-east-1b", "us-east-1c"]
    config = {
      layout    = "hub"
      vpc       = { enabled = true, cidr = "10.80.0.0/16", dnsHostnames = true, dnsSupport = true }
      nat       = { enabled = true, mode = "regional" }
      endpoints = { s3 = { enabled = false }, ecr = { enabled = false } }
    }
  }
  assert {
    condition = (
      length(aws_subnet.hub_public_lb) == 3 &&
      length(aws_subnet.spoke_public_lb) == 0 &&
      length(aws_subnet.private) == 6
    )
    error_message = "O Hub deve manter sua malha de ingress e subnets privadas intacta."
  }
}

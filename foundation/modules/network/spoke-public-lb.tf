# Preserve as 12 subnets privadas (slots 0–11) e a subnet do NAT (slot 12).
# Só os ALBs recebem as três subnets públicas dedicadas (slots 13–15).
locals {
  spoke_public_lb_subnets = var.config.publicLoadBalancerSubnets ? {
    for index, az in var.azs : az => cidrsubnet(var.config.vpc.cidr, 4, 13 + index)
  } : {}
}

resource "aws_subnet" "spoke_public_lb" {
  for_each                = local.spoke_public_lb_subnets
  vpc_id                  = aws_vpc.this.id
  availability_zone       = each.key
  cidr_block              = each.value
  map_public_ip_on_launch = false
  tags = {
    Name                     = "${var.name}-lb-${each.key}"
    Tier                     = "public-lb"
    "kubernetes.io/role/elb" = "1"
  }
}

resource "aws_route_table" "spoke_public_lb" {
  count  = length(local.spoke_public_lb_subnets) > 0 ? 1 : 0
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-public-lb" }

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this[0].id
  }
}

resource "aws_route_table_association" "spoke_public_lb" {
  for_each       = local.spoke_public_lb_subnets
  subnet_id      = aws_subnet.spoke_public_lb[each.key].id
  route_table_id = aws_route_table.spoke_public_lb[0].id
}

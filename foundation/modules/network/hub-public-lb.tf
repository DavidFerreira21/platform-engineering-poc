# Only the disposable Hub uses public ingress. Keep the six private subnet CIDRs
# unchanged: they occupy the first twelve of sixteen equal CIDR slices of the VPC address space.
locals {
  hub_public_lb_subnets = var.config.layout == "hub" && var.config.nat.enabled ? {
    for index, az in var.azs : az => cidrsubnet(var.config.vpc.cidr, 4, 12 + index)
  } : {}
}

resource "aws_subnet" "hub_public_lb" {
  for_each                = local.hub_public_lb_subnets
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

resource "aws_route_table" "hub_public_lb" {
  count  = length(local.hub_public_lb_subnets) > 0 ? 1 : 0
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.name}-public-lb" }

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this[0].id
  }
}

resource "aws_route_table_association" "hub_public_lb" {
  for_each       = local.hub_public_lb_subnets
  subnet_id      = aws_subnet.hub_public_lb[each.key].id
  route_table_id = aws_route_table.hub_public_lb[0].id
}

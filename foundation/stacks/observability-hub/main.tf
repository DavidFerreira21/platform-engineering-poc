locals {
  private_read_enabled = var.private_read != null
  uat_management_cidrs = sort([for subnet in data.aws_subnet.uat_management : subnet.cidr_block])
}

resource "aws_security_group" "workspace" {
  name        = "poc-grafana-datasources"
  description = "Saida HTTPS do workspace para fontes privadas e APIs AWS."
  vpc_id      = var.hub.vpc_id

  # A VPC do Hub ja possui egress. Nao ha regra de entrada nesta SG.
  egress {
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group" "resource_endpoint" {
  count       = local.private_read_enabled ? 1 : 0
  name        = "poc-observability-resource-endpoint"
  description = "Somente o workspace Grafana consome o endpoint."
  vpc_id      = var.hub.vpc_id

  ingress {
    protocol        = "tcp"
    from_port       = 443
    to_port         = 443
    security_groups = [aws_security_group.workspace.id]
  }
}

resource "aws_security_group" "resource_gateway" {
  provider    = aws.uat
  count       = local.private_read_enabled ? 1 : 0
  name        = "poc-uat-resource-gateway"
  description = "Resource Gateway so alcanca HTTPS nas sub-redes Management."
  vpc_id      = var.uat.vpc_id

  egress {
    protocol    = "tcp"
    from_port   = 443
    to_port     = 443
    cidr_blocks = local.uat_management_cidrs
  }
}

resource "aws_vpclattice_resource_gateway" "uat" {
  provider                       = aws.uat
  count                          = local.private_read_enabled ? 1 : 0
  name                           = "poc-uat-observability"
  vpc_id                         = var.uat.vpc_id
  subnet_ids                     = var.uat.subnet_ids
  security_group_ids             = [aws_security_group.resource_gateway[0].id]
  ip_address_type                = "IPV4"
  ipv4_addresses_per_eni         = 2
  resource_config_dns_resolution = "IN_VPC"

  lifecycle {
    precondition {
      condition     = length(distinct([for s in data.aws_subnet.uat_management : s.availability_zone_id])) >= 2 && alltrue([for s in data.aws_subnet.uat_management : s.vpc_id == var.uat.vpc_id])
      error_message = "Escolha ao menos duas sub-redes Management na VPC UAT, em AZs distintas."
    }
  }
}

resource "aws_vpclattice_resource_configuration" "uat" {
  provider                                       = aws.uat
  count                                          = local.private_read_enabled ? 1 : 0
  name                                           = "poc-uat-observability"
  type                                           = "SINGLE"
  protocol                                       = "TCP"
  port_ranges                                    = ["443"]
  allow_association_to_shareable_service_network = false
  resource_gateway_identifier                    = aws_vpclattice_resource_gateway.uat[0].id

  resource_configuration_definition {
    dns_resource {
      domain_name     = var.private_read.alb_dns
      ip_address_type = "IPV4"
    }
  }
}

resource "aws_ram_resource_share" "uat" {
  provider                  = aws.uat
  count                     = local.private_read_enabled ? 1 : 0
  name                      = "poc-uat-observability"
  allow_external_principals = var.private_read.accept_ram_invite
}

resource "aws_ram_resource_association" "uat" {
  provider           = aws.uat
  count              = local.private_read_enabled ? 1 : 0
  resource_arn       = aws_vpclattice_resource_configuration.uat[0].arn
  resource_share_arn = aws_ram_resource_share.uat[0].arn
}

resource "aws_ram_principal_association" "hub" {
  provider           = aws.uat
  count              = local.private_read_enabled ? 1 : 0
  principal          = var.hub.account_id
  resource_share_arn = aws_ram_resource_share.uat[0].arn
}

resource "aws_ram_resource_share_accepter" "hub" {
  count     = try(var.private_read.accept_ram_invite, false) ? 1 : 0
  share_arn = aws_ram_resource_share.uat[0].arn

  depends_on = [aws_ram_principal_association.hub, aws_ram_resource_association.uat]
}

resource "aws_vpc_endpoint" "uat_read" {
  count                      = local.private_read_enabled ? 1 : 0
  vpc_id                     = var.hub.vpc_id
  vpc_endpoint_type          = "Resource"
  resource_configuration_arn = aws_vpclattice_resource_configuration.uat[0].arn
  subnet_ids                 = var.hub.subnet_ids
  security_group_ids         = [aws_security_group.resource_endpoint[0].id]

  depends_on = [aws_ram_principal_association.hub, aws_ram_resource_association.uat, aws_ram_resource_share_accepter.hub]
}

# A URL do datasource preserva o mesmo hostname que o certificado do ALB.
# Use o DNS regional da associacao, nunca o DNS do ALB na conta consumidora.
resource "aws_route53_zone" "read" {
  count = local.private_read_enabled && var.endpoint_dns != null ? 1 : 0
  name  = var.private_read.dns_zone
  vpc {
    vpc_id = var.hub.vpc_id
  }
}

resource "aws_route53_record" "read" {
  count   = local.private_read_enabled && var.endpoint_dns != null ? 1 : 0
  zone_id = aws_route53_zone.read[0].zone_id
  name    = var.private_read.query_hostname
  type    = "CNAME"
  ttl     = 60
  records = [var.endpoint_dns]

  lifecycle {
    precondition {
      condition     = startswith(var.endpoint_dns, "${aws_vpc_endpoint.uat_read[0].id}.") && strcontains(var.endpoint_dns, ".vpc-lattice-rsc.${var.region}.")
      error_message = "Use o DNS regional da associação deste Resource Endpoint, não o ALB da UAT."
    }
  }
}

output "vpc_id" {
  description = "ID da VPC criada."
  value       = aws_vpc.this.id
}

output "subnets" {
  description = "IDs de sub-redes privadas agrupados por função e ordenados por zona de disponibilidade."
  depends_on  = [aws_route.web, aws_route_table_association.private]

  value = { for group in local.groups : group => [for az in var.azs : aws_subnet.private["${group}-${az}"].id] }
}

output "public_lb_subnet_ids" {
  description = "IDs das subnets públicas dedicadas de ALB da Spoke em ordem de AZ, quando habilitadas."
  depends_on  = [aws_route_table_association.spoke_public_lb]
  value       = [for az in var.azs : aws_subnet.spoke_public_lb[az].id if contains(keys(local.spoke_public_lb_subnets), az)]
}

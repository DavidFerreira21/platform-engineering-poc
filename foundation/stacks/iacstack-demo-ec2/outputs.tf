output "instance_id" {
  description = "ID da EC2 de demonstração."
  value       = aws_instance.demo.id
}

output "security_group_id" {
  description = "ID do security group exclusivo da EC2."
  value       = aws_security_group.demo.id
}

output "egress_rule_id" {
  description = "ID da única regra egress da demonstração."
  value       = aws_vpc_security_group_egress_rule.demo.id
}

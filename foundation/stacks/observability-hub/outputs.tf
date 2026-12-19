output "grafana_workspace_id" {
  value = aws_grafana_workspace.hub.id
}

output "grafana_url" {
  value = "https://${aws_grafana_workspace.hub.endpoint}"
}

output "amp_reader_role_arn" {
  value = aws_iam_role.uat_amp_reader.arn
}

output "uat_management_cidrs" {
  value = local.uat_management_cidrs
}

output "resource_endpoint_id" {
  value = try(aws_vpc_endpoint.uat_read[0].id, null)
}

output "query_hostname" {
  value = try(var.private_read.query_hostname, null)
}

resource "aws_iam_role" "workspace" {
  name               = "poc-observability-grafana"
  assume_role_policy = data.aws_iam_policy_document.workspace_trust.json
}

resource "aws_iam_role_policy" "workspace_amp" {
  name   = "assume-poc-uat-amp-reader"
  role   = aws_iam_role.workspace.id
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Resource = aws_iam_role.uat_amp_reader.arn }]
  })
}

resource "aws_iam_role" "uat_amp_reader" {
  provider           = aws.uat
  name               = "poc-observability-amp-reader"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { AWS = aws_iam_role.workspace.arn } }]
  })
}

resource "aws_iam_role_policy" "uat_amp_reader" {
  provider = aws.uat
  role     = aws_iam_role.uat_amp_reader.id
  name     = "query-uat-workspace-only"
  policy   = jsonencode({
    Version   = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["aps:QueryMetrics", "aps:GetSeries", "aps:GetLabels", "aps:GetMetricMetadata"]
      Resource = "arn:${data.aws_partition.current.partition}:aps:${var.region}:${var.uat.account_id}:workspace/${var.uat.amp_id}"
    }]
  })
}

resource "aws_grafana_workspace" "hub" {
  name                     = "poc-observability-hub"
  description              = "Consulta dos sinais da Spoke UAT descartável."
  account_access_type      = "CURRENT_ACCOUNT"
  authentication_providers = ["AWS_SSO"]
  permission_type          = "CUSTOMER_MANAGED"
  role_arn                 = aws_iam_role.workspace.arn
  grafana_version          = "12.4"

  dynamic "vpc_configuration" {
    for_each = var.private_read == null ? [] : [1]
    content {
      subnet_ids         = var.hub.subnet_ids
      security_group_ids = [aws_security_group.workspace.id]
    }
  }

  depends_on = [aws_iam_role_policy.workspace_amp]
}

resource "aws_grafana_role_association" "admin" {
  workspace_id = aws_grafana_workspace.hub.id
  role         = "ADMIN"
  group_ids    = [var.grafana_admin_group_id]
}

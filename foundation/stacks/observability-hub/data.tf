data "aws_partition" "current" {}

data "aws_iam_policy_document" "workspace_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["grafana.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.hub.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${data.aws_partition.current.partition}:grafana:${var.region}:${var.hub.account_id}:/workspaces/*"]
    }
  }
}

data "aws_subnet" "uat_management" {
  provider = aws.uat
  for_each = var.uat.subnet_ids
  id       = each.key
}

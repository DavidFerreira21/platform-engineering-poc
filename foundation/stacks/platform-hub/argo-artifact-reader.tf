data "aws_partition" "argo_artifacts" {}

locals {
  argo_artifact_reader_namespace       = "argo-workflows"
  argo_artifact_reader_service_account = "argo-workflows-server"
  argo_artifact_reader_partition       = data.aws_partition.argo_artifacts.partition
  argo_artifact_reader_cluster_name    = module.eks.clusters["hub"].name
  argo_artifact_reader_cluster_arn     = "arn:${local.argo_artifact_reader_partition}:eks:${var.region}:${local.terraformstack_common.platform.aws.accountId}:cluster/${local.argo_artifact_reader_cluster_name}"
  argo_artifact_reader_bucket_arn      = "arn:${local.argo_artifact_reader_partition}:s3:::${local.terraformstack_bucket}"
  argo_review_keys = [
    "artifacts/*/*/plan-review.txt",
    "artifacts/*/*/plan-review.html",
    "artifacts/*/*/policy-review.html",
  ]
}

resource "aws_iam_role" "argo_artifact_reader" {
  name        = "platform-hub-argo-artifact-reader"
  description = "Read only review reports from the Hub workflow artifact bucket"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = {
        StringEquals = {
          "aws:RequestTag/eks-cluster-arn"            = local.argo_artifact_reader_cluster_arn
          "aws:RequestTag/kubernetes-namespace"       = local.argo_artifact_reader_namespace
          "aws:RequestTag/kubernetes-service-account" = local.argo_artifact_reader_service_account
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "argo_artifact_reader" {
  name = "read-workflow-reviews"
  role = aws_iam_role.argo_artifact_reader.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadReportObjects"
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = [for key in local.argo_review_keys : "${local.argo_artifact_reader_bucket_arn}/${key}"]
      },
      {
        Sid      = "CheckReportDirectory"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = local.argo_artifact_reader_bucket_arn
        # Argo probes whether each artifact key is a directory before serving it.
        Condition = {
          StringLike = {
            "s3:prefix" = concat(local.argo_review_keys, [for key in local.argo_review_keys : "${key}/"])
          }
        }
      },
      {
        Sid      = "LocateArtifactBucket"
        Effect   = "Allow"
        Action   = "s3:GetBucketLocation"
        Resource = local.argo_artifact_reader_bucket_arn
      }
    ]
  })
}

resource "aws_eks_pod_identity_association" "argo_artifact_reader" {
  cluster_name    = local.argo_artifact_reader_cluster_name
  namespace       = local.argo_artifact_reader_namespace
  service_account = local.argo_artifact_reader_service_account
  role_arn        = aws_iam_role.argo_artifact_reader.arn

  depends_on = [aws_iam_role_policy.argo_artifact_reader]
}

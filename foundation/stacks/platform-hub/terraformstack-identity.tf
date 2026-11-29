locals {
  terraformstack_common          = yamldecode(file("${path.module}/../../config/common.yaml"))
  terraformstack_bucket          = replace(replace(local.terraformstack_common.terraform.backend.bucketNamePattern, "{accountId}", data.aws_caller_identity.current.account_id), "{region}", var.region)
  terraformstack_backend_prefix  = local.terraformstack_common.terraform.backend.prefix
  terraformstack_artifact_prefix = local.terraformstack_common.terraform.artifacts.prefix
}

resource "aws_iam_role" "terraformstack_executor" {
  name = "TerraformClient"
  lifecycle {
    create_before_destroy = true
  }
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = {
        StringEquals = {
          "aws:RequestTag/kubernetes-namespace"       = "argo-workflows"
          "aws:RequestTag/kubernetes-service-account" = "terraformstack-executor"
          "aws:RequestTag/eks-cluster-name"           = module.eks.clusters["hub"].name
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "terraformstack_executor" {
  name = "terraformstack-state-artifacts-and-targets"
  role = aws_iam_role.terraformstack_executor.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetBucketLocation", "s3:ListBucketMultipartUploads"]
        Resource = ["arn:aws:s3:::${local.terraformstack_bucket}"]
      },
      {
        Effect = "Allow"
        Action = ["s3:GetObject", "s3:PutObject"]
        Resource = [
          "arn:aws:s3:::${local.terraformstack_bucket}/${local.terraformstack_backend_prefix}/*/terraform.tfstate",
          "arn:aws:s3:::${local.terraformstack_bucket}/${local.terraformstack_backend_prefix}/*/terraform.tfstate.tflock",
          "arn:aws:s3:::${local.terraformstack_bucket}/${local.terraformstack_artifact_prefix}/*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = ["arn:aws:s3:::${local.terraformstack_bucket}/${local.terraformstack_backend_prefix}/*/.binding"]
      },
      {
        Effect    = "Allow"
        Action    = ["s3:PutObject"]
        Resource  = ["arn:aws:s3:::${local.terraformstack_bucket}/${local.terraformstack_backend_prefix}/*/.binding"]
        Condition = { StringEquals = { "s3:if-none-match" = "*" } }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:DeleteObject"]
        Resource = ["arn:aws:s3:::${local.terraformstack_bucket}/${local.terraformstack_backend_prefix}/*/terraform.tfstate.tflock"]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"]
        Resource = ["arn:aws:s3:::${local.terraformstack_bucket}/${local.terraformstack_artifact_prefix}/*"]
      },
      {
        Effect = "Allow"
        Action = ["sts:AssumeRole", "sts:TagSession"]
        Resource = [
          "arn:aws:iam::*:role/TerraformClient",
          aws_iam_role.terraformstack_platform_execution.arn
        ]
      }
    ]
  })
}

resource "aws_iam_role" "terraformstack_platform_execution" {
  name = "TerraformExecution-platform-hub"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = { ArnEquals = { "aws:PrincipalArn" = aws_iam_role.terraformstack_executor.arn } }
    }]
  })
}

resource "aws_eks_pod_identity_association" "terraformstack_executor" {
  cluster_name    = module.eks.clusters["hub"].name
  namespace       = "argo-workflows"
  service_account = "terraformstack-executor"
  role_arn        = aws_iam_role.terraformstack_executor.arn
}

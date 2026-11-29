locals {
  terraformstack_common = yamldecode(file("${path.module}/../../config/common.yaml"))
  terraformstack_bucket = replace(replace(local.terraformstack_common.terraform.backend.bucketNamePattern, "{accountId}", data.aws_caller_identity.current.account_id), "{region}", var.region)
  terraformstack_role_arns = flatten([
    for entity in values(local.terraformstack_common.entities) : [
      for environment, target in entity.environments :
      "arn:aws:iam::${target.accountId}:role/${replace(local.terraformstack_common.terraform.execution.roleNamePattern, "{environment}", environment)}"
    ]
  ])
  terraformstack_backend_prefix = local.terraformstack_common.terraform.backend.prefix
  terraformstack_artifact_prefix = local.terraformstack_common.terraform.artifacts.prefix
}

resource "aws_iam_role" "terraformstack_executor" {
  name = "TerraformStackExecutor"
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
          "aws:RequestTag/eks-cluster-name"            = module.eks.clusters["hub"].name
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
        Action   = ["s3:ListBucket"]
        Resource = ["arn:aws:s3:::${local.terraformstack_bucket}"]
        Condition = { StringLike = { "s3:prefix" = [
          local.terraformstack_backend_prefix, "${local.terraformstack_backend_prefix}/*",
          local.terraformstack_artifact_prefix, "${local.terraformstack_artifact_prefix}/*"
        ] } }
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation"]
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
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["arn:aws:s3:::${local.terraformstack_bucket}/${local.terraformstack_backend_prefix}/*/.binding"]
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
        Effect   = "Allow"
        Action   = ["sts:AssumeRole"]
        Resource = local.terraformstack_role_arns
      }
    ]
  })
}

resource "aws_eks_pod_identity_association" "terraformstack_executor" {
  cluster_name    = module.eks.clusters["hub"].name
  namespace       = "argo-workflows"
  service_account = "terraformstack-executor"
  role_arn        = aws_iam_role.terraformstack_executor.arn
}

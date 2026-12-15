mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}

variables {
  entity      = "entity-a"
  environment = "uat"
  region      = "us-east-1"
  account_id  = "111122223333"
}

run "scoped_spoke_roles" {
  command = plan

  assert {
    condition = (
      aws_iam_role.eks_cluster.name == "entity-a-uat-eks-cluster" &&
      aws_iam_role.eks_node.name == "entity-a-uat-eks-node" &&
      length(aws_iam_role_policy_attachment.eks_cluster) == 5 &&
      length(aws_iam_role_policy_attachment.eks_node) == 2
    )
    error_message = "Somente as roles nomeadas e políticas Auto Mode esperadas devem entrar."
  }

  assert {
    condition = (
      length(output.bridge_parameter_names) == 2 &&
      output.bridge_parameter_names["eks-cluster-role-arn"] == "/platform/entity-a/uat/iam/eks-cluster-role-arn" &&
      output.bridge_parameter_names["eks-node-role-arn"] == "/platform/entity-a/uat/iam/eks-node-role-arn"
    )
    error_message = "O Bridge IAM publica apenas os dois ARNs de runtime EKS."
  }
}

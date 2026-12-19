mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
}

variables {
  entity      = "contoso-bank"
  environment = "uat"
  region      = "us-east-1"
  account_id  = "111122223333"
}

run "scoped_spoke_roles" {
  command = plan

  assert {
    condition = local.logical_entity == "contoso-bank" && alltrue([
      for permission in ["iam:CreateRole", "iam:AttachRolePolicy", "iam:PassRole"] : anytrue([
        for statement in jsondecode(file("${path.module}/../../iam/executor/uat-eks-policy.json")).Statement :
        statement.Effect == "Allow" &&
        contains(flatten([statement.Action]), permission) &&
        alltrue([for name in [aws_iam_role.eks_cluster.name, aws_iam_role.eks_node.name] :
          contains(flatten([statement.Resource]), "arn:aws:iam::UAT_ACCOUNT:role/${name}")
        ])
      ])
    ])
    error_message = "A policy UatEksRoles precisa cobrir os nomes das duas roles EKS do Contoso Bank."
  }

  assert {
    condition = (
      aws_iam_role.eks_cluster.name == "contoso-bank-uat-eks-cluster" &&
      aws_iam_role.eks_node.name == "contoso-bank-uat-eks-node" &&
      length(aws_iam_role_policy_attachment.eks_cluster) == 5 &&
      length(aws_iam_role_policy_attachment.eks_node) == 2
    )
    error_message = "Somente as roles nomeadas e políticas Auto Mode esperadas devem entrar."
  }

  assert {
    condition = (
      length(output.bridge_parameter_names) == 2 &&
      output.bridge_parameter_names["eks-cluster-role-arn"] == "/platform/contoso-bank/uat/iam/eks-cluster-role-arn" &&
      output.bridge_parameter_names["eks-node-role-arn"] == "/platform/contoso-bank/uat/iam/eks-node-role-arn"
    )
    error_message = "O Bridge IAM publica apenas os dois ARNs de runtime EKS."
  }
}

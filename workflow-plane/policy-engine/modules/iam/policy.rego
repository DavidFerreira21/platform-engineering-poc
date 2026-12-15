package policy_modules.iam

import rego.v1

import data.policy_modules.common

context := json.unmarshal(input.context)
prefix := sprintf("%s-%s", [context.variables.entity, context.variables.environment])

roles := {
	"aws_iam_role.eks_cluster": {"name": concat("", [prefix, "-eks-cluster"]), "service": "eks.amazonaws.com", "actions": {"sts:AssumeRole", "sts:TagSession"}},
	"aws_iam_role.eks_node": {"name": concat("", [prefix, "-eks-node"]), "service": "ec2.amazonaws.com", "actions": {"sts:AssumeRole"}},
}

cluster_policies := {"AmazonEKSClusterPolicy", "AmazonEKSComputePolicy", "AmazonEKSBlockStoragePolicy", "AmazonEKSLoadBalancingPolicy", "AmazonEKSNetworkingPolicy"}
node_policies := {"AmazonEKSWorkerNodeMinimalPolicy", "AmazonEC2ContainerRegistryPullOnly"}

attachments := object.union(
	{sprintf("aws_iam_role_policy_attachment.eks_cluster[%s]", [json.marshal(policy)]): {"role": roles["aws_iam_role.eks_cluster"].name, "policy": policy} |
		some policy in cluster_policies
	},
	{sprintf("aws_iam_role_policy_attachment.eks_node[%s]", [json.marshal(policy)]): {"role": roles["aws_iam_role.eks_node"].name, "policy": policy} |
		some policy in node_policies
	},
)

action_set(value) := {value} if is_string(value)
action_set(value) := {a | some a in value} if is_array(value)

safe_role(address, snapshot) if {
	role := roles[address]
	snapshot.name == role.name
	doc := json.unmarshal(snapshot.assume_role_policy)
	count(doc.Statement) == 1
	statement := doc.Statement[0]
	statement.Effect == "Allow"
	object.keys(statement.Principal) == {"Service"}
	action_set(statement.Principal.Service) == {role.service}
	action_set(statement.Action) == role.actions
	object.get(statement, "Condition", null) == null
}

safe_attachment(address, snapshot) if {
	spec := attachments[address]
	snapshot.role == spec.role
	snapshot.policy_arn == concat("", ["arn:aws:iam::aws:policy/", spec.policy])
}

scoped(c, snapshot) if {
	c.type == "aws_iam_role"
	safe_role(c.address, snapshot)
}

scoped(c, snapshot) if {
	c.type == "aws_iam_role_policy_attachment"
	safe_attachment(c.address, snapshot)
}

allowed(c) if {
	c.mode == "data"
	c.type == "aws_partition"
	c.address == "data.aws_partition.current"
	c.change.actions == ["read"]
}

allowed(c) if {
	c.mode == "managed"
	common.creates_or_updates(c)
	scoped(c, c.change.after)
}

allowed(c) if {
	c.mode == "managed"
	common.deletes(c)
	scoped(c, c.change.before)
}

default result := {"decision": "Deny", "reason": "Role ou policy fora do contrato da UAT", "covered": []}

result := {"decision": "RequireApproval", "reason": "IAM exige revisão humana", "covered": [c.address | some c in common.spoke_changes]} if {
	common.spoke_context("iam")
	every c in common.spoke_changes {
		allowed(c)
	}
}

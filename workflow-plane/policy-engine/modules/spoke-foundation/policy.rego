package policy_modules.spoke_foundation

import rego.v1

plan := json.unmarshal(input.document)
context := json.unmarshal(input.context)
changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]; not startswith(c.address, "module.gitops_bridge.")]

valid_context if {
	context.policyProfile == "spoke-foundation"
	context.target.type == "aws"
	context.variables.entity == "contoso-bank"
	context.variables.environment == "uat"
	context.variables.account_id == context.target.accountId
	context.variables.region == context.target.region
	context.variables.execution_role_arn == context.target.roleArn
	context.operation in {"apply", "destroy"}
}

allowed(c) if {
	data.policy_modules.network.allowed(c)
}

allowed(c) if {
	startswith(c.address, "module.management.module.cluster[\"management\"].")
	data.policy_modules.eks.allowed_managed(c)
}

# Exceção do lab: apenas Management UAT, com API privada preservada
# e acesso público IPv4 aberto somente no ciclo descartável.
allowed(c) if {
	c.mode == "managed"
	c.type == "aws_eks_cluster"
	c.address == "module.management.module.cluster[\"management\"].aws_eks_cluster.this[0]"
	context.operation == "apply"
	c.change.actions in [["create"], ["update"]]
	endpoint := c.change.after.vpc_config[0]
	endpoint.endpoint_private_access == true
	endpoint.endpoint_public_access == true
	endpoint.public_access_cidrs == ["0.0.0.0/0"]
}

default result := {"decision": "Deny", "reason": "Contexto ou recursos fora do escopo Spoke Foundation", "covered": []}

result := {"decision": "RequireApproval", "reason": "Mudança na fundação da spoke exige revisão humana", "covered": [c.address | some c in changes]} if {
	valid_context
	every c in changes {
		allowed(c)
	}
}

# Somente os recursos de bootstrap conhecidos, sempre sujeitos ao plano aprovado.
allowed(c) if {
	c.mode == "managed"
	c.address in {"aws_eks_access_entry.bootstrap[0]", "aws_eks_access_policy_association.bootstrap[0]", "aws_eks_pod_identity_association.eso[0]"}
	startswith(c.address, sprintf("%s.", [c.type]))
	context.operation == "destroy"
}

allowed(c) if {
	c.mode == "managed"
	context.operation == "apply"
	c.change.actions in [["create"], ["update"]]
	c.address in {"aws_eks_access_entry.bootstrap[0]", "aws_eks_access_policy_association.bootstrap[0]"}
	startswith(c.address, sprintf("%s.", [c.type]))
	c.change.after.principal_arn == context.target.roleArn
	c.change.after.cluster_name == "contoso-bank-uat-management"
}

allowed(c) if {
	c.mode == "managed"
	context.operation == "apply"
	c.change.actions in [["create"], ["update"]]
	c.address == "aws_eks_pod_identity_association.eso[0]"
	c.type == "aws_eks_pod_identity_association"
	c.change.after.cluster_name == "contoso-bank-uat-management"
	c.change.after.namespace == "external-secrets"
	c.change.after.service_account == "external-secrets"
	c.change.after.role_arn == sprintf("arn:aws:iam::%s:role/contoso-bank-uat-eso", [context.target.accountId])
}

package policy_modules.eks

import rego.v1

plan := json.unmarshal(input.document)
context := json.unmarshal(input.context)
changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]; not startswith(c.address, "module.gitops_bridge.")]

valid_context if {
	context.policyProfile == "eks"
	context.target.type == "aws"
	context.variables.entity == "entity-a"
	context.variables.environment == "uat"
	context.variables.account_id == context.target.accountId
	context.variables.region == context.target.region
	context.variables.execution_role_arn == context.target.roleArn
	context.operation in {"apply", "destroy"}
}

managed_types := {"aws_eks_cluster", "aws_ec2_tag", "aws_cloudwatch_log_group", "aws_eks_access_entry", "aws_eks_access_policy_association", "aws_security_group", "aws_security_group_rule", "aws_vpc_security_group_ingress_rule", "aws_vpc_security_group_egress_rule", "aws_iam_role", "aws_iam_role_policy_attachment"}

allowed(c) if {
	c.mode == "data"
	startswith(c.type, "aws_")
	c.change.actions == ["read"]
}

allowed(c) if {
	c.mode == "managed"
	some profile in {"pci", "nonpci"}
	startswith(c.address, sprintf("module.eks.module.cluster[%s].", [json.marshal(profile)]))
	allowed_managed(c)
}

# A Spoke Foundation reutiliza os controles AWS para o Management.
allowed_managed(c) if {
	c.mode == "managed"
	c.type in managed_types
	not unsafe(c)
}

# O módulo EKS 21.1 usa uma espera local após criar o cluster.
allowed_managed(c) if {
	c.mode == "managed"
	c.type == "time_sleep"
	endswith(c.address, ".time_sleep.this[0]")
	not unsafe(c)
}

unsafe(c) if {
	context.operation == "apply"
	"delete" in c.change.actions
}

private_endpoint(c) if {
	c.change.after.vpc_config[0].endpoint_private_access == true
	c.change.after.vpc_config[0].endpoint_public_access == false
}

unsafe(c) if {
	c.type == "aws_eks_cluster"
	c.change.after != null
	not private_endpoint(c)
}

default result := {"decision": "Deny", "reason": "Contexto ou recursos fora do escopo eks", "covered": []}

result := {"decision": "RequireApproval", "reason": "Mudança AWS exige revisão humana", "covered": [c.address | some c in changes]} if {
	valid_context
	every c in changes {
		allowed(c)
	}
}

addon_addresses := {
	"aws_eks_access_entry.addons",
	"kubernetes_namespace_v1.addon[\"argocd\"]",
	"kubernetes_namespace_v1.addon[\"external-secrets\"]",
	"kubernetes_role_binding_v1.addon[\"argocd\"]",
	"kubernetes_role_binding_v1.addon[\"external-secrets\"]",
	"kubernetes_cluster_role_v1.crds",
	"kubernetes_cluster_role_binding_v1.crds",
}

allowed(c) if {
	c.mode == "managed"
	c.address in addon_addresses
	startswith(c.address, sprintf("%s.", [c.type]))
	not unsafe(c)
	addon_scope(c)
}

addon_scope(c) if context.operation == "destroy"

addon_scope(c) if {
	c.type == "aws_eks_access_entry"
	c.change.after.cluster_name == "entity-a-uat-management"
	c.change.after.principal_arn == context.variables.argocd_role_arn
	c.change.after.kubernetes_groups == ["platform:management-addons"]
}

addon_scope(c) if {
	c.type == "kubernetes_namespace_v1"
	c.change.after.metadata[0].name in {"argocd", "external-secrets"}
}

addon_scope(c) if {
	c.type == "kubernetes_role_binding_v1"
	c.change.after.metadata[0].namespace in {"argocd", "external-secrets"}
	c.change.after.subject[0].name == "platform:management-addons"
}

addon_scope(c) if {
	c.type == "kubernetes_cluster_role_binding_v1"
	c.change.after.role_ref[0].name == "management-addon-crds"
	c.change.after.subject[0].name == "platform:management-addons"
}

addon_scope(c) if {
	c.type == "kubernetes_cluster_role_v1"
	c.change.after.metadata[0].name == "management-addon-crds"
	every rule in c.change.after.rule {
		management_rule(rule)
	}
}

management_rule(rule) if {
	rule.api_groups == ["apiextensions.k8s.io"]
	rule.resources == ["customresourcedefinitions"]
	every verb in rule.verbs { verb in {"get", "list", "watch", "create", "patch", "update"} }
}

management_rule(rule) if {
	count(rule.api_groups) == 1
	count(rule.resources) > 0
	allowed_resources := data.managementDiscovery[rule.api_groups[0]]
	every resource in rule.resources { resource in allowed_resources }
	every verb in rule.verbs { verb in {"get", "list", "watch"} }
}

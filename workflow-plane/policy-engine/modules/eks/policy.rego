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
	cluster_address(c)
	not c.type in {"aws_iam_role", "aws_iam_role_policy_attachment"}
	managed_operation(c)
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
	managed_operation(c)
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
		rule.resources in {["customresourcedefinitions"], ["namespaces"]}
		every verb in rule.verbs { verb in {"get", "list", "watch", "create", "patch", "update"} }
	}
}

managed_operation(c) if data.policy_modules.common.creates_or_updates(c)
managed_operation(c) if data.policy_modules.common.deletes(c)

cluster_address(c) if {
	some profile in {"pci", "nonpci"}
	startswith(c.address, sprintf("module.eks.module.cluster[%s].", [json.marshal(profile)]))
}

cluster_address(c) if startswith(c.address, "module.management.module.cluster[\"management\"].")

# O único endpoint público autorizado continua sendo o Management do lab.
allowed(c) if {
	c.mode == "managed"
	c.type == "aws_eks_cluster"
	c.address == "module.management.module.cluster[\"management\"].aws_eks_cluster.this[0]"
	data.policy_modules.common.creates_or_updates(c)
	endpoint := c.change.after.vpc_config[0]
	endpoint.endpoint_private_access == true
	endpoint.endpoint_public_access == true
	endpoint.public_access_cidrs == ["0.0.0.0/0"]
}

bootstrap_addresses := {
	"aws_eks_access_entry.bootstrap[0]": "aws_eks_access_entry",
	"aws_eks_access_policy_association.bootstrap[0]": "aws_eks_access_policy_association",
	"aws_eks_pod_identity_association.eso[0]": "aws_eks_pod_identity_association",
}

allowed(c) if {
	c.mode == "managed"
	c.type == bootstrap_addresses[c.address]
	data.policy_modules.common.deletes(c)
	c.change.before.cluster_name == "entity-a-uat-management"
}

allowed(c) if {
	c.mode == "managed"
	c.type == bootstrap_addresses[c.address]
	data.policy_modules.common.creates_or_updates(c)
	c.change.after.cluster_name == "entity-a-uat-management"
	safe_bootstrap(c.type, c.change.after)
}

safe_bootstrap("aws_eks_access_entry", after) if {
	after.principal_arn == context.target.roleArn
}

safe_bootstrap("aws_eks_access_policy_association", after) if {
	after.principal_arn == context.target.roleArn
	after.policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
	after.access_scope[0].type == "cluster"
}

safe_bootstrap("aws_eks_pod_identity_association", after) if {
	after.namespace == "external-secrets"
	after.service_account == "external-secrets"
	after.role_arn == sprintf("arn:aws:iam::%s:role/entity-a-uat-eso", [context.target.accountId])
}

faturas_access_address := "aws_eks_access_entry.faturas_gitops[0]"

faturas_access_scope(entry) if {
	entry.cluster_name == "entity-a-uat-nonpci"
	entry.principal_arn == context.variables.argocd_role_arn
	entry.kubernetes_groups == ["platform:faturas-gitops"]
}

allowed(c) if {
	c.mode == "managed"
	c.type == "aws_eks_access_entry"
	c.address == faturas_access_address
	context.operation == "apply"
	data.policy_modules.common.creates_or_updates(c)
	not unsafe(c)
	faturas_access_scope(c.change.after)
}

allowed(c) if {
	c.mode == "managed"
	c.type == "aws_eks_access_entry"
	c.address == faturas_access_address
	context.operation == "destroy"
	data.policy_modules.common.deletes(c)
	faturas_access_scope(c.change.before)
}

unsafe(c) if {
	endswith(c.address, ".aws_security_group_rule.cluster[\"faturas_management_api\"]")
	c.change.after != null
	not faturas_api_scope(c)
}

faturas_api_scope(c) if {
	c.address == "module.eks.module.cluster[\"nonpci\"].aws_security_group_rule.cluster[\"faturas_management_api\"]"
	rule := c.change.after
	rule.type == "ingress"
	rule.protocol == "tcp"
	rule.from_port == 443
	rule.to_port == 443
	count(rule.cidr_blocks) > 0
	every cidr in rule.cidr_blocks {
		net.cidr_is_valid(cidr)
		some private in ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]
		net.cidr_contains(private, cidr)
		to_number(split(cidr, "/")[1]) >= 16
	}
}

package policy_modules.bridge

import rego.v1

plan := json.unmarshal(input.document)
context := json.unmarshal(input.context)
changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]; startswith(c.address, "module.gitops_bridge.")]

network_keys := {"vpc-id", "web-nonpci-subnet-ids", "web-pci-subnet-ids", "management-subnet-ids", "database-subnet-ids", "public-lb-subnet-ids"}
foundation_keys := {"vpc-id", "management-subnet-ids", "web-nonpci-subnet-ids", "web-pci-subnet-ids", "database-subnet-ids", "management/cluster-name", "management/cluster-endpoint"}
eks_keys := {sprintf("%s/%s", [profile, field]) |
	some profile in {"management", "nonpci", "pci"}
	some field in {"cluster-name", "cluster-endpoint"}
}

keys_for := {
	"network": network_keys,
	"spoke-foundation": foundation_keys,
	"eks": eks_keys,
	"iam": {"eks-cluster-role-arn", "eks-node-role-arn"},
	"object-storage": {"bucket-name", "region"},
	"observability": {"amp-workspace-id", "amp-remote-write-url", "loki-bucket-name", "tempo-bucket-name", "region"},
	"database": {"host", "port", "database", "region", "credentials-secret-arn"},
}

bridge_prefix := object.get({"object-storage": "faturas-s3", "database": "faturas-database"}, context.policyProfile, context.policyProfile)
prefix := sprintf("/platform/%s/%s/%s/", [context.variables.entity, context.variables.environment, bridge_prefix])

valid_context if {
	some profile in object.keys(keys_for)
	data.policy_modules.common.spoke_context(profile)
}

valid_parameter(c, snapshot) if {
	some key in keys_for[context.policyProfile]
	c.address == sprintf("module.gitops_bridge.aws_ssm_parameter.this[%s]", [json.marshal(key)])
	snapshot.name == concat("", [prefix, key])
	snapshot.type == "String"
	snapshot.tier == "Standard"
}

allowed(c) if {
	c.mode == "managed"
	c.type == "aws_ssm_parameter"
	context.operation == "apply"
	c.change.actions in [["create"], ["update"]]
	valid_parameter(c, c.change.after)
}

allowed(c) if {
	c.mode == "managed"
	c.type == "aws_ssm_parameter"
	context.operation == "destroy"
	c.change.actions == ["delete"]
	valid_parameter(c, c.change.before)
}

default result := {"decision": "Deny", "reason": "Parâmetro fora do contrato ou remoção não autorizada do Bridge", "covered": []}

result := {"decision": "NotApplicable", "reason": "Sem mudanças no Bridge", "covered": []} if {
	valid_context
	count(changes) == 0
}

result := {"decision": "RequireApproval", "reason": "Alteração SSM gerenciada pelo Terraform exige aprovação", "covered": [c.address | some c in changes]} if {
	valid_context
	count(changes) > 0
	every c in changes {
		allowed(c)
	}
}

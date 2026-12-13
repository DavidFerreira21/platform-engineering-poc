package policy_modules.bridge

import rego.v1

plan := json.unmarshal(input.document)
context := json.unmarshal(input.context)
changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]; startswith(c.address, "module.gitops_bridge.")]

network_keys := {"vpc-id", "web-nonpci-subnet-ids", "web-pci-subnet-ids", "database-nonpci-subnet-ids", "database-pci-subnet-ids"}
foundation_keys := {"vpc-id", "management-subnet-ids", "web-nonpci-subnet-ids", "web-pci-subnet-ids", "database-subnet-ids", "management/cluster-name", "management/cluster-endpoint"}
eks_keys := {sprintf("%s/%s", [profile, field]) |
	some profile in {"nonpci", "pci"}
	some field in {"cluster-name", "cluster-endpoint"}
}

keys_for := {"network": network_keys, "spoke-foundation": foundation_keys, "eks": eks_keys}
prefix := sprintf("/platform/%s/%s/%s/", [context.variables.entity, context.variables.environment, context.policyProfile])

valid_context if {
	context.policyProfile in {"network", "spoke-foundation", "eks"}
	context.target.type == "aws"
	context.variables.entity == "entity-a"
	context.variables.environment == "uat"
	context.variables.account_id == context.target.accountId
	context.variables.region == context.target.region
	context.variables.execution_role_arn == context.target.roleArn
	context.operation in {"apply", "destroy"}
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

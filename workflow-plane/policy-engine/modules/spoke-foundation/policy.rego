package policy_modules.spoke_foundation

import rego.v1

plan := json.unmarshal(input.document)
context := json.unmarshal(input.context)
changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]; not startswith(c.address, "module.gitops_bridge.")]

valid_context if {
	context.policyProfile == "spoke-foundation"
	context.target.type == "aws"
	context.variables.entity == "entity-a"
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

default result := {"decision": "Deny", "reason": "Contexto ou recursos fora do escopo Spoke Foundation", "covered": []}

result := {"decision": "RequireApproval", "reason": "Mudança na fundação da spoke exige revisão humana", "covered": [c.address | some c in changes]} if {
	valid_context
	every c in changes {
		allowed(c)
	}
}

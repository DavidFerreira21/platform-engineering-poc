package policy_modules.common

import rego.v1

context := json.unmarshal(input.context)

# Regra transversal: destroy nunca é automático. Este módulo não concede
# cobertura a recursos; os módulos especializados precisam fazê-lo.
default result := {"decision": "NotApplicable", "reason": "Sem restrição adicional", "covered": []}

result := {"decision": "RequireApproval", "reason": "Destroy exige aprovação", "covered": []} if {
	context.operation == "destroy"
}

# Binding resolvido pela pipeline; cada perfil ainda limita seus recursos.
spoke_context(profile) if {
	context.policyProfile == profile
	context.target.type == "aws"
	context.variables.entity == "entity-a"
	context.variables.environment == "uat"
	context.variables.account_id == context.target.accountId
	context.variables.region == context.target.region
	context.variables.execution_role_arn == context.target.roleArn
	context.operation in {"apply", "destroy"}
}

spoke_changes := [c | some c in object.get(json.unmarshal(input.document), "resource_changes", []); c.change.actions != ["no-op"]; not startswith(c.address, "module.gitops_bridge.")]

creates_or_updates(c) if {
	context.operation == "apply"
	c.change.actions in [["create"], ["update"]]
}

deletes(c) if {
	context.operation == "destroy"
	c.change.actions == ["delete"]
}

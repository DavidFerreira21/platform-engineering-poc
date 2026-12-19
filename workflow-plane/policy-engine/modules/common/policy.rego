package policy_modules.common

import rego.v1

context := json.unmarshal(input.context)
plan := json.unmarshal(input.document)
planned := [r | some r in plan.planned_values.root_module.resources; r.mode == "data"]

# O Terraform pode registrar as leituras concluídas no prior_state do próprio plano.
# Não completar dados parciais nem usar leituras adiadas para o apply.
known_data := {r.address: r.values | some r in planned} if {
	count(planned) > 0
	not pending_read
} else := refreshed if {
	count(planned) == 0
	plan.complete == true
	not pending_read
	configured := {r.address | some r in plan.configuration.root_module.resources; r.mode == "data"}
	refreshed := {r.address: r.values |
		some r in plan.prior_state.values.root_module.resources
		r.mode == "data"
		split(r.address, "[")[0] in configured
	}
}

pending_read if {
	some c in plan.resource_changes
	c.mode == "data"
	c.change.actions != ["no-op"]
}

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
	context.variables.entity == "contoso-bank"
	context.variables.environment == "uat"
	context.variables.account_id == context.target.accountId
	context.variables.region == context.target.region
	context.variables.execution_role_arn == context.target.roleArn
	context.operation in {"apply", "destroy"}
}

spoke_changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]; not startswith(c.address, "module.gitops_bridge.")]

creates_or_updates(c) if {
	context.operation == "apply"
	c.change.actions in [["create"], ["update"]]
}

deletes(c) if {
	context.operation == "destroy"
	c.change.actions == ["delete"]
}

package policy_modules.demo_ec2

import rego.v1

instance := "aws_instance.demo"
group := "aws_security_group.demo"
egress := "aws_vpc_security_group_egress_rule.demo"
addresses := {instance, group, egress}
description := "IaC Stack demo: managed egress"
demo_tags := {"IacStackDemo": "iacstack-ec2-demo"}

plan := json.unmarshal(input.document)
context := json.unmarshal(input.context)

changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]]
drifts := [c |
	some c in object.get(plan, "resource_drift", [])
	c.change.actions != ["no-op"]
	not empty_root_volume_tags_refresh(c)
]

is_resource(c) if {
	c.mode == "managed"
	c.provider_name == "registry.terraform.io/hashicorp/aws"
	parts := split(c.address, ".")
	parts[0] == c.type
	c.address in addresses
}

# O refresh do provider pode normalizar tags ausentes do volume raiz para {}.
empty_root_volume_tags_refresh(c) if {
	is_resource(c)
	c.address == instance
	c.change.actions == ["update"]
	b := c.change.before
	a := c.change.after
	b.tags == demo_tags
	object.remove(b, {"root_block_device"}) == object.remove(a, {"root_block_device"})
	count(b.root_block_device) == 1
	count(a.root_block_device) == 1
	before := b.root_block_device[0]
	after := a.root_block_device[0]
	object.get(before, "tags", null) == null
	after.tags == {}
	object.remove(before, {"tags"}) == object.remove(after, {"tags"})
}

# A execução inicial deve criar exatamente a EC2, seu SG privado e a regra
# inofensiva do laboratório. Qualquer outra mudança fica bloqueada.
initial_create if {
	context.operation == "apply"
	context.exitCode == 2
	count(changes) == count(addresses)
	{c.address | some c in changes} == addresses
	count(drifts) == 0
	every c in changes {
		is_resource(c)
		c.change.after.tags == demo_tags
		c.change.actions == ["create"]
		c.change.before == null
		safe_create(c)
	}
}

safe_create(c) if {
	c.address == instance
	a := c.change.after
	a.instance_type == "t3.micro"
	a.associate_public_ip_address == false
	count(a.metadata_options) == 1
	a.metadata_options[0].http_tokens == "required"
	count(a.root_block_device) == 1
	a.root_block_device[0].encrypted == true
	a.root_block_device[0].volume_type == "gp3"
	object.get(a, "network_interface", []) in [[], null]
}

safe_create(c) if {
	c.address == group
	object.get(c.change.after, "ingress", []) in [[], null]
	object.get(c.change.after, "egress", []) in [[], null]
}

safe_create(c) if {
	c.address == egress
	restrictive_rule(c.change.after)
	c.change.after.description == description
}

restrictive_rule(rule) if {
	rule.ip_protocol == "-1"
	rule.cidr_ipv4 == "192.0.2.0/24"
	object.get(rule, "cidr_ipv6", null) in [null, ""]
	object.get(rule, "prefix_list_id", null) in [null, ""]
	object.get(rule, "referenced_security_group_id", null) in [null, ""]
}

only_description(change, from, to) if {
	change.actions == ["update"]
	change.before.description == from
	change.after.description == to
	restrictive_rule(change.before)
	restrictive_rule(change.after)
	object.remove(change.before, {"description"}) == object.remove(change.after, {"description"})
}

# O provider AWS também projeta a regra standalone no campo computado egress
# do SG. Aceitamos essa observação somente se não houver nenhuma outra mudança
# no SG e a projeção corresponder à mesma regra privada do laboratório.
group_egress(rule) if {
	rule.protocol == "-1"
	rule.cidr_blocks == ["192.0.2.0/24"]
	rule.from_port == 0
	rule.to_port == 0
	object.get(rule, "ipv6_cidr_blocks", []) in [[], null]
	object.get(rule, "prefix_list_ids", []) in [[], null]
	object.get(rule, "security_groups", []) in [[], null]
	object.get(rule, "self", false) == false
}

projection_before(rules, _) if {
	rules in [[], null]
}

projection_before(rules, from) if {
	count(rules) == 1
	group_egress(rules[0])
	rules[0].description == from
}

group_projection(c, from, to) if {
	is_resource(c)
	c.address == group
	c.change.actions == ["update"]
	b := c.change.before
	a := c.change.after
	a.tags == demo_tags
	object.get(a, "ingress", []) in [[], null]
	object.remove(b, {"egress"}) == object.remove(a, {"egress"})
	projection_before(object.get(b, "egress", []), from)
	count(a.egress) == 1
	group_egress(a.egress[0])
	a.egress[0].description == to
}

# Pós-refresh: before da mudança planejada precisa ser exatamente o after do
# drift. Alteração declarada no Git, mudança de CIDR/portas e replacement não
# satisfazem esse contrato.
corrective_drift if {
	context.operation == "apply"
	context.exitCode == 2
	count(changes) == 1
	count(drifts) in {1, 2}
	update := changes[0]
	some out_of_band in drifts
	is_resource(update)
	is_resource(out_of_band)
	update.address == egress
	out_of_band.address == egress
	observed := update.change.before.description
	is_string(observed)
	observed != description
	only_description(out_of_band.change, description, observed)
	only_description(update.change, observed, description)
	out_of_band.change.after == update.change.before
	not unknown_after(update.change)
	every d in drifts {
		expected_drift_event(d, out_of_band, observed)
	}
	count(drifts) == count({d.address | some d in drifts})
}

expected_drift_event(d, standalone, _) if {
	d == standalone
}

expected_drift_event(d, _, observed) if {
	group_projection(d, description, observed)
}

no_actionable_drift if {
	count(drifts) == 0
}

no_actionable_drift if {
	count(drifts) == 1
	c := drifts[0]
	b := object.get(c.change.before, "egress", [])
	group_projection(c, projected_description(b), description)
}

projected_description(rules) := rules[0].description if {
	count(rules) == 1
} else := ""

unknown_after(change) if {
	walk(object.get(change, "after_unknown", {}), [_, true])
}

safe_destroy if {
	context.operation == "destroy"
	context.exitCode == 2
	count(changes) > 0
	count(changes) == count({c.address | some c in changes})
	every c in changes {
		is_resource(c)
		c.change.actions == ["delete"]
		is_object(c.change.before)
		c.change.before.tags == demo_tags
		c.change.after == null
	}
}

# Cobertura é declarada apenas quando uma regra realmente aceita o plano.
covered := [c.address | some c in changes]

result := {"decision": "AutoApply", "reason": "Criação inicial da EC2 privada no contrato do lab", "covered": covered} if {
	initial_create
} else := {"decision": "RequireApproval", "reason": "Correção do drift de descrição da regra de saída exige aprovação", "covered": covered, "drift": true} if {
	corrective_drift
} else := {"decision": "RequireApproval", "reason": "Destroy do lab exige aprovação", "covered": covered} if {
	safe_destroy
} else := {"decision": "NotApplicable", "reason": "Plan sem mudanças", "covered": []} if {
	context.operation == "apply"
	context.exitCode == 0
	count(changes) == 0
	no_actionable_drift
} else := {"decision": "Deny", "reason": "Mudança fora do contrato da demo EC2", "covered": []}

package policy_modules.database

import rego.v1

import data.policy_modules.common

context := json.unmarshal(input.context)

name := sprintf("%s-%s-cartoes-faturas", [context.variables.entity, context.variables.environment])

addresses := {
	"module.database.aws_db_subnet_group.this": "aws_db_subnet_group",
	"module.database.aws_security_group.this": "aws_security_group",
	"module.database.aws_vpc_security_group_ingress_rule.postgresql[\"0\"]": "aws_vpc_security_group_ingress_rule",
	"module.database.aws_vpc_security_group_ingress_rule.postgresql[\"1\"]": "aws_vpc_security_group_ingress_rule",
	"module.database.aws_vpc_security_group_ingress_rule.postgresql[\"2\"]": "aws_vpc_security_group_ingress_rule",
	"module.database.aws_rds_cluster.this": "aws_rds_cluster",
	"module.database.aws_rds_cluster_instance.writer": "aws_rds_cluster_instance",
}

managed(c) if {
	c.mode == "managed"
	c.type == addresses[c.address]
}

allowed(c) if {
	c.mode == "data"
	c.type in {"aws_ssm_parameter", "aws_subnet"}
	c.change.actions == ["read"]
}

allowed(c) if {
	managed(c)
	common.deletes(c)
}

allowed(c) if {
	managed(c)
	common.creates_or_updates(c)
	safe(c.type, c.change.after)
	valid_source(c)
}

safe("aws_db_subnet_group", after) if {
	after.name == name
	count(after.subnet_ids) == 3
}

safe("aws_security_group", after) if {
	after.name == name
	object.get(after, "ingress", null) in {null, []}
	object.get(after, "egress", null) in {null, []}
}

safe("aws_vpc_security_group_ingress_rule", after) if {
	after.ip_protocol == "tcp"
	after.from_port == 5432
	after.to_port == 5432
	data.policy_modules.network.private_cidr(after.cidr_ipv4)
}

safe("aws_rds_cluster", after) if {
	after.cluster_identifier == name
	after.engine == "aurora-postgresql"
	after.engine_version == "17.11"
	after.engine_mode == "provisioned"
	after.storage_encrypted == true
	after.manage_master_user_password == true
	after.database_name == "cartoes"
	after.port == 5432
	after.backup_retention_period == 1
	after.skip_final_snapshot == true
	after.deletion_protection == false
}

safe("aws_rds_cluster_instance", after) if {
	after.identifier == concat("", [name, "-writer"])
	after.instance_class == "db.t3.medium"
	after.publicly_accessible == false
}

default result := {"decision": "Deny", "reason": "Banco ou recurso fora do contrato privado do lab", "covered": []}

result := {"decision": "RequireApproval", "reason": "Database exige revisão humana", "covered": [c.address | some c in common.spoke_changes]} if {
	common.spoke_context("database")
	every c in common.spoke_changes {
		allowed(c)
	}
}

valid_source(c) if c.type != "aws_vpc_security_group_ingress_rule"

# Confere exatamente a sub-rede PCI consultada no próprio plano;
# CIDR privado por si só não distingue PCI de Non-PCI ou outra VPC.
valid_source(c) if {
	c.type == "aws_vpc_security_group_ingress_rule"
	some index in {"0", "1", "2"}
	c.address == sprintf("module.database.aws_vpc_security_group_ingress_rule.postgresql[%s]", [json.marshal(index)])
	subnet := common.known_data[sprintf("data.aws_subnet.pci[%s]", [json.marshal(index)])]
	subnet.cidr_block == c.change.after.cidr_ipv4
	vpc := common.known_data["data.aws_ssm_parameter.vpc"]
	vpc.name == sprintf("/platform/%s/%s/network/vpc-id", [context.variables.entity, context.variables.environment])
	subnet.vpc_id == vpc.value
	ssm := common.known_data["data.aws_ssm_parameter.pci_subnets"]
	ssm.name == sprintf("/platform/%s/%s/network/web-pci-subnet-ids", [context.variables.entity, context.variables.environment])
	ids := split(ssm.value, ",")
	count(ids) == 3
	subnet.id == ids[to_number(index)]
}

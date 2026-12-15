package policy_modules.network

import rego.v1

plan := json.unmarshal(input.document)
context := json.unmarshal(input.context)
changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]; not startswith(c.address, "module.gitops_bridge.")]

valid_context if {
	context.policyProfile == "network"
	context.target.type == "aws"
	context.variables.entity == "entity-a"
	context.variables.environment == "uat"
	context.variables.account_id == context.target.accountId
	context.variables.region == context.target.region
	context.variables.execution_role_arn == context.target.roleArn
	context.operation in {"apply", "destroy"}
}

managed_types := {"aws_vpc", "aws_subnet", "aws_route_table", "aws_route_table_association", "aws_internet_gateway", "aws_eip", "aws_nat_gateway", "aws_route", "aws_vpc_endpoint", "aws_security_group"}

allowed(c) if {
	c.mode == "data"
	startswith(c.type, "aws_")
	c.change.actions == ["read"]
}

allowed(c) if {
	c.mode == "managed"
	startswith(c.address, "module.network.")
	c.type in managed_types
	managed_operation(c)
	not unsafe(c)
}

unsafe(c) if {
	context.operation == "apply"
	"delete" in c.change.actions
}

private_cidr(cidr) if {
	some block in ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]
	net.cidr_contains(block, cidr)
}

unsafe(c) if {
	c.type == "aws_vpc"
	c.change.after != null
	not private_cidr(c.change.after.cidr_block)
}

unsafe(c) if {
	c.type == "aws_subnet"
	c.change.after != null
	c.change.after.map_public_ip_on_launch != false
}

default result := {"decision": "Deny", "reason": "Contexto ou recursos fora do escopo network", "covered": []}

result := {"decision": "RequireApproval", "reason": "Mudança AWS exige revisão humana", "covered": [c.address | some c in changes]} if {
	valid_context
	every c in changes {
		allowed(c)
	}
}

managed_operation(c) if data.policy_modules.common.creates_or_updates(c)
managed_operation(c) if data.policy_modules.common.deletes(c)

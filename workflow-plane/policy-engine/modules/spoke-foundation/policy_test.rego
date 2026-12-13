package policy_modules.spoke_foundation

import rego.v1

context_fixture := {
	"policyProfile": "spoke-foundation", "operation": "apply", "exitCode": 2,
	"target": {"type": "aws", "accountId": "123456789012", "region": "us-east-1", "roleArn": "arn:aws:iam::123456789012:role/Lab"},
	"variables": {"entity": "entity-a", "environment": "uat", "account_id": "123456789012", "region": "us-east-1", "execution_role_arn": "arn:aws:iam::123456789012:role/Lab"},
}

vpc := {"mode": "managed", "type": "aws_vpc", "address": "module.network.aws_vpc.this", "change": {"actions": ["create"], "after": {"cidr_block": "10.81.0.0/16"}}}
management := {
	"mode": "managed", "type": "aws_eks_cluster", "address": "module.management.module.cluster[\"management\"].aws_eks_cluster.this[0]",
	"change": {"actions": ["create"], "after": {"vpc_config": [{"endpoint_private_access": true, "endpoint_public_access": false}]}},
}

policy_input(changes) := {"document": json.marshal({"resource_changes": changes}), "context": json.marshal(context_fixture)}

test_network_and_management_approval if {
	result.decision == "RequireApproval" with input as policy_input([vpc, management])
}

test_reject_workload_in_foundation if {
	unexpected := object.union(management, {"address": "module.management.module.cluster[\"pci\"].aws_eks_cluster.this[0]"})
	result.decision == "Deny" with input as policy_input([vpc, unexpected])
}

test_reject_public_management if {
	public := object.union(management, {"change": {"actions": ["create"], "after": {"vpc_config": [{"endpoint_private_access": true, "endpoint_public_access": true}]}}})
	result.decision == "Deny" with input as policy_input([public])
}

test_reject_implicit_replacement if {
	replacement := object.union(vpc, {"change": {"actions": ["delete", "create"], "after": vpc.change.after}})
	result.decision == "Deny" with input as policy_input([replacement])
}

test_integrated_profile_requests_approval_for_aws_bridge_and_wait if {
	wait := {"mode": "managed", "type": "time_sleep", "address": "module.management.module.cluster[\"management\"].time_sleep.this[0]", "change": {"actions": ["create"]}}
	bridge := {"mode": "managed", "type": "aws_ssm_parameter", "address": "module.gitops_bridge.aws_ssm_parameter.this[\"management/cluster-endpoint\"]", "change": {"actions": ["create"], "after": {"name": "/platform/entity-a/uat/spoke-foundation/management/cluster-endpoint", "type": "String", "tier": "Standard"}}}
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input([vpc, management, wait, bridge])
}

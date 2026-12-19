package policy_modules.common

import rego.v1

account := "123456789012"
bucket := "contoso-bank-uat-123456789012-cartoes-faturas"
bucket_arn := concat("", ["arn:aws:s3:::", bucket])
role_arn := "arn:aws:iam::123456789012:role/TerraformExecution-contoso-bank-uat"
client := "10.81.48.0/20"
vpc := "vpc-uat"

ctx(profile) := {
	"policyProfile": profile,
	"operation": "apply",
	"target": {"type": "aws", "accountId": account, "region": "us-east-1", "roleArn": role_arn},
	"variables": {"entity": "contoso-bank", "environment": "uat", "account_id": account, "region": "us-east-1", "execution_role_arn": role_arn},
}

managed(address, kind, after) := {
	"mode": "managed", "type": kind, "address": address,
	"change": {"actions": ["create"], "after": after},
}

parameter(profile, key) := managed(
	sprintf("module.gitops_bridge.aws_ssm_parameter.this[%s]", [json.marshal(key)]),
	"aws_ssm_parameter",
	{"name": sprintf("/platform/contoso-bank/uat/%s/%s", [object.get({"object-storage": "faturas-s3", "database": "faturas-database"}, profile, profile), key]), "type": "String", "tier": "Standard"},
)

policy_input(profile, changes) := {
	"document": json.marshal({"resource_changes": changes}),
	"context": json.marshal(ctx(profile)),
}

bucket_block := {
	"bucket": bucket,
	"block_public_acls": true, "block_public_policy": true,
	"ignore_public_acls": true, "restrict_public_buckets": true,
}

tls_statement := {
	"Effect": "Deny", "Principal": "*", "Action": "s3:*",
	"Resource": [bucket_arn, concat("", [bucket_arn, "/*"])],
	"Condition": {"Bool": {"aws:SecureTransport": "false"}},
}

storage_changes := [
	managed("module.object_storage.aws_s3_bucket.this", "aws_s3_bucket", {"bucket": bucket, "force_destroy": false}),
	managed("module.object_storage.aws_s3_bucket_public_access_block.this", "aws_s3_bucket_public_access_block", bucket_block),
	managed("module.object_storage.aws_s3_bucket_ownership_controls.this", "aws_s3_bucket_ownership_controls", {"bucket": bucket, "rule": [{"object_ownership": "BucketOwnerEnforced"}]}),
	managed("module.object_storage.aws_s3_bucket_server_side_encryption_configuration.this", "aws_s3_bucket_server_side_encryption_configuration", {"bucket": bucket, "rule": [{"apply_server_side_encryption_by_default": [{"sse_algorithm": "AES256"}]}]}),
	managed("module.object_storage.aws_s3_bucket_policy.tls_only", "aws_s3_bucket_policy", {"bucket": bucket, "policy": json.marshal({"Statement": [tls_statement]})}),
	parameter("object-storage", "bucket-name"),
]

test_private_bucket_full_plan if {
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("object-storage", storage_changes)
}

test_public_bucket_rejected if {
	c := managed("module.object_storage.aws_s3_bucket_public_access_block.this", "aws_s3_bucket_public_access_block", object.union(bucket_block, {"block_public_policy": false}))
	data.iacstack.decision.decision == "Deny" with input as policy_input("object-storage", [c])
}

test_bucket_policy_public_grant_rejected if {
	policy := {"bucket": bucket, "policy": json.marshal({"Statement": [tls_statement, object.union(tls_statement, {"Effect": "Allow"})]})}
	c := managed("module.object_storage.aws_s3_bucket_policy.tls_only", "aws_s3_bucket_policy", policy)
	data.iacstack.decision.decision == "Deny" with input as policy_input("object-storage", [c])
}

test_bucket_force_destroy_rejected if {
	c := managed("module.object_storage.aws_s3_bucket.this", "aws_s3_bucket", {"bucket": bucket, "force_destroy": true})
	data.iacstack.decision.decision == "Deny" with input as policy_input("object-storage", [c])
}

test_network_contract_only_current_subnet_keys if {
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("network", [parameter("network", "database-subnet-ids")])
	data.iacstack.decision.decision == "Deny" with input as policy_input("network", [parameter("network", "database-nonpci-subnet-ids")])
}

test_bridge_never_publishes_database_password if {
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("database", [parameter("database", "host")])
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("database", [parameter("database", "credentials-secret-arn")])
	data.iacstack.decision.decision == "Deny" with input as policy_input("database", [parameter("database", "password")])
}

test_eks_management_exception_still_restricted if {
	after := {"vpc_config": [{"endpoint_private_access": true, "endpoint_public_access": true, "public_access_cidrs": ["0.0.0.0/0"]}]}
	management := managed("module.management.module.cluster[\"management\"].aws_eks_cluster.this[0]", "aws_eks_cluster", after)
	workload := managed("module.eks.module.cluster[\"nonpci\"].aws_eks_cluster.this[0]", "aws_eks_cluster", after)
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("eks", [management, parameter("eks", "management/cluster-endpoint")])
	data.iacstack.decision.decision == "Deny" with input as policy_input("eks", [workload])
}

test_eks_cannot_create_iam_role if {
	c := managed("module.eks.module.cluster[\"nonpci\"].aws_iam_role.this[0]", "aws_iam_role", {"name": "another-role"})
	data.iacstack.decision.decision == "Deny" with input as policy_input("eks", [c])
}

node_role := {
	"name": "contoso-bank-uat-eks-node",
	"assume_role_policy": json.marshal({"Statement": [{"Effect": "Allow", "Principal": {"Service": "ec2.amazonaws.com"}, "Action": "sts:AssumeRole"}]}),
}

node_attach := managed(
	"aws_iam_role_policy_attachment.eks_node[\"AmazonEKSWorkerNodeMinimalPolicy\"]",
	"aws_iam_role_policy_attachment",
	{"role": node_role.name, "policy_arn": "arn:aws:iam::aws:policy/AmazonEKSWorkerNodeMinimalPolicy"},
)

test_iam_role_and_expected_attachment if {
	c := managed("aws_iam_role.eks_node", "aws_iam_role", node_role)
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("iam", [c, node_attach, parameter("iam", "eks-node-role-arn")])
}

test_iam_admin_policy_rejected if {
	c := object.union(node_attach, {"change": {"actions": ["create"], "after": {"role": node_role.name, "policy_arn": "arn:aws:iam::aws:policy/AdministratorAccess"}}})
	data.iacstack.decision.decision == "Deny" with input as policy_input("iam", [c])
}

test_iam_does_not_accept_inline_workload_policy if {
	c := managed("aws_iam_role_policy.cartoes", "aws_iam_role_policy", {"name": "CartoesInvoices"})
	data.iacstack.decision.decision == "Deny" with input as policy_input("iam", [c])
}

writer := {"identifier": "contoso-bank-uat-cartoes-faturas-writer", "instance_class": "db.t3.medium", "publicly_accessible": false}

test_aurora_writer_must_be_small_and_private if {
	address := "module.database.aws_rds_cluster_instance.writer"
	good := managed(address, "aws_rds_cluster_instance", writer)
	public := managed(address, "aws_rds_cluster_instance", object.union(writer, {"publicly_accessible": true}))
	large := managed(address, "aws_rds_cluster_instance", object.union(writer, {"instance_class": "db.r7g.16xlarge"}))
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("database", [good])
	data.iacstack.decision.decision == "Deny" with input as policy_input("database", [public])
	data.iacstack.decision.decision == "Deny" with input as policy_input("database", [large])
}

database_input_with_source(cidr, source) := {
	"document": json.marshal({
		"resource_changes": [managed("module.database.aws_vpc_security_group_ingress_rule.postgresql[\"0\"]", "aws_vpc_security_group_ingress_rule", {"cidr_ipv4": cidr, "ip_protocol": "tcp", "from_port": 5432, "to_port": 5432})],
		"planned_values": {"root_module": {"resources": [
			{"mode": "data", "address": "data.aws_subnet.pci[\"0\"]", "values": {"id": "subnet-0", "cidr_block": client, "vpc_id": vpc}},
			{"mode": "data", "address": "data.aws_ssm_parameter.vpc", "values": {"name": "/platform/contoso-bank/uat/network/vpc-id", "value": vpc}},
			{"mode": "data", "address": "data.aws_ssm_parameter.pci_subnets", "values": {"name": source, "value": "subnet-0,subnet-1,subnet-2"}},
		]}},
	}),
	"context": json.marshal(ctx("database")),
}

database_input(cidr) := database_input_with_source(cidr, "/platform/contoso-bank/uat/network/web-pci-subnet-ids")

test_database_ingress_must_match_pci_data if {
	data.iacstack.decision.decision == "RequireApproval" with input as database_input(client)
	data.iacstack.decision.decision == "Deny" with input as database_input("10.81.96.0/20")
	data.iacstack.decision.decision == "Deny" with input as database_input("0.0.0.0/0")
	data.iacstack.decision.decision == "Deny" with input as database_input_with_source(client, "/platform/contoso-bank/uat/network/web-nonpci-subnet-ids")
}

database_refreshed := doc if {
	original := json.unmarshal(database_input(client).document)
	doc := {
		"complete": true,
		"resource_changes": original.resource_changes,
		"planned_values": {"root_module": {}},
		"configuration": {"root_module": {"resources": [
			{"mode": "data", "address": "data.aws_subnet.pci"},
			{"mode": "data", "address": "data.aws_ssm_parameter.vpc"},
			{"mode": "data", "address": "data.aws_ssm_parameter.pci_subnets"},
		]}},
		"prior_state": {"values": original.planned_values},
	}
}

database_plan(doc) := {"document": json.marshal(doc), "context": json.marshal(ctx("database"))}

test_database_refreshed_pci_requires_approval if {
	data.iacstack.decision.decision == "RequireApproval" with input as database_plan(database_refreshed)
}

test_database_rejects_stale_or_incomplete_evidence if {
	doc := database_refreshed
	pending := {"mode": "data", "type": "aws_subnet", "address": "data.aws_subnet.pci[\"0\"]", "change": {"actions": ["read"]}}
	every patch in [
		{"complete": false},
		{"configuration": {"root_module": {"resources": []}}},
		{"resource_changes": array.concat(doc.resource_changes, [pending])},
		{"planned_values": {"root_module": {"resources": [pending]}}},
		{"planned_values": {"root_module": {"resources": [doc.prior_state.values.root_module.resources[0]]}}},
	] {
		data.iacstack.decision.decision == "Deny" with input as database_plan(object.union(doc, patch))
	}
}

test_database_rejects_wrong_refreshed_source if {
	every change in [
		{"path": "/prior_state/values/root_module/resources/0/values/cidr_block", "value": "10.81.96.0/20"},
		{"path": "/prior_state/values/root_module/resources/0/values/vpc_id", "value": "vpc-other"},
		{"path": "/prior_state/values/root_module/resources/0/values/id", "value": "subnet-other"},
		{"path": "/prior_state/values/root_module/resources/1/values/name", "value": "/platform/contoso-bank/prod/network/vpc-id"},
		{"path": "/prior_state/values/root_module/resources/2/values/name", "value": "/platform/contoso-bank/uat/network/web-nonpci-subnet-ids"},
	] {
		bad := json.patch(database_refreshed, [object.union(change, {"op": "replace"})])
		data.iacstack.decision.decision == "Deny" with input as database_plan(bad)
	}
}

test_bridge_keeps_public_lb_subnets_in_network_only if {
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("network", [parameter("network", "public-lb-subnet-ids")])
	data.iacstack.decision.decision == "Deny" with input as policy_input("iam", [parameter("iam", "public-lb-subnet-ids")])
}

test_observability_approved_and_strict if {
	amp := managed("aws_prometheus_workspace.this", "aws_prometheus_workspace", {"alias": "contoso-bank-uat-observability"})
	loki := managed("module.telemetry_storage[\"loki\"].aws_s3_bucket.this", "aws_s3_bucket", {"bucket": "contoso-bank-uat-123456789012-observability-loki", "force_destroy": false})
	tempo := managed("module.telemetry_storage[\"tempo\"].aws_s3_bucket.this", "aws_s3_bucket", {"bucket": "contoso-bank-uat-123456789012-observability-tempo", "force_destroy": false})
	data.iacstack.decision.decision == "RequireApproval" with input as policy_input("observability", [amp, loki, tempo, parameter("observability", "amp-remote-write-url")])
	data.iacstack.decision.decision == "Deny" with input as policy_input("observability", [amp, parameter("observability", "credentials")])
	foreign := managed("module.telemetry_storage[\"tempo\"].aws_s3_bucket.this", "aws_s3_bucket", {"bucket": bucket, "force_destroy": false})
	data.iacstack.decision.decision == "Deny" with input as policy_input("observability", [amp, foreign])
}

observability_nodeport_input(cidr, group, port) := {
	"context": json.marshal(ctx("observability")),
	"document": json.marshal({
		"resource_changes": [managed("aws_vpc_security_group_ingress_rule.otel_nodeport[\"0\"]", "aws_vpc_security_group_ingress_rule", {"cidr_ipv4": cidr, "security_group_id": group, "from_port": port, "to_port": port, "ip_protocol": "tcp"})],
		"planned_values": {"root_module": {"resources": [
			{"mode": "data", "address": "data.aws_ssm_parameter.vpc", "values": {"name": "/platform/contoso-bank/uat/network/vpc-id", "value": vpc}},
			{"mode": "data", "address": "data.aws_ssm_parameter.nonpci", "values": {"name": "/platform/contoso-bank/uat/network/web-nonpci-subnet-ids", "value": "subnet-first,subnet-second,subnet-third"}},
			{"mode": "data", "address": "data.aws_subnet.nonpci[\"0\"]", "values": {"id": "subnet-first", "vpc_id": vpc, "owner_id": account, "cidr_block": client, "map_public_ip_on_launch": false, "tags": {"Tier": "web-nonpci"}}},
			{"mode": "data", "address": "data.aws_eks_cluster.management", "values": {"name": "contoso-bank-uat-management", "vpc_config": [{"vpc_id": vpc, "cluster_security_group_id": "sg-management"}]}},
		]}},
	}),
}

test_observability_nodeport_only_management_and_nonpci if {
	data.iacstack.decision.decision == "RequireApproval" with input as observability_nodeport_input(client, "sg-management", 30417)
	data.iacstack.decision.decision == "Deny" with input as observability_nodeport_input("0.0.0.0/0", "sg-management", 30417)
	data.iacstack.decision.decision == "Deny" with input as observability_nodeport_input("10.81.96.0/20", "sg-management", 30417)
	data.iacstack.decision.decision == "Deny" with input as observability_nodeport_input(client, "sg-other", 30417)
	data.iacstack.decision.decision == "Deny" with input as observability_nodeport_input(client, "sg-management", 22)
}

observability_refreshed := doc if {
	original := json.unmarshal(observability_nodeport_input(client, "sg-management", 30417).document)
	doc := {
		"complete": true,
		"resource_changes": original.resource_changes,
		"planned_values": {"root_module": {}},
		"configuration": {"root_module": {"resources": [
			{"mode": "data", "address": "data.aws_ssm_parameter.vpc"},
			{"mode": "data", "address": "data.aws_ssm_parameter.nonpci"},
			{"mode": "data", "address": "data.aws_subnet.nonpci"},
			{"mode": "data", "address": "data.aws_eks_cluster.management"},
		]}},
		"prior_state": {"values": original.planned_values},
	}
}

observability_plan(doc) := {"document": json.marshal(doc), "context": json.marshal(ctx("observability"))}

test_observability_refreshed_nonpci_requires_approval if {
	data.iacstack.decision.decision == "RequireApproval" with input as observability_plan(observability_refreshed)
}

test_observability_rejects_wrong_nodeport_evidence if {
	every change in [
		{"path": "/prior_state/values/root_module/resources/1/values/name", "value": "/platform/contoso-bank/uat/network/web-pci-subnet-ids"},
		{"path": "/prior_state/values/root_module/resources/2/values/tags/Tier", "value": "web-pci"},
		{"path": "/prior_state/values/root_module/resources/2/values/owner_id", "value": "444455556666"},
		{"path": "/prior_state/values/root_module/resources/2/values/map_public_ip_on_launch", "value": true},
		{"path": "/prior_state/values/root_module/resources/2/values/vpc_id", "value": "vpc-other"},
		{"path": "/prior_state/values/root_module/resources/3/values/vpc_config/0/cluster_security_group_id", "value": "sg-other"},
		{"path": "/resource_changes/0/change/after/from_port", "value": 22},
	] {
		bad := json.patch(observability_refreshed, [object.union(change, {"op": "replace"})])
		data.iacstack.decision.decision == "Deny" with input as observability_plan(bad)
	}
}

test_observability_rejects_stale_or_partial_network_data if {
	doc := observability_refreshed
	pending := {"mode": "data", "type": "aws_eks_cluster", "address": "data.aws_eks_cluster.management", "change": {"actions": ["read"]}}
	every patch in [
		{"complete": false},
		{"configuration": {"root_module": {"resources": []}}},
		{"resource_changes": array.concat(doc.resource_changes, [pending])},
		{"planned_values": {"root_module": {"resources": [doc.prior_state.values.root_module.resources[0]]}}},
	] {
		data.iacstack.decision.decision == "Deny" with input as observability_plan(object.union(doc, patch))
	}
}

observability_pci_nodeport_input(cidr, group, port) := result if {
	original := observability_nodeport_input(cidr, group, port)
	doc := json.unmarshal(original.document)
	patches := [
		{"op": "replace", "path": "/resource_changes/0/address", "value": "aws_vpc_security_group_ingress_rule.otel_nodeport[\"pci-0\"]"},
		{"op": "replace", "path": "/planned_values/root_module/resources/1/address", "value": "data.aws_ssm_parameter.pci"},
		{"op": "replace", "path": "/planned_values/root_module/resources/1/values/name", "value": "/platform/contoso-bank/uat/network/web-pci-subnet-ids"},
		{"op": "replace", "path": "/planned_values/root_module/resources/2/address", "value": "data.aws_subnet.pci[\"0\"]"},
		{"op": "replace", "path": "/planned_values/root_module/resources/2/values/tags/Tier", "value": "web-pci"},
	]
	result := object.union(original, {"document": json.marshal(json.patch(doc, patches))})
}

test_observability_nodeport_only_management_and_pci if {
	data.iacstack.decision.decision == "RequireApproval" with input as observability_pci_nodeport_input(client, "sg-management", 30417)
	data.iacstack.decision.decision == "Deny" with input as observability_pci_nodeport_input("0.0.0.0/0", "sg-management", 30417)
	data.iacstack.decision.decision == "Deny" with input as observability_pci_nodeport_input("10.81.96.0/20", "sg-management", 30417)
	data.iacstack.decision.decision == "Deny" with input as observability_pci_nodeport_input(client, "sg-other", 30417)
	data.iacstack.decision.decision == "Deny" with input as observability_pci_nodeport_input(client, "sg-management", 22)
}

test_observability_pci_rejects_nonpci_source if {
	original := observability_pci_nodeport_input(client, "sg-management", 30417)
	wrong := object.union(original, {"document": replace(original.document, "web-pci", "web-nonpci")})
	data.iacstack.decision.decision == "Deny" with input as wrong
}

package policy_modules.demo_ec2

import rego.v1

tag := {"IacStackDemo": "iacstack-ec2-demo"}
base_ec2 := {"instance_type": "t3.micro", "associate_public_ip_address": false, "metadata_options": [{"http_tokens": "required"}], "root_block_device": [{"encrypted": true, "volume_type": "gp3"}], "network_interface": [], "tags": tag}
base_group := {"ingress": [], "egress": [], "tags": tag}
desired := {"description": description, "ip_protocol": "-1", "cidr_ipv4": "192.0.2.0/24", "security_group_id": "sg-test", "tags": tag}
manual := object.union(desired, {"description": "alterado fora do Git"})

delta(address, actions, before, after) := {
	"address": address,
	"mode": "managed",
	"type": split(address, ".")[0],
	"provider_name": "registry.terraform.io/hashicorp/aws",
	"change": {"actions": actions, "before": before, "after": after},
}

creates := [delta(instance, ["create"], null, base_ec2), delta(group, ["create"], null, base_group), delta(egress, ["create"], null, desired)]
drift := delta(egress, ["update"], desired, manual)
correction := delta(egress, ["update"], manual, desired)

request(operation, exit_code, resources, drift_events) := {
	"document": json.marshal({"resource_changes": resources, "resource_drift": drift_events}),
	"context": json.marshal({"operation": operation, "exitCode": exit_code, "policyProfile": "demo-ec2"}),
}

test_create_three_auto_applies if {
	data.iacstack.decision.decision == "AutoApply" with input as request("apply", 2, creates, [])
}

test_same_creation_with_drift_denied if {
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, creates, [drift])
}

test_partial_creation_denied if {
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [creates[0], creates[1]], [])
}

test_additional_resource_denied if {
	more := array.concat(creates, [delta("aws_vpc.demo", ["create"], null, {})])
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, more, [])
}

test_public_instance_denied if {
	bad := object.union(base_ec2, {"associate_public_ip_address": true})
	changeset := [delta(instance, ["create"], null, bad), creates[1], creates[2]]
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, changeset, [])
}

test_inline_ingress_denied if {
	bad := object.union(base_group, {"ingress": [{"cidr_blocks": ["0.0.0.0/0"]}]})
	changeset := [creates[0], delta(group, ["create"], null, bad), creates[2]]
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, changeset, [])
}

test_only_corrective_description_change_requires_approval if {
	answer := data.iacstack.decision with input as request("apply", 2, [correction], [drift])
	answer.decision == "RequireApproval"
	answer.drift == true
}

test_declared_description_change_without_drift_denied if {
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [correction], [])
}

test_drift_plus_declared_change_denied if {
	different := object.union(desired, {"description": "não é o baseline"})
	bad := delta(egress, ["update"], manual, different)
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [bad], [drift])
}

test_drift_cidr_change_denied if {
	different := object.union(desired, {"cidr_ipv4": "0.0.0.0/0"})
	bad := delta(egress, ["update"], manual, different)
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [bad], [drift])
}

test_replacement_denied if {
	bad := delta(egress, ["delete", "create"], manual, desired)
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [bad], [drift])
}

test_unknown_corrective_values_denied if {
	bad := object.union(correction, {"change": object.union(correction.change, {"after_unknown": {"cidr_ipv4": true}})})
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [bad], [drift])
}

test_explicit_demo_destroy_requires_approval if {
	deletes := [delta(instance, ["delete"], base_ec2, null), delta(group, ["delete"], base_group, null), delta(egress, ["delete"], desired, null)]
	data.iacstack.decision.decision == "RequireApproval" with input as request("destroy", 2, deletes, [])
}

test_delete_in_apply_denied if {
	deletes := [delta(egress, ["delete"], desired, null)]
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, deletes, [])
}

test_no_change_is_no_changes if {
	data.iacstack.decision.decision == "NoChanges" with input as request("apply", 0, [], [])
}

inline_egress(desc) := {"description": desc, "protocol": "-1", "cidr_blocks": ["192.0.2.0/24"], "from_port": 0, "to_port": 0}
sg_with_rule(desc) := object.union(base_group, {"egress": [inline_egress(desc)]})
sg_drift := delta(group, ["update"], sg_with_rule(description), sg_with_rule(manual.description))

test_corrective_drift_with_mirrored_group_requires_approval if {
	data.iacstack.decision.decision == "RequireApproval" with input as request("apply", 2, [correction], [sg_drift, drift])
}

test_corrective_drift_with_initial_empty_group_projection_requires_approval if {
	refreshed := delta(group, ["update"], base_group, sg_with_rule(manual.description))
	data.iacstack.decision.decision == "RequireApproval" with input as request("apply", 2, [correction], [drift, refreshed])
}

test_corrective_drift_with_root_volume_tag_normalization_requires_approval if {
	before := object.union(base_ec2, {"root_block_device": [{"encrypted": true, "volume_type": "gp3", "tags": null}]})
	after := object.union(base_ec2, {"root_block_device": [{"encrypted": true, "volume_type": "gp3", "tags": {}}]})
	volume_refresh := delta(instance, ["update"], before, after)
	refreshed := delta(group, ["update"], base_group, sg_with_rule(manual.description))
	data.iacstack.decision.decision == "RequireApproval" with input as request("apply", 2, [correction], [drift, refreshed, volume_refresh])
	data.iacstack.decision.decision == "NoChanges" with input as request("apply", 0, [], [volume_refresh])
}

test_corrective_drift_with_root_volume_change_denied if {
	before := object.union(base_ec2, {"root_block_device": [{"encrypted": true, "volume_type": "gp3", "tags": null}]})
	after := object.union(base_ec2, {"root_block_device": [{"encrypted": true, "volume_type": "gp3", "tags": {"Name": "external"}}]})
	volume_change := delta(instance, ["update"], before, after)
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [correction], [drift, volume_change])
}

test_unrelated_group_drift_denied if {
	bad := object.union(sg_with_rule(manual.description), {"description": "also changed the group"})
	group_drift := delta(group, ["update"], sg_with_rule(description), bad)
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [correction], [drift, group_drift])
}

test_planning_group_update_when_correcting_drift_denied if {
	group_update := delta(group, ["update"], sg_with_rule(manual.description), sg_with_rule(description))
	data.iacstack.decision.decision == "Deny" with input as request("apply", 2, [correction, group_update], [sg_drift, drift])
}

test_computed_group_initial_refresh_is_no_changes if {
	refresh := delta(group, ["update"], base_group, sg_with_rule(description))
	data.iacstack.decision.decision == "NoChanges" with input as request("apply", 0, [], [refresh])
}

test_computed_group_refresh_after_correction_is_no_changes if {
	refresh := delta(group, ["update"], sg_with_rule(manual.description), sg_with_rule(description))
	data.iacstack.decision.decision == "NoChanges" with input as request("apply", 0, [], [refresh])
}

test_destroy_wrongly_tagged_demo_address_denied if {
	unrelated := object.union(base_group, {"tags": {"IacStackDemo": "other-resource"}})
	deletes := [delta(group, ["delete"], unrelated, null)]
	data.iacstack.decision.decision == "Deny" with input as request("destroy", 2, deletes, [])
}

test_partial_tagged_demo_destroy_requires_approval if {
	deletes := [delta(egress, ["delete"], desired, null)]
	data.iacstack.decision.decision == "RequireApproval" with input as request("destroy", 2, deletes, [])
}

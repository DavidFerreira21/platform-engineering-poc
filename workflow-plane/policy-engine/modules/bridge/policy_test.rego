package policy_modules.bridge

import rego.v1

fixture_context(profile, operation) := {
    "policyProfile": profile,
    "operation": operation,
    "target": {"type":"aws","accountId":"123456789012","region":"us-east-1","roleArn":"arn:aws:iam::123456789012:role/TerraformExecution-contoso-bank-uat"},
    "variables": {"entity":"contoso-bank","environment":"uat","account_id":"123456789012","region":"us-east-1","execution_role_arn":"arn:aws:iam::123456789012:role/TerraformExecution-contoso-bank-uat"},
}

parameter(key, actions, before, after) := {
    "mode":"managed","type":"aws_ssm_parameter",
    "address":sprintf("module.gitops_bridge.aws_ssm_parameter.this[%s]", [json.marshal(key)]),
    "change":{"actions":actions,"before":before,"after":after},
}

snapshot(name) := {"name":name,"type":"String","tier":"Standard"}

test_network_bridge_create_requires_approval if {
    name := "/platform/contoso-bank/uat/network/vpc-id"
    c := parameter("vpc-id", ["create"], null, snapshot(name))
    result.decision == "RequireApproval" with input as {"document":json.marshal({"resource_changes":[c]}),"context":json.marshal(fixture_context("network","apply"))}
}

test_eks_bridge_update_requires_approval if {
    name := "/platform/contoso-bank/uat/eks/nonpci/cluster-endpoint"
    c := parameter("nonpci/cluster-endpoint", ["update"], snapshot(name), snapshot(name))
    result.decision == "RequireApproval" with input as {"document":json.marshal({"resource_changes":[c]}),"context":json.marshal(fixture_context("eks","apply"))}
}

test_foreign_environment_denied if {
    name := "/platform/contoso-bank/prod/network/vpc-id"
    c := parameter("vpc-id", ["create"], null, snapshot(name))
    result.decision == "Deny" with input as {"document":json.marshal({"resource_changes":[c]}),"context":json.marshal(fixture_context("network","apply"))}
}

test_unlisted_key_denied if {
    name := "/platform/contoso-bank/uat/network/password"
    c := parameter("password", ["create"], null, snapshot(name))
    result.decision == "Deny" with input as {"document":json.marshal({"resource_changes":[c]}),"context":json.marshal(fixture_context("network","apply"))}
}

test_delete_requires_destroy if {
    name := "/platform/contoso-bank/uat/network/vpc-id"
    c := parameter("vpc-id", ["delete"], snapshot(name), null)
    doc := json.marshal({"resource_changes":[c]})
    result.decision == "Deny" with input as {"document":doc,"context":json.marshal(fixture_context("network","apply"))}
    result.decision == "RequireApproval" with input as {"document":doc,"context":json.marshal(fixture_context("network","destroy"))}
}

test_spoke_management_endpoint_requires_approval if {
    c := parameter("management/cluster-endpoint", ["create"], null, snapshot("/platform/contoso-bank/uat/spoke-foundation/management/cluster-endpoint"))
    result.decision == "RequireApproval" with input as {"document":json.marshal({"resource_changes":[c]}),"context":json.marshal(fixture_context("spoke-foundation","apply"))}
}

test_spoke_workload_endpoint_rejected if {
    c := parameter("pci/cluster-endpoint", ["create"], null, snapshot("/platform/contoso-bank/uat/spoke-foundation/pci/cluster-endpoint"))
    result.decision == "Deny" with input as {"document":json.marshal({"resource_changes":[c]}),"context":json.marshal(fixture_context("spoke-foundation","apply"))}
}

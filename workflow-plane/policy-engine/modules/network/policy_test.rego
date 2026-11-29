package policy_modules.network

import rego.v1

fixture_context := json.marshal({"policyProfile":"network","operation":"apply","target":{"type":"aws","accountId":"123456789012","region":"us-east-1","roleArn":"arn:aws:iam::123456789012:role/TerraformExecution-entity-a-uat"},"variables":{"entity":"entity-a","environment":"uat","account_id":"123456789012","region":"us-east-1","execution_role_arn":"arn:aws:iam::123456789012:role/TerraformExecution-entity-a-uat"}})

fixture_change := {"mode":"managed","type":"aws_vpc","address":"module.network.aws_vpc.this","change":{"actions":["create"],"after":{"cidr_block":"10.81.0.0/16"}}}

test_network_approval if {
    result.decision == "RequireApproval" with input as {"document":json.marshal({"resource_changes":[fixture_change]}),"context":fixture_context}
}

test_network_public_cidr_denied if {
    change := object.union(fixture_change, {"change":{"actions":["create"],"after":{"cidr_block":"8.8.0.0/16"}}})
    result.decision == "Deny" with input as {"document":json.marshal({"resource_changes":[change]}),"context":fixture_context}
}

test_network_unrelated_resource_denied if {
    change := object.union(fixture_change, {"address":"aws_iam_role.unexpected","type":"aws_iam_role"})
    result.decision == "Deny" with input as {"document":json.marshal({"resource_changes":[change]}),"context":fixture_context}
}

package policy_modules.network

import rego.v1

fixture_context := json.marshal({"policyProfile":"network","operation":"apply","target":{"type":"aws","accountId":"123456789012","region":"us-east-1","roleArn":"arn:aws:iam::123456789012:role/TerraformExecution-contoso-bank-uat"},"variables":{"entity":"contoso-bank","environment":"uat","account_id":"123456789012","region":"us-east-1","execution_role_arn":"arn:aws:iam::123456789012:role/TerraformExecution-contoso-bank-uat"}})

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

public_lb_subnet := {
    "mode": "managed", "type": "aws_subnet",
    "address": "module.network.aws_subnet.spoke_public_lb[\"us-east-1a\"]",
    "change": {"actions": ["create"], "after": {
        "map_public_ip_on_launch": false, "availability_zone": "us-east-1a",
        "cidr_block": "10.81.208.0/20", "tags": {"Tier": "public-lb", "kubernetes.io/role/elb": "1"},
    }},
}

test_dedicated_public_lb_requires_approval if {
    result.decision == "RequireApproval" with input as {
        "document": json.marshal({"resource_changes": [public_lb_subnet]}), "context": fixture_context,
    }
}

test_forbid_tagging_private_subnet_as_public_lb if {
    bad := object.union(public_lb_subnet, {"address": "module.network.aws_subnet.private[\"web-pci-us-east-1a\"]"})
    result.decision == "Deny" with input as {
        "document": json.marshal({"resource_changes": [bad]}), "context": fixture_context,
    }
}

test_public_lb_never_assigns_public_ip_to_instances if {
    after := object.union(public_lb_subnet.change.after, {"map_public_ip_on_launch": true})
    bad := object.union(public_lb_subnet, {"change": {"actions": ["create"], "after": after}})
    result.decision == "Deny" with input as {
        "document": json.marshal({"resource_changes": [bad]}), "context": fixture_context,
    }
}

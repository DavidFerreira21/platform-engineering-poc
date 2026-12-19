package policy_modules.eks

import rego.v1

fixture_context := json.marshal({"policyProfile":"eks","operation":"apply","target":{"type":"aws","accountId":"123456789012","region":"us-east-1","roleArn":"arn:aws:iam::123456789012:role/TerraformExecution-contoso-bank-uat"},"variables":{"entity":"contoso-bank","environment":"uat","account_id":"123456789012","region":"us-east-1","execution_role_arn":"arn:aws:iam::123456789012:role/TerraformExecution-contoso-bank-uat"}})

fixture_change := {"mode":"managed","type":"aws_eks_cluster","address":"module.eks.module.cluster[\"nonpci\"].aws_eks_cluster.this[0]","change":{"actions":["create"],"after":{"vpc_config":[{"endpoint_private_access":true,"endpoint_public_access":false}]}}}

test_eks_approval if {
    result.decision == "RequireApproval" with input as {"document":json.marshal({"resource_changes":[fixture_change]}),"context":fixture_context}
}

test_eks_public_endpoint_denied if {
    change := object.union(fixture_change, {"change":{"actions":["create"],"after":{"vpc_config":[{"endpoint_private_access":true,"endpoint_public_access":true}]}}})
    result.decision == "Deny" with input as {"document":json.marshal({"resource_changes":[change]}),"context":fixture_context}
}

test_eks_replacement_denied if {
    change := object.union(fixture_change, {"change":{"actions":["delete","create"],"after":fixture_change.change.after}})
    result.decision == "Deny" with input as {"document":json.marshal({"resource_changes":[change]}),"context":fixture_context}
}

test_no_cluster_admin_binding if {
    binding := {"mode":"managed","type":"kubernetes_cluster_role_binding_v1","address":"kubernetes_cluster_role_binding_v1.crds","change":{"actions":["create"],"after":{"role_ref":[{"name":"cluster-admin"}],"subject":[{"name":"platform:management-addons"}]}}}
    result.decision == "Deny" with input as {"document":json.marshal({"resource_changes":[binding]}),"context":fixture_context}
}

fixture_local_argocd_ingress := {
    "mode": "managed",
    "type": "aws_security_group_rule",
    "address": "module.eks.module.cluster[\"nonpci\"].aws_security_group_rule.cluster[\"argocd_management_api\"]",
    "change": {"actions": ["create"], "after": {
        "type": "ingress", "protocol": "tcp", "from_port": 443, "to_port": 443,
        "cidr_blocks": ["10.80.1.0/24", "10.80.2.0/24", "10.80.3.0/24"],
    }},
}

test_local_argocd_privately_reaches_both_workload_apis if {
    pci := object.union(fixture_local_argocd_ingress, {"address": replace(fixture_local_argocd_ingress.address, "nonpci", "pci")})
    result.decision == "RequireApproval" with input as {
        "document": json.marshal({"resource_changes": [fixture_local_argocd_ingress, pci]}),
        "context": fixture_context,
    }
}

test_local_argocd_api_not_internet if {
    after := object.union(fixture_local_argocd_ingress.change.after, {"cidr_blocks": ["0.0.0.0/0"]})
    change := object.union(fixture_local_argocd_ingress, {"change": {"actions": ["create"], "after": after}})
    result.decision == "Deny" with input as {
        "document": json.marshal({"resource_changes": [change]}),
        "context": fixture_context,
    }
}

test_direct_hub_workload_access_is_no_longer_allowed if {
    entry := {
        "mode": "managed",
        "type": "aws_eks_access_entry",
        "address": "aws_eks_access_entry.faturas_gitops[0]",
        "change": {"actions": ["create"], "after": {"cluster_name": "contoso-bank-uat-nonpci"}},
    }
    result.decision == "Deny" with input as {
        "document": json.marshal({"resource_changes": [entry]}),
        "context": fixture_context,
    }
}

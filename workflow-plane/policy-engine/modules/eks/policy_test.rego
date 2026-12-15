package policy_modules.eks

import rego.v1

fixture_context := json.marshal({"policyProfile":"eks","operation":"apply","target":{"type":"aws","accountId":"123456789012","region":"us-east-1","roleArn":"arn:aws:iam::123456789012:role/TerraformExecution-entity-a-uat"},"variables":{"entity":"entity-a","environment":"uat","account_id":"123456789012","region":"us-east-1","execution_role_arn":"arn:aws:iam::123456789012:role/TerraformExecution-entity-a-uat"}})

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

test_management_discovery_is_read_only if {
    management_rule({"api_groups":["apiregistration.k8s.io"], "resources":["apiservices"], "verbs":["get","list","watch"]})
    not management_rule({"api_groups":[""], "resources":["secrets"], "verbs":["list"]})
    not management_rule({"api_groups":[""], "resources":["nodes"], "verbs":["patch"]})
    not management_rule({"api_groups":["*"], "resources":["*"], "verbs":["watch"]})
    not management_rule({"api_groups":["rbac.authorization.k8s.io"], "resources":["clusterroles"], "verbs":["update"]})
}

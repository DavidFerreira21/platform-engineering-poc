package policy_modules.eks

import rego.v1

plan := json.unmarshal(input.document)
context := json.unmarshal(input.context)
changes := [c | some c in object.get(plan, "resource_changes", []); c.change.actions != ["no-op"]; not startswith(c.address, "module.gitops_bridge.")]

valid_context if {
    context.policyProfile == "eks"
    context.target.type == "aws"
    context.variables.entity == "entity-a"
    context.variables.environment == "uat"
    context.variables.account_id == context.target.accountId
    context.variables.region == context.target.region
    context.variables.execution_role_arn == context.target.roleArn
    context.operation in {"apply", "destroy"}
}

managed_types := {"aws_eks_cluster", "aws_ec2_tag", "aws_cloudwatch_log_group", "aws_eks_access_entry", "aws_eks_access_policy_association", "aws_security_group", "aws_security_group_rule", "aws_vpc_security_group_ingress_rule", "aws_vpc_security_group_egress_rule", "aws_iam_role", "aws_iam_role_policy_attachment"}

allowed(c) if {
    c.mode == "data"
    startswith(c.type, "aws_")
    c.change.actions == ["read"]
}

allowed(c) if {
    c.mode == "managed"
    startswith(c.address, "module.eks.module.cluster[")
    c.type in managed_types
    not unsafe(c)
}

unsafe(c) if {
    context.operation == "apply"
    "delete" in c.change.actions
}

private_endpoint(c) if {
    c.change.after.vpc_config[0].endpoint_private_access == true
    c.change.after.vpc_config[0].endpoint_public_access == false
}

unsafe(c) if {
    c.type == "aws_eks_cluster"
    c.change.after != null
    not private_endpoint(c)
}

default result := {"decision": "Deny", "reason": "Contexto ou recursos fora do escopo eks", "covered": []}

result := {"decision": "RequireApproval", "reason": "Mudança AWS exige revisão humana", "covered": [c.address | some c in changes]} if {
    valid_context
    every c in changes {
        allowed(c)
    }
}

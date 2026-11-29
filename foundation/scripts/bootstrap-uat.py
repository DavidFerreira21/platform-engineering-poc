#!/usr/bin/env python3
"""Bootstrap manual da role UAT; nenhuma criação de rede/cluster por este script."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

import yaml

ROOT = Path(__file__).resolve().parents[2]
PROFILE = "entity-a-uat"
POLICY_NAME = "platform-spoke-network-eks"
PROJECT = "platform-engineering-poc"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def aws(profile, region, *args):
    return json.loads(subprocess.check_output(
        ["aws", "--profile", profile, "--region", region, "--no-cli-pager", "--output", "json", *args],
        text=True) or "{}")


def statement(actions, resources, condition=None):
    result = {"Effect": "Allow", "Action": actions, "Resource": resources}
    if condition:
        result["Condition"] = condition
    return result


def policy(account, region, entity, environment, execution_role):
    prefix = f"{entity}-{environment}"
    scope = {"StringEquals": {"aws:RequestedRegion": region}}
    role = f"arn:aws:iam::{account}:role/{prefix}-*"
    cluster = f"arn:aws:eks:{region}:{account}:cluster/{prefix}-*"
    access = f"arn:aws:eks:{region}:{account}:access-entry/{prefix}-*/*"
    managed = [
        "AmazonEKSClusterPolicy", "AmazonEKSComputePolicy", "AmazonEKSBlockStoragePolicy",
        "AmazonEKSLoadBalancingPolicy", "AmazonEKSNetworkingPolicy",
        "AmazonEKSWorkerNodeMinimalPolicy", "AmazonEC2ContainerRegistryPullOnly",
    ]
    # EC2 usa autorização mista por tipo de recurso (incluindo IDs ainda
    # desconhecidos no create). Escopo regional e conjunto explícito de APIs;
    # não é uma fronteira de isolamento entre VPCs na mesma conta.
    network_actions = [
        "CreateVpc", "DeleteVpc", "ModifyVpcAttribute", "CreateSubnet", "DeleteSubnet",
        "ModifySubnetAttribute", "CreateRouteTable", "DeleteRouteTable", "AssociateRouteTable",
        "DisassociateRouteTable", "ReplaceRouteTableAssociation", "CreateRoute", "ReplaceRoute",
        "DeleteRoute", "CreateInternetGateway", "AttachInternetGateway", "DetachInternetGateway",
        "DeleteInternetGateway", "AllocateAddress", "ReleaseAddress", "CreateNatGateway",
        "DeleteNatGateway", "CreateVpcEndpoint", "ModifyVpcEndpoint", "DeleteVpcEndpoints",
        "CreateSecurityGroup", "DeleteSecurityGroup", "AuthorizeSecurityGroupIngress",
        "RevokeSecurityGroupIngress", "AuthorizeSecurityGroupEgress", "RevokeSecurityGroupEgress",
        "UpdateSecurityGroupRuleDescriptionsIngress", "UpdateSecurityGroupRuleDescriptionsEgress",
        "CreateTags", "DeleteTags",
    ]
    return {"Version": "2012-10-17", "Statement": [
        statement(["ec2:Describe*", *["ec2:" + a for a in network_actions]], "*", scope),
        statement(["eks:DescribeClusterVersions", "eks:ListClusters", "eks:ListAccessPolicies"], "*", scope),
        statement(["eks:CreateCluster", "eks:DescribeCluster", "eks:UpdateClusterConfig",
                   "eks:UpdateClusterVersion", "eks:DeleteCluster", "eks:DescribeUpdate",
                   "eks:ListUpdates", "eks:ListAccessEntries", "eks:CreateAccessEntry",
                   "eks:TagResource", "eks:UntagResource", "eks:ListTagsForResource"], cluster, scope),
        statement(["eks:DescribeAccessEntry", "eks:DeleteAccessEntry", "eks:UpdateAccessEntry",
                   "eks:AssociateAccessPolicy", "eks:DisassociateAccessPolicy",
                   "eks:ListAssociatedAccessPolicies", "eks:TagResource", "eks:UntagResource",
                   "eks:ListTagsForResource"], access, scope),
        statement(["iam:GetRole", "iam:ListRoleTags"], f"arn:aws:iam::{account}:role/{execution_role}"),
        statement(["iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:ListRoleTags",
                   "iam:UpdateAssumeRolePolicy", "iam:UpdateRole", "iam:UpdateRoleDescription",
                   "iam:TagRole", "iam:UntagRole", "iam:ListAttachedRolePolicies",
                   "iam:ListRolePolicies", "iam:ListInstanceProfilesForRole"], role),
        statement(["iam:AttachRolePolicy", "iam:DetachRolePolicy"], role,
                  {"ArnEquals": {"iam:PolicyARN": [f"arn:aws:iam::aws:policy/{p}" for p in managed]}}),
        statement(["iam:PassRole"], role,
                  {"StringEquals": {"iam:PassedToService": ["eks.amazonaws.com", "ec2.amazonaws.com"]}}),
        statement(["iam:CreateServiceLinkedRole"], "*",
                  {"StringEquals": {"iam:AWSServiceName": ["eks.amazonaws.com", "eks-nodegroup.amazonaws.com"]}}),
        statement(["logs:DescribeLogGroups"], "*", scope),
        statement(["logs:CreateLogGroup", "logs:DeleteLogGroup", "logs:PutRetentionPolicy",
                   "logs:DeleteRetentionPolicy", "logs:TagResource", "logs:UntagResource",
                   "logs:ListTagsForResource", "logs:TagLogGroup", "logs:UntagLogGroup",
                   "logs:ListTagsLogGroup"], f"arn:aws:logs:{region}:{account}:log-group:/aws/eks/{prefix}-*/cluster*", scope),
        statement(["ssm:DescribeParameters"], "*", scope),
        statement(["ssm:GetParameter", "ssm:GetParameters", "ssm:PutParameter", "ssm:DeleteParameter", "ssm:AddTagsToResource", "ssm:RemoveTagsFromResource", "ssm:ListTagsForResource"],
                  [f"arn:aws:ssm:{region}:{account}:parameter/platform/{entity}/{environment}/{part}/*"
                   for part in ("network", "eks")], scope),
    ]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Somente conferir cadastro, role e policy existentes")
    args = parser.parse_args()
    common = yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text())
    entity, environment = "entity-a", "uat"
    target = common["entities"][entity]["environments"][environment]
    platform = common["platform"]["aws"]
    account, region = target["accountId"], target["region"]
    require(all(isinstance(v, str) and re.fullmatch(r"[0-9]{12}", v) for v in
                (account, platform["accountId"])) and account != platform["accountId"],
            "Cadastro de plataforma/UAT inválido.")
    require(aws("platform-hub", platform["region"], "sts", "get-caller-identity")["Account"] == platform["accountId"],
            "Sessão do Hub fora da conta cadastrada.")
    identity = aws(PROFILE, region, "sts", "get-caller-identity")
    require(identity["Account"] == account, "Sessão UAT fora da conta cadastrada.")
    match = re.fullmatch(r"arn:aws:sts::[0-9]{12}:assumed-role/([^/]+)/[^/]+", identity["Arn"])
    require(match is not None, "Use uma sessão de role temporária autorizada (IAM Identity Center).")
    admin = aws(PROFILE, region, "iam", "get-role", "--role-name", match.group(1))["Role"]["Arn"]
    name = common["terraform"]["execution"]["roleNamePattern"].format(entity=entity, environment=environment)
    require(name == "TerraformExecution-entity-a-uat", "Nome de role diverge do contrato UAT.")
    trust = json.loads((ROOT / "foundation/iam/executor/target-trust.json").read_text()
                       .replace("PLATFORM_ACCOUNT_ID", platform["accountId"]))
    permissions = policy(account, region, entity, environment, name)
    tags = {"Project": PROJECT, "Entity": entity, "Environment": environment,
            "PlatformAdminRoleArn": admin}
    # Listar primeiro evita confundir AccessDenied com ausência.
    roles = aws(PROFILE, region, "iam", "list-roles")["Roles"]
    existing = next((item for item in roles if item["RoleName"] == name), None)
    if existing:
        role = aws(PROFILE, region, "iam", "get-role", "--role-name", name)["Role"]
        require(role["Arn"] == f"arn:aws:iam::{account}:role/{name}", "Role existente em path inesperado.")
        require(role["AssumeRolePolicyDocument"] == trust, "Trust existente diverge; revisar manualmente.")
        actual_tags = {tag["Key"]: tag["Value"] for tag in role.get("Tags", [])}
        require(all(actual_tags.get(key) == value for key, value in tags.items()),
                "Tags/role administrativa existentes divergem; revisar manualmente.")
        require(not aws(PROFILE, region, "iam", "list-attached-role-policies", "--role-name", name)["AttachedPolicies"],
                "Role existente contém policies gerenciadas; revisar manualmente.")
        inline = aws(PROFILE, region, "iam", "list-role-policies", "--role-name", name)["PolicyNames"]
        require(set(inline) <= {POLICY_NAME}, "Role existente contém policy inline não gerenciada pelo bootstrap.")
        if POLICY_NAME in inline:
            old = aws(PROFILE, region, "iam", "get-role-policy", "--role-name", name,
                      "--policy-name", POLICY_NAME)["PolicyDocument"]
            if old == permissions:
                print("Role UAT, trust e policy já conferidos.")
                return
    require(not args.check, "Role/policy UAT ausente ou divergente; execute o bootstrap autorizado.")
    print(f"Conta UAT: {account}; região: {region}; role: {name}")
    print(json.dumps(permissions, indent=2))
    require(input("Digite CREATE-UAT para autorizar somente a role/policy: ").strip() == "CREATE-UAT",
            "Operação cancelada.")
    require(aws(PROFILE, region, "sts", "get-caller-identity")["Account"] == account,
            "Identidade mudou antes da operação.")
    if not existing:
        aws(PROFILE, region, "iam", "create-role", "--role-name", name,
            "--assume-role-policy-document", json.dumps(trust),
            "--tags", json.dumps([{"Key": k, "Value": v} for k, v in tags.items()]))
    aws(PROFILE, region, "iam", "put-role-policy", "--role-name", name,
        "--policy-name", POLICY_NAME, "--policy-document", json.dumps(permissions))
    print("Bootstrap UAT concluído. Valide AssumeRole a partir do executor no Hub.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError, yaml.YAMLError) as exc:
        print(f"Bootstrap interrompido: {exc}", file=sys.stderr)
        sys.exit(1)

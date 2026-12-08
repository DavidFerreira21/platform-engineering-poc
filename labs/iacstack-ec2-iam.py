#!/usr/bin/env python3
"""Monta a policy de execução isolada da demo para a conta e VPC verificadas."""
import json
import re
import sys

account, region, vpc, subnet, ami = sys.argv[1:]
for value, pattern in zip((account, region, vpc, subnet, ami),
                          (r"[0-9]{12}", r"[a-z]{2}-[a-z]+-[0-9]+",
                           r"vpc-[0-9a-f]{8,17}", r"subnet-[0-9a-f]{8,17}", r"ami-[0-9a-f]{8,17}")):
    if not re.fullmatch(pattern, value):
        raise SystemExit("Entrada inválida para policy EC2")
base = f"arn:aws:ec2:{region}:{account}:"
tag = {"aws:ResourceTag/IacStackDemo": "iacstack-ec2-demo"}
req = {"aws:RequestTag/IacStackDemo": "iacstack-ec2-demo"}
def allow(sid, action, resource, conditions=None):
    return {"Sid": sid, "Effect": "Allow", "Action": action, "Resource": resource,
            "Condition": conditions or {"StringEquals": {"aws:RequestedRegion": region}}}

rules = [
    allow("ReadDemoRegion", ["ec2:Describe*"], "*"),
    # CreateSecurityGroup does not provide ec2:Vpc for the new security-group
    # resource. The separate VPC resource grant limits the request to the lab VPC.
    allow("CreateDemoGroup", "ec2:CreateSecurityGroup", base + "security-group/*",
          {"StringEquals": req}),
    allow("CreateGroupInVPC", "ec2:CreateSecurityGroup", base + f"vpc/{vpc}"),
    allow("RunOnApprovedDependencies", "ec2:RunInstances", [
        f"arn:aws:ec2:{region}::image/{ami}", base + f"subnet/{subnet}"]),
    allow("RunWithDemoGroup", "ec2:RunInstances", base + "security-group/*",
          {"StringEquals": tag}),
    allow("RunWithNoPublicNetworkInterface", "ec2:RunInstances", base + "network-interface/*",
          {"BoolIfExists": {"ec2:AssociatePublicIpAddress": "false"},
           "ArnEqualsIfExists": {"ec2:Subnet": base + f"subnet/{subnet}"}}),
    allow("RunSmallTaggedInstance", "ec2:RunInstances", base + "instance/*",
          {"StringEquals": {**req, "ec2:InstanceType": "t3.micro"}}),
    allow("RunTaggedEncryptedVolume", "ec2:RunInstances", base + "volume/*",
          {"StringEquals": req, "BoolIfExists": {"ec2:Encrypted": "true"}}),
    allow("ManageOnlyDemoGroup", ["ec2:AuthorizeSecurityGroupEgress", "ec2:RevokeSecurityGroupEgress",
         "ec2:ModifySecurityGroupRules", "ec2:UpdateSecurityGroupRuleDescriptionsEgress", "ec2:DeleteSecurityGroup"],
          base + "security-group/*", {"StringEquals": tag}),
    allow("ManageOnlyDemoRule", ["ec2:ModifySecurityGroupRules", "ec2:RevokeSecurityGroupEgress"],
          base + "security-group-rule/*", {"StringEquals": tag}),
    allow("AllowTaggedRuleOnCreate", "ec2:AuthorizeSecurityGroupEgress", base + "security-group-rule/*",
          {"StringEquals": req}),
    allow("TerminateOnlyDemoInstance", "ec2:TerminateInstances", base + "instance/*", {"StringEquals": tag}),
    allow("TagOnlyDuringCreation", "ec2:CreateTags",
          [base + x + "/*" for x in ["instance", "volume", "security-group", "security-group-rule"]],
          {"StringEquals": {**req, "ec2:CreateAction": ["RunInstances", "CreateSecurityGroup", "AuthorizeSecurityGroupEgress"]}}),
]
print(json.dumps({"Version": "2012-10-17", "Statement": rules}))

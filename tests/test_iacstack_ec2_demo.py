"""Validação offline das fontes da demo. Não usa cluster nem AWS."""
import importlib.util
import json
from pathlib import Path
import subprocess
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
WF = ROOT / "workflow-plane/argo-workflows/iacstack"
EXAMPLES = ROOT / "control-plane/iacstack/examples/demo-ec2"


def render(path):
    return list(yaml.safe_load_all(subprocess.check_output(["kubectl", "kustomize", str(path)], text=True)))


class DemoTest(unittest.TestCase):
    def test_gitops_active_and_retained_destroy(self):
        active, = render(EXAMPLES / "active")
        destroy, = render(EXAMPLES / "destroy")
        self.assertEqual(active["metadata"], destroy["metadata"])
        self.assertEqual(active["spec"]["sourceRef"], destroy["spec"]["sourceRef"])
        self.assertEqual(active["spec"]["reconciliation"]["driftCheckInterval"], "1m")
        self.assertEqual(active["spec"]["lifecycle"], {"deletionPolicy": "Retain"})
        self.assertEqual(destroy["spec"]["lifecycle"], {"deletionPolicy": "Retain", "destroy": True})
        path = ROOT / active["spec"]["sourceRef"]["path"]
        self.assertTrue((path / "main.tf").is_file())

    def test_opt_in_profile_and_review_render(self):
        resources = render(WF)
        spec = next(r for r in resources if r["kind"] == "WorkflowTemplate")["spec"]
        volume = next(v for v in spec["volumes"] if v["name"] == "ec2-demo-profile")
        self.assertEqual(volume["configMap"], {"name": "iacstack-ec2-demo-profile", "optional": True})
        nodes = {t["name"]: t for t in spec["templates"]}
        self.assertIn("policy-review", {a["name"] for a in nodes["decision"]["outputs"]["artifacts"]})
        self.assertEqual(nodes["approval"]["inputs"]["parameters"][0]["default"], "Reject")
        maps = [x["data"] for x in resources if x["kind"] == "ConfigMap"]
        self.assertTrue(any("render-policy-review.py" in x for x in maps))
        self.assertTrue(any("demo-ec2" in x.get("profiles.yaml", "") for x in maps))

    def test_state_scope_and_account(self):
        spec = importlib.util.spec_from_file_location("resolver", WF / "resolve-target.py")
        resolver = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(resolver)
        common = yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text())
        account = str(common["platform"]["aws"]["accountId"])
        region = common["platform"]["aws"]["region"]
        backend = common["terraform"]["backend"]
        platform = dict(accountId=account, region=region,
                        bucket=backend["bucketNamePattern"].format(accountId=account, region=region))
        target = resolver.resolve(common, platform, "platform", "hub", "iacstack-demo-ec2")
        self.assertEqual(target["target"]["roleArn"], f"arn:aws:iam::{account}:role/TerraformExecution-platform-hub")
        self.assertTrue(target["backend"]["use_lockfile"])
        self.assertTrue(target["backend"]["key"].endswith("/platform/hub/iacstack-demo-ec2/terraform.tfstate"))
        with self.assertRaises(ValueError):
            resolver.resolve(common, platform, "contoso-bank", "uat", "iacstack-demo-ec2")

    def test_policy_review_contains_no_raw_plan_payload(self):
        raw = subprocess.check_output(["python3", str(WF / "render-policy-review.py"),
                                       "RequireApproval", "<script>", "true", "<secret>", "b" * 64], text=True)
        self.assertIn("Aprovação manual", raw)
        self.assertIn("OPA Decision", raw)
        self.assertIn("b" * 64, raw)
        self.assertNotIn("<script>", raw)
        self.assertNotIn("<secret>", raw)

    def test_security_group_create_keeps_tag_and_vpc_grants_separate(self):
        raw = subprocess.check_output(["python3", str(ROOT / "labs/iacstack-ec2-iam.py"),
                                       "111111111111", "us-east-1", "vpc-0123456789abcdef0",
                                       "subnet-0123456789abcdef0", "ami-0123456789abcdef0"], text=True)
        rules = {rule["Sid"]: rule for rule in json.loads(raw)["Statement"]}
        self.assertEqual(rules["CreateDemoGroup"]["Condition"], {
            "StringEquals": {"aws:RequestTag/IacStackDemo": "iacstack-ec2-demo"},
        })
        self.assertEqual(rules["CreateGroupInVPC"]["Resource"],
                         "arn:aws:ec2:us-east-1:111111111111:vpc/vpc-0123456789abcdef0")

    def test_iam_keeps_destroy_tag_scoped(self):
        raw = subprocess.check_output(["python3", str(ROOT / "labs/iacstack-ec2-iam.py"),
                                       "111111111111", "us-east-1", "vpc-0123456789abcdef0",
                                       "subnet-0123456789abcdef0", "ami-0123456789abcdef0"], text=True)
        policy = json.loads(raw)
        for action in ("ec2:TerminateInstances", "ec2:DeleteSecurityGroup", "ec2:ModifySecurityGroupRules"):
            matches = [rule for rule in policy["Statement"] if action in ([rule["Action"]] if isinstance(rule["Action"],str) else rule["Action"])]
            self.assertTrue(matches)
            for r in matches:
                self.assertEqual(r["Condition"]["StringEquals"]["aws:ResourceTag/IacStackDemo"], "iacstack-ec2-demo")
        self.assertNotIn("iam:PassRole", raw)
        self.assertNotIn("ec2:AuthorizeSecurityGroupIngress", raw)

import json
from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[1]
BRIDGE = ROOT / "workflow-plane/argocd/management/uat/bridge"


class UatBridgeTest(unittest.TestCase):
    def test_ssm_mapping_and_permissions(self):
        expected = {
            "uat-vpc": ("spoke-foundation", [
                "vpc-id", "management-subnet-ids", "web-pci-subnet-ids",
                "web-nonpci-subnet-ids", "database-subnet-ids",
                "management/cluster-name", "management/cluster-endpoint",
            ]),
            "uat-eks": ("eks", [
                "pci/cluster-name", "pci/cluster-endpoint",
                "nonpci/cluster-name", "nonpci/cluster-endpoint",
            ]),
        }
        resources = [doc for path in BRIDGE.glob("*.yaml")
                     for doc in yaml.safe_load_all(path.read_text())]
        self.assertEqual(len(resources), 3)
        store, = [doc for doc in resources if doc["kind"] == "SecretStore"]
        self.assertEqual(store["metadata"]["name"], "uat-ssm")
        self.assertEqual(store["spec"]["provider"]["aws"],
                         {"region": "us-east-1", "service": "ParameterStore"})
        arns = []
        for doc in resources:
            self.assertEqual(doc["metadata"]["namespace"], "external-secrets")
            if doc is store:
                continue
            self.assertEqual(doc["kind"], "ExternalSecret")
            spec = doc["spec"]
            name = doc["metadata"]["name"]
            stack, keys = expected.pop(name)
            self.assertEqual(spec["secretStoreRef"], {"name": "uat-ssm", "kind": "SecretStore"})
            self.assertEqual(spec["target"]["name"], name)
            mapping = {key.replace("/", "-"): f"/platform/entity-a/uat/{stack}/{key}" for key in keys}
            self.assertEqual(len(spec["data"]), len(mapping))
            self.assertEqual({item["secretKey"]: item["remoteRef"]["key"]
                              for item in spec["data"]}, mapping)
            arns.extend("arn:aws:ssm:us-east-1:UAT_ACCOUNT:parameter" + path for path in mapping.values())
        self.assertFalse(expected)
        policy = json.loads((ROOT / "foundation/iam/executor/uat-eso-policy.json").read_text())
        statement, = policy["Statement"]
        self.assertEqual(statement["Effect"], "Allow")
        self.assertEqual(statement["Action"], "ssm:GetParameter")
        self.assertCountEqual(statement["Resource"], arns)

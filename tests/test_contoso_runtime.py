#!/usr/bin/env python3
"""Protege a separação de escopo do runtime IaCStack do Contoso Bank."""
import subprocess
import unittest
from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[1]
RUNTIME = ROOT / "control-plane/iacstack"
CATALOG = ROOT / "workflow-plane/argocd/hub/catalog/iacstack"
UAT = "contoso-bank-uat"
UAT_NAME = "iacstack-controller-contoso-uat"


class ContosoRuntimeTest(unittest.TestCase):
    def test_logical_entity_in_environment_and_domain_records(self):
        config = ROOT / "foundation/config"
        entity = yaml.safe_load((config / "common.yaml").read_text())["entities"]["contoso-bank"]
        self.assertEqual(entity["logicalId"], "contoso-bank")
        for env in ("uat", "prod"):
            record = yaml.safe_load((config / "contoso-bank" / env / "environment.yaml").read_text())
            self.assertEqual((record["entity"], record["environment"]), (entity["logicalId"], env))
        domain = yaml.safe_load((ROOT / "data-plane/contoso-bank/domains/faturas/domain.yaml").read_text())
        self.assertEqual(domain["entity"], entity["logicalId"])

    def test_controller_installation_does_not_take_crd_or_legacy_namespace(self):
        legacy = yaml.safe_load((CATALOG / "iacstack-controller.yaml").read_text())
        uat = yaml.safe_load((CATALOG / f"{UAT_NAME}.yaml").read_text())
        chart, files = uat["spec"]["sources"]

        self.assertEqual(uat["spec"]["destination"], {"namespace": UAT, "server": "HUB_EKS_ARN"})
        self.assertEqual(chart["targetRevision"], legacy["spec"]["sources"][0]["targetRevision"])
        self.assertTrue(chart["helm"]["skipCrds"])
        self.assertEqual(chart["helm"]["releaseName"], UAT_NAME)
        self.assertEqual(chart["helm"]["valueFiles"], [
            "$poc/control-plane/iacstack/values.yaml",
            "$poc/control-plane/iacstack/values-contoso-uat.yaml",
        ])
        self.assertEqual(files["ref"], "poc")
        self.assertNotIn("path", files)
        self.assertEqual(yaml.safe_load((RUNTIME / "values-contoso-uat.yaml").read_text()),
                         {"controller": {"stackNamespace": UAT}})
        self.assertEqual(legacy["spec"]["destination"]["namespace"], "platform-system")
        ns = yaml.safe_load((RUNTIME / "overlays/contoso-uat/namespace.yaml").read_text())
        self.assertEqual(ns["kind"], "Namespace")
        self.assertEqual(ns["metadata"]["name"], UAT)

    def test_executor_claim_stays_namespaced_and_admission_lists_exact_controllers(self):
        docs = list(yaml.safe_load_all(subprocess.check_output(
            ["kubectl", "kustomize", RUNTIME / "overlays/eks"], text=True)))
        scoped = [d for d in docs if d["kind"] in {"Role", "RoleBinding"}]
        self.assertEqual({(d["kind"], d["metadata"]["namespace"]) for d in scoped},
                         {(k, ns) for k in ("Role", "RoleBinding") for ns in ("platform-system", UAT)})
        for doc in scoped:
            if doc["kind"] == "Role":
                self.assertEqual(doc["rules"], [
                    {"apiGroups": ["iacstack.io"], "resources": ["iacstacks"], "verbs": ["get"]},
                    {"apiGroups": ["iacstack.io"], "resources": ["iacstacks/status"], "verbs": ["get", "patch"]},
                ])
            else:
                self.assertEqual(doc["subjects"], [
                    {"kind": "ServiceAccount", "name": "iacstack-executor", "namespace": "argo-workflows"},
                ])
        policy = next(d for d in docs if d["kind"] == "ValidatingAdmissionPolicy"
                      and d["metadata"]["name"] == "iacstack-execution")
        statement, = policy["spec"]["validations"]
        self.assertEqual(statement["expression"].split(), [
            "request.userInfo.username", "in", "[",
            "'system:serviceaccount:platform-system:iacstack-controller',",
            f"'system:serviceaccount:{UAT}:{UAT_NAME}'", "]",
        ])
        self.assertEqual(policy["spec"]["failurePolicy"], "Fail")


if __name__ == "__main__":
    unittest.main()

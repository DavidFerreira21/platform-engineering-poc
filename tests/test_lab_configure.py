#!/usr/bin/env python3
"""Testes locais do assistente, sem credenciais, AWS ou Git remoto."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

import yaml

ROOT = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "labs"))
from check_config import github_url, repository_references, validate_common
from configure import build_common, repository_changes, update_client_policy, update_target_trust, local_inputs


class ConfigureTests(unittest.TestCase):
    def test_origin(self):
        self.assertEqual(github_url("git@github.com:example/lab.git"), "https://github.com/example/lab.git")
        self.assertEqual(github_url("https://github.com/example/lab"), "https://github.com/example/lab.git")
        with self.assertRaises(ValueError):
            github_url("https://user:token@github.com/example/lab")

    def test_account_configuration(self):
        original = (ROOT / "foundation/config/common.yaml").read_text()
        updated = build_common(original, "111122223333", "444455556666", "777788889999")
        data = yaml.safe_load(updated)
        validate_common(data)
        self.assertEqual(data["platform"]["aws"]["accountId"], "111122223333")
        self.assertEqual(data["entities"]["entity-a"]["environments"]["uat"]["accountId"], "444455556666")
        self.assertEqual(data["terraform"], yaml.safe_load(original)["terraform"])
        self.assertEqual(build_common(updated, "111122223333", "444455556666", "777788889999"), updated)
        with self.assertRaises(ValueError):
            build_common(original, "111122223333", "111122223333", "777788889999")

    def test_controller_origin_excludes_oci_chart(self):
        path = ROOT / "workflow-plane/argocd/hub/catalog/iacstack/iacstack-controller.yaml"
        sources = yaml.safe_load(path.read_text())["spec"]["sources"]
        self.assertTrue(sources[0]["repoURL"].startswith("oci://"))
        self.assertFalse(sources[0].get("chart"))
        refs = next(refs for source, _, refs in repository_references() if source == path)
        self.assertEqual(refs, [sources[1]["repoURL"]])

    def test_active_uat_stacks_are_included_in_git_configuration(self):
        root = ROOT / "data-plane/entity-a/core-infrastructure/uat"
        registered = {path for path, kind, _ in repository_references(ROOT) if kind == "repository"}
        self.assertEqual(registered.intersection(root.rglob("stack.yaml")),
                         {root / slot / "stack.yaml" for slot in ("iam", "network", "eks")})

    def test_domain_stacks_are_included_in_git_configuration(self):
        root = ROOT / "data-plane/entity-a/domains/faturas/uat/infrastructure"
        registered = {path for path, kind, _ in repository_references(ROOT) if kind == "repository"}
        self.assertEqual(registered.intersection(root.rglob("stack.yaml")),
                         {root / slot / "stack.yaml" for slot in ("object-storage", "database")})

    def test_eso_can_read_only_the_declared_bridge_parameters(self):
        paths = ROOT / "workflow-plane/argocd/management/uat"
        manifests = list(paths.rglob("*.yaml"))
        keys = set()
        for path in manifests:
            for spec in yaml.safe_load_all(path.read_text()):
                if spec and spec.get("kind") == "ExternalSecret":
                    self.assertEqual(spec["spec"]["secretStoreRef"]["name"], "uat-ssm")
                    keys.update(item["remoteRef"]["key"] for item in spec["spec"]["data"])
        iam = json.loads((ROOT / "foundation/iam/executor/uat-eso-policy.json").read_text())
        statement, = iam["Statement"]
        self.assertEqual(statement["Action"], "ssm:GetParameter")
        self.assertEqual(set(statement["Resource"]), {
            "arn:aws:ssm:us-east-1:UAT_ACCOUNT:parameter" + key for key in keys
        })
        self.assertEqual(len(keys), 20)

    def test_faturas_reads_bridge_metadata_but_no_password(self):
        root = ROOT / "data-plane/entity-a/domains/faturas/uat/application"
        store, external = yaml.safe_load_all((root / "bridge.yaml").read_text())
        self.assertEqual(store["spec"]["provider"]["aws"]["service"], "ParameterStore")
        items = external["spec"]["data"]
        metadata = {item["secretKey"]: item["remoteRef"]["key"] for item in items}
        self.assertEqual(set(metadata), {"DATABASE_HOST", "DATABASE_PORT", "DATABASE_NAME",
                         "DATABASE_CREDENTIAL_SECRET_ARN", "S3_BUCKET", "AWS_REGION"})
        self.assertTrue(all("/uat/faturas-" in path for path in metadata.values()))
        image, = yaml.safe_load((root / "kustomization.yaml").read_text())["images"]
        self.assertRegex(image["digest"], r"^sha256:[a-f0-9]{64}$")
        workload = yaml.safe_load((root / "deployment.yaml").read_text())["spec"]["template"]["spec"]
        self.assertEqual(workload["serviceAccountName"], "faturas")
        self.assertNotIn("imagePullSecrets", workload)

    def test_fork_rewrites_only_git_sources(self):
        destination = "https://github.com/example/reproduction.git"
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            originals = {}
            for path, _, _ in repository_references(ROOT):
                local = root / path.relative_to(ROOT)
                local.parent.mkdir(parents=True, exist_ok=True)
                originals[local] = path.read_text()
                local.write_text(originals[local])
            changes = repository_changes(root, destination)
            self.assertTrue(changes)
            for path, content in changes.items():
                if path.suffix == ".yaml":
                    previous = list(yaml.safe_load_all(originals[path]))
                    current = list(yaml.safe_load_all(content))
                    for before, after in zip(previous, current):
                        if before and before.get("kind") == "Application":
                            before_spec, after_spec = before["spec"], after["spec"]
                            for old, new in zip(before_spec.get("sources", [before_spec.get("source")]),
                                                after_spec.get("sources", [after_spec.get("source")])):
                                if old.get("chart") or old["repoURL"].startswith("oci://"):
                                    self.assertEqual(old, new)
                                else:
                                    old["repoURL"] = destination
                            self.assertEqual(before, after)
                path.write_text(content)
            for _, _, refs in repository_references(root):
                self.assertTrue(all(ref == destination for ref in refs))
            self.assertEqual(repository_changes(root, destination), {})

    def test_fork_rewrites_platform_account_in_both_trust_arns(self):
        original = (ROOT / "foundation/iam/executor/target-trust.json").read_text()
        account = "111122223333"
        updated = update_target_trust(original, account)
        expected = json.loads(original)
        statement = expected["Statement"][0]
        statement["Principal"]["AWS"] = f"arn:aws:iam::{account}:root"
        statement["Condition"]["ArnEquals"]["aws:PrincipalArn"] = (
            f"arn:aws:iam::{account}:role/TerraformClient"
        )
        self.assertEqual(json.loads(updated), expected)
        self.assertEqual(update_target_trust(updated, account), updated)
        original_policy = (ROOT / "foundation/iam/executor/uat-client-policy.json").read_text()
        updated_policy = update_client_policy(original_policy, account)
        self.assertEqual(json.loads(updated_policy)["Statement"][0]["Resource"],
                         f"arn:aws:iam::{account}:role/TerraformExecution-entity-a-uat")
        self.assertEqual(update_client_policy(updated_policy, account), updated_policy)

    def test_hub_uses_terraform_network_defaults(self):
        with patch("configure.ask", side_effect=["instance", "us-east-1", "group"]):
            values = local_inputs()
        self.assertIn("identity_center", values)
        self.assertNotIn("api_public_access_cidrs", values)


if __name__ == "__main__":
    unittest.main()

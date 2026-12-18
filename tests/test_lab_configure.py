#!/usr/bin/env python3
"""Testes locais do assistente, sem credenciais, AWS ou Git remoto."""
import json
import subprocess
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
                         {root / slot / "stack.yaml" for slot in ("iam", "network", "eks", "observability")})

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

    def test_argo_registration_rejects_stale_ssm_before_any_apply(self):
        fixture = r"""
set -euo pipefail
source labs/argocd-local.sh
uat_account=111122223333
uat() {
  local target=nonpci
  case " $* " in *"/pci/"*|*" entity-a-uat-pci "*) target=pci;; esac
  case "$1 $2" in
    'ssm get-parameter')
      if [[ "$4" == */cluster-name ]]; then
        echo "entity-a-uat-$target"
      elif [[ "${STALE:-}" == yes && "$target" == nonpci ]]; then
        echo "https://stale.eks.amazonaws.com"
      else
        echo "https://$target.eks.amazonaws.com"
      fi
      ;;
    'eks describe-cluster')
      jq -n --arg target "$target" '{cluster:{
        arn:("arn:aws:eks:us-east-1:111122223333:cluster/entity-a-uat-" + $target),
        endpoint:("https://" + $target + ".eks.amazonaws.com"),status:"ACTIVE",
        certificateAuthority:{data:"dGVzdA=="},
        resourcesVpcConfig:{endpointPrivateAccess:true,endpointPublicAccess:false}
      }}'
      ;;
    *) return 1;;
  esac
}
uat_management() { cat; }
uat_argocd_local_clusters
"""
        good = subprocess.run(["bash", "-c", fixture], cwd=ROOT, text=True, capture_output=True, check=True)
        secrets = {obj["metadata"]["name"]: obj for obj in json.loads(good.stdout)["items"]}
        self.assertEqual(set(secrets), {"entity-a-uat-pci", "entity-a-uat-nonpci"})
        for tier, namespaces, project, cluster_resources in (
            ("pci", "faturas", "faturas-uat", "true"),
            ("nonpci", "ping,observability", "ping-uat", "false"),
        ):
            obj = secrets[f"entity-a-uat-{tier}"]
            self.assertEqual(obj["metadata"]["labels"]["argocd.argoproj.io/secret-type"], "cluster")
            data = obj["stringData"]
            self.assertEqual((data["namespaces"], data["project"], data["clusterResources"]), (namespaces, project, cluster_resources))
            config = json.loads(data["config"])
            self.assertFalse(config["tlsClientConfig"]["insecure"])
            self.assertEqual(config["awsAuthConfig"]["roleARN"], f"arn:aws:iam::111122223333:role/entity-a-uat-argocd-{tier}")
            self.assertNotIn("bearerToken", config)
        stale = subprocess.run(["bash", "-c", "STALE=yes\n" + fixture], cwd=ROOT, text=True, capture_output=True)
        self.assertNotEqual(stale.returncode, 0)
        self.assertEqual(stale.stdout, "")
        self.assertIn("Bridge diverge", stale.stderr)

    def test_local_argo_owns_workload_destinations(self):
        workload = ROOT / "workflow-plane/argocd/management/uat/workloads"
        projects = {doc["metadata"]["name"]: doc for doc in yaml.safe_load_all((workload / "projects.yaml").read_text())}
        for app, project, target, namespace in (
            ("uat-faturas", "faturas-uat", "entity-a-uat-pci", "faturas"),
            ("uat-faturas-eso", "faturas-uat", "entity-a-uat-pci", "faturas"),
            ("uat-ping", "ping-uat", "entity-a-uat-nonpci", "ping"),
        ):
            with self.subTest(app=app):
                spec = yaml.safe_load((workload / f"{app}.yaml").read_text())["spec"]
                self.assertEqual(spec["project"], project)
                self.assertEqual(spec["destination"], {"name": target, "namespace": namespace})
                expected_server = "PCI_EKS_ENDPOINT" if project == "faturas-uat" else "NONPCI_EKS_ENDPOINT"
                expected_namespaces = ["faturas"] if project == "faturas-uat" else ["ping", "observability"]
                self.assertEqual(projects[project]["spec"]["destinations"], [
                    {"server": expected_server, "namespace": ns} for ns in expected_namespaces
                ])
                self.assertFalse((ROOT / f"workflow-plane/argocd/hub/catalog/spoke-uat/{app}.yaml").exists())
        ping = ROOT / "control-plane/crossplane/lab22/nonpci/composition.yaml"
        objects = yaml.safe_load(ping.read_text())["spec"]["pipeline"][0]["input"]["resources"]
        composed = {item["base"]["kind"]: item["base"]["spec"] for item in objects}
        self.assertEqual(composed["Service"]["type"], "ClusterIP")
        pod = composed["Deployment"]["template"]["spec"]
        self.assertFalse(pod["automountServiceAccountToken"])
        self.assertNotIn("env", pod["containers"][0])

    def test_faturas_reads_bridge_metadata_but_no_password(self):
        root = ROOT / "data-plane/entity-a/domains/faturas/uat/application"
        store, external = yaml.safe_load_all((root / "bridge.yaml").read_text())
        self.assertEqual(store["spec"]["provider"]["aws"]["service"], "ParameterStore")
        items = external["spec"]["data"]
        metadata = {item["secretKey"]: item["remoteRef"]["key"] for item in items}
        self.assertEqual(set(metadata), {"DATABASE_HOST", "DATABASE_PORT", "DATABASE_NAME",
                         "DATABASE_CREDENTIAL_SECRET_ARN", "S3_BUCKET", "AWS_REGION"})
        self.assertTrue(all("/uat/faturas-" in path for path in metadata.values()))
        image = yaml.safe_load((root / "microservice.yaml").read_text())["spec"]["image"]
        self.assertRegex(image, r"^ghcr[.]io/davidferreira21/platform-engineering-poc-app@sha256:[a-f0-9]{64}$")
        pci = ROOT / "control-plane/crossplane/lab22/pci/composition.yaml"
        objects = yaml.safe_load(pci.read_text())["spec"]["pipeline"][0]["input"]["resources"]
        deploy = next(item["base"] for item in objects if item["base"]["kind"] == "Deployment")
        workload = deploy["spec"]["template"]["spec"]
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

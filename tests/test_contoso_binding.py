#!/usr/bin/env python3
"""Exercita o resolve da pipeline sem cluster, Docker ou AWS."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "workflow-plane/argo-workflows/iacstack"


class ContosoBindingTest(unittest.TestCase):
    def test_resolve_binds_canonical_state_and_rejects_other_namespaces(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            checkout = root / "repo"
            checkout.mkdir()
            subprocess.run(["git", "init", "-q", str(checkout)], check=True)
            subprocess.run(["git", "-C", str(checkout), "-c", "user.name=Fixture", "-c",
                            "user.email=fixture@example.invalid", "commit", "--allow-empty",
                            "-qm", "fixture"], check=True)
            for name in ("bin", "platform/profile", "platform/scripts", "platform/common", "platform/platform", "run"):
                (root / name).mkdir(parents=True, exist_ok=True)
            deployed = root / "platform"
            shutil.copyfile(SRC / "resolve-target.py", deployed / "scripts/resolve-target.py")
            account, target = "111122223333", "444455556666"
            common = yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text())
            common["platform"]["aws"]["accountId"] = account
            common["entities"]["contoso-bank"]["environments"]["uat"]["accountId"] = target
            (deployed / "common/common.yaml").write_text(yaml.safe_dump(common))
            (deployed / "platform/platform.json").write_text(json.dumps({
                "accountId": account, "region": "us-east-1",
                "bucket": f"terraformstack-tfstate-{account}-us-east-1",
            }))
            profile = json.loads((SRC / "aws-spoke.json").read_text())
            profile.update(repository=str(checkout), gitOpsRepository=str(checkout))
            (deployed / "profile/aws-spoke.json").write_text(json.dumps(profile))
            script = root / "pipeline.sh"
            s = (SRC / "pipeline.sh").read_text()
            script.write_text(s.replace("/tmp/", f"{root}/run/").replace("/platform/", f"{deployed}/"))
            for name, body in {
                "aws": f"""case " $* " in
*' --query Arn '*) echo 'arn:aws:sts::{target}:assumed-role/TerraformExecution-contoso-bank-uat/test';;
*) echo '{account}';;
esac""",
                "iacstack": """case "$1 $2" in
'intent read') printf '%s' "$INTENT";;
result*) jq -n --arg reason "$5" '{reason:$reason}' > "${RESULT_FILE:?}";;
esac""",
            }.items():
                tool = root / "bin" / name
                tool.write_text("#!/usr/bin/env bash\n" + body + "\n")
                tool.chmod(0o755)

            def run(namespace, entity="contoso-bank", environment="uat"):
                intent = {"intent": {
                    "stack": "contoso-bank-uat-network", "namespace": namespace,
                    "inputs": {"entity": entity, "environment": environment},
                    "sourceRef": {"repository": str(checkout),
                                  "path": "foundation/stacks/network", "version": "latest"},
                    "revisionAnnotation": "",
                }}
                result = root / "run/execution-result"
                subprocess.run(["bash", str(script), "resolve"], check=True, capture_output=True,
                               env={**os.environ, "WORKFLOW": "fake", "INTENT": json.dumps(intent),
                                    "RESULT_FILE": str(result), "PATH": f"{root}/bin:{os.environ['PATH']}"})
                out = root / "run/execution-context" if (root / "run/allowed").read_text().strip() == "true" else result
                return json.loads(out.read_text())

            account_id = yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text())[
                "entities"]["contoso-bank"]["environments"]["uat"]["accountId"]
            client_policy = json.loads((ROOT / "foundation/iam/executor/uat-client-policy.json").read_text())
            self.assertEqual(client_policy["Statement"][0]["Resource"],
                             f"arn:aws:iam::{account_id}:role/TerraformExecution-contoso-bank-uat")
            execution_trust = json.loads((ROOT / "foundation/iam/executor/target-trust.json").read_text())
            self.assertEqual(execution_trust["Statement"][0]["Condition"]["ArnEquals"]["aws:PrincipalArn"],
                             f"arn:aws:iam::{account_id}:role/TerraformClient")

            actual = run("contoso-bank-uat")
            self.assertEqual(actual["backend"]["key"], "backend/contoso-bank/uat/network/terraform.tfstate")
            self.assertEqual(actual["context"], {"entity": "contoso-bank", "environment": "uat"})
            self.assertEqual(actual["variables"]["entity"], "contoso-bank")
            self.assertEqual(actual["variables"]["execution_role_arn"],
                             f"arn:aws:iam::{target}:role/TerraformExecution-contoso-bank-uat")
            binding_input = {k: v for k, v in actual.items() if k not in {"revision", "binding"}}
            expected_hash = hashlib.sha256(json.dumps(binding_input, sort_keys=True,
                                                      separators=(",", ":")).encode()).hexdigest()
            self.assertEqual(actual["binding"], expected_hash)
            for namespace, entity, environment in (
                ("platform-system", "contoso-bank", "uat"),
                ("contoso-bank-prd", "contoso-bank", "prod"),
                ("contoso-bank-uat", "unregistered-bank", "uat"),
            ):
                self.assertEqual(run(namespace, entity, environment)["reason"], "ContextNotAllowed")

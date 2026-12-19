"""Trusted domain-slot transport only; no AWS, Kubernetes or Terraform calls."""
import copy
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
WFS = ROOT / "workflow-plane/argo-workflows/iacstack"
MODULE = importlib.util.spec_from_file_location("resolve_target", WFS / "resolve-target.py")
resolver = importlib.util.module_from_spec(MODULE)
MODULE.loader.exec_module(resolver)
PLATFORM_ACCOUNT = "111122223333"
TARGET_ACCOUNT = "444455556666"


def registry():
    common = yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text())
    common["platform"]["aws"]["accountId"] = PLATFORM_ACCOUNT
    common["entities"]["contoso-bank"]["environments"]["uat"]["accountId"] = TARGET_ACCOUNT
    platform = {"accountId": PLATFORM_ACCOUNT, "region": "us-east-1",
                "bucket": f"terraformstack-tfstate-{PLATFORM_ACCOUNT}-us-east-1"}
    profile = json.loads((WFS / "aws-spoke.json").read_text())
    return common, platform, profile


def slot_intent(profile, domain="faturas", part="pci", kind="object-storage",
                reference="default", revision="a" * 40):
    scope = ("contoso-bank", "uat", domain, part, kind, reference)
    slot = "--".join(scope)
    profile["domainStacks"][slot] = dict(kind=kind, domain=domain, part=part, reference=reference,
                                        enabled=True, sourceRevision=revision)
    return {
        "stack": slot, "namespace": profile["stackNamespace"],
        "inputs": {**profile["context"], "domain": domain, "part": part, "reference": reference},
        "sourceRef": {"repository": profile["repository"], "path": f"foundation/stacks/domain-{kind}",
                      "version": "latest"},
        "revisionAnnotation": "",
    }, scope


def fixture_policies():
    return {"profiles": {"domain-object-storage": ["common", "domain_object_storage", "domain_bridge"],
                         "domain-database": ["common", "domain_database", "domain_bridge"]}}


class DomainRouteTest(unittest.TestCase):
    def test_tuple_separates_state_bridge_role_and_terraform_context(self):
        common, platform, profile = registry()
        seen = {name: set() for name in ("key", "bridge", "role")}
        for domain in ("faturas", "compras"):
            for part in ("pci", "non-pci"):
                for kind in ("object-storage", "database"):
                    for ref in ("default", "dedicado"):
                        i, scope = slot_intent(profile, domain, part, kind, ref)
                        out = resolver.resolve_domain(common, platform, profile, fixture_policies(), i)
                        identity = f"contoso-bank/uat/domains/{domain}/{part}/{kind}/{ref}"
                        backend = out["backend"]
                        self.assertEqual(backend["key"], f"backend/{identity}/terraform.tfstate")
                        self.assertEqual(backend["workspace_key_prefix"], f"backend/{identity}/workspaces")
                        self.assertTrue(backend["encrypt"] and backend["use_lockfile"])
                        self.assertEqual(out["bridgePrefix"], f"/platform/{identity}")
                        self.assertEqual(out["variables"]["entity"], "contoso-bank")
                        self.assertEqual(out["variables"]["domain"], domain)
                        self.assertEqual(out["variables"]["part"], part)
                        self.assertEqual(out["variables"]["reference"], ref)
                        self.assertEqual(out["context"], i["inputs"])
                        digest = hashlib.sha256(json.dumps(scope, separators=(",", ":")).encode()).hexdigest()[:32]
                        self.assertEqual(out["target"]["roleArn"], f"arn:aws:iam::{TARGET_ACCOUNT}:role/TerraformDomain-{digest}")
                        for label, value in (("key", backend["key"]), ("bridge", out["bridgePrefix"]),
                                             ("role", out["target"]["roleArn"])):
                            self.assertNotIn(value, seen[label])
                            seen[label].add(value)
        legacy = resolver.resolve(common, platform, "contoso-bank", "uat", "object-storage",
                                  "contoso-bank", "contoso-bank-uat")
        self.assertEqual(legacy["backend"]["key"], "backend/contoso-bank/uat/object-storage/terraform.tfstate")
        self.assertEqual(legacy["target"]["roleArn"], f"arn:aws:iam::{TARGET_ACCOUNT}:role/TerraformExecution-contoso-bank-uat")

    def test_blocks_missing_opt_in_policy_bad_source_and_context(self):
        common, platform, profile = registry()
        self.assertEqual(profile["domainStacks"], {})
        policies = fixture_policies()
        i, _ = slot_intent(profile)

        def deny(edit):
            p, req, pol = copy.deepcopy((profile, i, policies))
            edit(p, req, pol)
            with self.assertRaises((KeyError, TypeError, ValueError)):
                resolver.resolve_domain(common, platform, p, pol, req)

        for edit in (
            lambda p, _, __: p["domainStacks"].clear(),
            lambda p, r, _: p["domainStacks"][r["stack"]].update(enabled=False),
            lambda p, r, _: p["domainStacks"][r["stack"]].update(domain="infra/../compras"),
            lambda p, r, _: p["domainStacks"][r["stack"]].update(part="all"),
            lambda p, r, _: p["domainStacks"][r["stack"]].update(backend="untrusted"),
            lambda p, r, _: p["domainStacks"][r["stack"]].update(sourceRevision="main"),
            lambda p, r, _: p["stacks"].update({r["stack"]: {}}),
            lambda _, r, __: r["inputs"].update(domain="compras"),
            lambda _, r, __: r["inputs"].update(part="non-pci"),
            lambda _, r, __: r["inputs"].update(reference="test"),
            lambda _, r, __: r["inputs"].update(account_id="000000000000"),
            lambda _, r, __: r["inputs"].update(entity="unregistered-bank"),
            lambda _, r, __: r["sourceRef"].update(path="foundation/stacks/object-storage"),
            lambda _, r, __: r["sourceRef"].update(version="my-branch"),
            lambda _, r, __: r["sourceRef"].update(version="b" * 40),
            lambda _, r, __: r["sourceRef"].update(repository="https://example.invalid/different.git"),
            lambda _, r, __: r.update(namespace="contoso-bank-prd"),
            lambda _, r, __: r.update(stack="contoso-bank-uat-object-storage"),
            lambda _, __, pol: pol["profiles"].clear(),
        ):
            deny(edit)

    def test_configured_slot_cannot_exceed_dns_label_limit(self):
        common, platform, profile = registry()
        request, _ = slot_intent(profile, reference="a" * 36)
        self.assertGreater(len(request["stack"]), 63)
        with self.assertRaisesRegex(ValueError, "Identidade do slot"):
            resolver.resolve_domain(common, platform, profile, fixture_policies(), request)

    @unittest.skipUnless(shutil.which("jq") and shutil.which("git"), "jq and git required for transport test")
    def test_pipeline_pins_reviewed_commit_and_rejects_before_aws(self):
        common, platform, profile = registry()
        shipped_profile = copy.deepcopy(profile)
        self.assertEqual(shipped_profile["domainStacks"], {})
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for p in ("repo", "bin", "run", "platform/common", "platform/platform",
                      "platform/scripts", "platform/profile", "platform/policy"):
                (root / p).mkdir(parents=True)
            source = root / "repo"
            subprocess.run(["git", "init", "-q", str(source)], check=True)

            config = source / "foundation/config/contoso-bank/uat"
            (config / "domains").mkdir(parents=True)
            env_flags = {"entity": "contoso-bank", "environment": "uat",
                         "core": {"eksManagement": True, "eksPci": True, "eksNonPci": True}}
            eks_flags = {"eks": {"clusters": {"pci": True, "nonPci": True}}}
            domain_flags = {"objectStorage": {"pci": True, "nonPci": True},
                            "database": {"pci": True, "nonPci": True}}
            env_file = config / "environment.yaml"
            eks_file = config / "eks.yaml"
            eks_base = source / "foundation/config/eks.yaml"
            eks_entity = config.parent / "eks.yaml"
            eks_base.write_text(yaml.safe_dump({"eks": {"clusters": {"pci": False, "nonPci": True}}}))
            eks_entity.write_text(yaml.safe_dump({"eks": {"clusters": {"pci": False}}}))
            domain_file = config / "domains/faturas.yaml"
            env_file.write_text(yaml.safe_dump(env_flags))
            eks_file.write_text(yaml.safe_dump(eks_flags))
            domain_file.write_text(yaml.safe_dump(domain_flags))

            def commit(message):
                subprocess.run(["git", "-C", str(source), "add", "foundation/config"], check=True)
                subprocess.run(["git", "-C", str(source), "-c", "user.name=Fixture", "-c",
                                "user.email=fixture@example.invalid", "commit", "--allow-empty", "-qm", message], check=True)
                return subprocess.check_output(["git", "-C", str(source), "rev-parse", "HEAD"], text=True).strip()

            trusted = commit("trusted")
            eks_file.unlink()
            eks_entity.write_text(yaml.safe_dump({"eks": {"clusters": {"pci": True}}}))
            entity_override = commit("entity overrides PCI, baseline preserves Non-PCI")
            eks_entity.write_text(yaml.safe_dump({"eks": {"clusters": {"pci": False}}}))
            eks_file.write_text(yaml.safe_dump(eks_flags))
            domain_flags["objectStorage"]["pci"] = False
            domain_file.write_text(yaml.safe_dump(domain_flags))
            disabled = commit("bucket disabled")
            domain_flags["objectStorage"]["pci"] = True
            domain_file.write_text(yaml.safe_dump(domain_flags))
            env_flags["core"]["eksPci"] = False
            eks_flags["eks"]["clusters"]["pci"] = False
            env_file.write_text(yaml.safe_dump(env_flags))
            eks_file.write_text(yaml.safe_dump(eks_flags))
            part_disabled = commit("part disabled")
            env_flags["core"]["eksPci"] = True
            env_file.write_text(yaml.safe_dump(env_flags))
            contradictory = commit("registry/EKS mismatch")
            eks_flags["eks"]["clusters"]["pci"] = True
            eks_file.write_text(yaml.safe_dump(eks_flags))
            domain_flags["objectStorage"]["pci"] = "true"
            domain_file.write_text(yaml.safe_dump(domain_flags))
            malformed = commit("quoted boolean")
            domain_file.unlink()
            missing = commit("no flags")
            domain_file.symlink_to("../environment.yaml")
            symlink = commit("flags must not be symlinks")
            profile.update(repository=str(source), gitOpsRepository=str(source))
            req, _ = slot_intent(profile, revision=trusted)
            req["revisionAnnotation"] = disabled
            role = resolver.resolve_domain(common, platform, profile, fixture_policies(), req)["target"]["roleArn"].split("/")[-1]
            mounted = root / "platform"
            (mounted / "common/common.yaml").write_text(yaml.safe_dump(common))
            (mounted / "platform/platform.json").write_text(json.dumps(platform))
            (mounted / "policy/profiles.yaml").write_text(yaml.safe_dump(fixture_policies()))
            shutil.copyfile(WFS / "resolve-target.py", mounted / "scripts/resolve-target.py")
            script = root / "pipeline.sh"
            # Rewrite the two mounted path prefixes once; the temporary host path
            # can itself contain /tmp without being replaced a second time.
            script.write_text((WFS / "pipeline.sh").read_text()
                              .replace("/tmp/", "TMP_MARKER/")
                              .replace("/platform/", f"{mounted}/")
                              .replace("TMP_MARKER/", f"{root}/run/"))
            commands = {
                "aws": f"""printf 'called\\n' >> "$AWS_CALLS"
case " $* " in
*' --query Arn '*) echo 'arn:aws:sts::{TARGET_ACCOUNT}:assumed-role/{role}/test';;
*) echo '{PLATFORM_ACCOUNT}';;
esac""",
                "iacstack": """case "$1 $2" in
'intent read') printf '%s' "$INTENT";;
result*) jq -n --arg reason "$5" '{reason:$reason}' > "$RESULT_FILE";;
esac""",
            }
            for command, body in commands.items():
                executable = root / "bin" / command
                executable.write_text("#!/usr/bin/env bash\n" + body + "\n")
                executable.chmod(0o755)
            result = root / "run/execution-result"
            calls = root / "aws-calls"

            def run(registered, inputs):
                (mounted / "profile/aws-spoke.json").write_text(json.dumps(registered))
                calls.write_text("")
                subprocess.run(["bash", str(script), "resolve"], check=True, capture_output=True, text=True,
                               env={**os.environ, "WORKFLOW": "fixture", "INTENT": json.dumps({"intent": inputs}),
                                    "RESULT_FILE": str(result), "AWS_CALLS": str(calls),
                                    "PATH": f"{root}/bin:{os.environ['PATH']}"})
                allowed = (root / "run/allowed").read_text() == "true\n"
                path = root / "run/execution-context" if allowed else result
                return allowed, json.loads(path.read_text()), calls.read_text()

            enabled, resolved, aws = run(profile, req)
            self.assertTrue(enabled and aws)
            self.assertEqual(resolved["revision"], trusted)
            self.assertNotIn("trustedRevision", resolved)
            revised = copy.deepcopy(profile)
            revised["domainStacks"][req["stack"]]["sourceRevision"] = entity_override
            enabled, resolved, aws = run(revised, req)
            self.assertTrue(enabled and aws)
            self.assertEqual(resolved["revision"], entity_override)
            for setup, attempt in (
                (shipped_profile, req),
                (profile, {**req, "inputs": {**req["inputs"], "part": "non-pci"}}),
            ):
                enabled, result_data, aws = run(setup, attempt)
                self.assertFalse(enabled or aws)
                self.assertEqual(result_data["reason"], "DomainSlotNotAllowed")

            for revision in (disabled, part_disabled, contradictory, malformed, missing, symlink):
                revised = copy.deepcopy(profile)
                revised["domainStacks"][req["stack"]]["sourceRevision"] = revision
                enabled, result_data, aws = run(revised, req)
                self.assertFalse(enabled or aws)
                self.assertEqual(result_data["reason"], "DomainFlagsNotAllowed")

            # Disabling bucket must not disable a separately enabled database lane.
            database, _ = slot_intent(profile, kind="database", revision=disabled)
            enabled, result_data, aws = run(profile, database)
            # AWS was consulted with a different dedicated role from storage.
            self.assertFalse(enabled)
            self.assertTrue(aws)
            self.assertEqual(result_data["reason"], "TargetIdentityMismatch")


if __name__ == "__main__":
    unittest.main()

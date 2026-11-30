#!/usr/bin/env python3
"""Exercita resolução Git e autorização no runner usado pelo Workflow."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
PIPELINE = ROOT / "workflow-plane/argo-workflows/iacstack"
RUNNER = os.environ.get("IACSTACK_RUNNER", "iacstack-runner:local")
REPOSITORY = "file:///fixture/source"


class IaCStackResolutionTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.fixture = Path(tmp.name)
        self.source = self.fixture / "source"
        self.source.mkdir()
        self.git("init", "--quiet", "--initial-branch=main")
        self.git("commit", "--quiet", "--allow-empty", "-m", "Primeira revisão")
        self.first = self.git("rev-parse", "HEAD")
        self.git("tag", "-a", "v1.0.0", "-m", "Revisão anotada")
        self.git("commit", "--quiet", "--allow-empty", "-m", "Segunda revisão")
        self.head = self.git("rev-parse", "HEAD")
        self.profile = json.loads((PIPELINE / "simulator.json").read_text())
        self.profile.update(repository=REPOSITORY, gitOpsRepository=REPOSITORY)
        self.platform = self.fixture / "platform.json"
        self.platform.write_text(json.dumps({"accountId":"111122223333", "region":"us-east-1", "bucket":"terraformstack-tfstate-111122223333-us-east-1"}))
        self.common = self.fixture / "common.yaml"
        common = yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text())
        common["platform"]["aws"]["accountId"] = "111122223333"
        self.common.write_text(yaml.safe_dump(common))
        self.bin = self.fixture / "bin"
        self.bin.mkdir()
        aws = self.bin / "aws"
        aws.write_text('#!/bin/sh\nprintf "111122223333\\n"\n')
        aws.chmod(0o755)

    def git(self, *args):
        return subprocess.check_output([
            "git", "-C", str(self.source), "-c", "user.name=Simulator",
            "-c", "user.email=simulator@example.invalid", *args,
        ], text=True).strip()

    def request(self, *, version="latest", annotation="", inputs=None, operation="apply", **controls):
        return {
            "workflow": "fixture",
            "intentHash": "a" * 64,
            "intent": {
                "stack": "simulator-network",
                "namespace": self.profile["stackNamespace"],
                "uid": "fixture-stack",
                "generation": 1,
                "deleting": False,
                "operation": operation,
                "sourceRef": {"repository": REPOSITORY, "path": self.profile["path"], "version": version},
                "revisionAnnotation": annotation,
                "inputs": self.profile["context"] if inputs is None else inputs,
            },
            **controls,
        }

    def resolve(self, **intent):
        profile = self.fixture / "simulator.json"
        profile.write_text(json.dumps(self.profile))
        request = self.request(**intent)
        output = subprocess.check_output([
            "docker", "run", "--rm", "--network=none", "--user", f"{os.getuid()}:{os.getgid()}",
            "-v", f"{self.fixture}:/fixture:ro",
            "-v", f"{profile}:/platform/profile/simulator.json:ro",
            "-v", f"{PIPELINE / 'aws-spoke.json'}:/platform/profile/aws-spoke.json:ro",
            "-v", f"{PIPELINE / 'pipeline.sh'}:/pipeline.sh:ro",
            "-v", f"{PIPELINE / 'resolve-target.py'}:/platform/scripts/resolve-target.py:ro",
            "-v", f"{self.common}:/platform/common/common.yaml:ro",
            "-v", f"{self.platform}:/platform/platform/platform.json:ro",
            "-e", f"INTENT={json.dumps(request)}", "-e", "WORKFLOW=fixture", RUNNER,
            "-ec", 'export PATH=/fixture/bin:$PATH; bash /pipeline.sh resolve; if grep -qx true /tmp/allowed; then '
            'cat /tmp/execution-context; else cat /tmp/execution-result; fi',
        ], text=True)
        return json.loads(output)

    def test_branch_tag_commit_and_gitops_resolution(self):
        for version, annotation, expected in (
            ("refs/heads/main", self.first, self.head),
            ("v1.0.0", self.head, self.first),
            (self.first, "", self.first),
            ("latest", self.first, self.first),
            ("latest", "", self.head),
        ):
            with self.subTest(version=version, annotation=annotation):
                self.assertEqual(self.resolve(version=version, annotation=annotation)["revision"], expected)

    def test_external_source_uses_its_own_head(self):
        self.profile["gitOpsRepository"] = "https://example.invalid/gitops.git"
        self.assertEqual(self.resolve(annotation="invalid-external-sha")["revision"], self.head)

    def test_pin_and_destination_binding(self):
        resolved = self.resolve(annotation=self.first)
        pinned = self.resolve(annotation=self.head, pinnedReference=self.first, binding=resolved["binding"])
        self.assertEqual(pinned["revision"], self.first)
        self.assertEqual(pinned["binding"], resolved["binding"])

        self.profile["iac"] = "tofu"
        self.assertEqual(self.resolve(binding=resolved["binding"])["reason"], "BindingChanged")

    def test_s3_backend_and_distinct_keys(self):
        resolved = self.resolve(annotation=self.first)
        self.assertEqual(resolved["backend"]["key"], "backend/simulator/network/terraform.tfstate")
        self.assertEqual(resolved["backend"]["bucket"], "terraformstack-tfstate-111122223333-us-east-1")
        self.assertTrue(resolved["backend"]["use_lockfile"])
        self.assertTrue(resolved["backend"]["encrypt"])

    def test_rejects_unapproved_context_and_gitops_annotation(self):
        self.assertEqual(self.resolve(inputs={"environment": "other"})["reason"], "ContextNotAllowed")
        self.assertEqual(self.resolve(annotation="HEAD")["reason"], "InvalidGitOpsRevision")

    def test_authorization_uses_the_saved_plan_without_a_manual_hash(self):
        token = "b" * 64
        context = json.dumps({"path": "network", "iac": "terraform", "backend": {"region": "us-east-1"}})
        cases = (
            ("RequireApproval", "Approve", "apply", None),
            ("RequireApproval", "Approve", "destroy", None),
            ("RequireApproval", "Reject", "apply", "ApprovalRejected"),
            ("AutoApply", "Reject", "apply", None),
            ("Deny", "Reject", "apply", "PolicyDenied"),
            ("NoChanges", "Reject", "apply", "PlanNoChanges"),
        )
        for decision, approval, operation, blocked_reason in cases:
            with self.subTest(decision=decision, approval=approval, operation=operation):
                intent = self.request(operation=operation)
                output = subprocess.check_output([
                    "docker", "run", "--rm", "--network=none",
                    "-v", f"{PIPELINE / 'pipeline.sh'}:/pipeline.sh:ro",
                    "-e", f"INTENT={json.dumps(intent)}", "-e", "WORKFLOW=fixture",
                    "-e", f"EXECUTION_CONTEXT={context}", "-e", f"PLAN_HASH={token}",
                    "-e", f"DECISION={decision}", "-e", f"APPROVAL={approval}", RUNNER,
                    "-ec", "bash /pipeline.sh authorize; "
                    "jq -cn --rawfile request /tmp/authorization-request "
                    "--rawfile result /tmp/execution-result '{request:$request,result:$result}'",
                ], text=True)
                envelopes = json.loads(output)
                if blocked_reason is not None:
                    self.assertEqual(envelopes["request"], "")
                    self.assertEqual(json.loads(envelopes["result"])["reason"], blocked_reason)
                else:
                    self.assertEqual(envelopes["result"], "")
                    self.assertEqual(json.loads(envelopes["request"]), {
                        "workflow": intent["workflow"], "intentHash": intent["intentHash"], "token": token,
                    })


if __name__ == "__main__":
    unittest.main()

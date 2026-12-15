#!/usr/bin/env python3
"""Origens GitOps e workflows legados devem encerrar antes da troca de namespace."""
import json
import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ContosoCutoverTest(unittest.TestCase):
    def check(self, stacks=(), applications=(), workflows=(), missing=None):
        fixture = r"""
source labs/hub.sh
hub() {
  case "$4" in
    iacstacks) test "$MISSING" != stacks && printf '%s' "$STACKS";;
    applications) test "$MISSING" != applications && printf '%s' "$APPS";;
    workflows) test "$MISSING" != workflows && printf '%s' "$WORKFLOWS";;
    *) return 1;;
  esac
}
hub_check_contoso_cutover
"""
        return subprocess.run(
            ["bash", "-c", fixture], cwd=ROOT, text=True, capture_output=True, env={
                **os.environ, "MISSING": missing or "", "STACKS": json.dumps({"items": stacks}),
                "APPS": json.dumps({"items": applications}), "WORKFLOWS": json.dumps({"items": workflows}),
            },
        )

    def workflow(self, namespace, phase="Running"):
        return {"metadata": {"name": "entity-a-uat-network-123", "labels": {
            "iacstack.io/stack-name": "entity-a-uat-network",
        }}, "status": {"phase": phase}, "spec": {"arguments": {"parameters": [
            {"name": "intent", "value": json.dumps({"intent": {"namespace": namespace}})},
        ]}}}

    def test_old_stack_or_application_blocks_even_without_workflow(self):
        self.assertNotEqual(self.check(stacks=[{"metadata": {"name": "entity-a-uat-iam"}}]).returncode, 0)
        app = {"metadata": {"name": "entity-a-uat-network"},
               "spec": {"destination": {"namespace": "platform-system"}}}
        self.assertNotEqual(self.check(applications=[app]).returncode, 0)
        app["spec"]["destination"]["namespace"] = "contoso-bank-uat"
        self.assertEqual(self.check(applications=[app]).returncode, 0)

    def test_terminal_legacy_and_current_workflows_are_not_blocked(self):
        self.assertNotEqual(self.check(workflows=[self.workflow("platform-system")]).returncode, 0)
        self.assertEqual(self.check(workflows=[self.workflow("platform-system", "Succeeded")]).returncode, 0)
        self.assertEqual(self.check(workflows=[self.workflow("contoso-bank-uat")]).returncode, 0)
        workflow = self.workflow("platform-system")
        workflow["spec"]["arguments"]["parameters"][0]["value"] = "malformed"
        self.assertNotEqual(self.check(workflows=[workflow]).returncode, 0)

    def test_inventory_failures_are_not_treated_as_empty(self):
        for inventory in ("stacks", "applications", "workflows"):
            with self.subTest(inventory=inventory):
                self.assertNotEqual(self.check(missing=inventory).returncode, 0)

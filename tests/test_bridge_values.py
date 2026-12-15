#!/usr/bin/env python3
"""Compara SSM e ESO num fixture local, sem consultar AWS ou Kubernetes."""
import base64
import json
import os
from pathlib import Path
import subprocess
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
BRIDGE = ROOT / "workflow-plane/argocd/management/uat"
METADATA = {
    doc["metadata"]["name"]: {
        field["secretKey"]: field["remoteRef"]["key"] for field in doc["spec"]["data"]
    }
    for file in [BRIDGE / "bridge/vpc.yaml", *sorted((BRIDGE / "domain-bridge").glob("*/external-secret.yaml"))]
    for doc in yaml.safe_load_all(file.read_text()) if doc["kind"] == "ExternalSecret"
}
FIXTURE = r"""
set -euo pipefail
source labs/bridge-values.sh
uat() {
  [[ "$1 $2 $3" == "ssm get-parameters --names" ]]
  shift 3
  local path
  for path in $(jq -r '.Parameters[].Name' <<<"$FIXTURE_SSM"); do
    [[ " $* " == *" $path "* ]] || return 1
  done
  [[ "$*" == *"--no-with-decryption --output json" ]] || return 1
  printf '%s\n' "$FIXTURE_SSM"
}
uat_management() {
  [[ "$1 $2 $3 $4 $5 $6" == "-n external-secrets get secret $FIXTURE_NAME -o" ]] || return 1
  local field
  for field in $(jq -r 'keys[]' <<<"$FIXTURE_K8S"); do
    [[ "$7" == *"index .data \"$field\""* ]] || return 1
  done
  [[ "$7" != *"password"* ]] || return 1
  printf '%s\n' "$FIXTURE_K8S"
}
uat_bridge_check_metadata "$DESTINATION"
"""


class BridgeValuesTest(unittest.TestCase):
    def check(self, secret, *, dest=None, change=None, missing=None, wrong_type=None):
        fields = METADATA[secret]
        values = {key: f"fixture-value-{position}" for position, key in enumerate(fields)}
        materialized = {
            key: base64.b64encode((value if key != change else "stale-fixture").encode()).decode()
            for key, value in values.items() if key != missing
        }
        params = [
            {"Name": path, "Value": values[key], "Type": "SecureString" if key == wrong_type else "String"}
            for key, path in reversed(tuple(fields.items()))
        ]
        result = subprocess.run(
            ["bash", "-c", FIXTURE], cwd=ROOT, capture_output=True, text=True,
            env={**os.environ, "FIXTURE_NAME": secret, "DESTINATION": dest or secret,
                 "FIXTURE_SSM": json.dumps({"Parameters": params, "InvalidParameters": []}),
                 "FIXTURE_K8S": json.dumps(materialized)},
        )
        output = result.stdout + result.stderr
        self.assertNotIn("fixture-value", output)
        self.assertNotIn("stale-fixture", output)
        for encoded in materialized.values():
            self.assertNotIn(encoded, output)
        return result

    def test_compares_exact_allowlisted_fields_against_the_manifests(self):
        self.assertEqual(set(METADATA), {"uat-vpc", "uat-iam", "uat-eks", "faturas-s3", "faturas-database"})
        for secret, fields in METADATA.items():
            with self.subTest(secret=secret):
                result = self.check(secret)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f"{len(fields)} campos de metadados conferidos.", result.stdout)

    def test_reports_mismatch_or_missing_field_without_values(self):
        for fixture in ({"change": "pci-cluster-endpoint"}, {"missing": "pci-cluster-endpoint"}):
            with self.subTest(fixture=fixture):
                result = self.check("uat-eks", **fixture)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("faltando ou divergente: pci-cluster-endpoint", result.stderr)

    def test_refuses_unexpected_secret_and_non_string_ssm_type(self):
        self.assertNotEqual(self.check("uat-vpc", dest="unrelated").returncode, 0)
        self.assertNotEqual(self.check("faturas-database", wrong_type="host").returncode, 0)

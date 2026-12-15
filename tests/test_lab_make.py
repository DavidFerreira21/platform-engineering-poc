"""Protege a trilha de instalação sem chamar AWS ou Kubernetes."""
from pathlib import Path
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]


def make(*args):
    return subprocess.run(["make", "--no-print-directory", *args], cwd=ROOT,
                          check=True, capture_output=True, text=True).stdout


class LabMakeTest(unittest.TestCase):
    def test_hub_uat_and_acceptance_order(self):
        self.assertEqual(make("-n", "up").splitlines(), [
            "python3 labs/run_steps.py 01 03 04 05",
        ])
        self.assertEqual(make("-n", "all").splitlines(), [
            "python3 labs/run_steps.py 01 03 04 05",
            "python3 labs/run_steps.py 13 14 15 16 17",
        ])
        self.assertEqual(make("-n", "up-acceptance").splitlines(), [
            "python3 labs/run_steps.py 01 02 03 04 05 06",
        ])

    def test_no_crossplane_in_bootstrap_or_active_steps(self):
        self.assertNotIn("crossplane", make("show-steps").lower())
        self.assertNotIn("crossplane", (ROOT /
            "workflow-plane/argocd/hub/bootstrap/namespaces.yaml").read_text().lower())
        for target in ("up-07", "up-08"):
            result = subprocess.run(["make", "-n", target], cwd=ROOT,
                                    capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)

    def test_optional_argo_ui_and_syntax_validation(self):
        self.assertEqual(make("-n", "argo-ui").strip(), "python3 labs/run_steps.py argo-ui")
        make("check-labs")


if __name__ == "__main__":
    unittest.main()

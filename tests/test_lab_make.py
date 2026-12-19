"""Protege a trilha de instalação sem chamar AWS ou Kubernetes."""
from pathlib import Path
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]


def make(*args):
    return subprocess.run(["make", "--no-print-directory", *args], cwd=ROOT,
                          check=True, capture_output=True, text=True).stdout


class LabMakeTest(unittest.TestCase):
    def test_hub_and_uat_installation_order(self):
        self.assertEqual(make("-n", "up").splitlines(), [
            "python3 labs/run_steps.py 01 02 03 04",
        ])
        self.assertEqual(make("-n", "all").splitlines(), [
            "bash labs/check-faturas-image.sh",
            "python3 labs/run_steps.py 01 02 03 04",
            "python3 labs/run_steps.py argo-ui",
            "python3 labs/run_steps.py 13 14 15 16 17",
            "python3 labs/run_steps.py 20 21",
            "python3 labs/run_steps.py 22",
            "python3 labs/run_steps.py 26a 26b 26c",
        ])

    def test_spoke_browser_exposure_is_explicit_and_kept_out_of_make_all(self):
        self.assertEqual(make("-n", "apps-ui").strip(), "python3 labs/run_steps.py apps-ui")
        self.assertNotIn("apps-ui", make("-n", "all"))

    def test_domain_offers_and_faturas_can_run_separately(self):
        self.assertEqual(make("-n", "app-infra").strip(), "python3 labs/run_steps.py 20 21")
        self.assertEqual(make("-n", "faturas").strip(), "python3 labs/run_steps.py 22")

    def test_helm_runs_through_argocd_and_crossplane_is_not_in_active_recipe(self):
        steps = make("show-steps")
        self.assertEqual(steps.count("uat_helm_guard "), 2)
        self.assertNotIn("helm install", steps)
        self.assertNotIn("uat_crossplane_", steps)
        self.assertNotIn("crossplane", steps.split("# Etapa 22")[0].lower())
        self.assertNotIn("crossplane", (ROOT /
            "workflow-plane/argocd/hub/bootstrap/namespaces.yaml").read_text().lower())
        for target in ("up-05", "up-06", "up-07", "up-08", "up-acceptance"):
            result = subprocess.run(["make", "-n", target], cwd=ROOT,
                                    capture_output=True, text=True)
            self.assertNotEqual(result.returncode, 0)

    def test_observability_runs_with_all_and_can_be_retried(self):
        self.assertEqual(make("-n", "observability-uat").strip(),
                         "python3 labs/run_steps.py 26a 26b 26c")
        self.assertEqual(make("-n", "all").splitlines()[-1],
                         make("-n", "observability-uat").strip())
        for step in ("26a", "26b", "26c"):
            self.assertEqual(make("-n", f"up-{step}").strip(), f"python3 labs/run_steps.py {step}")
        steps = make("show-steps").split("# Etapa 26a")[1]
        self.assertLess(steps.index("uat_wait entity-a-uat-observability"), steps.index("obs_hub_backend uat-loki"))
        self.assertLess(steps.index("obs_hub_backend uat-tempo"), steps.index("obs_apply_local gateway"))
        self.assertIn("uat_management -n observability rollout status deployment/otel-argo-metrics", steps)
        for command in ("uat_management", "uat_workload_kubectl nonpci", "uat_workload_kubectl pci"):
            self.assertIn(f"{command} -n observability rollout status daemonset/otel-collector", steps)
        self.assertLess(steps.index("obs_apply_local pci-runtime"), steps.index("obs_apply_local pci-collector"))

    def test_argo_ui_and_syntax_validation(self):
        self.assertEqual(make("-n", "argo-ui").strip(), "python3 labs/run_steps.py argo-ui")
        make("check-labs")
        steps = make("show-steps")
        for guide in ("01-platform-management-cluster.md", "02-argo-workflows.md",
                      "03-iacstack-crd.md", "04-iacstack-runtime.md"):
            self.assertIn(guide, steps)
        ui = steps.index("apoio/argo-workflows-alb.md")
        self.assertLess(steps.index("# Etapa 04"), ui)
        self.assertLess(ui, steps.index("# Etapa 13"))
        self.assertNotIn("apoio/spoke-apps-alb.md", steps)


if __name__ == "__main__":
    unittest.main()

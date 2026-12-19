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
        self.assertLess(steps.index("uat_wait contoso-bank-uat-observability"), steps.index("obs_hub_backend uat-loki"))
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

    def test_gateway_baseline_is_ordered_in_lab_16_without_exposure(self):
        steps = subprocess.run(
            ["python3", "labs/run_steps.py", "--show", "16"], cwd=ROOT,
            check=True, capture_output=True, text=True,
        ).stdout
        self.assertLess(steps.index("uat_argocd_local_clusters"), steps.index("uat_gateway_install management"))
        self.assertLess(steps.index("uat_gateway_install management"), steps.index("uat_gateway_install pci"))
        self.assertLess(steps.index("uat_gateway_install pci"), steps.index("uat_gateway_install nonpci"))
        self.assertNotIn("apps-ui", steps)
        baseline = (ROOT / "labs/uat-gateway-baseline.sh").read_text()
        self.assertEqual(baseline.count("gateway_kubectl apply -f"), 1)
        self.assertIn("gateway_kubectl apply -f observability-plane/gateway/eks-auto-alb.yaml", baseline)
        self.assertNotIn("delete ", baseline)

    def test_gateway_baseline_preserves_existing_crd_owner(self):
        script = r"""
            set -euo pipefail
            source labs/uat-gateway-baseline.sh
            uat_account=123456789012
            uat() {
                case "$2" in
                    describe-cluster)
                        jq -n --arg mode "$MODE" '{
                          cluster:{
                            arn:"arn:aws:eks:us-east-1:123456789012:cluster/contoso-bank-uat-management",
                            status:"ACTIVE",
                            kubernetesNetworkConfig:{elasticLoadBalancing:{
                              enabled:true,gatewayApi:{crds:{managed:($mode|fromjson)}}}}
                            }
                        }'
                        ;;
                    update-cluster-config) echo "update: $*" >&2; echo fixture-id ;;
                    describe-update) echo Successful ;;
                    *) return 1 ;;
                esac
            }
            uat_management() {
                case "$1 $2" in
                    "get crd")
                        if [[ "$*" == *"-o name" ]]; then
                            if [[ "$EXTERNAL" == 1 ]]; then echo crd/gatewayclasses; fi
                        elif [[ "$*" == *targetgroupconfigurations* && "$#" == 9 ]]; then
                            jq -n '{items:[range(5)|{spec:{versions:[{name:"v1",served:true}]}}]}'
                        else
                            echo '{"spec":{"versions":[{"name":"v1","served":true}]}}'
                        fi
                        ;;
                    "get gatewayclass") echo '{"spec":{"controllerName":"eks.amazonaws.com/gateway-alb"}}' ;;
                    "wait --for=condition=Established"|"wait --for=condition=Accepted") ;;
                    *) return 1 ;;
                esac
            }
            uat_gateway_install management
        """
        for mode, external, expected in (
            ("null", "0", '"managed":true'),
            ("null", "1", '"managed":false'),
            ("true", "0", None),
            ("false", "1", None),
        ):
            with self.subTest(mode=mode, external=external):
                result = subprocess.run(
                    ["bash", "-c", f"MODE={mode} EXTERNAL={external};\n" + script],
                    cwd=ROOT, capture_output=True, text=True, check=True,
                )
                if expected:
                    self.assertIn(expected, result.stderr)
                else:
                    self.assertNotIn("update:", result.stderr)


if __name__ == "__main__":
    unittest.main()

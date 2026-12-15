import json
from pathlib import Path
import subprocess
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
SPOKE = ROOT / "observability-plane/spoke/uat"
HUB_APPS = ROOT / "workflow-plane/argocd/hub/catalog/spoke-uat"
LOCAL_APPS = ROOT / "workflow-plane/argocd/management/uat/observability"


class ObservabilityUatTest(unittest.TestCase):
    def read(self, path):
        return yaml.safe_load(path.read_text())

    def test_gitops_ownership_and_destinations(self):
        for backend in ("loki", "tempo"):
            app = self.read(HUB_APPS / f"uat-{backend}.yaml")["spec"]
            self.assertEqual(app["destination"], {
                "server": "MANAGEMENT_EKS_ARN", "namespace": "observability"
            })
            self.assertEqual(app["source"]["helm"]["valuesObject"]["serviceAccount"]["name"], backend)
        apps = {p: self.read(LOCAL_APPS / f"uat-otel-{p}.yaml")["spec"]
                for p in ("gateway", "gateway-network", "management-runtime",
                          "nonpci-runtime", "management-collector", "nonpci-collector")}
        for part, app in apps.items():
            expected = "entity-a-uat-nonpci" if part.startswith("nonpci") else "uat-management-observability-local"
            self.assertEqual(app["destination"], {"name": expected, "namespace": "observability"})
            self.assertTrue((ROOT / app["source"]["path"]).is_dir())
        infra = self.read(HUB_APPS / "entity-a-uat-observability.yaml")["spec"]
        self.assertEqual(infra["destination"]["namespace"], "contoso-bank-uat")

    def test_processors_send_metrics_direct_and_gateway_requires_client_cert(self):
        pairs = {
            "management-collector": "otel-collector-config.yaml",
            "nonpci-collector": "otel-collector-config.yaml",
        }
        for agent, filename in pairs.items():
            cfg = self.read(SPOKE / agent / filename)
            pipes = cfg["service"]["pipelines"]
            self.assertEqual(pipes["metrics"]["exporters"], ["prometheusremotewrite/amp"])
            self.assertEqual(pipes["logs"]["exporters"], ["otlp/gateway"])
            self.assertEqual(pipes["traces"]["exporters"], ["otlp/gateway"])
            self.assertIn("ca_file", cfg["exporters"]["otlp/gateway"]["tls"])
        gateway = self.read(SPOKE / "gateway/otel-gateway-config.yaml")
        self.assertIn("client_ca_file", gateway["receivers"]["otlp"]["protocols"]["grpc"]["tls"])
        self.assertEqual(gateway["service"]["pipelines"]["logs"]["exporters"], ["otlphttp/loki"])
        self.assertEqual(gateway["service"]["pipelines"]["traces"]["exporters"], ["otlp/tempo"])

    def test_network_chart_fails_without_verified_inputs_and_never_defaults_public(self):
        args = ["helm", "template", "otel-test", str(SPOKE / "gateway-network"), "-n", "observability"]
        bad = subprocess.run(args, text=True, capture_output=True)
        self.assertNotEqual(bad.returncode, 0)
        public = subprocess.run(args + ["--set", "managementSubnets={subnet-1,subnet-2,subnet-3}",
            "--set", "nonPciCidrs={0.0.0.0/0,10.81.64.0/20,10.81.80.0/20}"], text=True, capture_output=True)
        self.assertNotEqual(public.returncode, 0)
        out = subprocess.check_output(args + ["--set", "managementSubnets={subnet-1,subnet-2,subnet-3}",
            "--set", "nonPciCidrs={10.81.48.0/20,10.81.64.0/20,10.81.80.0/20}"], text=True)
        svc = yaml.safe_load(out)
        self.assertEqual(svc["spec"]["ports"][0]["port"], 4317)
        self.assertEqual(svc["metadata"]["annotations"]["service.beta.kubernetes.io/aws-load-balancer-scheme"], "internal")
        self.assertNotIn("0.0.0.0/0", svc["spec"]["loadBalancerSourceRanges"])

    def test_tls_bootstrap_does_not_create_keys_after_an_inventory_error(self):
        code = r"""
source labs/observability-tls.sh
obs_tls_target() {
  case "$1 $2" in
    'management get') return 1 ;;
    *) echo unexpected >&2; return 1 ;;
  esac
}
openssl() { echo unexpected >&2; return 1; }
obs_tls_bootstrap
"""
        res = subprocess.run(["bash", "-c", code], cwd=ROOT, text=True, capture_output=True)
        self.assertNotEqual(res.returncode, 0)
        self.assertIn("inventário mTLS", res.stderr)
        self.assertNotIn("unexpected", res.stderr)

    def test_cloudformation_identity_scopes_only_management_and_nonpci(self):
        class Loader(yaml.SafeLoader):
            pass
        Loader.add_multi_constructor("!", lambda loader, tag, node: {tag: loader.construct_scalar(node)})
        path = ROOT / "foundation/iam/observability/pod-identity.yaml"
        resources = yaml.load(path.read_text(), Loader=Loader)["Resources"]
        pairs = {(r["Properties"]["ClusterName"], r["Properties"]["ServiceAccount"]) for r in resources.values()
                 if r["Type"] == "AWS::EKS::PodIdentityAssociation"}
        self.assertEqual(pairs, {("entity-a-uat-management", "loki"), ("entity-a-uat-management", "tempo"),
                                 ("entity-a-uat-management", "otel-collector"), ("entity-a-uat-nonpci", "otel-collector")})
        rules = resources["CollectorRole"]["Properties"]["Policies"][0]["PolicyDocument"]["Statement"]
        self.assertEqual([rule["Action"] for rule in rules], ["aps:RemoteWrite"])
        self.assertNotIn("faturas", json.dumps(resources))


if __name__ == "__main__":
    unittest.main()

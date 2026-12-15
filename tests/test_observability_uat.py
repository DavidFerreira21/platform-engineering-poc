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

    def test_metrics_keep_sigv4_and_internal_otlp_uses_no_certificates(self):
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
            self.assertEqual(cfg["exporters"]["otlp/gateway"]["tls"], {"insecure": True})
            self.assertEqual(cfg["exporters"]["prometheusremotewrite/amp"]["auth"],
                             {"authenticator": "sigv4auth"})
            collector = self.read(SPOKE / agent / "collector.yaml")
            volumes = collector["spec"]["template"]["spec"]["volumes"]
            self.assertNotIn("tls", {v["name"] for v in volumes})
        gateway = self.read(SPOKE / "gateway/otel-gateway-config.yaml")
        receiver = gateway["receivers"]["otlp"]["protocols"]["grpc"]
        self.assertNotIn("tls", receiver)
        self.assertNotIn("auth", receiver)
        deployment = self.read(SPOKE / "gateway/deployment.yaml")
        self.assertNotIn("tls", {v["name"] for v in deployment["spec"]["template"]["spec"]["volumes"]})
        self.assertEqual(gateway["service"]["pipelines"]["logs"]["exporters"], ["otlphttp/loki"])
        self.assertEqual(gateway["service"]["pipelines"]["traces"]["exporters"], ["otlp/tempo"])

    def test_nodeport_is_private_and_has_no_load_balancer(self):
        out = subprocess.check_output(
            ["helm", "template", "otel-test", str(SPOKE / "gateway-network"), "-n", "observability"],
            text=True,
        )
        svc = yaml.safe_load(out)
        self.assertEqual(svc["spec"]["type"], "NodePort")
        self.assertEqual(svc["spec"]["externalTrafficPolicy"], "Local")
        self.assertEqual(svc["spec"]["ports"][0]["nodePort"], 30417)
        self.assertEqual(svc["spec"]["ports"][0]["port"], 4317)
        self.assertNotIn("loadBalancerClass", svc["spec"])
        self.assertNotIn("annotations", svc["metadata"])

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

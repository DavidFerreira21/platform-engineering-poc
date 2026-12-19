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
                          "nonpci-runtime", "pci-runtime", "pci-collector", "management-collector", "nonpci-collector")}
        for part, app in apps.items():
            tier = part.split("-")[0]
            expected = f"contoso-bank-uat-{tier}" if tier in ("pci", "nonpci") else "uat-management-observability-local"
            if tier == "pci":
                self.assertEqual(app["project"], "faturas-uat")
            self.assertEqual(app["destination"], {"name": expected, "namespace": "observability"})
            self.assertTrue((ROOT / app["source"]["path"]).is_dir())
        infra = self.read(HUB_APPS / "contoso-bank-uat-observability.yaml")["spec"]
        self.assertEqual(infra["destination"]["namespace"], "contoso-bank-uat")

    def test_management_cache_matches_bootstrap_permissions(self):
        config = self.read(HUB_APPS.parent.parent / "bootstrap/argocd-cm.yaml")
        self.assertEqual(config["data"]["resource.respectRBAC"], "normal")
        self.assertEqual(config["metadata"]["labels"]["app.kubernetes.io/part-of"], "argocd")
        bindings = yaml.safe_load_all((ROOT / "observability-plane/uat/bootstrap/management-rbac.yaml").read_text())
        binding = next(b for b in bindings if b["kind"] == "RoleBinding"
                       and b["metadata"]["name"] == "uat-observability-gitops")
        script = r"""
source labs/uat.sh
management_arn=management
uat_management() { printf '%s' "$mock_binding"; }
hub() { cat; }
uat_register_management https://example.com/repo.git
"""
        def render(value):
            return subprocess.run(["bash", "-euo", "pipefail", "-c", 'mock_binding="$1"\n' + script, "_", value],
                                  cwd=ROOT, capture_output=True, text=True)

        for value, expected in [("", "argocd,external-secrets"),
                                (json.dumps(binding), "argocd,external-secrets,observability")]:
            result = render(value)
            self.assertEqual(result.returncode, 0, result.stderr)
            project, cluster = yaml.safe_load_all(result.stdout)
            self.assertEqual(cluster["stringData"]["namespaces"], expected)
            self.assertEqual(cluster["stringData"]["clusterResources"], "true")
            self.assertEqual(cluster["stringData"]["project"], project["metadata"]["name"])
            self.assertEqual(project["spec"]["clusterResourceWhitelist"], [
                {"group": "apiextensions.k8s.io", "kind": "CustomResourceDefinition"}])
        binding["subjects"][0]["name"] = "outro-grupo"
        denied = render(json.dumps(binding))
        self.assertNotEqual(denied.returncode, 0)
        self.assertEqual(denied.stdout, "")

    def test_workload_project_keeps_observability_on_workload_lab_reruns(self):
        paths = ROOT / "workflow-plane/argocd/management/uat/workloads/projects.yaml"
        projects = {p["metadata"]["name"]: p["spec"]
                    for p in yaml.safe_load_all(paths.read_text())}
        self.assertEqual(projects["ping-uat"]["destinations"], [
            {"server": "NONPCI_EKS_ENDPOINT", "namespace": "ping"},
            {"server": "NONPCI_EKS_ENDPOINT", "namespace": "observability"},
        ])
        self.assertEqual(projects["faturas-uat"]["destinations"], [
            {"server": "PCI_EKS_ENDPOINT", "namespace": "faturas"},
            {"server": "PCI_EKS_ENDPOINT", "namespace": "observability"},
        ])
        registration = (ROOT / "labs/argocd-local.sh").read_text()
        self.assertIn("nonpci) ns=ping,observability; cluster_resources=false", registration)
        self.assertIn("pci) ns=faturas,observability; cluster_resources=true", registration)
        helper = (ROOT / "labs/observability-uat.sh").read_text()
        self.assertIn("uat_argocd_local_clusters || return", helper)
        self.assertIn('uat_local_workload_projects "$obs_repository"', helper)

    def test_runtime_changes_roll_all_otel_collectors(self):
        amp = "https://aps.example.com/api/v1/remote_write"
        gateway = "10.80.10.12:30417"
        for target, expected in (("management", {"DaemonSet", "Deployment"}),
                                 ("nonpci", {"DaemonSet"}), ("pci", {"DaemonSet"})):
            bash = r"""
source labs/observability-uat.sh
obs_repository=https://example.com/fake.git
revision=0123456
obs_remote_write="$1"
obs_gateway="$2"
uat_management() { if [[ "$1" == apply ]]; then cat; fi; }
obs_apply_local "$3-collector"
"""
            result = subprocess.check_output(
                ["bash", "-euo", "pipefail", "-c", bash, "_", amp, gateway, target],
                cwd=ROOT, text=True,
            )
            patches = json.loads(result)["spec"]["source"]["kustomize"]["patches"]
            self.assertEqual({patch["target"]["kind"] for patch in patches}, expected)
            for patch in patches:
                spec = json.loads(patch["patch"])["spec"]["template"]["metadata"]
                self.assertEqual(spec["annotations"]["observability.platform.io/amp-remote-write-url"], amp)
                self.assertEqual(spec["annotations"].get("observability.platform.io/gateway-endpoint"),
                                 gateway if target != "management" else None)

    def test_infra_waits_for_eks_and_preserves_reverse_teardown(self):
        core = ROOT / "data-plane/contoso-bank/core-infrastructure/uat"
        obs = self.read(core / "observability/stack.yaml")
        eks = self.read(core / "eks/stack.yaml")
        self.assertEqual(obs["metadata"]["namespace"], eks["metadata"]["namespace"])
        self.assertEqual(obs["spec"]["dependsOn"], [{"name": eks["metadata"]["name"]}])
        self.assertIn({"name": "contoso-bank-uat-network"}, eks["spec"]["dependsOn"])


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

    def test_pci_reuses_daemonset_with_own_config(self):
        output = subprocess.check_output(["kubectl", "kustomize", str(SPOKE / "pci-collector")], text=True)
        resources = {r["kind"]: r for r in yaml.safe_load_all(output)}
        config = resources["ConfigMap"]
        pod = resources["DaemonSet"]["spec"]["template"]["spec"]
        self.assertEqual(pod["volumes"][0]["configMap"]["name"], config["metadata"]["name"])
        cfg = yaml.safe_load(config["data"]["config.yaml"])
        self.assertIn("/var/log/pods/faturas_faturas-*_*/faturas/*.log", cfg["receivers"]["filelog"]["include"])
        self.assertNotIn("ping_", output)
        self.assertIn("contoso-bank-uat-pci", output)
        self.assertEqual(cfg["service"]["pipelines"]["logs"]["exporters"], ["otlp/gateway"])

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

    def test_cloudformation_identity_scopes_uat_collectors(self):
        class Loader(yaml.SafeLoader):
            pass
        Loader.add_multi_constructor("!", lambda loader, tag, node: {tag: loader.construct_scalar(node)})
        path = ROOT / "foundation/iam/observability/pod-identity.yaml"
        resources = yaml.load(path.read_text(), Loader=Loader)["Resources"]
        pairs = {(r["Properties"]["ClusterName"], r["Properties"]["ServiceAccount"]) for r in resources.values()
                 if r["Type"] == "AWS::EKS::PodIdentityAssociation"}
        self.assertEqual(pairs, {("contoso-bank-uat-management", "loki"), ("contoso-bank-uat-management", "tempo"),
                                 ("contoso-bank-uat-management", "otel-collector"), ("contoso-bank-uat-nonpci", "otel-collector"),
                                 ("contoso-bank-uat-pci", "otel-collector")})
        rules = resources["CollectorRole"]["Properties"]["Policies"][0]["PolicyDocument"]["Statement"]
        self.assertEqual([rule["Action"] for rule in rules], ["aps:RemoteWrite"])
        self.assertNotIn("faturas", json.dumps(resources))


if __name__ == "__main__":
    unittest.main()

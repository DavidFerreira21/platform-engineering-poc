import json
from pathlib import Path
import subprocess
import sys
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
IMAGE = "ghcr.io/example/backstage@sha256:" + "a" * 64
HOST = "backstage.example.com"


class BackstageGatewayTest(unittest.TestCase):
    def render(self, host=HOST, image=IMAGE):
        return subprocess.run(
            [sys.executable, "labs/render-backstage-gateway.py", "--host", host, "--image", image],
            cwd=ROOT, text=True, capture_output=True,
        )

    def test_one_host_on_existing_gateway_and_only_one_granted_service(self):
        result = self.render()
        self.assertEqual(result.returncode, 0, result.stderr)
        deploy, svc, targets, grant, route = json.loads(result.stdout)["items"]
        self.assertEqual([i["kind"] for i in (deploy, svc, targets, grant, route)],
                         ["Deployment", "Service", "TargetGroupConfiguration", "ReferenceGrant", "HTTPRoute"])
        self.assertEqual(route["metadata"]["namespace"], "argo-workflows")
        self.assertEqual(route["spec"]["hostnames"], [HOST])
        self.assertEqual(route["spec"]["parentRefs"], [{"name": "argo-workflows-gateway-ui", "sectionName": "https"}])
        self.assertEqual(route["spec"]["rules"][0]["backendRefs"], [
            {"name": "backstage", "namespace": "backstage", "port": 7007}
        ])
        self.assertEqual(grant["metadata"]["namespace"], "backstage")
        self.assertEqual(grant["spec"]["to"], [{"group": "", "kind": "Service", "name": "backstage"}])
        self.assertEqual(grant["spec"]["from"], [
            {"group": "gateway.networking.k8s.io", "kind": "HTTPRoute", "namespace": "argo-workflows"}
        ])
        self.assertEqual(targets["spec"]["targetReference"], {"kind": "Service", "name": "backstage"})
        self.assertEqual(targets["spec"]["defaultConfiguration"]["protocol"], "HTTP")
        self.assertEqual(svc["spec"]["type"], "ClusterIP")
        pod = deploy["spec"]["template"]["spec"]
        self.assertFalse(pod["automountServiceAccountToken"])
        env = pod["containers"][0]["env"]
        self.assertEqual(env[0]["value"], f"https://{HOST}")
        self.assertEqual(len(env), 6)
        self.assertTrue(all(x["valueFrom"]["secretKeyRef"]["name"] == "backstage-oauth" for x in env[1:]))
        self.assertEqual(pod["containers"][0]["readinessProbe"]["httpGet"]["path"],
                         targets["spec"]["defaultConfiguration"]["healthCheckConfig"]["healthCheckPath"])

    def test_invalid_hosts_and_mutable_image_rejected(self):
        for host in ("*", "localhost", "argo-workflows.lab", "https://example.com", "a.example.com/path",
                     "123.123.123.123", "abc.elb.amazonaws.com"):
            self.assertNotEqual(self.render(host=host).returncode, 0, host)
        self.assertNotEqual(self.render(image="ghcr.io/example/backstage:latest").returncode, 0)

    def test_cert_only_adds_sni_without_mutating_default_or_route_policy(self):
        path = ROOT / "workflow-plane/argocd/hub/catalog/argo-workflows/argo-workflows-gateway-ui.yaml"
        original = yaml.safe_load(path.read_text())
        cert = "arn:aws:acm:us-east-1:111122223333:certificate/12345678-1234-1234-1234-123456789abc"
        out = subprocess.run([sys.executable, "labs/add-backstage-listener-cert.py", cert],
                             cwd=ROOT, input=path.read_text(), text=True, capture_output=True, check=True)
        changed = yaml.safe_load(out.stdout)
        patches = changed["spec"]["source"]["kustomize"]["patches"]
        ops = yaml.safe_load(patches[0]["patch"])
        self.assertEqual(ops.pop(), {"op": "add", "path": "/spec/listenerConfigurations/0/certificates",
                                    "value": [cert]})
        self.assertEqual(ops, yaml.safe_load(original["spec"]["source"]["kustomize"]["patches"][0]["patch"]))
        patches[0]["patch"] = original["spec"]["source"]["kustomize"]["patches"][0]["patch"]
        self.assertEqual(changed, original)

    def test_make_all_remains_opt_in(self):
        r = subprocess.run(["make", "-n", "all"], cwd=ROOT, capture_output=True, text=True, check=True)
        self.assertNotIn("backstage", r.stdout.lower())

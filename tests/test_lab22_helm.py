"""Verifica charts renderizados como no Argo CD e guardas de migração sem AWS."""
import json
import os
from pathlib import Path
import subprocess
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
APPS = ROOT / "workflow-plane/argocd/management/uat/workloads"


class Lab22HelmTest(unittest.TestCase):
    def test_render_apps_and_contracts(self):
        for app, namespace, tier in (("uat-faturas", "faturas", "pci"), ("uat-ping", "ping", "nonpci")):
            spec = yaml.safe_load((APPS / f"{app}.yaml").read_text())["spec"]
            source = spec["source"]
            self.assertEqual(spec["destination"], {"name": f"entity-a-uat-{tier}", "namespace": namespace})
            self.assertEqual(source["helm"]["valueFiles"], ["values.yaml"])
            self.assertNotIn("directory", source)
            self.assertNotIn("kustomize", source)
            self.assertIn("FailOnSharedResource=true", spec["syncPolicy"]["syncOptions"])
            path = ROOT / source["path"]
            subprocess.run(["helm", "lint", "--strict", str(path)], check=True)
            rendered = subprocess.check_output(["helm", "template", app, str(path), "-n", namespace], text=True)
            manifests = {d["kind"]: d for d in yaml.safe_load_all(rendered)}
            expected = {"Deployment", "Service"}
            if tier == "pci":
                expected |= {"ServiceAccount", "ExternalSecret", "SecretStore"}
            self.assertEqual(set(manifests), expected)
            self.assertTrue(all(d.get("metadata", {}).get("namespace", namespace) == namespace for d in manifests.values()))
            svc = manifests["Service"]
            deploy = manifests["Deployment"]
            self.assertEqual(svc["metadata"]["name"], namespace)
            self.assertEqual(deploy["metadata"]["name"], namespace)
            self.assertEqual(svc["spec"]["type"], "ClusterIP")
            self.assertEqual(svc["spec"]["selector"], deploy["spec"]["template"]["metadata"]["labels"])
            pod = deploy["spec"]["template"]["spec"]
            self.assertFalse(pod["automountServiceAccountToken"])
            self.assertEqual(pod["nodeSelector"]["karpenter.sh/nodepool"], "small-uat")
            image = yaml.safe_load((path / "values.yaml").read_text())["image"]
            self.assertEqual(pod["containers"][0]["image"], image)
            readiness = pod["containers"][0]["readinessProbe"]["httpGet"]["path"]
            self.assertEqual(readiness, "/ready" if tier == "pci" else "/healthz")
            if tier == "pci":
                self.assertEqual(pod["serviceAccountName"], "faturas")
                self.assertEqual(manifests["ServiceAccount"]["metadata"]["name"], pod["serviceAccountName"])
                self.assertEqual(pod["initContainers"][0]["image"], image)
                for container in [pod["containers"][0], pod["initContainers"][0]]:
                    self.assertEqual(container["envFrom"], [{"secretRef": {"name": "faturas-runtime"}}])
                self.assertEqual(manifests["ExternalSecret"]["spec"]["target"]["name"], "faturas-runtime")
            else:
                self.assertNotIn("env", pod["containers"][0])
                self.assertNotIn("envFrom", pod["containers"][0])

    def test_guard_blocks_legacy_xr_app_resources_but_accepts_valid_tracking(self):
        def check(app=None, crd="", request="", inventory=None):
            script = """
set -euo pipefail
source labs/lab22-helm.sh
uat_management() { printf '%s' "$LAB_APP"; }
uat_workload_kubectl() {
  case "$*" in
    *'get crd '*) printf '%s' "$LAB_CRD";;
    *'get microservices.'*) printf '%s' "$LAB_REQUEST";;
    *'get deployment/'*) printf '%s' "$LAB_INVENTORY";;
    *) return 2;;
  esac
}
uat_helm_guard nonpci ping
"""
            return subprocess.run(["bash", "-c", script], cwd=ROOT, capture_output=True, text=True,
                                  env=dict(os.environ, LAB_APP=json.dumps(app) if app else "",
                                           LAB_CRD=crd, LAB_REQUEST=request, LAB_INVENTORY=json.dumps(inventory))).returncode
        app = yaml.safe_load((APPS / "uat-ping.yaml").read_text())
        tracked = {"kind": "Deployment", "apiVersion": "apps/v1", "metadata": {
            "name": "ping", "annotations": {"argocd.argoproj.io/tracking-id": "uat-ping:apps/Deployment:ping/ping"},
        }}
        self.assertEqual(check(inventory={"kind": "List", "items": []}), 0)
        self.assertNotEqual(check(app=app, crd="legacy-crd", request="microservice/ping"), 0)
        self.assertNotEqual(check(app={"spec": {"source": {"directory": {}}}}), 0)
        self.assertNotEqual(check(inventory=tracked), 0)
        self.assertEqual(check(app=app, inventory=tracked), 0)
        tracked["metadata"]["ownerReferences"] = [{"kind": "Microservice"}]
        self.assertNotEqual(check(app=app, inventory=tracked), 0)
        tracked["metadata"].pop("ownerReferences")
        tracked["metadata"]["annotations"]["argocd.argoproj.io/tracking-id"] = "other:apps/Deployment:ping/ping"
        self.assertNotEqual(check(app=app, inventory={"kind":"List", "items": [tracked]}), 0)

    def test_guards_and_eso_are_ordered_in_actual_make_entrypoint(self):
        steps = subprocess.check_output(["make", "show-steps"], cwd=ROOT, text=True)
        self.assertLess(steps.index("uat_helm_guard pci faturas"), steps.index("faturas_deploy_identity"))
        self.assertLess(steps.index("uat_helm_guard nonpci ping"), steps.index("uat_local_application uat-ping"))
        self.assertLess(steps.index("uat_local_application uat-faturas-eso"), steps.index('uat_local_application uat-faturas "'))
        self.assertNotIn("uat_crossplane_", steps)


if __name__ == "__main__":
    unittest.main()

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
    def test_relay_readiness_requires_a_loopback_listener(self):
        # Captura o Pod gerado e interrompe o bootstrap antes do port-forward.
        script = r"""
source labs/workload-private.sh
uat_account=111122223333
management_arn=arn:aws:eks:us-east-1:$uat_account:cluster/contoso-bank-uat-management
uat() {
  if [[ "$2" == describe-cluster ]]; then
    echo '{"cluster":{"arn":"arn:aws:eks:us-east-1:111122223333:cluster/contoso-bank-uat-pci",
      "status":"ACTIVE","endpoint":"https://lab.eks.amazonaws.com",
      "resourcesVpcConfig":{"endpointPrivateAccess":true,"endpointPublicAccess":false}}}'
  fi
}
kubectl() {
  if [[ "$*" == *"create -f -"* ]]; then cat; return 1; fi
  return 2
}
if uat_workload_open pci; then exit 1; fi
"""
        result = subprocess.run(["bash", "-eu", "-c", script], cwd=ROOT, text=True,
                                check=True, capture_output=True)
        pod = json.loads(result.stderr)["spec"]
        self.assertFalse(pod["automountServiceAccountToken"])
        relay = pod["containers"][0]
        compile(relay["command"][4], "relay", "exec")
        self.assertIn('asyncio.start_server(relay, "127.0.0.1", 8443)', relay["command"][4])
        probe = relay["readinessProbe"]["exec"]["command"]
        self.assertEqual(probe[-1], "/proc/net/tcp")
        for address, state, ready in [("0100007F:20FB", "0A", True),
                                      ("0100007F:20FB", "01", False),
                                      ("00000000:20FB", "0A", False),
                                      ("0100007F:01BB", "0A", False)]:
            row = f"   0: {address} 00000000:0000 {state} 00000000:00000000"
            status = subprocess.run(probe[:-1], input=row, text=True).returncode
            self.assertEqual(status, 0 if ready else 1)

    def test_render_apps_and_contracts(self):
        for app, namespace, tier in (("uat-faturas", "faturas", "pci"), ("uat-ping", "ping", "nonpci")):
            spec = yaml.safe_load((APPS / f"{app}.yaml").read_text())["spec"]
            source = spec["source"]
            self.assertEqual(spec["destination"], {"name": f"contoso-bank-uat-{tier}", "namespace": namespace})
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
                bridge = manifests["ExternalSecret"]["spec"]
                self.assertEqual(bridge["target"]["name"], "faturas-runtime")
                actual_keys = {item["remoteRef"]["key"] for item in bridge["data"]}
                self.assertEqual(actual_keys, {
                    f"/platform/contoso-bank/uat/{scope}/{key}"
                    for scope, keys in {
                        "faturas-s3": ("bucket-name", "region"),
                        "faturas-database": ("host", "port", "database", "credentials-secret-arn"),
                    }.items()
                    for key in keys
                })
                eso = json.loads((ROOT / "foundation/iam/executor/uat-eso-policy.json").read_text())
                allowed_keys = {"/" + arn.split(":parameter/", 1)[1]
                                for item in eso["Statement"] for arn in item["Resource"]}
                self.assertLessEqual(actual_keys, allowed_keys)
                for scope, stack in (("faturas-s3", "object-storage"),
                                     ("faturas-database", "database")):
                    root = (ROOT / "foundation/stacks" / stack / "main.tf").read_text()
                    self.assertIn(f'/platform/${{var.entity}}/${{var.environment}}/{scope}', root)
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

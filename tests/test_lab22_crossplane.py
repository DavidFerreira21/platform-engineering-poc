"""Contratos do Lab 22 sem credenciais ou chamadas à AWS."""
from pathlib import Path
import re
import unittest

import yaml

ROOT = Path(__file__).resolve().parents[1]
CONTROL = ROOT / "control-plane/crossplane/lab22"
DOMAINS = ROOT / "data-plane/entity-a/domains"
ARGO = ROOT / "workflow-plane/argocd/management/uat/workloads"


class CrossplaneAppContract(unittest.TestCase):
    def test_argo_syncs_requests_not_composed_objects(self):
        for domain, tier in [("faturas", "pci"), ("ping", "nonpci")]:
            spec = yaml.safe_load((ARGO / f"uat-{domain}.yaml").read_text())["spec"]
            self.assertEqual(spec["destination"], {"name": f"entity-a-uat-{tier}", "namespace": domain})
            source = ROOT / spec["source"]["path"]
            self.assertEqual(source, DOMAINS / domain / "uat/application")
            expected = {"microservice.yaml", "bridge.yaml"} if tier == "pci" else {"microservice.yaml"}
            self.assertEqual({p.name for p in source.glob("*.yaml")}, expected)
            self.assertEqual(set(spec["source"]["directory"]["include"].strip("{}").split(",")), expected)
            for filename in expected:
                for obj in yaml.safe_load_all((source / filename).read_text()):
                    self.assertIn(obj["kind"], {"Microservice", "SecretStore", "ExternalSecret"})

    def test_native_namespaced_requests_use_one_composition_per_tier(self):
        for domain, tier in [("faturas", "pci"), ("ping", "nonpci")]:
            request = yaml.safe_load((DOMAINS / domain / "uat/application/microservice.yaml").read_text())
            xrd = yaml.safe_load((CONTROL / tier / "xrd.yaml").read_text())
            composition = yaml.safe_load((CONTROL / tier / "composition.yaml").read_text())
            schema = xrd["spec"]["versions"][0]["schema"]["openAPIV3Schema"]["properties"]["spec"]
            self.assertRegex(request["spec"]["image"], schema["properties"]["image"]["pattern"])
            self.assertNotRegex("registry.example/untrusted:latest", schema["properties"]["image"]["pattern"])
            self.assertEqual(xrd["spec"]["scope"], "Namespaced")
            self.assertEqual(xrd["spec"]["enforcedCompositionRef"]["name"], composition["metadata"]["name"])
            self.assertEqual(composition["spec"]["compositeTypeRef"],
                             {key: request[key] for key in ("apiVersion", "kind")})
            resources = composition["spec"]["pipeline"][0]["input"]["resources"]
            self.assertEqual({x["base"]["kind"] for x in resources},
                             {"Deployment", "Service", "ServiceAccount"} if tier == "pci"
                             else {"Deployment", "Service"})
            for x in resources:
                self.assertIn(("metadata.namespace", "metadata.namespace"), {
                    (patch["fromFieldPath"], patch["toFieldPath"]) for patch in x["patches"]})
            deployment = next(x for x in resources if x["base"]["kind"] == "Deployment")
            template = deployment["base"]["spec"]["template"]["spec"]
            self.assertFalse(template["automountServiceAccountToken"])
            self.assertEqual(deployment["readinessChecks"][0]["matchCondition"],
                             {"type": "Available", "status": "True"})
            if tier == "pci":
                self.assertIn("@sha256:", request["spec"]["image"])
                self.assertEqual(template["serviceAccountName"], "faturas")
                self.assertEqual(template["containers"][0]["envFrom"][0]["secretRef"]["name"], "faturas-runtime")
                self.assertEqual(template["initContainers"][0]["envFrom"][0]["secretRef"]["name"], "faturas-runtime")
                self.assertIn("spec.template.spec.initContainers[0].image",
                              [x["toFieldPath"] for x in deployment["patches"]])
                self.assertEqual(template["containers"][0]["readinessProbe"]["httpGet"]["path"], "/ready")

    def test_no_cloud_providers_or_namespace_owned_by_the_composition(self):
        self.assertNotIn("Provider", (CONTROL / "function.yaml").read_text())
        for tier in ("pci", "nonpci"):
            s = (CONTROL / tier / "composition.yaml").read_text()
            self.assertFalse(re.search(r"kind: (Namespace|Provider|Object|Bucket)", s))
        text = (ROOT / "labs/22-uat-faturas.md").read_text()
        self.assertLess(text.index("uat_crossplane_guard pci"), text.index("uat_crossplane_install pci"))
        self.assertLess(text.index("uat_crossplane_install nonpci"), text.index("uat_local_application uat-ping"))


if __name__ == "__main__":
    unittest.main()

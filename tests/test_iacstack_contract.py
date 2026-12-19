#!/usr/bin/env python3
"""Verifica o contrato v1alpha1 e o transporte da pipeline."""

import json
import importlib.util
import tempfile
import subprocess
from pathlib import Path
import unittest

import yaml
from jsonschema import Draft7Validator, ValidationError

ROOT = Path(__file__).resolve().parents[1]
IACSTACK = ROOT / "control-plane/iacstack"
CRD = IACSTACK / "crd"
SIMULATOR = IACSTACK / "examples/simulator/stacks.yaml"
CONTROLLER_VALUES = IACSTACK / "values.yaml"
CATALOG = ROOT / "workflow-plane/argocd/hub/catalog/iacstack"
PIPELINE = ROOT / "workflow-plane/argo-workflows/iacstack"


class IaCStackContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        docs = yaml.safe_load_all(subprocess.check_output(["kubectl", "kustomize", CRD], text=True))
        cls.crds = {doc["metadata"]["name"]: doc for doc in docs if doc}
        crd = cls.crd = cls.crds["iacstacks.iacstack.io"]
        cls.schema = crd["spec"]["versions"][0]["schema"]["openAPIV3Schema"]
        Draft7Validator.check_schema(cls.schema)
        spec = cls.schema["properties"]["spec"]
        for fields in (spec, spec["properties"]["sourceRef"], spec["properties"]["lifecycle"]):
            fields["additionalProperties"] = False
        cls.validator = Draft7Validator(cls.schema)

    def test_runner_pinned_to_poc_registry(self):
        app = yaml.safe_load((CATALOG / "iacstack-pipeline.yaml").read_text())
        images = app["spec"]["sources"][0]["kustomize"]["images"]
        self.assertEqual(len(images), 1)
        self.assertRegex(images[0], r"^iacstack-runner=ghcr[.]io/davidferreira21/platform-engineering-poc-iacstack-runner@sha256:[0-9a-f]{64}$")

    def test_official_release_keeps_one_crd_owner_and_poc_permissions(self):
        app = yaml.safe_load((CATALOG / "iacstack-controller.yaml").read_text())
        chart, local = app["spec"]["sources"]
        version = chart["targetRevision"]
        self.assertEqual(chart["repoURL"], "oci://ghcr.io/iacstack/charts/iacstack-controller")
        self.assertEqual(chart["path"], ".")
        self.assertEqual(chart["helm"]["valueFiles"], ["$poc/control-plane/iacstack/values.yaml"])
        self.assertEqual(local["ref"], "poc")
        self.assertTrue(chart["helm"]["skipCrds"])
        self.assertFalse(app["spec"]["syncPolicy"]["automated"]["prune"])
        self.assertIn(f"/v{version}/", (CRD / "kustomization.yaml").read_text())
        dockerfile = (ROOT / "workflow-plane/terraform-executor/Dockerfile").read_text()
        lines = {line.strip() for line in dockerfile.splitlines()}
        for engine, arg, stage in (("terraform", "TF_BASE", ""), ("opentofu", "TOFU_BASE", " AS opentofu")):
            self.assertIn(f"ARG {arg}=ghcr.io/iacstack/iacstack-runner-{engine}:v{version}", lines)
            self.assertIn("FROM ${" + arg + "}" + stage, lines)
        self.assertNotIn("iacstack-source", dockerfile)
        self.assertEqual(set(self.crds), {"iacstacks.iacstack.io", "iacstackapprovals.iacstack.io"})
        for crd in self.crds.values():
            self.assertEqual(crd["metadata"]["annotations"]["argocd.argoproj.io/sync-options"],
                             "Prune=false,Delete=false")
        rendered = list(yaml.safe_load_all(subprocess.check_output(
            ["helm", "template", chart["helm"]["releaseName"], chart["repoURL"], "--version", version,
             "--namespace", app["spec"]["destination"]["namespace"], "-f", CONTROLLER_VALUES], text=True)))
        dep = next(d for d in rendered if d and d["kind"] == "Deployment")
        spec = dep["spec"]["template"]["spec"]
        self.assertEqual(spec["serviceAccountName"], "iacstack-controller")
        self.assertEqual(spec["containers"][0]["image"], f"ghcr.io/iacstack/iacstack-controller:v{version}")
        guardrails = list(yaml.safe_load_all(subprocess.check_output(
            ["kubectl", "kustomize", IACSTACK / "overlays/eks"], text=True)))
        self.assertEqual({d["kind"] for d in guardrails},
                         {"Role", "RoleBinding", "ValidatingAdmissionPolicy", "ValidatingAdmissionPolicyBinding"})
        app_crd = yaml.safe_load((CATALOG / "iacstack-crd.yaml").read_text())
        self.assertEqual(app_crd["spec"]["source"]["path"], "control-plane/iacstack/crd")
        self.assertNotIn("finalizers", app_crd["metadata"])

    @staticmethod
    def example(**changes):
        spec = {"sourceRef": {"repository": "https://example.org/stacks.git", "path": "stacks/network"}}
        spec.update(changes)
        return {"spec": spec}

    def test_ec2_demo_retries_once_without_changing_destroy_policy(self):
        demo = IACSTACK / "examples" / "demo-ec2"
        manifests = {}
        for overlay in ("active", "destroy"):
            manifest = yaml.safe_load(subprocess.check_output(
                ["kubectl", "kustomize", demo / overlay], text=True))
            self.validator.validate(manifest)
            manifests[overlay] = manifest["spec"]
        active, destroy = manifests["active"], manifests["destroy"]
        self.assertEqual(active["reconciliation"]["retryPolicy"],
                         {"strategy": "Fixed", "interval": "1m", "maxRetries": 1})
        self.assertEqual(destroy["reconciliation"]["retryPolicy"], {"strategy": "None"})
        self.assertTrue(destroy["lifecycle"]["destroy"])

    def test_simulator_manifests_match_pipeline_profile(self):
        manifests = list(yaml.safe_load_all(SIMULATOR.read_text(encoding="utf-8")))
        profile = json.loads((PIPELINE / "simulator.json").read_text(encoding="utf-8"))
        self.assertEqual({item["metadata"]["name"] for item in manifests}, set(profile["slots"]))
        for manifest in manifests:
            with self.subTest(stack=manifest["metadata"]["name"]):
                self.validator.validate(manifest)
                self.assertEqual(manifest["metadata"]["namespace"], profile["stackNamespace"])
                self.assertEqual(manifest["spec"]["sourceRef"]["path"], profile["path"])
                self.assertEqual(manifest["spec"]["sourceRef"]["repository"], profile["repository"])
                self.assertEqual(manifest["spec"]["inputs"], profile["context"])

    def test_spoke_manifests_match_pipeline_profile(self):
        profile = json.loads((PIPELINE / "aws-spoke.json").read_text(encoding="utf-8"))
        root = ROOT / "data-plane/contoso-bank/core-infrastructure/uat"
        manifests = []
        catalog = CATALOG.parent / "spoke-uat"
        for name in profile["stacks"]:
            app = yaml.safe_load((catalog / f"{name}.yaml").read_text(encoding="utf-8"))
            self.assertEqual(app["spec"]["project"], "contoso-bank-uat-stacks")
            self.assertEqual(app["spec"]["destination"], {"server": "HUB_EKS_ARN", "namespace": profile["stackNamespace"]})
            path = ROOT / app["spec"]["source"]["path"]
            domain = ROOT / "data-plane/contoso-bank/domains/faturas/uat/infrastructure"
            self.assertIn(path.parent, {root, domain})
            rendered = list(yaml.safe_load_all(subprocess.check_output(
                ["kubectl", "kustomize", path], text=True)))
            manifest, = rendered
            self.assertEqual(manifest["kind"], "IaCStack")
            self.assertEqual(manifest["metadata"]["name"], name)
            manifests.append(manifest)
        self.assertEqual({item["metadata"]["name"] for item in manifests}, set(profile["stacks"]))
        self.assertEqual(profile["context"], {"entity": "contoso-bank", "environment": "uat"})
        self.assertEqual(profile["terraformContext"], {"entity": "entity-a", "environment": "uat"})
        self.assertEqual({item["stack"] for item in profile["stacks"].values()}, {"iam", "network", "eks", "object-storage", "database", "observability"})
        for manifest in manifests:
            name = manifest["metadata"]["name"]
            with self.subTest(stack=name):
                self.validator.validate(manifest)
                self.assertEqual(manifest["metadata"]["namespace"], profile["stackNamespace"])
                self.assertEqual(manifest["spec"]["sourceRef"]["path"], profile["stacks"][name]["path"])
                self.assertEqual(manifest["spec"]["sourceRef"]["repository"], profile["repository"])
                self.assertEqual(manifest["spec"]["inputs"], profile["context"])
                self.assertEqual(manifest["spec"]["reconciliation"]["retryPolicy"]["strategy"], "None")
                slot = profile["stacks"][name]["stack"]
                self.assertEqual(profile["stacks"][name]["policyProfile"], slot)
                deps = {"eks": ["iam", "network"], "object-storage": ["iam"], "database": ["network"], "observability": ["eks"]}
                self.assertEqual(manifest["spec"].get("dependsOn", []),
                                 [{"name": f"entity-a-uat-{dep}"} for dep in deps.get(slot, [])])

    def test_central_backend_and_role_resolution(self):
        spec = importlib.util.spec_from_file_location("resolve_target", PIPELINE / "resolve-target.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        common = yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text())
        common["platform"]["aws"]["accountId"] = "111122223333"
        platform = {"accountId": "111122223333", "region": "us-east-1",
                    "bucket": "terraformstack-tfstate-111122223333-us-east-1"}
        network = module.resolve(common, platform, "simulator", "simulator", "simulator-network")
        dependent = module.resolve(common, platform, "simulator", "simulator", "simulator-dependent")
        uat = module.resolve(common, platform, "entity-a", "uat", "network")
        prod = module.resolve(common, platform, "entity-a", "prod", "eks")
        local = module.resolve(common, platform, "platform", "hub", "iacstack-demo-ec2")
        self.assertEqual(len({x["backend"]["key"] for x in (network, dependent, uat, prod)}), 4)
        for target in (network, dependent, uat, prod):
            self.assertEqual(target["backend"]["bucket"], platform["bucket"])
            self.assertTrue(target["backend"]["use_lockfile"])
            self.assertTrue(target["backend"]["encrypt"])
        self.assertEqual(uat["backend"]["key"], "backend/entity-a/uat/network/terraform.tfstate")
        self.assertEqual(uat, module.resolve(common, platform, "entity-a", "uat", "network",
                                             "contoso-bank", "contoso-bank-uat"))
        with self.assertRaisesRegex(ValueError, "namespace diverge"):
            module.resolve(common, platform, "entity-a", "uat", "network", "contoso-bank", "platform-system")
        with self.assertRaisesRegex(ValueError, "namespace diverge"):
            module.resolve(common, platform, "entity-a", "uat", "network", "contoso-bank", "contoso-bank-prd")
        workload = module.resolve(common, platform, "entity-a", "uat", "eks")
        self.assertNotEqual(workload["backend"]["key"], uat["backend"]["key"])
        backend_roots = {module.resolve(common, platform, "entity-a", "uat", slot)["backend"]["key"]
                         for slot in ("iam", "network", "eks", "object-storage", "database", "observability")}
        self.assertEqual(len(backend_roots), 6)
        self.assertIn("backend/entity-a/uat/observability/terraform.tfstate", backend_roots)
        with self.assertRaisesRegex(ValueError, "apenas na Spoke UAT"):
            module.resolve(common, platform, "entity-a", "prod", "observability")
        with self.assertRaises(ValueError):
            module.resolve(common, platform, "entity-a", "uat", "spoke-foundation")
        self.assertTrue(uat["target"]["roleArn"].endswith(":role/TerraformExecution-entity-a-uat"))
        self.assertTrue(prod["target"]["roleArn"].endswith(":role/TerraformExecution-entity-a-prod"))
        self.assertEqual(local["target"]["roleArn"], "arn:aws:iam::111122223333:role/TerraformExecution-platform-hub")
        self.assertEqual(local["backend"]["key"], "backend/platform/hub/iacstack-demo-ec2/terraform.tfstate")
        self.assertNotEqual(uat["target"]["accountId"], prod["target"]["accountId"])
        common["entities"]["entity-b"] = {"environments": {"uat": {"accountId": "444455556666", "region": "us-east-1"}}}
        other = module.resolve(common, platform, "entity-b", "uat", "network")
        self.assertEqual(other["target"]["roleArn"], "arn:aws:iam::444455556666:role/TerraformExecution-entity-b-uat")
        self.assertNotEqual(other["backend"]["key"], uat["backend"]["key"])
        with self.assertRaises(ValueError):
            module.resolve(common, dict(platform, accountId="777788889999"), "entity-a", "uat", "network")
        with self.assertRaises(KeyError):
            module.resolve(common, platform, "entity-a", "unknown", "network")
        with self.assertRaises(ValueError):
            module.resolve(common, platform, "entity-a", "uat", "../network")
        with self.assertRaises(ValueError):
            module.resolve(common, dict(platform, bucket="untrusted-bucket"), "entity-a", "uat", "network")

    def test_plan_review_html_uses_official_cli(self):
        pipeline = (PIPELINE / "pipeline.sh").read_text()
        self.assertIn(
            'iacstack report plan --output /tmp/plan-review.html < "$workspace/plan.json"',
            pipeline,
        )

    def test_native_plan_log_redacts_copies_of_sensitive_values(self):
        spec = importlib.util.spec_from_file_location("redact_plan_log", PIPELINE / "redact-plan-log.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        native = ('  ~ label = "antes" -> "depois"\n'
                  '  ~ output = "credencial-ficticia" -> (known after apply)\n'
                  '  ~ document = <<-EOT\n      primeira linha\n      segunda linha\n    EOT\n')
        plan = {"resource_changes": [{"change": {
            "before": {"nested": ["credencial-ficticia"], "text": "primeira linha\nsegunda linha"},
            "before_sensitive": {"nested": [True], "text": True},
        }}]}
        public = module.redact(native, plan)
        self.assertIn('  ~ label = "antes" -> "depois"', public)
        self.assertIn("~ output = (sensitive value) -> (known after apply)", public)
        self.assertNotIn("credencial-ficticia", public)
        self.assertNotIn("segunda linha", public)
        self.assertEqual(module.redact(native, {}), native)

    def test_workspace_integrity(self):
        spec = importlib.util.spec_from_file_location("workspace_integrity", PIPELINE / "workspace-integrity.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        with tempfile.TemporaryDirectory() as directory:
            workspace = Path(directory)
            root = workspace / "source" / "stack"
            root.mkdir(parents=True)
            for name in ("main.tf", ".terraform.lock.hcl"):
                (root / name).write_text("original")
            for name in ("plan.bin", "variables.tfvars.json", "plan.json", "policy-context.json"):
                (workspace / name).write_text("original")
            args = (workspace, "stack", "a" * 40, "b" * 64, "c" * 64)
            original = module.manifest(*args)
            for path in (root / "main.tf", root / ".terraform.lock.hcl", workspace / "variables.tfvars.json", workspace / "plan.bin"):
                path.write_text("changed")
                self.assertNotEqual(original, module.manifest(*args))
                path.write_text("original")
            self.assertEqual(original, module.manifest(*args))
            (root / "unexpected.tf").write_text("extra")
            self.assertNotEqual(original, module.manifest(*args))
            (root / "unexpected.tf").unlink()
            (root / "link").symlink_to("/tmp")
            with self.assertRaises(ValueError):
                module.manifest(*args)

    def test_optional_inputs_and_lifecycle_defaults(self):
        self.validator.validate(self.example())
        self.validator.validate(self.example(inputs={"anything": "any value"}))
        self.validator.validate(self.example(workflowRef={"name": "custom-workflow"}))
        self.validator.validate(self.example(sourceRef={
            "repository": "opaque-repository", "path": "stacks/network", "version": "v1.2.3",
        }))
        properties = self.schema["properties"]["spec"]["properties"]
        self.assertEqual(properties["sourceRef"]["properties"]["version"]["default"], "latest")
        self.assertFalse(properties["lifecycle"]["properties"]["destroy"]["default"])
        self.assertEqual(properties["lifecycle"]["properties"]["deletionPolicy"]["default"], "Retain")

    def test_previous_fields_and_invalid_types_are_rejected(self):
        for request in (
            {"spec": {}},
            self.example(sourceRef={"name": "foundation-stacks", "path": "a"}),
            self.example(sourceRef={"repository": "repo", "path": "a", "name": "old"}),
            self.example(sourceRef={"repository": "repo", "path": "/absolute"}),
            self.example(inputs={"scope": ["one", "two"]}),
            self.example(context={"scope": "old"}),
            self.example(workflowRef={"name": "../custom"}),
            self.example(workflowRef={}),
            self.example(target={"entity": "entity-a", "environment": "uat"}),
            self.example(configuration={"version": "latest"}),
            self.example(timeout={"apply": "15m"}),
            self.example(healthChecks=[]),
            self.example(module={"name": "old"}),
            self.example(reconciliation={"driftCheckInterval": "garbage"}),
            self.example(lifecycle={"destroy": "true"}),
            self.example(lifecycle={"deletionPolicy": "Delete"}),
            self.example(lifecycle={"destroyResourcesOnDeletion": True}),
            self.example(reconciliation={"retryPolicy": {"strategy": "Always"}}),
        ):
            with self.subTest(request=request), self.assertRaises(ValidationError):
                self.validator.validate(request)

    def test_controls_and_workflow_contract(self):
        self.validator.validate(self.example(
            dependsOn=[{"name": "network-uat"}], suspend=True,
            reconciliation={"driftCheckInterval": "6h", "retryPolicy": {
                "strategy": "ExponentialBackoff", "interval": "5m", "maxInterval": "1h",
            }},
            lifecycle={"destroy": False, "deletionPolicy": "Destroy"},
        ))
        template = yaml.safe_load((PIPELINE / "workflowtemplate.yaml").read_text(encoding="utf-8"))
        config = yaml.safe_load(CONTROLLER_VALUES.read_text(encoding="utf-8"))
        transport = next(w["parameters"] for w in config["workflows"] if w["name"] == config["defaultWorkflow"])
        inputs = {p["name"] for p in template["spec"]["arguments"]["parameters"]}
        self.assertEqual(inputs, {transport["input"]["intent"]})
        templates = {item["name"]: item for item in template["spec"]["templates"]}
        steps = lambda name: [item["name"] for group in templates[name]["steps"] for item in group]
        self.assertEqual(steps("reconcile"), ["resolve", "prepare", "execute", "cleanup"])
        self.assertEqual(steps("execute"), ["init", "validate", "plan", "opa", "decision",
                                            "approval", "authorize", "apply", "verify"])
        outputs = {p["globalName"] for t in templates.values()
                   for p in t.get("outputs", {}).get("parameters", []) if "globalName" in p}
        self.assertTrue(set(transport["output"].values()).issubset(outputs))
        self.assertEqual(templates["opa"]["container"]["command"], ["/opa"])
        self.assertNotIn("volumes", templates["resolve"])
        self.assertEqual(template["spec"]["artifactRepositoryRef"]["configMap"], "iacstack-artifact-repository")
        self.assertFalse(any("persistentVolumeClaim" in volume for volume in template["spec"]["volumes"]))
        for name in ("prepare", "init", "plan", "apply"):
            artifact = templates[name]["outputs"]["artifacts"][0]
            self.assertIn("{{workflow.uid}}", artifact["s3"]["key"])
        self.assertEqual(templates["opa"]["inputs"]["artifacts"][0]["name"], "policy-input")
        self.assertEqual(templates["approval"]["suspend"]["duration"], "24h")
        approval = next(step for group in templates["execute"]["steps"] for step in group
                        if step["name"] == "approval")
        self.assertNotIn("arguments", approval)
        self.assertNotIn("workflows.argoproj.io/display-name", templates["approval"].get("annotations", {}))
        self.assertIn({"name": "plan-summary", "globalName": "plan-summary",
                       "valueFrom": {"path": "/tmp/plan-summary"}},
                      templates["plan"]["outputs"]["parameters"])
        self.assertEqual(templates["approval"]["inputs"]["parameters"], [
            {"name": "approval", "default": "Reject", "enum": ["Reject", "Approve"],
             "description": "{{workflow.outputs.parameters.plan-summary}}. Open the **plan** node and read its logs or the **plan-review** artifact before deciding. Replacements are counted separately."},
        ])
        self.assertEqual(templates["approval"]["outputs"]["parameters"], [
            {"name": "approval", "valueFrom": {"supplied": {}, "default": "Reject"}},
        ])
        authorize = next(step for group in templates["execute"]["steps"] for step in group
                         if step["name"] == "authorize")
        arguments = {p["name"]: p["value"] for p in authorize["arguments"]["parameters"]}
        self.assertEqual(set(arguments), {"decision", "plan-hash", "approval"})
        self.assertEqual(arguments["plan-hash"], "{{steps.plan.outputs.parameters.plan-hash}}")
        self.assertIn("steps.approval.outputs.parameters.approval", arguments["approval"])
        self.assertIn("plan-hash", {p["name"] for p in templates["plan"]["outputs"]["parameters"]})
        review = next(artifact for artifact in templates["plan"]["outputs"]["artifacts"]
                      if artifact["name"] == "plan-review")
        self.assertEqual(review["archive"], {"none": {}})
        self.assertTrue(review["path"].endswith("/plan-review.txt"))
        self.assertIn("drift-detected", {p["name"] for p in templates["plan"]["outputs"]["parameters"]})
        self.assertIn("manifest-hash", {p["name"] for p in templates["apply"]["inputs"]["parameters"]})
        self.assertNotIn("bridge", templates)
        self.assertNotIn("bridge-needed", {p["name"] for p in templates["decision"]["outputs"]["parameters"]})
        script = (PIPELINE / "pipeline.sh").read_text(encoding="utf-8")
        self.assertNotIn("publish_bridge", script)
        self.assertNotIn("bridge_parameters", script)
        cleanup_step = template["spec"]["templates"][0]["steps"][-1][0]
        self.assertEqual(cleanup_step["continueOn"], {"failed": True, "error": True})
        self.assertEqual(templates["cleanup"]["container"]["args"], ["cleanup"])
        confirmed = {p.get("globalName") for p in templates["prepare"]["outputs"]["parameters"]}
        self.assertIn(transport["output"]["resolvedSource"], confirmed)
        for name in ["resolve", "prepare", "init", "validate", "plan", "apply", "verify", "cleanup"]:
            self.assertEqual(templates[name]["container"]["image"], "iacstack-runner:local")


if __name__ == "__main__":
    unittest.main()

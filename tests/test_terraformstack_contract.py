#!/usr/bin/env python3
"""Verifica o contrato v1alpha1 e o transporte da pipeline."""

import json
import importlib.util
import tempfile
from pathlib import Path
import unittest

import yaml
from jsonschema import Draft7Validator, ValidationError

ROOT = Path(__file__).resolve().parents[1]
TERRAFORMSTACK = ROOT / "control-plane/terraformstack"
CRD = TERRAFORMSTACK / "crd/terraformstack.yaml"
SIMULATOR = TERRAFORMSTACK / "examples/simulator/stacks.yaml"
CONTROLLER = TERRAFORMSTACK / "controller"
PIPELINE = ROOT / "workflow-plane/argo-workflows/terraformstack"


class TerraformStackContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        crd = yaml.safe_load(CRD.read_text(encoding="utf-8"))
        cls.schema = crd["spec"]["versions"][0]["schema"]["openAPIV3Schema"]
        Draft7Validator.check_schema(cls.schema)
        spec = cls.schema["properties"]["spec"]
        for fields in (spec, spec["properties"]["sourceRef"]):
            fields["additionalProperties"] = False
        cls.validator = Draft7Validator(cls.schema)

    @staticmethod
    def example(**changes):
        spec = {"sourceRef": {"repository": "https://example.org/stacks.git", "path": "stacks/network"}}
        spec.update(changes)
        return {"spec": spec}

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
                self.assertEqual(manifest["spec"]["context"], profile["context"])

    def test_spoke_manifests_match_pipeline_profile(self):
        profile = json.loads((PIPELINE / "aws-spoke.json").read_text(encoding="utf-8"))
        root = TERRAFORMSTACK / "examples/spoke-uat"
        manifests = [yaml.safe_load(path.read_text(encoding="utf-8"))
                     for path in sorted(root.rglob("stack.yaml"))]
        self.assertEqual({item["metadata"]["name"] for item in manifests}, set(profile["stacks"]))
        self.assertEqual(profile["context"], {"entity": "entity-a", "environment": "uat"})
        self.assertEqual({item["stack"] for item in profile["stacks"].values()}, {"network", "eks"})
        for manifest in manifests:
            name = manifest["metadata"]["name"]
            with self.subTest(stack=name):
                self.validator.validate(manifest)
                self.assertEqual(manifest["metadata"]["namespace"], profile["stackNamespace"])
                self.assertEqual(manifest["spec"]["sourceRef"]["path"], profile["stacks"][name]["path"])
                self.assertEqual(manifest["spec"]["sourceRef"]["repository"], profile["repository"])
                self.assertEqual(manifest["spec"]["context"], profile["context"])
                self.assertEqual(manifest["spec"]["reconciliation"]["retryPolicy"]["strategy"], "None")
                self.assertEqual(manifest["spec"].get("dependsOn", []),
                                 [{"name": "entity-a-uat-network"}] if name.endswith("-eks") else [])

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
        local = module.resolve(common, platform, "platform", "hub", "network")
        self.assertEqual(len({x["backend"]["key"] for x in (network, dependent, uat, prod)}), 4)
        for target in (network, dependent, uat, prod):
            self.assertEqual(target["backend"]["bucket"], platform["bucket"])
            self.assertTrue(target["backend"]["use_lockfile"])
            self.assertTrue(target["backend"]["encrypt"])
        self.assertTrue(uat["target"]["roleArn"].endswith(":role/TerraformExecution-entity-a-uat"))
        self.assertTrue(prod["target"]["roleArn"].endswith(":role/TerraformExecution-entity-a-prod"))
        self.assertEqual(local["target"]["roleArn"], "arn:aws:iam::111122223333:role/TerraformExecution-platform-hub")
        self.assertEqual(local["backend"]["key"], "backend/platform/hub/network/terraform.tfstate")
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

    def test_plan_review_redacts_values_and_bounds_the_inline_parameter(self):
        spec = importlib.util.spec_from_file_location("plan_review", PIPELINE / "plan-review.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        context = {
            "context": {"entity": "entity-a", "environment": "uat"},
            "revision": "b" * 40,
            "target": {"type": "aws", "accountId": "111122223333", "region": "us-east-1"},
        }
        changes = [{
            "address": 'aws_vpc.network["segredo-indice"]',
            "change": {
                "actions": ["update"],
                "before": {"cidr_block": "10.80.0.0/16", "ipv6_cidr_block": "2001:db8::/56",
                           "enable_dns_support": True, "tags": {"Token": "segredo-anterior"}},
                "after": {"cidr_block": "10.81.0.0/16", "ipv6_cidr_block": "2001:db8:1::/56",
                          "tags": {"Token": "segredo-novo"}},
                "after_sensitive": {"ipv6_cidr_block": True},
                "after_unknown": {"enable_dns_support": True},
            },
        }, {
            "address": "aws_subnet.private[0]",
            "change": {"actions": ["create", "delete"]},
        }]
        changes.extend({"address": f"aws_subnet.private[{i}]", "change": {"actions": ["create"]}}
                       for i in range(1, 700))
        plan_hash = "a" * 64
        report = module.render({"resource_changes": changes}, context, "apply", plan_hash)
        summary = module.inline_report(report)
        self.assertIn(plan_hash, summary)
        self.assertIn("10.80.0.0/16 → 10.81.0.0/16", summary)
        self.assertIn("ipv6_cidr_block: sensível", summary)
        self.assertIn("enable_dns_support: true → conhecido após apply", summary)
        self.assertIn("substituir (criar antes de excluir)", summary)
        self.assertIn("plan-review", summary)
        self.assertNotIn("2001:db8", report)
        self.assertNotIn("segredo", report)
        self.assertIn("aws_subnet.private[699]", report)
        self.assertLessEqual(len(summary.encode("utf-8")), module.SUMMARY_LIMIT)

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

    def test_optional_context_and_version(self):
        self.validator.validate(self.example())
        self.validator.validate(self.example(context={"anything": "any value"}))
        self.validator.validate(self.example(workflowRef={"name": "custom-workflow"}))
        self.validator.validate(self.example(sourceRef={
            "repository": "opaque-repository", "path": "stacks/network", "version": "v1.2.3",
        }))
        properties = self.schema["properties"]["spec"]["properties"]
        self.assertEqual(properties["sourceRef"]["properties"]["version"]["default"], "latest")
        self.assertFalse(properties["lifecycle"]["properties"]["destroy"]["default"])
        self.assertFalse(properties["lifecycle"]["properties"]["destroyResourcesOnDeletion"]["default"])

    def test_previous_fields_and_invalid_types_are_rejected(self):
        for request in (
            {"spec": {}},
            self.example(sourceRef={"name": "foundation-stacks", "path": "a"}),
            self.example(sourceRef={"repository": "repo", "path": "a", "name": "old"}),
            self.example(sourceRef={"repository": "repo", "path": "/absolute"}),
            self.example(context={"scope": ["one", "two"]}),
            self.example(workflowRef={"name": "../custom"}),
            self.example(workflowRef={}),
            self.example(target={"entity": "entity-a", "environment": "uat"}),
            self.example(configuration={"version": "latest"}),
            self.example(timeout={"apply": "15m"}),
            self.example(healthChecks=[]),
            self.example(module={"name": "old"}),
            self.example(reconciliation={"driftCheckInterval": "garbage"}),
            self.example(lifecycle={"destroy": "true"}),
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
            lifecycle={"destroy": False, "destroyResourcesOnDeletion": False},
        ))
        template = yaml.safe_load((PIPELINE / "workflowtemplate.yaml").read_text(encoding="utf-8"))
        config = yaml.safe_load((CONTROLLER / "controller-config.yaml").read_text(encoding="utf-8"))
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
        self.assertEqual(template["spec"]["artifactRepositoryRef"]["configMap"], "terraformstack-artifact-repository")
        self.assertFalse(any("persistentVolumeClaim" in volume for volume in template["spec"]["volumes"]))
        for name in ("prepare", "init", "plan", "apply"):
            artifact = templates[name]["outputs"]["artifacts"][0]
            self.assertIn("{{workflow.uid}}", artifact["s3"]["key"])
        self.assertEqual(templates["opa"]["inputs"]["artifacts"][0]["name"], "policy-input")
        self.assertEqual(templates["approval"]["suspend"]["duration"], "24h")
        approval = next(step for group in templates["execute"]["steps"] for step in group
                        if step["name"] == "approval")
        for parameter in ("plan-summary", "plan-hash"):
            self.assertIn({"name": parameter}, templates["approval"]["inputs"]["parameters"])
            self.assertIn({"name": parameter,
                           "value": "{{steps.plan.outputs.parameters." + parameter + "}}"},
                          approval["arguments"]["parameters"])
        self.assertIn("plan-review", {artifact["name"] for artifact in templates["plan"]["outputs"]["artifacts"]})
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
            self.assertEqual(templates[name]["container"]["image"], "terraformstack-runner:local")


if __name__ == "__main__":
    unittest.main()

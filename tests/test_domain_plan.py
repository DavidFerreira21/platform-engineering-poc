import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("domain_plan", ROOT / "labs/domain_plan.py")
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)
FATURAS = "data-plane/entity-a/domains/faturas/domain.yaml"
AUTORIZADOR = "data-plane/entity-a/domains/autorizador/domain.yaml"


class DomainPlanTests(unittest.TestCase):
    def example(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name).resolve()
        for source in ("foundation/config/common.yaml", "foundation/config/entity-a/uat/environment.yaml", FATURAS):
            dest = root / source
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes((ROOT / source).read_bytes())
        config = root / AUTORIZADOR
        config.parent.mkdir(parents=True)
        config.write_text("entity: contoso-bank\ndomain: autorizador\nowners: [team-autorizador]\nenvironments: [uat]\n", encoding="utf-8")
        return root

    def test_make_public_entrypoint_preview_only(self):
        p = subprocess.run(
            ["make", "domain-plan", f"DOMAIN_CONFIG={FATURAS}"],
            cwd=ROOT, capture_output=True, text=True, check=True,
        )
        out = json.loads(p.stdout)
        self.assertEqual(out["execution"], "preview-only")
        self.assertEqual(out["domain"], "faturas")
        self.assertNotIn("accountId", p.stdout)
        self.assertNotIn("IaCStack", p.stdout)

    def test_deterministic_distinct_domain_and_part(self):
        root = self.example()
        faturas = MODULE.domain_plan(root, FATURAS, "uat")
        autorizador = MODULE.domain_plan(root, AUTORIZADOR, "uat")
        self.assertEqual(faturas, MODULE.domain_plan(root, FATURAS, "uat"))
        proposals = set()
        refs = set()
        for plan in (faturas, autorizador):
            self.assertEqual([p["part"] for p in plan["parts"]], ["pci", "non-pci"])
            for part in plan["parts"]:
                prop = part["objectStorage"]["proposal"]
                self.assertEqual(prop["kind"], "ObjectStorageProposal")
                self.assertEqual(prop["spec"]["execution"], "preview-only")
                self.assertIs(prop["spec"]["private"], True)
                self.assertEqual(prop["spec"]["part"], part["namespace"]["clusterRole"])
                self.assertEqual(part["namespace"]["name"], plan["domain"])
                self.assertEqual(part["database"]["clusterScope"], part["part"])
                self.assertEqual(part["database"]["allocation"], "logical")
                self.assertEqual(part["observability"]["identity"]["part"], part["part"])
                proposals.add(prop["metadata"]["name"])
                refs.add(part["objectStorage"]["reference"])
                refs.add(part["database"]["reference"])
        self.assertEqual(len(proposals), 4)
        self.assertEqual(len(refs), 8)

    def test_declared_part_only_and_target_must_exist(self):
        root = self.example()
        config = root / AUTORIZADOR
        config.write_text(config.read_text() + "parts: [non-pci]\n", encoding="utf-8")
        parts = MODULE.domain_plan(root, AUTORIZADOR, "uat")["parts"]
        self.assertEqual([p["part"] for p in parts], ["non-pci"])
        env = root / "foundation/config/entity-a/uat/environment.yaml"
        env.write_text(env.read_text().replace("eksNonPci: true", "eksNonPci: false"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "baseline"):
            MODULE.domain_plan(root, AUTORIZADOR, "uat")

    def test_reject_path_and_context_injection(self):
        root = self.example()
        for path in (f"../{FATURAS}", str(root / FATURAS), "foundation/config/common.yaml"):
            with self.subTest(path=path), self.assertRaises(ValueError):
                MODULE.domain_plan(root, path, "uat")
        with self.assertRaisesRegex(ValueError, "não declarado"):
            MODULE.domain_plan(root, FATURAS, "prod")
        config = root / AUTORIZADOR
        before = config.read_text()
        for invalid in ("bucket: selected\n", "accountId: '123456789012'\n", "parts: [pci, pci]\n",
                        "parts: [anywhere]\n", "owners: [attacker]\n"):
            config.write_text(before + invalid, encoding="utf-8")
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                MODULE.domain_plan(root, AUTORIZADOR, "uat")
        config.write_text(before.replace("contoso-bank", "other-bank"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "diverge"):
            MODULE.domain_plan(root, AUTORIZADOR, "uat")
        config.unlink()
        config.symlink_to(root / FATURAS)
        with self.assertRaisesRegex(ValueError, "simbólicos"):
            MODULE.domain_plan(root, AUTORIZADOR, "uat")

    def test_s3_proposal_rejects_ambiguous_or_oversized_input(self):
        self.assertNotEqual(
            MODULE.object_storage_proposal("contoso-bank", "uat", "foo-non", "pci", "default")["metadata"]["name"],
            MODULE.object_storage_proposal("contoso-bank", "uat", "foo", "non-pci", "default")["metadata"]["name"],
        )
        for inputs in [
            ("contoso-bank", "uat", "../faturas", "pci", "default"),
            ("contoso-bank", "uat", "faturas", "other", "default"),
            ("a" * 62, "uat", "faturas", "pci", "default"),
        ]:
            with self.subTest(inputs=inputs), self.assertRaises(ValueError):
                MODULE.object_storage_proposal(*inputs)


if __name__ == "__main__":
    unittest.main()

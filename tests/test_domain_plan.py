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
FATURAS = "data-plane/contoso-bank/domains/faturas/domain.yaml"
AUTORIZADOR = "data-plane/contoso-bank/domains/autorizador/domain.yaml"
ENV_BASE = Path("foundation/config/contoso-bank/uat")
FATURAS_FLAGS = ENV_BASE / "domains/faturas.yaml"
AUTORIZADOR_FLAGS = ENV_BASE / "domains/autorizador.yaml"


class DomainPlanTests(unittest.TestCase):
    def example(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name).resolve()
        for source in ("foundation/config/common.yaml", "foundation/config/eks.yaml",
                       ENV_BASE / "environment.yaml", ENV_BASE / "eks.yaml", FATURAS_FLAGS, FATURAS):
            dest = root / source
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes((ROOT / source).read_bytes())
        (root / AUTORIZADOR_FLAGS).write_bytes((root / FATURAS_FLAGS).read_bytes())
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

    def test_directory_alias_does_not_change_the_preview_and_is_unique(self):
        root = self.example()
        canonical = MODULE.domain_plan(root, FATURAS, "uat")
        registry = root / "foundation/config/common.yaml"
        original = registry.read_text()

        # A revision predating the alias still uses its own physical directory.
        registry.write_text("".join(line for line in original.splitlines(keepends=True)
                                    if "configDirectory:" not in line))
        (root / "foundation/config/contoso-bank").rename(root / "foundation/config/entity-a")
        (root / "data-plane/contoso-bank").rename(root / "data-plane/entity-a")
        self.assertEqual(canonical, MODULE.domain_plan(
            root, FATURAS.replace("contoso-bank", "entity-a"), "uat"))

        (root / "foundation/config/entity-a").rename(root / "foundation/config/contoso-bank")
        (root / "data-plane/entity-a").rename(root / "data-plane/contoso-bank")
        registry.write_text(original + "  another:\n    configDirectory: contoso-bank\n")
        with self.assertRaises(ValueError):
            MODULE.domain_plan(root, FATURAS, "uat")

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
        env = root / "foundation/config/contoso-bank/uat/environment.yaml"
        env.write_text(env.read_text().replace("eksNonPci: true", "eksNonPci: false"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "baseline"):
            MODULE.domain_plan(root, AUTORIZADOR, "uat")

    def test_disabled_capabilities_are_absent_without_changing_other_parts(self):
        root = self.example()
        path = root / AUTORIZADOR_FLAGS
        path.write_text(
            "objectStorage: {pci: false, nonPci: true}\ndatabase: {pci: true, nonPci: false}\n",
            encoding="utf-8",
        )
        pci, non_pci = MODULE.domain_plan(root, AUTORIZADOR, "uat")["parts"]
        self.assertNotIn("objectStorage", pci)
        self.assertNotIn("database", non_pci)
        self.assertIn("database", pci)
        self.assertIn("objectStorage", non_pci)
        self.assertEqual(pci["namespace"]["name"], "autorizador")
        self.assertIn("observability", non_pci)

    def test_require_agreeing_spoke_flags_and_keep_management(self):
        root = self.example()
        env = root / ENV_BASE / "environment.yaml"
        original = env.read_text()
        env.write_text(original.replace("eksManagement: true", "eksManagement: false"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "eksManagement"):
            MODULE.domain_plan(root, FATURAS, "uat")
        env.write_text(original.replace("eksPci: true", "eksPci: false"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "diverge"):
            MODULE.domain_plan(root, FATURAS, "uat")
        eks = root / ENV_BASE / "eks.yaml"
        eks.write_text(eks.read_text().replace("    pci: true", "    pci: false"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "parte ausente"):
            MODULE.domain_plan(root, FATURAS, "uat")
        (root / FATURAS_FLAGS).write_text(
            "objectStorage: {pci: false, nonPci: true}\ndatabase: {pci: false, nonPci: true}\n",
            encoding="utf-8",
        )
        parts = MODULE.domain_plan(root, FATURAS, "uat")["parts"]
        self.assertEqual([p["part"] for p in parts], ["non-pci"])

    def test_eks_layers_use_environment_over_entity_over_baseline(self):
        root = self.example()
        (root / ENV_BASE.parent / "eks.yaml").write_text(
            "eks: {clusters: {pci: false}}\n", encoding="utf-8",
        )
        # The UAT override still wins over the newly added middle layer.
        self.assertIn("pci", [p["part"] for p in MODULE.domain_plan(root, FATURAS, "uat")["parts"]])
        (root / ENV_BASE / "eks.yaml").unlink()
        with self.assertRaisesRegex(ValueError, "diverge"):
            MODULE.domain_plan(root, FATURAS, "uat")

    def test_domain_flags_fail_closed_and_require_exact_booleans(self):
        root = self.example()
        path = root / FATURAS_FLAGS
        original = path.read_text()
        for bad in ('"true"', "yes", "1", "null"):
            with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, "true ou false"):
                path.write_text(original.replace("pci: true", f"pci: {bad}"), encoding="utf-8")
                MODULE.domain_plan(root, FATURAS, "uat")
        for malformed in ("extra: true\n", "database: {}\n"):
            with self.subTest(malformed=malformed), self.assertRaises(ValueError):
                path.write_text(original + malformed, encoding="utf-8")
                MODULE.domain_plan(root, FATURAS, "uat")
        path.unlink()
        with self.assertRaisesRegex(ValueError, "não encontrada"):
            MODULE.domain_plan(root, FATURAS, "uat")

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

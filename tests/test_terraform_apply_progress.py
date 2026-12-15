#!/usr/bin/env python3
"""Exercita o filtro e a montagem do apply sem Terraform, cluster ou AWS."""

from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
PIPELINE = ROOT / "workflow-plane/argo-workflows/iacstack"
FILTER = PIPELINE / "apply-progress.py"


class ApplyProgressTest(unittest.TestCase):
    def filter(self, lines):
        return subprocess.run(
            [sys.executable, str(FILTER)], input="\n".join(lines) + "\n",
            capture_output=True, text=True, check=True,
        ).stdout.splitlines()

    def test_fixed_events_never_print_address_or_id(self):
        self.assertEqual(self.filter([
            "Acquiring state lock. This may take a few moments...",
            'module.privatecustomer["account\\"-42"].aws_s3_bucket.privatename["private-key"]: Creating...',
            'aws_s3_bucket.privatename[4]: Still creating... [1m10s elapsed]',
            'aws_s3_bucket.privatename["private"]: Creation complete after 1m24s [id=bucket-identifier]',
            "aws_subnet.private: Modifying...",
            "aws_subnet.private: Modifications complete after 2s [id=subnet-secret]",
            "aws_subnet.private: Destroying...",
            "aws_subnet.private: Destruction complete after 4s",
            "Apply complete! Resources: 1 added, 1 changed, 1 destroyed.",
            "Destroy complete! Resources: 2 destroyed.",
            "Releasing state lock. This may take a few moments...",
        ]), [
            "Aguardando o lock do state.",
            "Criação de recurso iniciada.",
            "Criação de recurso em andamento (1m10s).",
            "Criação de recurso concluída em 1m24s.",
            "Alteração de recurso iniciada.",
            "Alteração de recurso concluída em 2s.",
            "Destruição de recurso iniciada.",
            "Destruição de recurso concluída em 4s.",
            "Resumo do apply: 1 criados, 1 alterados, 1 destruídos.",
            "Resumo do destroy: 2 destruídos.",
            "Liberando o lock do state.",
        ])

    def test_untrusted_lines_and_diagnostic_tails_are_not_displayed(self):
        self.assertEqual(self.filter([
            "Outputs:",
            "db_password = renderedSecret",
            'module.x["ssm/token"].terraform_data.fixture (local-exec): Creating...',
            "resource: Creating... TOKEN_FOLLOWS",
            "resource: Still creating... [secret elapsed]",
            "Apply complete! Resources: malicious added, 0 changed, 0 destroyed.",
            "Apply complete! Resources: 1 added, 0 changed, 0 destroyed. extraneous",
            "Error: CustomerIdentifierException az-account=555555555555",
            "  with module.run[\"customer\"].resource.secret,",
            "expected a permission named iam:TokenCanAppearHere",
            "Error: another secret or error code",
        ]), ["O Terraform/OpenTofu reportou um erro. A saída bruta não é exibida."])

    def test_real_apply_capture_preserves_private_log_and_failure(self):
        source = (PIPELINE / "pipeline.sh").read_text()
        # Execute o mesmo bloco do workflow, injetando apenas o binário fake.
        capture = source.split("    echo 'Executando o plano aprovado;", 1)[1].split("\n    ;;", 1)[0]
        block = "    echo 'Executando o plano aprovado;" + capture
        block = block.replace("/platform/scripts/apply-progress.py", str(FILTER))
        raw = "aws_subnet.private: Creation complete after 5s [id=never-display]\n"
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            fake = directory / "terraform-fake"
            fake.write_text('#!/usr/bin/env bash\nprintf "%s\\n" '
                            '"aws_subnet.private: Creation complete after 5s [id=never-display]"\n'
                            'exit "$FAKE_RESULT"\n')
            fake.chmod(0o755)
            for code in (0, 5):
                (directory / "apply-status").unlink(missing_ok=True)
                process = subprocess.run(
                    ["bash", "-c", "set -euo pipefail\n" + block], text=True, capture_output=True,
                    env={"PATH": "/usr/bin:/bin", "workspace": temp, "root": temp,
                         "approved": str(directory / "approved"), "IAC_BIN": str(fake),
                         "FAKE_RESULT": str(code)},
                )
                self.assertEqual(process.returncode, 0 if code == 0 else 1, process.stderr)
                self.assertIn("Criação de recurso concluída em 5s.", process.stdout)
                self.assertNotIn("never-display", process.stdout + process.stderr)
                self.assertEqual((directory / "apply.log").read_text(), raw)
                self.assertEqual((directory / "apply-status").exists(), code == 0)


if __name__ == "__main__":
    unittest.main()

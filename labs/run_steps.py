#!/usr/bin/env python3
"""Executa exclusivamente os blocos de instalação marcados nos guias."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
GUIDES = {
    "01": "01-platform-management-cluster.md",
    "02": "02-argocd-central.md",
    "03": "03-argo-workflows.md",
    "04": "04-iacstack-crd.md",
    "05": "05-iacstack-runtime.md",
    "06": "06-iacstack-simulator.md",
    "07": "07-crossplane-core.md",
    "08": "08-crossplane-gitops.md",
}
MARK = "<!-- make:up -->"
PATTERN = re.compile(r"^<!-- make:up -->\n```bash\n(.*?)\n```$", re.M | re.S)


def commands(step):
    text = (ROOT / "labs" / GUIDES[step]).read_text()
    blocks = PATTERN.findall(text)
    if not blocks or len(blocks) != text.count(MARK):
        raise ValueError(f"Blocos make:up inválidos na etapa {step}")
    return "set -euo pipefail\n" + "\n\n".join(blocks) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("steps", choices=GUIDES, nargs="+")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--show", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()
    scripts = [(step, commands(step)) for step in args.steps]
    for step, script in scripts:
        subprocess.run(["bash", "-n", "-c", script], cwd=ROOT, check=True)
        if args.show:
            print(f"# Etapa {step} — {GUIDES[step]}\n{script}", flush=True)
    if args.show or args.check:
        return
    subprocess.run(["bash", "labs/preflight.sh", "--tools"], cwd=ROOT, check=True)
    if os.environ.get("ECR") == "1" and any(step in {"04", "05"} for step in args.steps):
        # Fail before building AWS infrastructure if the complete candidate is missing.
        subprocess.run(["bash", "-c", "set -euo pipefail; source labs/hub.sh; "
                        "source labs/iacstack-release-mode.sh; rc_resolve"], cwd=ROOT, check=True)
    for step, script in scripts:
        print(f"\n=== Instalar etapa {step} — {GUIDES[step]} ===", flush=True)
        # bash -c mantém stdin do operador para SSO e aprovação Terraform.
        subprocess.run(["bash", "-c", script], cwd=ROOT, check=True)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, subprocess.CalledProcessError) as error:
        print(f"Instalação interrompida: {error}", file=sys.stderr)
        sys.exit(1)

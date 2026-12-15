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
    "argo-ui": "03-argo-ui.md",
    "04": "04-iacstack-crd.md",
    "05": "05-iacstack-runtime.md",
    "06": "06-iacstack-simulator.md",
    "07": "07-crossplane-core.md",
    "08": "08-crossplane-gitops.md",
    "13": "09-14-uat-spoke-foundation.md",
    "14": "14-uat-network.md",
    "15": "15-uat-eks.md",
    "16": "16-uat-management.md",
    "17": "17-uat-bridge.md",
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
    if os.environ.get("ECR", "0") != "0":
        parser.error("O modo de candidata privada foi removido. Use a release oficial sem ECR=1.")
    subprocess.run(["bash", "labs/preflight.sh", "--tools"], cwd=ROOT, check=True)
    for step, script in scripts:
        print(f"\n=== Instalar etapa {step} — {GUIDES[step]} ===", flush=True)
        # bash -c mantém stdin do operador para SSO e aprovação Terraform.
        result = subprocess.run(["bash", "-c", script], cwd=ROOT)
        if result.returncode:
            sys.exit(f"Etapa {step} interrompida (código {result.returncode}). Confira labs/{GUIDES[step]}.")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(f"Falha na verificação antes da instalação (código {error.returncode}).")
    except ValueError as error:
        print(f"Instalação interrompida: {error}", file=sys.stderr)
        sys.exit(1)

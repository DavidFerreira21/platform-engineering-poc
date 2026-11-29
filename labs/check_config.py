#!/usr/bin/env python3
"""Conferência local de configuração; não cria recursos nem imprime IDs."""
import json
from pathlib import Path
import re
import subprocess
import sys

import yaml

ROOT = Path(__file__).resolve().parents[1]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def github_url(url):
    url = url.strip()
    if url.startswith("git@github.com:"):
        url = "https://github.com/" + url.split(":", 1)[1]
    require(bool(re.fullmatch(r"https://github[.]com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", url)),
            "Use origin de um repositório GitHub acessível via HTTPS.")
    return url.removesuffix(".git") + ".git"


def check():
    common = yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text())
    platform = common["platform"]["aws"]
    ids = [platform["accountId"]]
    require(platform["region"] == "us-east-1",
            "O Hub de referência usa us-east-1; adaptar rede, AZs e backend antes de mudar a região.")
    for env in ("uat", "prod"):
        target = common["entities"]["entity-a"]["environments"][env]
        ids.append(target["accountId"])
        require(bool(re.fullmatch(r"[a-z]{2}-[a-z]+-[0-9]+", target["region"])), "Região de destino inválida.")
    require(all(isinstance(i, str) and re.fullmatch(r"[0-9]{12}", i) for i in ids)
            and len(set(ids)) == len(ids), "Informe os três Account IDs autorizados, distintos e entre aspas em common.yaml.")
    tf = common["terraform"]
    require(tf["backend"] == {"type": "s3", "bucketNamePattern": "terraformstack-tfstate-{accountId}-{region}",
                              "prefix": "backend", "encrypt": True, "use_lockfile": True}
            and tf["artifacts"] == {"prefix": "artifacts", "retentionDays": 7}
            and tf["execution"]["roleNamePattern"] == "TerraformExecution-{entity}-{environment}",
            "Preserve o contrato de backend, artifacts e roles da POC.")
    origin = github_url(subprocess.check_output(["git", "remote", "get-url", "origin"], cwd=ROOT, text=True))
    paths = [ROOT / "workflow-plane/argocd/demo/application.yaml"]
    paths.extend((ROOT / "workflow-plane/argocd/hub/catalog").rglob("*.yaml"))
    for path in paths:
        doc = yaml.safe_load(path.read_text())
        if doc.get("kind") != "Application":
            continue
        spec = doc["spec"]
        for src in spec.get("sources", [spec.get("source")]):
            if src and not src.get("chart"):
                require(github_url(src["repoURL"]) == origin,
                        f"Atualize repoURL para seu origin em {path.relative_to(ROOT)}.")
    profile = json.loads((ROOT / "workflow-plane/argo-workflows/terraformstack/simulator.json").read_text())
    require(profile["repository"] == origin and profile["gitOpsRepository"] == origin,
            "Atualize repository e gitOpsRepository em simulator.json.")
    for doc in yaml.safe_load_all((ROOT / "control-plane/terraformstack/examples/simulator/stacks.yaml").read_text()):
        require(doc["spec"]["sourceRef"]["repository"] == origin, "Atualize sourceRef.repository em stacks.yaml.")


if __name__ == "__main__":
    try:
        check()
    except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError, yaml.YAMLError) as exc:
        print(f"[ERRO] Cadastro/origem: {exc}. Consulte labs/00-prerequisites.md.", file=sys.stderr)
        sys.exit(1)

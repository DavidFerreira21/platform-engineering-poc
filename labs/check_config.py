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


def validate_common(common):
    entities = common["entities"]
    directories = [entry.get("configDirectory", key) for key, entry in entities.items()]
    require(all(isinstance(name, str) and re.fullmatch(r"[a-z][a-z0-9]*(?:-[a-z0-9]+)*", name)
                and name not in {"platform", "simulator"} for name in directories)
            and len(set(directories)) == len(directories),
            "Cada configDirectory deve ser um segmento único e sem caminhos relativos.")
    platform = common["platform"]["aws"]
    sso = common["sso"]
    require(bool(re.fullmatch(r"[\w-]+", sso["session"], re.ASCII)), "Nome da sessão SSO inválido.")
    region_pattern = r"[a-z]{2}-[a-z]+-[0-9]+"
    require(bool(re.fullmatch(region_pattern, sso["region"])), "Região do IAM Identity Center inválida.")
    ids = [platform["accountId"]]
    require(platform["region"] == "us-east-1",
            "O Hub de referência usa us-east-1; adaptar rede, AZs e backend antes de mudar a região.")
    for env in ("uat", "prod"):
        target = common["entities"]["entity-a"]["environments"][env]
        ids.append(target["accountId"])
        require(bool(re.fullmatch(region_pattern, target["region"])), "Região de destino inválida.")
    targets = common["entities"]["entity-a"]["environments"]
    for account in (platform, targets["uat"], targets["prod"]):
        require(bool(re.fullmatch(r"[\w+=,.@-]{1,32}", account["permissionSet"], re.ASCII)),
                "Informe o nome do permission set SSO de cada conta.")
    require(all(isinstance(i, str) and re.fullmatch(r"[0-9]{12}", i) for i in ids)
            and len(set(ids)) == len(ids), "Informe os três Account IDs autorizados, distintos e entre aspas em common.yaml.")
    tf = common["terraform"]
    require(tf["backend"] == {"type": "s3", "bucketNamePattern": "terraformstack-tfstate-{accountId}-{region}",
                              "prefix": "backend", "encrypt": True, "use_lockfile": True}
            and tf["artifacts"] == {"prefix": "artifacts", "retentionDays": 7}
            and tf["execution"]["roleNamePattern"] == "TerraformExecution-{entity}-{environment}",
            "Preserve o contrato de backend, artifacts e roles da POC.")



def origin_url(root=ROOT):
    return github_url(subprocess.check_output(["git", "remote", "get-url", "origin"], cwd=root, text=True))


def application_git_references(spec):
    return [src["repoURL"] for src in spec.get("sources", [spec.get("source")])
            if src and not src.get("chart") and not src["repoURL"].startswith("oci://")]


def repository_references(root=ROOT):
    """Lista apenas campos Git efetivos; preserva URLs dos charts e exemplos históricos."""
    paths = [root / "workflow-plane/argocd/demo/application.yaml"]
    paths.extend(sorted((root / "workflow-plane/argocd/hub/catalog").rglob("*.yaml")))
    for path in paths:
        doc = yaml.safe_load(path.read_text())
        if not doc or doc.get("kind") != "Application":
            continue
        spec = doc["spec"]
        refs = application_git_references(spec)
        if refs:
            yield path, "repoURL", refs
    for name in ("simulator.json", "aws-spoke.json"):
        path = root / "workflow-plane/argo-workflows/iacstack" / name
        profile = json.loads(path.read_text())
        yield path, "profile", [profile["repository"], profile["gitOpsRepository"]]
    paths = [root / "control-plane/iacstack/examples/simulator/stacks.yaml"]
    paths.extend(sorted((root / "control-plane/iacstack/examples/validation").glob("*.yaml")))
    paths.extend(sorted((root / "data-plane/contoso-bank/core-infrastructure/uat").rglob("stack.yaml")))
    paths.extend(sorted((root / "data-plane/contoso-bank/domains").glob("*/uat/infrastructure/*/stack.yaml")))
    for path in paths:
        refs = [doc["spec"]["sourceRef"]["repository"]
                for doc in yaml.safe_load_all(path.read_text())
                if doc and doc.get("kind") == "IaCStack"
                and doc.get("spec", {}).get("sourceRef", {}).get("repository")]
        if refs:
            yield path, "repository", refs


def check():
    validate_common(yaml.safe_load((ROOT / "foundation/config/common.yaml").read_text()))
    origin = origin_url()
    for path, _, refs in repository_references():
        require(all(ref == origin for ref in refs),
                f"Origem Git diverge em {path.relative_to(ROOT)}. Execute make configure.")


if __name__ == "__main__":
    try:
        check()
    except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError, yaml.YAMLError) as exc:
        print(f"[ERRO] Cadastro/origem: {exc}. Consulte labs/apoio/pre-requisitos.md.", file=sys.stderr)
        sys.exit(1)

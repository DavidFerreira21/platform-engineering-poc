#!/usr/bin/env python3
"""Resolve destinos sem aceitar bucket, role ou chave arbitrários do CR."""
import json
import re
import sys
from pathlib import Path

import yaml


def resolve(common, platform, entity, environment, stack, logical_entity=None, stack_namespace=None):
    account = str(platform["accountId"])
    region = platform["region"]
    assert re.fullmatch(r"[0-9]{12}", account), "Conta da plataforma inválida"
    assert re.fullmatch(r"[a-z]{2}-[a-z]+-[0-9]+", region), "Região inválida"
    expected = common["platform"]["aws"]
    if account != str(expected["accountId"]) or region != expected["region"]:
        raise ValueError("Conta ou região da plataforma diverge do cadastro comum")
    tf = common["terraform"]
    settings = tf["backend"]
    if settings["type"] != "s3" or settings["encrypt"] is not True or settings["use_lockfile"] is not True:
        raise ValueError("Backend S3 criptografado e locking são obrigatórios")
    bucket = settings["bucketNamePattern"].format(accountId=account, region=region)
    if bucket != platform["bucket"]:
        raise ValueError("Bucket diverge do bootstrap")
    for item in (entity, environment, stack, settings["prefix"]):
        if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", item):
            raise ValueError("Segmento de destino inválido")
    if stack == "observability" and (entity, environment) != ("entity-a", "uat"):
        raise ValueError("Observabilidade disponível apenas na Spoke UAT cadastrada")
    if entity == "simulator" and environment == "simulator":
        if stack not in {"simulator-network", "simulator-dependent"}:
            raise ValueError("Slot não autorizado")
        key_root = f"{settings['prefix']}/simulator/{stack.removeprefix('simulator-')}"
        target = {"type": "kubernetes"}
    else:
        entry = expected if (entity, environment) == ("platform", "hub") else common["entities"][entity]["environments"][environment]
        if logical_entity is not None or stack_namespace is not None:
            registration = common["entities"][entity]
            if not logical_entity or not stack_namespace or (
                logical_entity != registration.get("logicalId") or stack_namespace != entry.get("stackNamespace")
            ):
                raise ValueError("Entidade lógica ou namespace diverge do cadastro")
        target_account = str(entry["accountId"])
        if not re.fullmatch(r"[0-9]{12}", target_account):
            raise ValueError("Conta de destino inválida")
        if stack not in {"iam", "network", "eks", "object-storage", "database", "observability"} and (entity, environment, stack) != ("platform", "hub", "iacstack-demo-ec2"):
            raise ValueError("Raiz AWS não cadastrada")
        role = tf["execution"]["roleNamePattern"].format(entity=entity, environment=environment)
        if not re.fullmatch(r"[A-Za-z0-9+=,.@_-]{1,64}", role):
            raise ValueError("Nome de role inválido")
        target = {"type": "aws", "accountId": target_account, "region": entry["region"],
                  "roleArn": f"arn:aws:iam::{target_account}:role/{role}"}
        key_root = f"{settings['prefix']}/{entity}/{environment}/{stack}"
    return {"backendAccount": account, "backend": {
        "bucket": bucket, "region": region, "key": f"{key_root}/terraform.tfstate",
        "encrypt": True, "use_lockfile": True,
        "workspace_key_prefix": f"{key_root}/workspaces",
    }, "target": target}


def main():
    common = yaml.safe_load(Path(sys.argv[1]).read_text())
    platform = json.loads(Path(sys.argv[2]).read_text())
    if len(sys.argv) == 5 and sys.argv[3] == "simulator":
        result = resolve(common, platform, "simulator", "simulator", sys.argv[4])
    elif len(sys.argv) in {6, 8}:
        result = resolve(common, platform, *sys.argv[3:])
    else:
        raise SystemExit("Informe simulator SLOT ou ENTITY ENVIRONMENT STACK [LOGICAL_ENTITY STACK_NAMESPACE]")
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()

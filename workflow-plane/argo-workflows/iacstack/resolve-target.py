#!/usr/bin/env python3
"""Resolve destinos sem aceitar bucket, role ou chave arbitrários do CR."""
import hashlib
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


DOMAIN_PARTS = {"pci", "non-pci"}
DOMAIN_KINDS = {"object-storage": "domain_object_storage", "database": "domain_database"}
DOMAIN_RESERVED = {"argocd", "default", "external-secrets", "monitoring", "observability"}


def domain_segment(value):
    if not isinstance(value, str) or len(value) > 63 or re.fullmatch(r"[a-z][a-z0-9]*(?:-[a-z0-9]+)*", value) is None:
        raise ValueError("Segmento de domínio inválido")
    return value


def resolve_domain(common, platform, profile, policies, intent):
    """Trust only the platform-owned slot, not routing data from the CR."""
    slot = intent["stack"]
    namespace = profile["stackNamespace"]
    record = profile.get("domainStacks", {}).get(slot)
    if slot in profile["stacks"] or not isinstance(record, dict) or set(record) != {
        "kind", "domain", "part", "reference", "sourceRevision", "enabled"
    } or record["enabled"] is not True:
        raise ValueError("Slot de domínio não habilitado no perfil")
    context, physical = profile["context"], profile["terraformContext"]
    entity, environment, logical = map(domain_segment, (physical["entity"], physical["environment"], context["entity"]))
    if context["environment"] != environment:
        raise ValueError("Ambiente lógico e técnico divergem")
    kind, domain, part, reference = map(domain_segment, (record["kind"], record["domain"], record["part"], record["reference"]))
    if (kind not in DOMAIN_KINDS or part not in DOMAIN_PARTS
            or domain in DOMAIN_RESERVED or domain.startswith("kube-") or len(domain) > 40):
        raise ValueError("Tipo, parte ou domínio fora do contrato")
    slot_parts = (entity, environment, domain, part, kind, reference)
    if len(slot) > 63 or slot != "--".join(slot_parts):
        raise ValueError("Identidade do slot não corresponde ao escopo registrado")
    policy_profile = f"domain-{kind}"
    if policies["profiles"].get(policy_profile) != ["common", DOMAIN_KINDS[kind], "domain_bridge"]:
        raise ValueError("Perfil OPA de domínio não está habilitado")
    revision = record["sourceRevision"]
    if not isinstance(revision, str) or re.fullmatch(r"[0-9a-f]{40}", revision) is None:
        raise ValueError("Origem de domínio exige commit completo no perfil confiável")
    path = f"foundation/stacks/{policy_profile}"
    repository = profile["repository"]
    if repository != profile["gitOpsRepository"] or profile["configurationPath"] != "foundation/config" or profile["iac"] != "terraform":
        raise ValueError("Origem ou executor do perfil inválido")
    source = intent["sourceRef"]
    requested_revision = source.get("version", "latest")
    inputs = {**context, "domain": domain, "part": part, "reference": reference}
    if (intent["namespace"] != namespace or intent["inputs"] != inputs
            or source["repository"] != repository or source["path"] != path
            or requested_revision not in ("latest", revision)):
        raise ValueError("Origem, namespace ou inputs não correspondem ao slot registrado")

    target = resolve(common, platform, entity, environment, kind, logical, namespace)
    identity = "/".join((entity, environment, "domains", domain, part, kind, reference))
    key_root = f"{common['terraform']['backend']['prefix']}/{identity}"
    target["backend"].update(key=f"{key_root}/terraform.tfstate", workspace_key_prefix=f"{key_root}/workspaces")
    ident_hash = hashlib.sha256(json.dumps(slot_parts, separators=(",", ":")).encode()).hexdigest()[:32]
    # One separate role per slot; never fall back to the legacy environment role.
    aws = target["target"]
    aws["roleArn"] = f"arn:aws:iam::{aws['accountId']}:role/TerraformDomain-{ident_hash}"
    return {**target, "repository": repository, "path": path, "configurationPath": profile["configurationPath"],
            "policyProfile": policy_profile, "iac": profile["iac"], "context": inputs,
            "stackNamespace": namespace, "bridgePrefix": f"/platform/{identity}",
            "variables": {**physical, "domain": domain, "part": part, "reference": reference,
                          "region": aws["region"], "account_id": aws["accountId"],
                          "execution_role_arn": aws["roleArn"]},
            "trustedRevision": revision}


def main():
    if len(sys.argv) == 6 and sys.argv[1] == "domain":
        try:
            common, platform, profile, policies = [yaml.safe_load(Path(path).read_text()) for path in sys.argv[2:]]
            result = resolve_domain(common, platform, profile, policies, json.load(sys.stdin)["intent"])
        except (KeyError, TypeError, ValueError, AttributeError, OSError, yaml.YAMLError):
            raise SystemExit("Perfil de domínio inexistente, incompatível ou não habilitado.") from None
        print(json.dumps(result, sort_keys=True))
        return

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

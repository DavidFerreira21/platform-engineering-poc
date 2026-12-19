#!/usr/bin/env python3
"""Render a single Domain's preview; never provision or update infrastructure."""
import argparse
import json
from pathlib import Path
import re
import sys

import yaml


PARTS = {"pci": "eksPci", "non-pci": "eksNonPci"}
PART_CONFIG_KEYS = {"pci": "pci", "non-pci": "nonPci"}
CAPABILITIES = ("objectStorage", "database")
RESERVED_DOMAINS = {"argocd", "default", "external-secrets", "monitoring", "observability"}
DOMAIN_FIELDS = {"entity", "domain", "owners", "environments", "parts"}
BASENAME = re.compile(r"[a-z][a-z0-9]*(?:-[a-z0-9]+)*")
MAX_CONFIG_BYTES = 64 * 1024


class UniqueKeyLoader(yaml.SafeLoader):
    """Reject duplicate/ambiguous fields instead of allowing last-one-wins."""


def unique_mapping(loader, node):
    fields = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node)
        if not isinstance(key, str) or key in fields:
            raise ValueError("campo YAML inválido ou duplicado")
        fields[key] = loader.construct_object(value_node)
    return fields


UniqueKeyLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, unique_mapping)
# YAML 1.2-style booleans: legacy YAML spellings (yes, on, off, ...) are not flags.
UniqueKeyLoader.yaml_implicit_resolvers = {
    first: [(tag, pattern) for tag, pattern in resolvers if tag != "tag:yaml.org,2002:bool"]
    for first, resolvers in yaml.SafeLoader.yaml_implicit_resolvers.items()
}
UniqueKeyLoader.add_implicit_resolver("tag:yaml.org,2002:bool", re.compile(r"^(?:true|false)$"), "tf")


def read_mapping(path):
    with path.open("rb") as source:
        raw = source.read(MAX_CONFIG_BYTES + 1)
    if len(raw) > MAX_CONFIG_BYTES:
        raise ValueError("arquivo de cadastro excede o limite")
    try:
        result = yaml.load(raw, Loader=UniqueKeyLoader)
    except yaml.YAMLError:
        raise ValueError("YAML inválido no cadastro") from None
    if not isinstance(result, dict):
        raise ValueError("cadastro deve ser um mapa YAML")
    return result


def slug(value, what, limit=63):
    if not isinstance(value, str) or len(value) > limit or BASENAME.fullmatch(value) is None:
        raise ValueError(f"identificador inválido: {what}")
    return value


def values(items, label):
    if not isinstance(items, list) or not items:
        raise ValueError(f"{label} exige uma lista não vazia")
    result = [slug(item, label) for item in items]
    if len(set(result)) != len(result):
        raise ValueError(f"{label} não admite duplicatas")
    return result


def mapping(value):
    if not isinstance(value, dict):
        raise ValueError("estrutura inválida no cadastro de plataforma")
    return value


def within(root, relative):
    candidate = root / relative
    if candidate.resolve(strict=True) != candidate:
        raise ValueError("não use links simbólicos em caminhos de cadastro")
    if not candidate.is_file():
        raise ValueError("cadastro deve ser um arquivo regular")
    return candidate


def object_storage_proposal(entity, environment, domain, part, reference):
    for field, value in (
        ("entity", entity), ("environment", environment), ("domain", domain), ("reference", reference)
    ):
        slug(value, field)
    if part not in PARTS:
        raise ValueError("parte do domínio não suportada")
    name = "--".join((entity, environment, domain, part, reference))
    if len(name) > 63:
        raise ValueError("nome da proposta excede 63 caracteres")
    return {
        "apiVersion": "experience.iacstack.io/v1alpha1",
        "kind": "ObjectStorageProposal",
        "metadata": {"name": name},
        "spec": {
            "entity": entity, "environment": environment, "domain": domain, "part": part,
            "reference": reference, "private": True, "execution": "preview-only",
        },
    }


def boolean(value, field):
    if type(value) is not bool:
        raise ValueError(f"{field} exige true ou false")
    return value


def spoke_parts(root, env_base, env):
    core = mapping(env.get("core"))
    if not boolean(core.get("eksManagement"), "core.eksManagement"):
        raise ValueError("core.eksManagement deve permanecer true")
    base = Path("foundation/config/eks.yaml")
    layers = (base, env_base.parent / "eks.yaml", env_base / "eks.yaml")
    stacks = {}
    for path in layers:
        candidate = root / path
        if path != base and not candidate.exists() and not candidate.is_symlink():
            continue
        layer = read_mapping(within(root, path))
        clusters = mapping(mapping(layer.get("eks")).get("clusters", {}))
        if set(clusters) - set(PART_CONFIG_KEYS.values()):
            raise ValueError("eks.clusters só aceita as partes PCI e Non-PCI")
        stacks.update(clusters)
    enabled = set()
    for part, field in PARTS.items():
        key = PART_CONFIG_KEYS[part]
        declared = boolean(core.get(field), f"core.{field}")
        concrete = boolean(stacks.get(key), f"eks.clusters.{key}")
        if declared != concrete:
            raise ValueError(f"baseline do ambiente diverge de eks.clusters.{key}")
        if declared:
            enabled.add(part)
    return enabled


def domain_capabilities(root, env_base, domain, enabled):
    try:
        flags = read_mapping(within(root, env_base / "domains" / f"{domain}.yaml"))
    except FileNotFoundError:
        raise ValueError("configuração de capacidades do domínio não encontrada") from None
    if set(flags) != set(CAPABILITIES):
        raise ValueError("capacidades do domínio exigem somente objectStorage e database")
    for capability in CAPABILITIES:
        config = mapping(flags[capability])
        if set(config) != set(PART_CONFIG_KEYS.values()):
            raise ValueError(f"{capability} exige somente as chaves pci e nonPci")
        for part, key in PART_CONFIG_KEYS.items():
            if boolean(config[key], f"{capability}.{key}") and part not in enabled:
                raise ValueError(f"{capability}.{key} pede parte ausente no baseline do ambiente")
    return flags


def domain_plan(root, config_arg, environment):
    environment = slug(environment, "ambiente")
    location = Path(config_arg)
    if location.is_absolute() or ".." in location.parts:
        raise ValueError("use caminho relativo, sem travessia de diretórios")
    if (len(location.parts) != 5 or location.parts[0] != "data-plane"
            or location.parts[2] != "domains" or location.parts[-1] != "domain.yaml"):
        raise ValueError("esperado data-plane/<entity>/domains/<domain>/domain.yaml")
    directory = slug(location.parts[1], "diretório da entidade")
    folder_domain = slug(location.parts[3], "diretório do domínio", 40)
    cfg = read_mapping(within(root, location))
    if set(cfg) - DOMAIN_FIELDS:
        raise ValueError("campo não permitido na declaração de domínio")
    domain = slug(cfg.get("domain"), "domínio", 40)
    if domain != folder_domain or domain in RESERVED_DOMAINS or domain.startswith("kube-"):
        raise ValueError("domínio reservado ou divergente do diretório")
    entity = slug(cfg.get("entity"), "entidade lógica")
    owners = values(cfg.get("owners"), "owners")
    environments = values(cfg.get("environments"), "environments")
    if environment not in environments:
        raise ValueError("ambiente não declarado para o domínio")

    common = read_mapping(within(root, Path("foundation/config/common.yaml")))
    registrations = mapping(common.get("entities"))
    matches = [
        entry for technical_id, entry in registrations.items()
        if slug(mapping(entry).get("configDirectory", technical_id), "diretório configurado") == directory
    ]
    if len(matches) != 1 or matches[0].get("logicalId") != entity:
        raise ValueError("entidade lógica diverge do cadastro de plataforma")
    registration = matches[0]
    registered = mapping(registration.get("environments"))
    if any(item not in registered for item in environments):
        raise ValueError("ambiente do domínio não cadastrado na plataforma")
    target = mapping(registered[environment])
    if not isinstance(target.get("accountId"), str) or not re.fullmatch(r"[0-9]{12}", target["accountId"]):
        raise ValueError("conta inválida no cadastro de plataforma")
    if not isinstance(target.get("region"), str) or not re.fullmatch(r"[a-z]{2}-[a-z]+-[0-9]+", target["region"]):
        raise ValueError("região inválida no cadastro de plataforma")

    env_base = Path("foundation/config") / directory / environment
    env = read_mapping(within(root, env_base / "environment.yaml"))
    if env.get("entity") != entity or env.get("environment") != environment:
        raise ValueError("registro de ambiente não corresponde ao domínio")
    enabled = spoke_parts(root, env_base, env)
    scope = set(values(cfg["parts"], "parts")) if "parts" in cfg else enabled
    if scope - PARTS.keys():
        raise ValueError("parte do domínio não suportada")
    if scope - enabled:
        raise ValueError("parte do domínio não declarada no baseline do ambiente")
    flags = domain_capabilities(root, env_base, domain, enabled)
    parts = []
    for part in PARTS:
        if part not in scope:
            continue
        identity = f"{entity}/{environment}/{domain}/{part}"
        key = PART_CONFIG_KEYS[part]
        item = {
            "part": part,
            "namespace": {"name": domain, "clusterRole": part, "target": "existing-environment-eks"},
            "observability": {
                "collection": "shared-spoke",
                "identity": {"entity": entity, "environment": environment, "domain": domain, "part": part},
            },
        }
        if flags["objectStorage"][key]:
            item["objectStorage"] = {
                "reference": f"{identity}/object-storage/default",
                "proposal": object_storage_proposal(entity, environment, domain, part, "default"),
            }
        if flags["database"][key]:
            item["database"] = {
                "reference": f"{identity}/database/default",
                "engine": "aurora-postgresql",
                "allocation": "logical",
                "clusterScope": part,
            }
        parts.append(item)
    return {
        "kind": "DomainPlanPreview", "execution": "preview-only", "entity": entity,
        "environment": environment, "domain": domain, "owners": sorted(owners), "parts": parts,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--domain-config", required=True)
    parser.add_argument("--environment", default="uat")
    args = parser.parse_args()
    if not args.domain_config:
        parser.error("informe DOMAIN_CONFIG")
    try:
        result = domain_plan(Path(__file__).resolve().parents[1], args.domain_config, args.environment)
    except (KeyError, OSError, TypeError, ValueError) as error:
        # A stray file path or parse exception can contain private local details.
        message = str(error) if isinstance(error, ValueError) else "cadastro incompleto ou indisponível"
        parser.error(message)
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()

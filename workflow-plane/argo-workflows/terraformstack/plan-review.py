#!/usr/bin/env python3
"""Renderiza as ações do plano para revisão no Argo Workflows."""
from collections import Counter
import ipaddress
import json
from pathlib import Path
import re
import sys


SUMMARY_LIMIT = 12 * 1024
BOOLEAN_FIELDS = {"enable_dns_hostnames", "enable_dns_support", "map_public_ip_on_launch",
                  "endpoint_private_access", "endpoint_public_access"}
CIDR_FIELDS = {"cidr_block", "ipv6_cidr_block"}
ACTION_LABELS = {
    ("create",): "criar",
    ("update",): "alterar",
    ("delete",): "excluir",
    ("create", "delete"): "substituir (criar antes de excluir)",
    ("delete", "create"): "substituir (excluir antes de criar)",
    ("read",): "ler",
    ("forget",): "remover do state",
}


def address_label(address):
    # Índices string podem vir de dados da aplicação.
    label = re.sub(r'\["(?:[^"\\]|\\.)*"\]', "[chave no artifact]", address)
    return label if re.fullmatch(r"[A-Za-z0-9_.:\[\] -]+", label) else "endereço no artifact"


def marked(mask, field):
    if isinstance(mask, dict):
        mask = mask.get(field)
    return bool(mask)


def field_value(field, value):
    if value is None:
        return "ausente"
    if field in BOOLEAN_FIELDS and isinstance(value, bool):
        return "true" if value else "false"
    if field in CIDR_FIELDS and isinstance(value, str) and re.fullmatch(r"[0-9A-Fa-f:./]+", value):
        try:
            return str(ipaddress.ip_network(value, strict=False))
        except ValueError:
            pass
    return "valor no artifact"


def updated_fields(change):
    before = change.get("before")
    after = change.get("after")
    if not isinstance(before, dict) or not isinstance(after, dict):
        return
    unknown = change.get("after_unknown")
    fields = set(before) | set(after)
    if isinstance(unknown, dict):
        fields.update(unknown)
    for field in sorted(fields):
        if not re.fullmatch(r"[A-Za-z0-9_]+", field):
            continue
        after_unknown = marked(unknown, field)
        if before.get(field) == after.get(field) and not after_unknown:
            continue
        if marked(change.get("before_sensitive"), field) or marked(change.get("after_sensitive"), field):
            yield f"  {field}: sensível"
        elif field in BOOLEAN_FIELDS or field in CIDR_FIELDS:
            old = field_value(field, before.get(field))
            new = "conhecido após apply" if after_unknown else field_value(field, after.get(field))
            yield f"  {field}: {old} → {new}"
        else:
            yield f"  {field}: alterado (valores no artifact)"


def render(plan, context, operation, plan_hash):
    destination = context.get("target", {})
    labels = context["context"]
    details = []
    counts = Counter()
    for resource in plan.get("resource_changes", []):
        change = resource["change"]
        actions = tuple(change["actions"])
        labels_for_resource = []
        if change.get("importing"):
            labels_for_resource.append("importar")
        if resource.get("previous_address"):
            labels_for_resource.append("mover")
        if actions != ("no-op",):
            labels_for_resource.append(ACTION_LABELS.get(actions, "ver ação no artifact"))
        if not labels_for_resource:
            continue
        counts.update(labels_for_resource)
        details.append(f"- {address_label(resource['address'])} · {', '.join(labels_for_resource)}")
        if "update" in actions or ("create" in actions and "delete" in actions):
            details.extend(updated_fields(change))

    header = [f"Destino: {labels['entity']}/{labels['environment']}",
              f"Operação: {operation}", f"Revisão Git: {context['revision']}", f"SHA-256 do plano: {plan_hash}"]
    if destination.get("type") == "aws":
        header.insert(1, f"Conta AWS: {destination['accountId']} · Região: {destination['region']}")
    summary = " · ".join(f"{count} {label}" for label, count in counts.items())
    return "\n".join([*header, "", summary or "Sem mudanças.", "", *details]) + "\n"


def inline_report(report):
    data = report.encode("utf-8")
    if len(data) <= SUMMARY_LIMIT:
        return report
    suffix = "\n\nResumo parcial. Abra o artifact plan-review no nó plan para ver todas as ações.\n"
    limit = SUMMARY_LIMIT - len(suffix.encode("utf-8"))
    return data[:limit].decode("utf-8", errors="ignore").rsplit("\n", 1)[0] + suffix


if __name__ == "__main__":
    plan, operation, plan_hash, report_file, summary_file = sys.argv[1:]
    report = render(json.loads(Path(plan).read_text()), json.load(sys.stdin), operation, plan_hash)
    Path(report_file).write_text(report, encoding="utf-8")
    Path(summary_file).write_text(inline_report(report), encoding="utf-8")

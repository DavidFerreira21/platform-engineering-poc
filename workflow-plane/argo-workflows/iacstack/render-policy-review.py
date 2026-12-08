#!/usr/bin/env python3
"""Artifact HTML seguro: nunca recebe plano JSON, tfvars ou credenciais."""
import html
import re
import sys

decision, operation, drift, plan_hash = sys.argv[1:]
labels = {
    "AutoApply": ("Auto-apply", "A política liberou a execução sem aprovação manual."),
    "RequireApproval": ("Aprovação manual", "Revise o plano antes de aprovar a execução."),
    "Deny": ("Bloqueado", "A política não autorizou o plano."),
    "NoChanges": ("Sem alterações", "Nenhuma alteração a aplicar."),
    "Error": ("Erro", "A decisão da política não pôde ser validada."),
}
label, detail = labels.get(decision, labels["Error"])
operation = operation if operation in {"apply", "destroy"} else "desconhecida"
plan_hash = plan_hash if re.fullmatch(r"[0-9a-f]{64}", plan_hash) else "não disponível"
print(f"""<!doctype html>
<html lang="pt-BR"><meta charset="utf-8"><title>IaC Stack · Policy Review</title>
<style>body{{font:1.2rem system-ui;background:#f1f5fa;color:#13294b;margin:3rem}}
main{{max-width:54rem;background:white;border-radius:1rem;padding:2rem}}h1{{font-size:2rem}}
code{{overflow-wrap:anywhere}}small{{color:#365477}}</style>
<main><small>IaC Stack · Policy Review</small><h1>{html.escape(label)}</h1>
<p>{html.escape(detail)}</p><p>Operação: {operation} · Drift: {"detectado" if drift == "true" else "não detectado"}</p>
<p>SHA-256 do plano:<br><code>{plan_hash}</code></p></main></html>""")

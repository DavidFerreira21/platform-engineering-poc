#!/usr/bin/env python3
"""Render the already filtered plan review without reading plan JSON or tfvars."""
import html
import re
import sys

summary, plan_hash = sys.argv[1:]
plan = html.escape(sys.stdin.read())
plan_hash = plan_hash if re.fullmatch(r"[0-9a-f]{64}", plan_hash) else "não disponível"
print(f"""<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>IaC Stack · Plan Review</title>
<style>
body{{font:1rem system-ui;background:#f1f5fa;color:#13294b;margin:0;padding:2rem}}
main{{max-width:76rem;margin:auto;background:white;border-radius:1rem;padding:2rem}}
h1{{margin:.35rem 0 1rem}}small{{color:#365477}}code{{overflow-wrap:anywhere}}
pre{{white-space:pre-wrap;overflow-wrap:anywhere;background:#f2f6fa;padding:1.25rem;border-radius:.6rem;line-height:1.6}}
</style></head><body>
<main><small>IaC Stack · Revisão de infraestrutura</small><h1>Plan Review</h1>
<p>{html.escape(summary)}</p><p>SHA-256 do plano: <code>{plan_hash}</code></p>
<pre>{plan}</pre>
</main></body></html>""")

#!/usr/bin/env python3
"""Artifact HTML seguro: nunca recebe plano JSON, tfvars ou credenciais."""
import html
import re
import sys

decision, operation, drift, plan_hash, policy_hash = sys.argv[1:]
labels = {
    "AutoApply": ("Auto-apply", "A política liberou a execução sem aprovação manual.", "create"),
    "RequireApproval": ("Aprovação manual", "Revise o plano antes de aprovar a execução.", "update"),
    "Deny": ("Bloqueado", "A política não autorizou o plano.", "deny"),
    "NoChanges": ("Sem alterações", "Nenhuma alteração a aplicar.", ""),
    "Error": ("Erro", "A decisão da política não pôde ser validada.", "deny"),
}
decision = decision if decision in labels else "Error"
label, detail, style = labels[decision]
operation = operation if operation in {"apply", "destroy"} else "desconhecida"


def fingerprint(value):
    return value if re.fullmatch(r"[0-9a-f]{64}", value) else "não disponível"


plan_hash = fingerprint(plan_hash)
policy_digest = fingerprint(policy_hash)
# Layout adaptado de website/static/examples/eks-lab/reports na release v0.1.0.
print(f"""<!doctype html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>IaC Stack Controller | OPA Decision</title>
<style>
body{{margin:0;background:#f4f7fb;color:#202b3c;font:16px/1.5 system-ui,sans-serif}}
header{{background:#142947;color:white;padding:1.4rem}}
header p{{margin:0;font-size:.9rem}}h1{{margin:.35rem 0 0;font-size:1.8rem}}
main{{max-width:72rem;margin:auto;padding:1rem}}
.metadata{{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,16rem),1fr));gap:1rem}}
dt{{font-weight:700;color:#425369;font-size:.88rem}}dd{{margin:.2rem 0 0;overflow-wrap:anywhere}}
.metadata,article{{background:white;padding:1rem;margin:.6rem 0;border:1px solid #c9d5e3;border-radius:.45rem}}
.create{{color:#086242}}.update{{color:#805300}}.deny{{color:#a31a30}}
</style>
</head>
<body>
<header><p>IaC Stack Controller</p><h1>OPA Decision</h1></header>
<main>
  <dl class="metadata">
    <div><dt>Operação</dt><dd>{operation}</dd></div>
    <div><dt>Drift</dt><dd>{"detectado" if drift == "true" else "não detectado"}</dd></div>
    <div><dt>SHA-256 do plano</dt><dd><code>{plan_hash}</code></dd></div>
  </dl>
  <article>
    <h2>Decisão do OPA</h2>
    <p class="{style}"><strong>{html.escape(label)}</strong> ({decision})</p>
    <p>{html.escape(detail)}</p>
    <dl><dt>SHA-256 da política</dt><dd><code>{policy_digest}</code></dd></dl>
  </article>
</main>
</body>
</html>""")

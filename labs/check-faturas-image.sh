#!/usr/bin/env bash
# Testa o pull anônimo usando o mesmo nome e digest/tag definidos no Kustomize.
set -euo pipefail
registry_repo="davidferreira21/platform-engineering-poc-app"
release="$(python3 - <<'PY'
import yaml
from pathlib import Path
path = Path("data-plane/entity-a/domains/faturas/uat/application/kustomization.yaml")
image, = yaml.safe_load(path.read_text())["images"]
expected = "ghcr.io/davidferreira21/platform-engineering-poc-app"
if image["name"] != expected:
    raise SystemExit("Imagem não prevista para Faturas")
print(image.get("digest") or image["newTag"])
PY
)"
if [[ ! "$release" =~ ^(sha256:[0-9a-f]{64}|[0-9]{2,})$ ]]; then
  echo 'Referência de imagem Faturas inválida.' >&2
  exit 1
fi
token="$(curl -fsS --max-time 15 --get 'https://ghcr.io/token' \
  --data-urlencode 'service=ghcr.io' \
  --data-urlencode "scope=repository:$registry_repo:pull" | jq -er '.token // .access_token')" ||
  { echo 'GHCR não permitiu o pull anônimo; a montagem foi interrompida antes da AWS.' >&2; exit 1; }
curl -fsSI --max-time 15 -H "Authorization: Bearer $token" \
  -H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
  "https://ghcr.io/v2/$registry_repo/manifests/$release" >/dev/null ||
  { echo 'Imagem pública de Faturas não encontrada; a montagem foi interrompida antes de provisionar.' >&2; exit 1; }
printf 'Imagem Faturas disponível sem autenticação: %s\n' "$release"

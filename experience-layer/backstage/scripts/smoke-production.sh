#!/usr/bin/env bash
set -euo pipefail

image=${1:?Informe a imagem Docker local.}
if docker run --rm "$image" >/dev/null 2>&1; then
  echo 'O contêiner não deve iniciar sem configuração publicada.' >&2
  exit 1
fi

cid=$(docker run --detach --rm \
  --publish 127.0.0.1::7007 \
  --env BACKSTAGE_PUBLIC_URL=https://backstage.example.com \
  --env BACKSTAGE_GITHUB_CLIENT_ID=fixture-only \
  --env BACKSTAGE_GITHUB_CLIENT_SECRET=fixture-only \
  --env BACKSTAGE_BACKEND_SECRET="$(node -p "Buffer.alloc(32, 42).toString('base64url')")" \
  --env BACKSTAGE_GITHUB_USER_ID=123456 \
  --env BACKSTAGE_GITHUB_USER_NAME=preview-admin "$image")
trap 'docker stop "$cid" >/dev/null 2>&1 || true' EXIT
base="http://$(docker port "$cid" 7007/tcp)"
# The Gateway terminates HTTPS. This direct localhost check does not complete OAuth.
for attempt in {1..45}; do
  if curl --silent --fail "$base/.backstage/health/v1/readiness" >/dev/null; then break; fi
  sleep 2
done
curl --silent --fail "$base/.backstage/health/v1/readiness" >/dev/null
curl --silent --fail "$base/" | grep -qi '<html'
guest=$(curl --silent --output /dev/null --write-out '%{http_code}' \
  -H 'X-Requested-With: XMLHttpRequest' "$base/api/auth/guest/refresh?env=production")
[[ "$guest" == 404 ]]
[[ $(curl --silent --output /dev/null --write-out '%{http_code}' "$base/api/catalog/entities") == 401 ]]
[[ $(curl --silent --output /dev/null --write-out '%{http_code}' -X POST \
  -H 'Content-Type: application/json' --data '{"templateRef":"template:default/s3-privado-preview","values":{}}' "$base/api/scaffolder/v2/tasks") == 401 ]]
echo 'Backstage publicado: health e frontend acessíveis; visitante e APIs anônimas bloqueados.'

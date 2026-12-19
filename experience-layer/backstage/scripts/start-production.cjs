'use strict';

const { readFileSync, renameSync, writeFileSync } = require('node:fs');
const { join } = require('node:path');

function productionSettings(env) {
  if (env.NODE_ENV !== 'production') {
    throw new Error('O launcher publicado exige NODE_ENV=production.');
  }
  if (Object.keys(env).some(key => key.startsWith('APP_CONFIG_'))) {
    throw new Error('Overrides APP_CONFIG_ não são permitidos na prévia publicada.');
  }

  for (const name of [
    'BACKSTAGE_PUBLIC_URL',
    'BACKSTAGE_GITHUB_CLIENT_ID',
    'BACKSTAGE_GITHUB_CLIENT_SECRET',
    'BACKSTAGE_BACKEND_SECRET',
    'BACKSTAGE_GITHUB_USER_ID',
    'BACKSTAGE_GITHUB_USER_NAME',
  ]) {
    if (!env[name]?.trim()) throw new Error(`Variável obrigatória ausente: ${name}`);
  }

  const rawUrl = env.BACKSTAGE_PUBLIC_URL;
  let publicUrl;
  try {
    publicUrl = new URL(rawUrl);
  } catch {
    throw new Error('BACKSTAGE_PUBLIC_URL precisa ser uma origem HTTPS pública.');
  }
  if (publicUrl.protocol !== 'https:' || publicUrl.origin !== rawUrl
    || !publicUrl.hostname.includes('.') || publicUrl.port
    || /^[\d.]+$/.test(publicUrl.hostname)
    || /(?:\.localhost|\.local|\.internal)$/.test(publicUrl.hostname)) {
    throw new Error('BACKSTAGE_PUBLIC_URL precisa ser uma origem HTTPS pública sem porta ou caminho.');
  }

  const userId = env.BACKSTAGE_GITHUB_USER_ID;
  const userName = env.BACKSTAGE_GITHUB_USER_NAME;
  if (userId !== userId.trim() || userName !== userName.trim()
    || !/^[1-9][0-9]{0,19}$/.test(userId)
    || userName.length > 39 || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(userName)) {
    throw new Error('O usuário publicado exige ID numérico imutável e nome de catálogo minúsculo.');
  }

  const key = env.BACKSTAGE_BACKEND_SECRET;
  const decoded = Buffer.from(key, 'base64url');
  if (decoded.length < 32 || decoded.toString('base64url') !== key) {
    throw new Error('BACKSTAGE_BACKEND_SECRET exige ao menos 32 bytes em base64url sem padding.');
  }

  return {
    apiVersion: 'backstage.io/v1alpha1',
    kind: 'User',
    metadata: { name: userName, annotations: { 'github.com/user-id': userId } },
    spec: { memberOf: [] },
  };
}

function start() {
  const identity = productionSettings(process.env);
  const root = join(__dirname, '..');
  const config = join(root, 'app-config.production.yaml');
  readFileSync(config);
  const catalog = '/var/lib/backstage/catalog-user.json';
  const staging = `${catalog}.${process.pid}.tmp`;
  writeFileSync(staging, JSON.stringify(identity) + '\n', {
    mode: 0o600,
    flag: 'wx',
  });
  renameSync(staging, catalog);

  process.chdir(root);
  process.env.BACKSTAGE_PRODUCTION_PREVIEW = 'enabled';
  const backend = join(root, 'packages/backend');
  process.argv = [process.execPath, backend, '--config', config];
  require(backend);
}

if (require.main === module) start();
module.exports = { productionSettings };

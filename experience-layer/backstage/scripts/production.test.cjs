'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { productionSettings } = require('./start-production.cjs');

const lab = {
  NODE_ENV: 'production',
  BACKSTAGE_PUBLIC_URL: 'https://backstage.example.com',
  BACKSTAGE_GITHUB_CLIENT_ID: 'test-only',
  BACKSTAGE_GITHUB_CLIENT_SECRET: 'test-only',
  BACKSTAGE_BACKEND_SECRET: Buffer.alloc(32, 2).toString('base64url'),
  BACKSTAGE_GITHUB_USER_ID: '123456',
  BACKSTAGE_GITHUB_USER_NAME: 'preview-admin',
};

test('registers one stable GitHub ID annotation, never the OAuth secret', () => {
  assert.deepEqual(productionSettings(lab), {
    apiVersion: 'backstage.io/v1alpha1',
    kind: 'User',
    metadata: {
      name: 'preview-admin',
      annotations: { 'github.com/user-id': '123456' },
    },
    spec: { memberOf: [] },
  });
});

test('production cannot fall back to guest, config override or missing credentials', () => {
  for (const key of Object.keys(lab)) {
    assert.throws(() => productionSettings({ ...lab, [key]: '' }));
  }
  assert.throws(() => productionSettings({ ...lab, NODE_ENV: 'development' }));
  assert.throws(() => productionSettings({
    ...lab,
    APP_CONFIG_backend_auth_dangerouslyDisableDefaultAuthPolicy: 'true',
  }));
});

test('requires an HTTPS origin and canonical base64url service key', () => {
  for (const url of [
    'http://backstage.example.com',
    'https://backstage.example.com/',
    'https://backstage.example.com/somewhere',
    'https://127.0.0.1',
    'https://backstage.example.com:7007',
    'https://user:password@backstage.example.com',
  ]) {
    assert.throws(() => productionSettings({ ...lab, BACKSTAGE_PUBLIC_URL: url }));
  }
  assert.throws(() => productionSettings({ ...lab, BACKSTAGE_BACKEND_SECRET: 'short' }));
  assert.throws(() => productionSettings({
    ...lab,
    BACKSTAGE_GITHUB_USER_ID: 'abc:fake',
  }));
});

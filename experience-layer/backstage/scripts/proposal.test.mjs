import assert from 'node:assert/strict';
import { test } from 'node:test';
import { renderObjectStorageProposal } from '../packages/backend/src/objectStorageProposal.ts';

const base = {
  entity: 'contoso-bank',
  environment: 'uat',
  domain: 'dados',
  part: 'non-pci',
  reference: 'exportacoes',
};

test('produces a private proposal with all identity fields', () => {
  const second = { ...base, domain: 'pagamentos', part: 'pci' };
  assert.deepEqual(JSON.parse(renderObjectStorageProposal(base)), {
    apiVersion: 'experience.iacstack.io/v1alpha1',
    kind: 'ObjectStorageProposal',
    metadata: { name: 'contoso-bank--uat--dados--non-pci--exportacoes' },
    spec: { ...base, private: true, execution: 'preview-only' },
  });
  assert.equal(
    JSON.parse(renderObjectStorageProposal(second)).metadata.name,
    'contoso-bank--uat--pagamentos--pci--exportacoes',
  );
});

test('rejects undeclared scope and malformed references', () => {
  for (const invalid of [
    { domain: 'nao-registrado' },
    { environment: 'prod' },
    { entity: 'outra-conta' },
    { part: 'fake' },
    { reference: '../s3' },
    { reference: 'abc\n' },
    { reference: 'a'.repeat(64) },
  ]) {
    assert.throws(() => renderObjectStorageProposal({ ...base, ...invalid }));
  }
});

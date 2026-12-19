import assert from 'node:assert/strict';
import { setTimeout } from 'node:timers/promises';

for (const name of [
  'AWS_ACCESS_KEY_ID',
  'AWS_SECRET_ACCESS_KEY',
  'AWS_SESSION_TOKEN',
  'AWS_PROFILE',
  'GH_TOKEN',
  'GITHUB_TOKEN',
  'KUBECONFIG',
]) {
  assert.ok(!process.env[name], `Run the preview smoke without ${name}`);
}

const api = 'http://127.0.0.1:7007/api';
const csrf = { 'x-requested-with': 'XMLHttpRequest' };
const response = await fetch(`${api}/auth/guest/refresh?env=development`, {
  headers: csrf,
});
assert.equal(response.status, 200, await response.clone().text());
const identity = await response.json();
const token = identity.backstageIdentity?.token;
assert.ok(token, 'Guest token absent');
const headers = { ...csrf, authorization: `Bearer ${token}`, 'content-type': 'application/json' };

// The local catalog processes configured locations asynchronously after the server starts.
let templateNames = [];
for (let attempt = 0; attempt < 45; attempt++) {
  const templates = await fetch(`${api}/catalog/entities?filter=kind=template`, { headers });
  assert.equal(templates.status, 200, await templates.clone().text());
  templateNames = (await templates.json()).map(row => row.metadata.name);
  if (templateNames.length > 0) break;
  await setTimeout(2_000);
}
assert.deepEqual(templateNames, ['s3-privado-preview']);

const templateRef = 'template:default/s3-privado-preview';
const taskUrl = `${api}/scaffolder/v2/tasks`;
const base = { entity: 'contoso-bank', environment: 'uat', reference: 'exportacoes' };
const create = (values, options = {}) => fetch(taskUrl, {
  method: 'POST',
  headers,
  body: JSON.stringify({ templateRef, values }),
  ...options,
});

const requests = [
  { ...base, domain: 'dados', part: 'non-pci' },
  { ...base, domain: 'pagamentos', part: 'pci' },
];
const ids = [];
for (const values of requests) {
  const created = await create(values);
  assert.equal(created.status, 201, await created.clone().text());
  const { id } = await created.json();
  const started = Date.now();
  while (Date.now() - started < 30_000) {
    const current = await fetch(`${taskUrl}/${id}`, { headers });
    assert.equal(current.status, 200, await current.clone().text());
    const task = await current.json();
    if (task.status === 'completed') {
      // The event is the same result rendered by the completion screen.
      const events = await fetch(`${taskUrl}/${id}/events`, { headers });
      assert.equal(events.status, 200, await events.clone().text());
      const complete = (await events.json()).find(event => event.type === 'completion');
      assert.ok(complete?.body.output);
      assert.match(complete.body.output.text[0].title, /nenhuma solicitação enviada/i);
      const match = complete.body.output.text[0].content.match(/```json\s+([\s\S]*?)\s*```/);
      assert.ok(match, 'Expected a visible JSON proposal');
      const proposal = JSON.parse(match[1]);
      assert.equal(proposal.kind, 'ObjectStorageProposal');
      assert.deepEqual(proposal.spec, { ...values, private: true, execution: 'preview-only' });
      const expectedId = [values.entity, values.environment, values.domain, values.part, values.reference].join('--');
      assert.equal(proposal.metadata.name, expectedId);
      ids.push(expectedId);
      break;
    }
    assert.notEqual(task.status, 'failed', JSON.stringify(task));
    await setTimeout(250);
  }
  assert.ok(ids.length > requests.indexOf(values), 'Scaffolder task did not complete');
}
assert.notEqual(ids[0], ids[1]);

for (const invalid of [
  { ...requests[0], domain: 'nao-registrado' },
  { ...requests[0], environment: 'prod' },
  { ...requests[0], reference: '../s3' },
]) {
  const rejected = await create(invalid);
  assert.equal(rejected.status, 400, await rejected.clone().text());
}
const unauthenticated = await create(requests[0], { headers: { 'content-type': 'application/json' } });
assert.equal(unauthenticated.status, 401, await unauthenticated.clone().text());

console.log('Backstage: duas propostas privadas distintas e pedidos inválidos ou não autenticados rejeitados.');


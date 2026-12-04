import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { createApp } from './server.mjs';
import { runInContext, createContext } from 'node:vm';
import { randomUUID } from 'node:crypto';

const lead = { name: 'Тест клиент', phone: '+7 701 123 45 67', city: 'Алматы',
  address: 'Абай 10', service: 'home', time: '09:00 – 12:00', language: 'Қазақша', comment: '' };
async function start(options = {}) {
  const app = createApp({ dbPath: ':memory:', ...options });
  await new Promise(done => app.server.listen(0, '127.0.0.1', done));
  const base = 'http://127.0.0.1:' + app.server.address().port;
  async function call(path, { method = 'GET', token, body, headers = {} } = {}) {
    const res = await fetch(base + path, { method, headers: {
      ...headers, ...(body ? { 'Content-Type': 'application/json' } : {}),
      ...(token ? { Authorization: 'Bearer ' + token } : {}),
    }, body: body ? JSON.stringify(body) : undefined });
    return { status: res.status, data: (res.headers.get('content-type') ?? '').includes('json') ? await res.json() : await res.text() };
  }
  return { ...app, call };
}
const register = (call, email) => call('/api/auth/register', {
  method: 'POST', body: { name: 'Тест хантер', email, password: 'password123' } });

test('Website → API → shared queue → one hunter → completion → CRUD', async t => {
  const app = await start(); t.after(() => app.close());
  const call = app.call;
  assert.equal((await call('/')).status, 200);
  assert.match((await call('/')).data, /fetch\(API_BASE/);
  assert.equal((await call('/.git/config')).status, 404);
  assert.equal((await call('/server/data/telecom.sqlite')).status, 404);
  assert.equal((await call('/api/leads')).status, 401);
  const a = (await register(call, 'one@example.com')).data;
  const b = (await register(call, 'two@example.com')).data;
  assert.equal((await register(call, 'one@example.com')).status, 409);
  assert.equal((await call('/api/auth/login', { method: 'POST',
    body: { email: 'one@example.com', password: 'wrong' } })).status, 401);
  assert.equal((await call('/api/auth/login', { method: 'POST',
    body: { email: ' ONE@example.com ', password: 'password123' } })).status, 200);
  assert.notEqual(app.db.prepare('SELECT password_hash FROM hunters LIMIT 1').get().password_hash, 'password123');
  assert.notEqual(app.db.prepare('SELECT token_hash FROM sessions LIMIT 1').get().token_hash, a.token);
  assert.equal((await call('/api/leads', { method: 'POST', body: lead })).status, 400);
  const submitted = await call('/api/leads', { method: 'POST',
    body: { ...lead, requestKey: 'browser-1', consent: true } });
  assert.equal(submitted.status, 201);
  const id = submitted.data.id;
  const duplicate = await call('/api/leads', { method: 'POST',
    body: { ...lead, requestKey: 'browser-1', consent: true } });
  assert.equal(duplicate.data.id, id);
  const queue = await call('/api/leads?scope=new', { token: a.token });
  assert.equal(queue.data.leads.length, 1);
  assert.equal(queue.data.leads[0].request_key, undefined);
  assert.equal((await call('/api/leads?scope=new&service=tv', { token: b.token })).data.leads.length, 0);
  assert.equal((await call('/api/leads?scope=new&search=' + encodeURIComponent('Алматы'), { token: b.token })).data.leads.length, 1);
  const claims = await Promise.all([a, b].map(user =>
    call('/api/leads/' + id + '/claim', { method: 'POST', token: user.token })));
  assert.deepEqual(claims.map(r => r.status).sort(), [200, 409]);
  const winner = claims[0].status === 200 ? a : b;
  const loser = winner === a ? b : a;
  assert.equal((await call('/api/leads?scope=new', { token: loser.token })).data.leads.length, 0);
  assert.equal((await call('/api/leads?scope=active', { token: winner.token })).data.leads.length, 1);
  assert.equal((await call('/api/leads?scope=active', { token: loser.token })).data.leads.length, 0);
  assert.equal((await call('/api/leads/' + id, { token: loser.token })).status, 404);
  assert.equal((await call('/api/leads/' + id, { method: 'PATCH', token: loser.token, body: { ...lead, notes: 'x' } })).status, 409);
  assert.equal((await call('/api/leads/' + id, { method: 'PATCH', token: winner.token, body: { ...lead, city: 'Астана', notes: 'Хабарластым' } })).status, 200);
  assert.equal((await call('/api/leads/' + id, { token: winner.token })).data.lead.notes, 'Хабарластым');
  const change = target => call('/api/leads/' + id + '/transition',
    { method: 'POST', token: winner.token, body: { target } });
  assert.equal((await change('done')).status, 200);
  assert.equal((await call('/api/leads?scope=done', { token: winner.token })).data.leads.length, 1);
  assert.equal((await change('active')).status, 200);
  assert.equal((await change('new')).status, 200);
  assert.equal((await call('/api/leads/' + id + '/claim', { method: 'POST', token: loser.token })).status, 200);
  assert.equal((await call('/api/leads/' + id, { method: 'DELETE', token: loser.token })).status, 409);
  assert.equal((await call('/api/leads/' + id + '/transition',
    { method: 'POST', token: loser.token, body: { target: 'done' } })).status, 200);
  assert.equal((await call('/api/leads/' + id, { method: 'DELETE', token: loser.token })).status, 200);
  await call('/api/auth/logout', { method: 'POST', token: a.token });
  assert.equal((await call('/api/auth/me', { token: a.token })).status, 401);
});

test('Validation, import atomicity, untrusted ownership and CORS', async t => {
  const app = await start(); t.after(() => app.close());
  const { call } = app;
  const { token } = (await register(call, 'test@example.com')).data;
  assert.equal((await call('/api/health', { headers: { Origin: 'https://evil.example' } })).status, 403);
  assert.equal((await call('/api/health', { headers: { Origin: 'http://localhost:5500' } })).status, 200);
  const imported = await call('/api/leads/import', { method: 'POST', token, body: { leads: [
    { ...lead, id: 'import-1', status: 'done', assigned_to: 999 },
  ] } });
  assert.equal(imported.data.count, 1);
  assert.equal((await call('/api/leads/import', { method: 'POST', token, body: { leads: [{ ...lead, id: 'import-1' }] } })).data.count, 0);
  assert.equal((await call('/api/leads/import', { method: 'POST', token, body: { leads: [
    { ...lead, id: 'import-2' }, { ...lead, id: 'import-3', phone: '123' },
  ] } })).status, 400);
  const rows = (await call('/api/leads', { token })).data.leads;
  assert.equal(rows.length, 1);
  assert.equal(rows[0].status, 'new');
  assert.equal(rows[0].assigned_to, null);
});

test('Actual website questionnaire submits to API and only then shows success', async t => {
  const app = await start(); t.after(() => app.close());
  const html = (await app.call('/')).data;
  const source = /<script>([\s\S]*?)<\/script>/.exec(html)[1];
  const nodes = new Map();
  const submit = { disabled: false, textContent: '' };
  const values = { ...lead, consent: 'on' };
  function node(id) {
    if (!nodes.has(id)) nodes.set(id, {
      innerHTML: '', textContent: '', disabled: false,
      classList: { toggle() {} }, elements: { consent: { checked: true }, phone: { focus() {} } },
      querySelector() { return submit; },
    });
    return nodes.get(id);
  }
  const base = 'http://127.0.0.1:' + app.server.address().port;
  const context = createContext({
    document: { getElementById: node, querySelectorAll: () => [] },
    location: { protocol: 'http:', origin: base },
    window: { scrollTo() {} }, crypto: { randomUUID }, alert() {},
    FormData: class { constructor() { return Object.entries(values); } },
    fetch, AbortSignal, console,
  });
  runInContext(source, context);
  runInContext("selected='home'; form();", context);
  await node('request').onsubmit({ preventDefault() {} });
  assert.match(node('content').innerHTML, /Өтініміңіз серверге жіберілді/);
  assert.equal(app.db.prepare('SELECT COUNT(*) AS n FROM leads').get().n, 1);
  assert.equal(app.db.prepare('SELECT city FROM leads').get().city, 'Алматы');
  // Invalid input from the API never produces a success screen.
  runInContext("selected='home'; form();", context);
  submit.disabled = false;
  values.service = 'home';
  values.name = 'x'.repeat(101);
  await node('request').onsubmit({ preventDefault() {} });
  assert.match(node('error').textContent, /name/);
  assert.equal(app.db.prepare('SELECT COUNT(*) AS n FROM leads').get().n, 1);
});

test('SQLite data and sessions survive server restart', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'telecom-api-test-'));
  const options = { dbPath: join(directory, 'test.sqlite') };
  let app = await start(options);
  try {
    const { token } = (await register(app.call, 'persist@example.com')).data;
    await app.call('/api/leads', { method: 'POST', body: { ...lead, consent: true, requestKey: 'persist-1' } });
    await app.close();
    app = await start(options);
    assert.equal((await app.call('/api/leads', { token })).data.leads.length, 1);
  } finally {
    await app.close();
    // Only the unique directory created by this test is removed.
    assert.equal(resolve(directory).startsWith(resolve(tmpdir()) + '\\'), process.platform === 'win32');
    rmSync(directory, { recursive: true, force: true });
  }
});

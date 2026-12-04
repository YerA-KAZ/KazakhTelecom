import { createServer } from 'node:http';
import { DatabaseSync } from 'node:sqlite';
import { randomBytes, randomUUID, scrypt, timingSafeEqual, createHash } from 'node:crypto';
import { promisify } from 'node:util';
import { mkdirSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const derive = promisify(scrypt);
const services = new Set(['home', 'tv', 'bundle', 'phone', 'business', 'digital']);
const tokenHash = token => createHash('sha256').update(token).digest('hex');
class Failure extends Error {
  constructor(status, message) { super(message); this.status = status; }
}
function field(body, key, max = 250, required = true) {
  const value = body[key] ?? '';
  if (typeof value !== 'string' || value.length > max || (required && !value.trim())) {
    throw new Failure(400, key + ' өрісін дұрыс толтырыңыз.');
  }
  return value.trim();
}
function validate(body) {
  const service = field(body, 'service');
  if (!services.has(service)) throw new Failure(400, 'Қызмет түрі белгісіз.');
  const phone = field(body, 'phone', 30);
  if (!/^[78]7\d{9}$/.test(phone.replace(/\D/g, ''))) {
    throw new Failure(400, 'Телефон форматы: +7 7XX XXX XX XX');
  }
  return {
    name: field(body, 'name', 100), phone, city: field(body, 'city', 100),
    address: field(body, 'address'), service,
    time: field(body, 'time', 100, false),
    language: field(body, 'language', 50, false),
    comment: field(body, 'comment', 1000, false),
  };
}
async function jsonBody(req, limit = 524288) {
  if (!(req.headers['content-type'] ?? '').toLowerCase().startsWith('application/json')) {
    throw new Failure(415, 'application/json қажет.');
  }
  let bytes = 0;
  const chunks = [];
  for await (const chunk of req) {
    bytes += chunk.length;
    if (bytes > limit) throw new Failure(413, 'Сұраныс тым үлкен.');
    chunks.push(chunk);
  }
  let body;
  try { body = JSON.parse(Buffer.concat(chunks).toString('utf8')); }
  catch { throw new Failure(400, 'JSON форматы қате.'); }
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new Failure(400, 'JSON объект қажет.');
  }
  return body;
}

export function createApp({ dbPath = resolve(here, 'data/telecom.sqlite'),
  sitePath = resolve(here, '../index.html') } = {}) {
  if (dbPath !== ':memory:') mkdirSync(dirname(dbPath), { recursive: true });
  const db = new DatabaseSync(dbPath);
  db.exec(`PRAGMA foreign_keys = ON; PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 5000;
    CREATE TABLE IF NOT EXISTS hunters (
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL,
      email TEXT NOT NULL UNIQUE, salt TEXT NOT NULL, password_hash TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS sessions (
      token_hash TEXT PRIMARY KEY, hunter_id INTEGER NOT NULL REFERENCES hunters(id),
      expires_at INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS leads (
      id TEXT PRIMARY KEY, request_key TEXT UNIQUE,
      name TEXT NOT NULL, phone TEXT NOT NULL, city TEXT NOT NULL, address TEXT NOT NULL,
      service TEXT NOT NULL, time TEXT NOT NULL DEFAULT '', language TEXT NOT NULL DEFAULT '',
      comment TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
      status TEXT NOT NULL DEFAULT 'new' CHECK(status IN ('new','active','done')),
      assigned_to INTEGER REFERENCES hunters(id),
      created_at TEXT NOT NULL, completed_at TEXT,
      CHECK ((status = 'new' AND assigned_to IS NULL) OR
        (status IN ('active','done') AND assigned_to IS NOT NULL)));
    CREATE INDEX IF NOT EXISTS lead_queue ON leads(status, assigned_to, service);
  `);
  const rate = new Map();
  const cleanup = setInterval(() => {
    const now = Date.now();
    for (const [key, value] of rate) if (value.until < now) rate.delete(key);
    db.prepare('DELETE FROM sessions WHERE expires_at < ?').run(now);
  }, 60000);
  cleanup.unref();
  function throttle(req, group, max) {
    const key = group + ':' + req.socket.remoteAddress;
    let item = rate.get(key);
    if (!item || item.until < Date.now()) {
      item = { count: 0, until: Date.now() + 15 * 60000 };
      rate.set(key, item);
    }
    if (++item.count > max) throw new Failure(429, 'Сұраныс тым жиі. Кейінірек көріңіз.');
  }
  function user(req) {
    const token = /^Bearer ([a-f0-9]{64})$/.exec(req.headers.authorization ?? '')?.[1];
    const hunter = token && db.prepare(`SELECT h.id, h.name, h.email FROM sessions s
      JOIN hunters h ON h.id = s.hunter_id
      WHERE s.token_hash = ? AND s.expires_at > ?`).get(tokenHash(token), Date.now());
    if (!hunter) throw new Failure(401, 'Қайта кіріңіз. Сессия аяқталған.');
    return hunter;
  }
  function session(hunter) {
    const token = randomBytes(32).toString('hex');
    db.prepare('INSERT INTO sessions VALUES (?, ?, ?)').run(
      tokenHash(token), hunter.id, Date.now() + 7 * 86400000);
    return { token, user: { id: hunter.id, name: hunter.name, email: hunter.email } };
  }
  function insertLead(values, { id = randomUUID(), requestKey = null } = {}) {
    db.prepare(`INSERT INTO leads
      (id,request_key,name,phone,city,address,service,time,language,comment,created_at)
      VALUES (?,?,?,?,?,?,?,?,?,?,?)`).run(id, requestKey, values.name, values.phone,
        values.city, values.address, values.service, values.time, values.language,
        values.comment, new Date().toISOString());
    return id;
  }
  function visibleLead(id, hunter) {
    const lead = db.prepare('SELECT * FROM leads WHERE id = ?').get(id);
    if (!lead || (lead.status !== 'new' && lead.assigned_to !== hunter.id)) {
      throw new Failure(404, 'Өтінім табылмады немесе сізге тиесілі емес.');
    }
    // Client retry keys are never exposed to hunters.
    delete lead.request_key;
    return lead;
  }
  const server = createServer(async (req, res) => {
    const send = (status, body) => {
      res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify(body));
    };
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Referrer-Policy', 'no-referrer');
    try {
      const origin = req.headers.origin;
      if (origin) {
        let allowed = false;
        try {
          const parsed = new URL(origin);
          allowed = ['http:', 'https:'].includes(parsed.protocol) &&
            ['localhost', '127.0.0.1', '[::1]', '10.0.2.2'].includes(parsed.hostname);
        } catch { /* Reject invalid or file origins. */ }
        const extra = (process.env.ALLOWED_ORIGINS ?? '').split(',');
        if (!allowed && !extra.includes(origin)) throw new Failure(403, 'Origin рұқсат етілмеген.');
        res.setHeader('Access-Control-Allow-Origin', origin);
        res.setHeader('Vary', 'Origin');
        res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
        res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PATCH, DELETE, OPTIONS');
      }
      if (req.method === 'OPTIONS') { res.writeHead(204); res.end(); return; }
      const url = new URL(req.url, 'http://localhost');
      const path = url.pathname;
      if (req.method === 'GET' && (path === '/' || path === '/index.html')) {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(readFileSync(sitePath)); return;
      }
      if (req.method === 'GET' && path === '/api/health') {
        send(200, { ok: true, service: 'telecom-local-api' }); return;
      }
      if (req.method === 'POST' && ['/api/auth/register', '/api/auth/login'].includes(path)) {
        throttle(req, 'auth', 40);
        const body = await jsonBody(req, 4096);
        const email = field(body, 'email', 254).toLowerCase();
        const password = body.password;
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
            typeof password !== 'string' || password.length < 1 || password.length > 256) {
          throw new Failure(400, 'Email немесе құпиясөз форматы қате.');
        }
        if (path.endsWith('/register')) {
          const name = field(body, 'name', 100);
          if (name.length < 2 || password.length < 8) throw new Failure(400, 'Аты-жөн 2+, құпиясөз 8+ таңба болуы керек.');
          const salt = randomBytes(16).toString('hex');
          const hash = (await derive(password, salt, 64)).toString('hex');
          let id;
          try {
            id = Number(db.prepare('INSERT INTO hunters (name,email,salt,password_hash) VALUES (?,?,?,?)')
              .run(name, email, salt, hash).lastInsertRowid);
          } catch (e) {
            if (String(e.message).includes('UNIQUE')) throw new Failure(409, 'Бұл email тіркелген.');
            throw e;
          }
          send(201, session({ id, name, email })); return;
        }
        const row = db.prepare('SELECT * FROM hunters WHERE email = ?').get(email);
        const hash = await derive(password, row?.salt ?? '00000000000000000000000000000000', 64);
        if (!row || !timingSafeEqual(hash, Buffer.from(row.password_hash, 'hex'))) {
          throw new Failure(401, 'Email немесе құпиясөз қате.');
        }
        send(200, session(row)); return;
      }
      if (req.method === 'POST' && path === '/api/leads') {
        throttle(req, 'create', 100);
        const body = await jsonBody(req, 8192);
        const values = validate(body);
        if (body.consent !== true) throw new Failure(400, 'Байланысуға келісім қажет.');
        const requestKey = field(body, 'requestKey', 150);
        const previous = db.prepare('SELECT * FROM leads WHERE request_key = ?').get(requestKey);
        if (previous && Object.keys(values).some(key => values[key] !== previous[key])) {
          throw new Failure(409, 'Бұл жіберу кілті басқа өтінімге тиесілі.');
        }
        const id = previous?.id ?? insertLead(values, { requestKey });
        send(previous ? 200 : 201, { id }); return;
      }
      if (!path.startsWith('/api/')) throw new Failure(404, 'Бет табылмады.');
      const hunter = user(req);
      if (req.method === 'GET' && path === '/api/auth/me') { send(200, { user: hunter }); return; }
      if (req.method === 'POST' && path === '/api/auth/logout') {
        db.prepare('DELETE FROM sessions WHERE token_hash = ?')
          .run(tokenHash(req.headers.authorization.slice(7)));
        send(200, { ok: true }); return;
      }
      if (req.method === 'GET' && path === '/api/leads') {
        const scope = url.searchParams.get('scope') ?? 'new';
        if (!['new', 'active', 'done'].includes(scope)) throw new Failure(400, 'Сүзгі қате.');
        const clauses = ['status = ?'], args = [scope];
        if (scope !== 'new') { clauses.push('assigned_to = ?'); args.push(hunter.id); }
        const service = url.searchParams.get('service');
        if (service) {
          if (!services.has(service)) throw new Failure(400, 'Қызмет белгісіз.');
          clauses.push('service = ?'); args.push(service);
        }
        const search = (url.searchParams.get('search') ?? '').trim();
        if (search.length > 100) throw new Failure(400, 'Іздеу тым ұзын.');
        if (search) {
          clauses.push("(instr(lower(name), lower(?)) > 0 OR instr(phone, ?) > 0 OR instr(lower(city), lower(?)) > 0)");
          args.push(search, search, search);
        }
        const rows = db.prepare('SELECT * FROM leads WHERE ' + clauses.join(' AND ') +
          ' ORDER BY created_at DESC, id DESC').all(...args);
        for (const row of rows) delete row.request_key;
        send(200, { leads: rows }); return;
      }
      if (req.method === 'POST' && path === '/api/leads/import') {
        const body = await jsonBody(req);
        if (!Array.isArray(body.leads) || body.leads.length > 500) throw new Failure(400, '500-ге дейінгі массив қажет.');
        const rows = body.leads.map(raw => {
          if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Failure(400, 'Өтінім объект болуы керек.');
          const id = field(raw, 'id', 150);
          if (!/^[A-Za-z0-9_-]+$/.test(id)) throw new Failure(400, 'id тек әріп, сан, - және _ болуы керек.');
          return { id, values: validate(raw) };
        });
        let count = 0;
        db.exec('BEGIN IMMEDIATE');
        try {
          for (const row of rows) {
            if (db.prepare('SELECT id FROM leads WHERE id = ?').get(row.id)) continue;
            insertLead(row.values, { id: row.id }); count++;
          }
          db.exec('COMMIT');
        } catch (e) { db.exec('ROLLBACK'); throw e; }
        send(200, { count }); return;
      }
      const match = /^\/api\/leads\/([^/]+)(?:\/(claim|transition))?$/.exec(path);
      if (match) {
        const id = decodeURIComponent(match[1]), action = match[2];
        if (req.method === 'GET' && !action) { send(200, { lead: visibleLead(id, hunter) }); return; }
        let changed;
        if (req.method === 'POST' && action === 'claim') {
          changed = db.prepare("UPDATE leads SET status='active', assigned_to=? WHERE id=? AND status='new' AND assigned_to IS NULL")
            .run(hunter.id, id).changes;
        } else if (req.method === 'POST' && action === 'transition') {
          const body = await jsonBody(req, 1024);
          const target = body.target;
          if (!['new', 'active', 'done'].includes(target)) throw new Failure(400, 'Күй белгісіз.');
          changed = db.prepare('UPDATE leads SET status=?, assigned_to=?, completed_at=? WHERE id=? AND assigned_to=? AND status=?')
            .run(target, target === 'new' ? null : hunter.id,
              target === 'done' ? new Date().toISOString() : null,
              id, hunter.id, target === 'active' ? 'done' : 'active').changes;
        } else if (req.method === 'PATCH' && !action) {
          const body = await jsonBody(req, 12288), values = validate(body);
          const notes = field(body, 'notes', 2000, false);
          changed = db.prepare(`UPDATE leads SET name=?,phone=?,city=?,address=?,service=?,time=?,language=?,comment=?,notes=?
            WHERE id=? AND assigned_to=? AND status='active'`).run(
              values.name, values.phone, values.city, values.address, values.service,
              values.time, values.language, values.comment, notes, id, hunter.id).changes;
        } else if (req.method === 'DELETE' && !action) {
          changed = db.prepare("DELETE FROM leads WHERE id=? AND assigned_to=? AND status='done'")
            .run(id, hunter.id).changes;
        } else throw new Failure(405, 'Әдіс рұқсат етілмеген.');
        if (changed !== 1) throw new Failure(409, 'Өтінім күйі өзгерген немесе ол сізге тиесілі емес. Тізімді жаңартыңыз.');
        send(200, { ok: true }); return;
      }
      throw new Failure(404, 'API табылмады.');
    } catch (e) {
      if (!res.headersSent) send(e.status ?? 500,
        { error: e.status ? e.message : 'Сервер қатесі. Қайта көріңіз.' });
      else res.end();
      if (!e.status) console.error('Request failed:', e.message);
    }
  });
  server.requestTimeout = 15000;
  server.headersTimeout = 10000;
  return { server, db, close: async () => {
    clearInterval(cleanup);
    await new Promise((done, reject) => {
      server.close(e => e ? reject(e) : done());
      server.closeAllConnections();
    });
    db.close();
  } };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const app = createApp(process.env.DB_PATH ? { dbPath: process.env.DB_PATH } : {});
  const host = process.env.HOST ?? '127.0.0.1';
  const port = Number(process.env.PORT ?? 8080);
  app.server.listen(port, host, () => {
    const actualPort = app.server.address().port;
    console.log('Telecom server: http://' + host + ':' + actualPort);
    console.log('Website: http://localhost:' + actualPort);
    console.log('Android emulator API: http://10.0.2.2:' + actualPort);
  });
  app.server.on('error', e => { console.error('Server:', e.message); process.exitCode = 1; });
  for (const signal of ['SIGINT', 'SIGTERM']) {
    process.once(signal, async () => { await app.close(); process.exit(0); });
  }
}

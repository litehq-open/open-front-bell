import crypto from 'node:crypto';

export const sha = value => crypto.createHash('sha256').update(value).digest();
export const equal = (a, b) => {
  const x = sha(a), y = sha(b);
  return crypto.timingSafeEqual(x, y);
};
export const escapeHtml = s => String(s ?? '').replace(/[&<>"']/g, c => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
}[c]));

export const routes = [
  ['POST', /^\/connect$/],
  ['POST', /^\/connect\/claim$/],
  ['GET', /^\/settings$/],
  ['GET', /^\/people$/],
  ['PUT', /^\/rings\/[^/]+$/],
  ['GET', /^\/rings\/[^/]+$/],
  ['DELETE', /^\/rings\/[^/]+$/],
  ['PUT', /^\/details\/[^/]+$/],
  ['PUT', /^\/health$/],
];

const companyNames = [
  'Marlow Law', 'Kauri Accounting', 'Harbour Legal',
  'Bridge Physio', 'Mason & Lee', 'Northlight Studio',
  'Alder & Co', 'Beacon Travel', 'Blue Door Design', 'Cedar Finance',
  'Coastline Media', 'Copper Lane', 'Dale & Sons', 'Eastgate Homes',
  'Ironbark Legal', 'Maple Payroll', 'Westside Legal', 'Fern & Field',
  'Granite Works', 'Hilltop Dental', 'Ivy Lane Studio', 'Juniper Books',
  'Kea Consulting', 'Lantern Interiors', 'Moss & Stone', 'Orchard Tax',
  'Pinecrest Care', 'Quarry Coffee', 'Riverbend Print', 'Silver Birch Spa',
];
const COMPANY_COUNTS = [1, 3, 6, 8, 12, 30, 300];
const makeCompanies = count => Array.from({ length: count }, (_, i) => ({
  id: `company-${i + 1}`,
  name: companyNames[i] || `Company ${i + 1}`,
  where: `Suite ${i + 1}`,
  // Every second company has a made-up business number, so both cases can be tried.
  ...(i % 2 === 0 ? { phone: `555 ${String(100 + i).padStart(4, '0')}` } : {}),
}));
const DAYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
const ASKS = ['off', 'optional', 'required'];
const PEOPLE_MODES = ['off', 'search', 'list'];
// Made-up people. Two share a name, each at a different company; some have no company.
const personFixtures = [
  { id: 'person-1', name: 'Sam Rivers', company_id: 'company-1' },
  { id: 'person-2', name: 'Sam Rivers', company_id: 'company-2' },
  { id: 'person-3', name: 'Nina Hart', company_id: 'company-3' },
  { id: 'person-4', name: 'Oliver Hartley', company_id: 'company-4' },
  { id: 'person-5', name: 'Lena Hartmann', company_id: 'company-5' },
  { id: 'person-6', name: 'Kofi Hart', company_id: 'company-6' },
  { id: 'person-7', name: 'Dev Sharma' },
  { id: 'person-8', name: 'Martha Hale', company_id: 'company-1' },
  { id: 'person-9', name: 'Sharon Pike', company_id: 'company-2' },
  { id: 'person-10', name: 'Charles Wren', company_id: 'company-3' },
  { id: 'person-11', name: 'Harriet Moss', company_id: 'company-4' },
  { id: 'person-12', name: 'Harold Lane', company_id: 'company-5' },
  { id: 'person-13', name: 'Shari Patel' },
  { id: 'person-14', name: 'Mehari Okafor' },
  { id: 'person-15', name: 'Rosa Martín' },
  { id: 'person-16', name: 'Hana Sato' },
  { id: 'person-17', name: 'Luca Moretti' },
  { id: 'person-18', name: 'Theo Marsh', company_id: 'company-6' },
  // Eleven people share a word starting with "har", so the ten cap can be seen.
  { id: 'person-19', name: 'Jonah Harlow', company_id: 'company-1' },
  { id: 'person-20', name: 'Priya Harper' },
  { id: 'person-21', name: 'Elise Harding', company_id: 'company-2' },
  { id: 'person-22', name: 'Marco Harmon', company_id: 'company-3' },
  { id: 'person-23', name: 'Tessa Harker' },
  // One 80-character name, so a search of 80 characters can match.
  { id: 'person-24', name: 'Ashcombe-Brightwater-Castleford-Dunmore-Everleigh-Fairhaven-Glenwood-Harrowgates' },
  // Names for the whole-text search: "lee m" finds both, "moore lee" finds neither.
  { id: 'person-25', name: 'Lee Moore', company_id: 'company-1' },
  { id: 'person-26', name: 'Ann Lee Moore', company_id: 'company-2' },
  // An accented name, so "Jose" does not find "José" and "José" does.
  { id: 'person-27', name: 'José Alvarez' },
];
// The whole of q is compared with the name. Capitals are ignored, accents are
// not: only lowercase both sides. Leading and trailing spaces of q are trimmed;
// spaces inside q are compared as typed.
const matchesName = (name, q) => {
  const n = String(name).toLowerCase();
  const needle = String(q).toLowerCase().trim();
  if (!needle) return false;
  if (n.startsWith(needle)) return true;
  for (let i = 1; i < n.length; i++) {
    if (/\s/.test(n[i - 1]) && !/\s/.test(n[i]) && n.startsWith(needle, i)) return true;
  }
  return false;
};
const byName = (a, b) =>
  a.name.localeCompare(b.name, 'en', { sensitivity: 'base' }) || a.id.localeCompare(b.id);
const BELLS = ['rang', 'failed', 'none'];
const RING_MAIL_WINDOW = 5 * 60 * 1000;
const FROM = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;
const TO = /^(([01][0-9]|2[0-3]):[0-5][0-9]|24:00)$/;
const DATE_TIME = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/;

const header = (headers, name) => {
  if (headers[name] != null) return headers[name];
  const key = Object.keys(headers).find(k => k.toLowerCase() === name);
  return key ? headers[key] : undefined;
};
const hashHex = value => sha(value).toString('hex');
const sameHash = (storedHex, raw) => {
  const a = Buffer.from(storedHex, 'hex');
  const b = sha(raw);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
};
const isDateTime = v => typeof v === 'string' && DATE_TIME.test(v) && !Number.isNaN(Date.parse(v));
const isEmail = v => typeof v === 'string' && v.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v);
const clientIp = headers =>
  String(header(headers, 'x-forwarded-for') || header(headers, 'x-real-ip') || 'local')
    .split(',')[0].trim() || 'local';

function sameOrigin(headers) {
  const origin = header(headers, 'origin');
  if (!origin || origin === 'null') return false;
  let url;
  try { url = new URL(origin); } catch { return false; }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') return false;
  const host = header(headers, 'host');
  return !host || url.host === host;
}

function parseHours(text) {
  const hours = [];
  for (const line of String(text ?? '').split('\n')) {
    const s = line.trim();
    if (!s) continue;
    const m = s.match(/^([a-z]{3})\s+(\S+)-(\S+)$/);
    if (!m || !DAYS.includes(m[1]) || !FROM.test(m[2]) || !TO.test(m[3])) return null;
    const mins = t => {
      const [h, m] = t.split(':').map(Number);
      return h * 60 + m;
    };
    if (mins(m[3]) <= mins(m[2])) return null;
    hours.push({ day: m[1], from: m[2], to: m[3] });
  }
  return hours;
}

const formatHours = hours => (hours || []).map(h => `${h.day} ${h.from}-${h.to}`).join('\n');

function validDetails(body) {
  if (typeof body.name !== 'string' || body.name.length < 1 || body.name.length > 120) return false;
  if (!isDateTime(body.left_at)) return false;
  if (body.phone != null && (typeof body.phone !== 'string' || body.phone.length > 40)) return false;
  if (body.email != null && !isEmail(body.email)) return false;
  if (body.message != null && (typeof body.message !== 'string' || body.message.length > 1000)) return false;
  if (body.ring_id != null && typeof body.ring_id !== 'string') return false;
  return true;
}

export function createSystem({ now = () => Date.now(), random = crypto.randomBytes } = {}) {
  const settings = {
    building_name: 'Harbour House',
    time_zone: 'Pacific/Auckland',
    hours: ['mon', 'tue', 'wed', 'thu', 'fri'].map(day => ({ day, from: '08:00', to: '17:00' })),
    notice: 'Welcome to Harbour House',
    most_shown: 12,
    common_company_ids: makeCompanies(6).slice(0, 8).map(c => c.id),
    companies: makeCompanies(6),
    people: 'search',
    ask: { enabled: true, phone: 'optional', email: 'optional', message: 'optional' },
    wait_seconds: 45,
  };
  const codes = new Map();
  const keys = new Map();
  const rings = new Map();
  const ringMails = new Map();
  const details = new Map();
  const attempts = new Map();
  let etagVersion = 1;
  const token = () => random(32).toString('hex');

  const recent = (scope, ip, at) =>
    (attempts.get(`${scope}:${ip}`) || []).filter(t => at - t < 60000);
  const tooMany = (scope, ip, at) => {
    const list = recent(scope, ip, at);
    attempts.set(`${scope}:${ip}`, list);
    if (list.length < 5) return null;
    return Math.max(1, Math.ceil((list[0] + 60000 - at) / 1000));
  };
  const record = (scope, ip, at) => {
    const list = recent(scope, ip, at);
    list.push(at);
    attempts.set(`${scope}:${ip}`, list);
  };
  const tooManyResult = wait => [
    429, { code: 'too_many', message: 'Too many tries' }, { 'retry-after': wait },
  ];

  function auth(headers) {
    const raw = String(header(headers, 'authorization') || '').replace(/^Bearer /, '');
    if (!raw) return false;
    let ok = false;
    for (const [hash, key] of keys) {
      if (sameHash(hash, raw) && key.active) ok = true;
    }
    return ok;
  }

  function findByToken(raw) {
    if (!raw) return null;
    let found = null;
    for (const [hash, code] of codes) {
      if (sameHash(hash, raw)) found = code;
    }
    return found;
  }

  function approve(code) {
    const at = now();
    let ok = false;
    for (const c of codes.values()) {
      if (!c.used && at < c.expires && c.code === String(code)) {
        c.approved = true;
        ok = true;
      }
    }
    return ok;
  }

  const personOut = p => {
    const company = p.company_id ? settings.companies.find(c => c.id === p.company_id) : null;
    return {
      id: p.id,
      name: p.name,
      ...(company ? { company_id: company.id, company_name: company.name } : {}),
    };
  };

  function handle(method, rawPath, input = {}, headers = {}) {
    // JSON can be null, a list or plain text. Treat all of those as an empty message.
    const body = input && typeof input === 'object' && !Array.isArray(input) ? input : {};
    const [path, queryString = ''] = String(rawPath ?? '').split('?');
    const query = new URLSearchParams(queryString);
    const at = now();
    const ip = clientIp(headers);

    if (path === '/connect' && method === 'POST') {
      const wait = tooMany('connect', ip, at);
      if (wait) return tooManyResult(wait);
      record('connect', ip, at);
      const code = String(crypto.randomInt(0, 1000000)).padStart(6, '0');
      const claim = token();
      codes.set(hashHex(claim), { code, expires: at + 600000, used: false, approved: false });
      return [201, { code, claim_token: claim, expires_in: 600, interval_seconds: 2 }];
    }

    if (path === '/connect/claim' && method === 'POST') {
      const raw = typeof body.claim_token === 'string' ? body.claim_token : '';
      const c = findByToken(raw);
      if (!c) {
        const wait = tooMany('claim', ip, at);
        if (wait) return tooManyResult(wait);
        record('claim', ip, at);
        return [410, { code: 'gone', message: 'The code ran out or was already used' }];
      }
      if (c.used || at >= c.expires) {
        return [410, { code: 'gone', message: 'The code ran out or was already used' }];
      }
      if (!c.approved) return [202, {}];
      c.used = true;
      const key = token();
      keys.set(hashHex(key), { active: true });
      return [200, { device_key: key, door_name: settings.building_name }];
    }

    if (path === '/' && method === 'POST') {
      if (!sameOrigin(headers)) return [403, { code: 'forbidden', message: 'Origin not allowed' }];
      const [action, ...args] = String(body.action || '').split(':');
      if (action === 'approve') {
        const wait = tooMany('approve', ip, at);
        if (wait) return tooManyResult(wait);
        const code = String(args[0] ?? body.code ?? '').trim();
        const match = [...codes.values()].find(c => !c.used && at < c.expires && c.code === code);
        if (match) match.approved = true;
        else record('approve', ip, at);
        return [303, {}, { location: '/' }];
      }
      if (action === 'off') {
        if (args[0]) {
          const key = keys.get(args[0]);
          if (key) key.active = false;
        } else {
          for (const key of keys.values()) key.active = false;
        }
        return [303, {}, { location: '/' }];
      }
      if (action === 'answer') {
        const ring = rings.get(args[0]);
        if (ring && !ring.cancelled && (args[1] === 'coming' || args[1] === 'cannot_come')) ring.state = args[1];
        return [303, {}, { location: '/' }];
      }
      if (action === 'notice') {
        settings.notice = String(body.value ?? '').slice(0, 200);
        etagVersion++;
        return [303, {}, { location: '/' }];
      }
      if (action === 'hours') {
        const hours = parseHours(body.value);
        if (hours) settings.hours = hours;
        etagVersion++;
        return [303, {}, { location: '/' }];
      }
      if (action === 'questions') {
        const ask = settings.ask;
        ask.enabled = body.enabled === '1' || body.enabled === 'on' || body.enabled === true || body.enabled === 'true';
        for (const field of ['phone', 'email', 'message']) {
          if (ASKS.includes(body[field])) ask[field] = body[field];
        }
        etagVersion++;
        return [303, {}, { location: '/' }];
      }
      if (action === 'companies') {
        const count = Number(body.value);
        if (COMPANY_COUNTS.includes(count)) {
          settings.companies = makeCompanies(count);
          settings.common_company_ids = settings.companies.slice(0, 8).map(c => c.id);
          etagVersion++;
        }
        return [303, {}, { location: '/' }];
      }
      if (action === 'people') {
        const mode = String(body.value ?? '');
        if (PEOPLE_MODES.includes(mode)) {
          settings.people = mode;
          etagVersion++;
        }
        return [303, {}, { location: '/' }];
      }
      return [303, {}, { location: '/' }];
    }

    if (!auth(headers)) return [401, { code: 'switched_off', message: 'This iPad is switched off' }];

    if (path === '/settings' && method === 'GET') {
      const etag = `"${etagVersion}"`;
      if (header(headers, 'if-none-match') === etag) return [304, {}, { etag }];
      return [200, settings, { etag }];
    }

    if (path === '/people' && method === 'GET') {
      const mode = settings.people;
      if (mode !== 'search' && mode !== 'list') {
        return [404, { code: 'not_found', message: 'This system does not offer people' }];
      }
      const listed = personFixtures.map(personOut).sort(byName);
      if (!query.has('q')) {
        if (mode !== 'list') {
          return [422, { code: 'invalid', message: 'Search needs 3 to 80 characters' }];
        }
        return [200, { people: listed.slice(0, 300) }];
      }
      const raw = query.get('q') ?? '';
      const q = raw.trim();
      if (raw.length > 80 || q.length < 3) {
        return [422, { code: 'invalid', message: 'Search needs 3 to 80 characters' }];
      }
      const matches = listed.filter(p => matchesName(p.name, q)).slice(0, 10);
      return [200, { people: matches }];
    }

    if (path === '/health' && method === 'PUT') return [204, {}];

    let m = path.match(/^\/rings\/([^/]+)$/);
    if (m && method === 'PUT') {
      const id = m[1];
      if (rings.has(id)) return [200, { state: rings.get(id).state }];
      const hasPerson = body.person_id != null;
      const hasCompany = body.company_id != null;
      if (hasPerson && (typeof body.person_id !== 'string' ||
          body.person_id.length < 1 || body.person_id.length > 80)) {
        return [422, { code: 'invalid', message: 'Invalid ring' }];
      }
      if (hasCompany && (typeof body.company_id !== 'string' || !body.company_id)) {
        return [422, { code: 'invalid', message: 'Invalid ring' }];
      }
      if (!hasCompany && !hasPerson) {
        return [422, { code: 'invalid', message: 'Invalid ring' }];
      }
      if (hasCompany && !settings.companies.some(c => c.id === body.company_id)) {
        return [404, { code: 'not_found', message: 'That company is no longer listed' }];
      }
      if (hasPerson && !personFixtures.some(p => p.id === body.person_id)) {
        return [404, { code: 'not_found', message: 'That person is no longer listed' }];
      }
      if (!BELLS.includes(body.bell) || !isDateTime(body.rang_at)) {
        return [422, { code: 'invalid', message: 'Invalid ring' }];
      }
      let ringMail = true;
      if (hasPerson) {
        const last = ringMails.get(body.person_id);
        if (last != null && at - last < RING_MAIL_WINDOW) {
          ringMail = false;
        } else {
          ringMails.set(body.person_id, at);
        }
      }
      rings.set(id, { ...body, state: 'waiting', ring_mail: ringMail });
      return [200, { state: 'waiting' }];
    }
    if (m && method === 'GET') {
      const ring = rings.get(m[1]);
      return ring
        ? [200, { state: ring.state }]
        : [404, { code: 'not_found', message: 'Unknown ring' }];
    }
    if (m && method === 'DELETE') {
      // Only the ring is touched. Its answer and any details left stay as they are.
      const ring = rings.get(m[1]);
      if (ring) ring.cancelled = true;
      return [204, {}];
    }

    m = path.match(/^\/details\/([^/]+)$/);
    if (m && method === 'PUT') {
      const id = m[1];
      if (details.has(id)) return [204, {}];
      const hasCompany = body.company_id != null;
      const hasPerson = body.person_id != null;
      if (!hasCompany && !hasPerson) {
        return [422, { code: 'invalid', message: 'Invalid details' }];
      }
      if (hasCompany && (typeof body.company_id !== 'string' || !body.company_id)) {
        return [422, { code: 'invalid', message: 'Invalid details' }];
      }
      if (hasPerson && (typeof body.person_id !== 'string' ||
          body.person_id.length < 1 || body.person_id.length > 80)) {
        return [422, { code: 'invalid', message: 'Invalid details' }];
      }
      if (hasCompany && !settings.companies.some(c => c.id === body.company_id)) {
        return [404, { code: 'not_found', message: 'That company is no longer listed' }];
      }
      if (hasPerson && !personFixtures.some(p => p.id === body.person_id)) {
        return [404, { code: 'not_found', message: 'That person is no longer listed' }];
      }
      if (!validDetails(body)) return [422, { code: 'invalid', message: 'Invalid details' }];
      details.set(id, { ...body });
      return [204, {}];
    }

    return [404, { code: 'not_found', message: 'Not found' }];
  }

  return { handle, approve, settings, rings, details, keys, codes };
}

export function page(system) {
  const { settings, rings, details, keys } = system;
  const nameOf = id => (settings.companies.find(c => c.id === id) || {}).name || id;
  const personOf = id => personFixtures.find(p => p.id === id);
  const who = (companyId, personId) => {
    const person = personId ? personOf(personId) : null;
    if (person) {
      return `${escapeHtml(person.name)}${companyId ? ` at ${escapeHtml(nameOf(companyId))}` : ''}`;
    }
    return escapeHtml(nameOf(companyId));
  };
  const ask = settings.ask || {};
  const option = (v, cur) =>
    `<option value="${v}"${v === cur ? ' selected' : ''}>${v}</option>`;

  const ringRows = [...rings].map(([id, r]) =>
    `<li><strong>${who(r.company_id, r.person_id)}</strong> — ring ${escapeHtml(id)}, ` +
    `bell ${escapeHtml(r.bell)}, state ${escapeHtml(r.state)}, ` +
    (r.ring_mail ? 'ring mail sent' : 'ring mail not sent (one per person in five minutes)') +
    (r.cancelled
      ? ', cancelled by the visitor'
      : `<form method="post"><input type="hidden" name="action" value="answer:${escapeHtml(id)}:coming">` +
        `<button>On my way</button></form>` +
        `<form method="post"><input type="hidden" name="action" value="answer:${escapeHtml(id)}:cannot_come">` +
        `<button>Can't come now</button></form>`) + `</li>`).join('');

  const detailRows = [...details].map(([id, d]) =>
    `<li><strong>${who(d.company_id, d.person_id)}</strong> (${escapeHtml(id)}): ` +
    `${escapeHtml(d.name)}` +
    (d.phone ? `, phone ${escapeHtml(d.phone)}` : '') +
    (d.email ? `, email ${escapeHtml(d.email)}` : '') +
    (d.message ? `, message ${escapeHtml(d.message)}` : '') +
    ` — ${escapeHtml(d.left_at)}</li>`).join('');

  const keyRows = [...keys].map(([hash, key], i) =>
    `<li>iPad ${i + 1} (${escapeHtml(hash.slice(0, 8))}): ` +
    `${key.active ? 'on' : 'switched off'}` +
    (key.active
      ? `<form method="post"><input type="hidden" name="action" value="off:${escapeHtml(hash)}">` +
        `<button>Switch this iPad off</button></form>`
      : '') + `</li>`).join('');

  const select = (name, cur) =>
    `<label>${name[0].toUpperCase() + name.slice(1)} ` +
    `<select name="${name}">${ASKS.map(v => option(v, cur)).join('')}</select></label>`;

  return `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>${escapeHtml(settings.building_name)}</title></head>
<body>
<h1>${escapeHtml(settings.building_name)}</h1>
<p>Pretend system for testing on your own network only.</p>
<section id="rings"><h2>Rings</h2><ul>${ringRows || '<li>No rings yet.</li>'}</ul></section>
<section id="details"><h2>Details left</h2><ul>${detailRows || '<li>No details yet.</li>'}</ul></section>
<h2>Approve an iPad</h2>
<form method="post"><input name="code" inputmode="numeric" maxlength="6" placeholder="iPad code">` +
  `<button name="action" value="approve">Approve</button></form>
<h2>Companies</h2>
<form method="post"><label>Number of companies ` +
  `<select name="value">${COMPANY_COUNTS.map(v => `<option value="${v}"${v === settings.companies.length ? ' selected' : ''}>${v}</option>`).join('')}</select></label>` +
  `<button name="action" value="companies">Change companies</button></form>
<h2>Notice</h2>
<form method="post"><input name="value" maxlength="200" value="${escapeHtml(settings.notice || '')}">` +
  `<button name="action" value="notice">Change notice</button></form>
<h2>Hours</h2>
<form method="post"><textarea name="value" rows="6">${escapeHtml(formatHours(settings.hours))}</textarea>` +
  `<button name="action" value="hours">Change hours</button></form>
<h2>Questions</h2>
<form method="post">
<label><input type="checkbox" name="enabled" value="1"${ask.enabled !== false ? ' checked' : ''}> Ask for details</label>
${select('phone', ask.phone || 'optional')}
${select('email', ask.email || 'optional')}
${select('message', ask.message || 'optional')}
<button name="action" value="questions">Change questions</button>
</form>
<h2>People at the door</h2>
<form method="post"><label>People ` +
  `<select name="value">${PEOPLE_MODES.map(v => option(v, settings.people || 'off')).join('')}</select></label>` +
  `<button name="action" value="people">Change people</button></form>
<h2>iPads</h2>
<ul>${keyRows || '<li>No iPads connected.</li>'}</ul>
<form method="post"><button name="action" value="off">Switch all iPads off</button></form>
<script>
setInterval(async () => {
  const r = await fetch('/');
  if (!r.ok) return;
  const d = new DOMParser().parseFromString(await r.text(), 'text/html');
  for (const id of ['rings', 'details']) {
    const el = document.getElementById(id), fresh = d.getElementById(id);
    if (el && fresh) el.innerHTML = fresh.innerHTML;
  }
}, 2000);
</script>
</body></html>`;
}

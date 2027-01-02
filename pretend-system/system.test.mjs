import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import crypto from 'node:crypto';
import { spawn } from 'node:child_process';
import { createSystem, escapeHtml, page, routes } from './core.mjs';
import { createServer, PORT, hostFor } from './system.mjs';

const iso = ms => new Date(ms).toISOString();
const json = { 'content-type': 'application/json' };
const origin = { origin: 'http://localhost' };
const ringBody = (over = {}) => ({
  company_id: 'company-1', rang_at: iso(1000), bell: 'rang', ...over,
});
const detailBody = (over = {}) => ({
  company_id: 'company-1', name: 'Alex Visitor', left_at: iso(1000), ...over,
});

function readGuide() {
  const lines = fs.readFileSync(new URL('../guide/openapi.yaml', import.meta.url), 'utf8').split('\n');
  const ops = [];
  let path = null;
  for (const line of lines) {
    if (/^components:/.test(line)) break;
    const p = line.match(/^  (\/\S*):$/);
    if (p) { path = p[1]; continue; }
    const m = line.match(/^    (get|post|put|delete|patch):$/);
    if (m && path) { ops.push({ method: m[1].toUpperCase(), path, statuses: [] }); continue; }
    const s = line.match(/^        "(\d{3})":/);
    if (s && ops.length) ops[ops.length - 1].statuses.push(s[1]);
  }
  return ops;
}

function connected(options = {}) {
  const s = createSystem(options);
  const [status, start] = s.handle('POST', '/connect');
  assert.equal(status, 201);
  assert.equal(s.approve(start.code), true);
  const [claimStatus, done] = s.handle('POST', '/connect/claim', { claim_token: start.claim_token });
  assert.equal(claimStatus, 200);
  return { s, start, done, auth: { authorization: `Bearer ${done.device_key}` } };
}

const listen = server => new Promise(resolve => server.listen(0, '127.0.0.1', () => resolve(server)));
const close = server => new Promise(resolve => server.close(resolve));
const baseUrl = server => `http://127.0.0.1:${server.address().port}`;

/* Guide coverage */

test('every guide path and method has a route', () => {
  const ops = readGuide();
  assert.equal(ops.length, 9);
  for (const op of ops) {
    const sample = op.path.replace(/\{[^}]+\}/g, 'sample');
    assert.ok(
      routes.some(([method, pattern]) => method === op.method && pattern.test(sample)),
      `missing route for ${op.method} ${op.path}`,
    );
  }
});

/* Connect */

test('POST /connect 201 returns a six-digit code and a claim token', () => {
  const s = createSystem();
  const [status, body] = s.handle('POST', '/connect');
  assert.equal(status, 201);
  assert.match(body.code, /^\d{6}$/);
  assert.match(body.claim_token, /^[0-9a-f]{64}$/);
  assert.equal(body.expires_in, 600);
  assert.ok(body.interval_seconds >= 2 && body.interval_seconds <= 30);
});

test('POST /connect 429 limits attempts to five per minute', () => {
  let now = 500000;
  const s = createSystem({ now: () => now });
  const headers = { 'x-forwarded-for': '1.1.1.1' };
  for (let i = 0; i < 5; i++) assert.equal(s.handle('POST', '/connect', {}, headers)[0], 201);
  const [status, body, extra] = s.handle('POST', '/connect', {}, headers);
  assert.equal(status, 429);
  assert.equal(body.code, 'too_many');
  assert.equal(typeof body.message, 'string');
  assert.ok(Number.isInteger(extra['retry-after']) && extra['retry-after'] >= 1);
  assert.equal(s.handle('POST', '/connect', {}, { 'x-forwarded-for': '2.2.2.2' })[0], 201);
  now += 60000;
  assert.equal(s.handle('POST', '/connect', {}, headers)[0], 201);
});

test('POST /connect/claim 202 waits until the code is approved', () => {
  const s = createSystem();
  const start = s.handle('POST', '/connect')[1];
  const [status, body] = s.handle('POST', '/connect/claim', { claim_token: start.claim_token });
  assert.equal(status, 202);
  assert.equal(body.device_key, undefined);
});

test('POST /connect/claim 200 returns the key once', () => {
  const s = createSystem();
  const start = s.handle('POST', '/connect')[1];
  s.approve(start.code);
  const [status, done] = s.handle('POST', '/connect/claim', { claim_token: start.claim_token });
  assert.equal(status, 200);
  assert.match(done.device_key, /^[0-9a-f]{64}$/);
  assert.equal(done.door_name, 'Harbour House');
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: start.claim_token })[0], 410);
});

test('POST /connect/claim 410 rejects unknown tokens', () => {
  const s = createSystem();
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: 'x'.repeat(32) })[0], 410);
  assert.equal(s.handle('POST', '/connect/claim', {})[0], 410);
});

test('POST /connect/claim 410 rejects an expired code with a fake clock', () => {
  let now = 2000000;
  const s = createSystem({ now: () => now });
  const a = s.handle('POST', '/connect')[1];
  assert.equal(a.expires_in, 600);
  now += 599999;
  assert.equal(s.approve(a.code), true);
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: a.claim_token })[0], 200);
  const b = s.handle('POST', '/connect')[1];
  assert.equal(s.approve(b.code), true);
  now += 600000;
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: b.claim_token })[0], 410);
  assert.equal(s.approve(b.code), false);
});

test('POST /connect/claim 429 limits wrong tokens to five per minute', () => {
  let now = 500000;
  const s = createSystem({ now: () => now });
  const headers = { 'x-forwarded-for': '1.1.1.1' };
  for (let i = 0; i < 5; i++) {
    assert.equal(s.handle('POST', '/connect/claim', { claim_token: 'x'.repeat(32) }, headers)[0], 410);
  }
  const [status, body, extra] = s.handle('POST', '/connect/claim', {
    claim_token: 'y'.repeat(32),
  }, headers);
  assert.equal(status, 429);
  assert.equal(body.code, 'too_many');
  assert.ok(extra['retry-after'] >= 1);
  now += 60000;
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: 'z'.repeat(32) }, headers)[0], 410);
});

/* Settings */

test('GET /settings 200 returns Harbour House and its six companies', () => {
  const { s, auth } = connected();
  const [status, settings, extra] = s.handle('GET', '/settings', {}, auth);
  assert.equal(status, 200);
  assert.equal(settings.building_name, 'Harbour House');
  assert.equal(settings.time_zone, 'Pacific/Auckland');
  assert.ok(Array.isArray(settings.hours) && settings.hours.length > 0);
  assert.deepEqual(settings.companies.map(c => c.name), [
    'Marlow Law', 'Kauri Accounting', 'Harbour Legal',
    'Bridge Physio', 'Mason & Lee', 'Northlight Studio',
  ]);
  assert.ok(extra.etag);
});

test('GET /settings 200 sends a business phone for some companies and none for others', () => {
  const s = createSystem();
  s.handle('POST', '/', { action: 'companies', value: '300' }, origin);
  const { companies } = s.settings;
  assert.equal(companies[0].phone, '555 0100');
  assert.equal('phone' in companies[1], false);
  for (const company of companies.filter(c => 'phone' in c)) {
    assert.match(company.phone, /^555 0[0-9]{3}$/);
    assert.ok(company.phone.length <= 40);
  }
});

test('GET /settings 200 sends most shown and common companies', () => {
  const { s, auth } = connected();
  const [, settings] = s.handle('GET', '/settings', {}, auth);
  assert.equal(settings.most_shown, 12);
  assert.deepEqual(settings.common_company_ids, [
    'company-1', 'company-2', 'company-3', 'company-4', 'company-5', 'company-6',
  ]);
});

test('the page chooses 1, 3, 6, 8, 12, 30 or 300 companies and settings change', () => {
  const { s, auth } = connected();
  const html = page(s);
  for (const count of [1, 3, 6, 8, 12, 30, 300]) {
    assert.ok(html.includes(`<option value="${count}"`), `missing company count ${count}`);
  }
  const [, , { etag: before }] = s.handle('GET', '/settings', {}, auth);
  assert.equal(s.handle('POST', '/', { action: 'companies', value: '30' }, origin)[0], 303);
  assert.equal(s.handle('POST', '/', { action: 'companies', value: '7' }, origin)[0], 303);
  assert.equal(s.handle('POST', '/', { action: 'companies', value: '30' }, origin)[0], 303);
  const [, thirty, { etag: after }] = s.handle('GET', '/settings', {}, auth);
  assert.equal(thirty.companies.length, 30);
  assert.equal(thirty.companies[29].name, 'Silver Birch Spa');
  assert.equal(thirty.companies[29].where, 'Suite 30');
  assert.deepEqual(thirty.common_company_ids, [
    'company-1', 'company-2', 'company-3', 'company-4',
    'company-5', 'company-6', 'company-7', 'company-8',
  ]);
  assert.equal(thirty.most_shown, 12);
  assert.notEqual(after, before);
  assert.equal(s.handle('POST', '/', { action: 'companies', value: '300' }, origin)[0], 303);
  assert.equal(s.settings.companies.length, 300);
  assert.equal(s.settings.common_company_ids.length, 8);
  assert.equal(s.handle('POST', '/', { action: 'companies', value: '1' }, origin)[0], 303);
  assert.equal(s.settings.companies.length, 1);
  assert.deepEqual(s.settings.common_company_ids, ['company-1']);
  assert.equal(s.handle('POST', '/', { action: 'companies', value: '30' }, origin)[0], 303);
  assert.equal(s.handle('PUT', '/rings/r30', ringBody({ company_id: 'company-30' }), auth)[0], 200);
  assert.equal(s.handle('POST', '/', { action: 'companies', value: '1' }, origin)[0], 303);
  assert.equal(s.handle('PUT', '/rings/r30b', ringBody({ company_id: 'company-30' }), auth)[0], 404);
  assert.equal(s.handle('POST', '/', { action: 'companies', value: '30' }, {})[0], 403);
});

test('GET /settings 304 when nothing changed', () => {
  const { s, auth } = connected();
  const [, , { etag }] = s.handle('GET', '/settings', {}, auth);
  assert.equal(s.handle('GET', '/settings', {}, { ...auth, 'if-none-match': etag })[0], 304);
});

test('GET /settings 401 when the key is unknown or switched off', () => {
  const { s, auth } = connected();
  assert.equal(s.handle('GET', '/settings', {}, {})[0], 401);
  assert.equal(s.handle('GET', '/settings', {}, { authorization: 'Bearer nope' })[0], 401);
  s.handle('POST', '/', { action: 'off' }, origin);
  const [status, problem] = s.handle('GET', '/settings', {}, auth);
  assert.equal(status, 401);
  assert.equal(problem.code, 'switched_off');
  assert.equal(typeof problem.message, 'string');
});

/* Rings */

test('PUT /rings/{ring_id} 200 and repeats give the same result', () => {
  const { s, auth } = connected();
  const [status, state] = s.handle('PUT', '/rings/r1', ringBody({ unknown_field: true }), auth);
  assert.equal(status, 200);
  assert.deepEqual(state, { state: 'waiting' });
  const [status2, state2] = s.handle('PUT', '/rings/r1', ringBody({ bell: 'failed' }), auth);
  assert.equal(status2, 200);
  assert.deepEqual(state2, { state: 'waiting' });
  assert.equal(s.rings.get('r1').bell, 'rang');
  s.handle('POST', '/', { action: 'answer:r1:coming' }, origin);
  assert.deepEqual(s.handle('PUT', '/rings/r1', ringBody(), auth)[1], { state: 'coming' });
});

test('PUT /rings/{ring_id} 401 without a live key', () => {
  const { s } = connected();
  assert.equal(s.handle('PUT', '/rings/r1', ringBody(), {})[0], 401);
  assert.equal(s.handle('PUT', '/rings/r1', ringBody(), { authorization: 'Bearer nope' })[0], 401);
});

test('PUT /rings/{ring_id} 404 for a company no longer listed', () => {
  const { s, auth } = connected();
  assert.equal(s.handle('PUT', '/rings/r1', ringBody({ company_id: 'gone' }), auth)[0], 404);
});

test('PUT /rings/{ring_id} 422 for an invalid ring', () => {
  const { s, auth } = connected();
  const bad = [
    ringBody({ bell: 'bad' }),
    ringBody({ rang_at: 'yesterday' }),
    { company_id: 'company-1', bell: 'rang' },
    { rang_at: iso(1000), bell: 'rang' },
    {},
  ];
  for (const body of bad) {
    const [status, problem] = s.handle('PUT', '/rings/r1', body, auth);
    assert.equal(status, 422, JSON.stringify(body));
    assert.equal(problem.code, 'invalid');
  }
});

test('GET /rings/{ring_id} 200 returns waiting, coming and cannot_come', () => {
  const { s, auth } = connected();
  s.handle('PUT', '/rings/r1', ringBody(), auth);
  assert.deepEqual(s.handle('GET', '/rings/r1', {}, auth)[1], { state: 'waiting' });
  s.handle('POST', '/', { action: 'answer:r1:coming' }, origin);
  assert.deepEqual(s.handle('GET', '/rings/r1', {}, auth)[1], { state: 'coming' });
  s.handle('POST', '/', { action: 'answer:r1:cannot_come' }, origin);
  assert.deepEqual(s.handle('GET', '/rings/r1', {}, auth)[1], { state: 'cannot_come' });
});

test('GET /rings/{ring_id} 401 without a live key', () => {
  const { s } = connected();
  assert.equal(s.handle('GET', '/rings/r1', {}, {})[0], 401);
});

test('GET /rings/{ring_id} 404 for an unknown ring', () => {
  const { s, auth } = connected();
  const [status, problem] = s.handle('GET', '/rings/missing', {}, auth);
  assert.equal(status, 404);
  assert.equal(typeof problem.code, 'string');
});

test('DELETE /rings/{ring_id} 204 cancels a ring, repeats, unknown and answered rings too', () => {
  const { s, auth } = connected();
  s.handle('PUT', '/rings/ring-1', ringBody(), auth);
  assert.equal(s.handle('DELETE', '/rings/ring-1', {}, auth)[0], 204);
  assert.equal(s.handle('DELETE', '/rings/ring-1', {}, auth)[0], 204);
  assert.equal(s.rings.get('ring-1').cancelled, true);
  assert.equal(s.handle('DELETE', '/rings/never-seen', {}, auth)[0], 204);
  assert.equal(s.rings.has('never-seen'), false);

  s.handle('PUT', '/rings/ring-2', ringBody(), auth);
  s.handle('POST', '/', { action: 'answer:ring-2:cannot_come' }, origin);
  assert.equal(s.handle('DELETE', '/rings/ring-2', {}, auth)[0], 204);
  assert.deepEqual(s.handle('GET', '/rings/ring-2', {}, auth)[1], { state: 'cannot_come' });
});

test('DELETE /rings/{ring_id} 401 without a live key', () => {
  const { s, auth } = connected();
  s.handle('PUT', '/rings/ring-1', ringBody(), auth);
  assert.equal(s.handle('DELETE', '/rings/ring-1')[0], 401);
  s.handle('POST', '/', { action: 'off' }, origin);
  assert.equal(s.handle('DELETE', '/rings/ring-1', {}, auth)[0], 401);
  assert.equal(s.rings.get('ring-1').cancelled, undefined);
});

test('DELETE /rings/{ring_id} 204 keeps the details and shows the ring as cancelled in the page', () => {
  const { s, auth } = connected();
  s.handle('PUT', '/rings/ring-1', ringBody(), auth);
  s.handle('PUT', '/details/details-1', detailBody({ ring_id: 'ring-1' }), auth);
  assert.match(page(s), /answer:ring-1:coming/);
  s.handle('DELETE', '/rings/ring-1', {}, auth);
  const html = page(s);
  assert.match(html, /cancelled by the visitor/);
  assert.doesNotMatch(html, /answer:ring-1:/);
  assert.equal(s.details.size, 1);
  s.handle('POST', '/', { action: 'answer:ring-1:coming' }, origin);
  assert.equal(s.rings.get('ring-1').state, 'waiting');
});

/* Details */

test('PUT /details/{details_id} 204 stores details and repeats give the same result', () => {
  const { s, auth } = connected();
  const [status] = s.handle('PUT', '/details/d1', detailBody({
    unknown_field: true, phone: '555-0100', email: 'alex@example.test', message: 'Please call',
  }), auth);
  assert.equal(status, 204);
  assert.equal(s.details.get('d1').name, 'Alex Visitor');
  const [status2] = s.handle('PUT', '/details/d1', detailBody({
    name: 'Someone Else', left_at: 'not a date',
  }), auth);
  assert.equal(status2, 204);
  assert.equal(s.details.get('d1').name, 'Alex Visitor');
});

test('PUT /details/{details_id} 401 without a live key', () => {
  const { s } = connected();
  assert.equal(s.handle('PUT', '/details/d1', detailBody(), {})[0], 401);
});

test('PUT /details/{details_id} 404 for a company no longer listed', () => {
  const { s, auth } = connected();
  assert.equal(s.handle('PUT', '/details/d1', detailBody({ company_id: 'gone' }), auth)[0], 404);
});

test('PUT /details/{details_id} 422 for invalid details', () => {
  const { s, auth } = connected();
  const bad = [
    detailBody({ name: '' }),
    detailBody({ name: 'x'.repeat(121) }),
    detailBody({ left_at: 'x' }),
    detailBody({ email: 'not-an-email' }),
    detailBody({ phone: '1'.repeat(41) }),
    detailBody({ message: 'x'.repeat(1001) }),
    { name: 'Alex Visitor', left_at: iso(1000) },
  ];
  for (const body of bad) {
    const [status, problem] = s.handle('PUT', '/details/d1', body, auth);
    assert.equal(status, 422, JSON.stringify(body).slice(0, 80));
    assert.equal(problem.code, 'invalid');
  }
});

/* People */

test('GET /people 401 without a live key', () => {
  const { s, auth } = connected();
  assert.equal(s.handle('GET', '/people?q=har', {}, {})[0], 401);
  assert.equal(s.handle('GET', '/people', {}, { authorization: 'Bearer nope' })[0], 401);
  s.handle('POST', '/', { action: 'off' }, origin);
  assert.equal(s.handle('GET', '/people?q=har', {}, auth)[0], 401);
});

test('GET /people?q= with three letters returns matches, name and company only', () => {
  const { s, auth } = connected();
  const [status, body] = s.handle('GET', '/people?q=hart', {}, auth);
  assert.equal(status, 200);
  assert.deepEqual(body.people.map(p => p.name), [
    'Kofi Hart', 'Lena Hartmann', 'Nina Hart', 'Oliver Hartley',
  ]);
  assert.deepEqual(body.people[0], {
    id: 'person-6', name: 'Kofi Hart', company_id: 'company-6', company_name: 'Northlight Studio',
  });
  for (const person of body.people) {
    assert.deepEqual(Object.keys(person).sort(), ['company_id', 'company_name', 'id', 'name']);
  }
  const [, caps] = s.handle('GET', '/people?q=HART', {}, auth);
  assert.deepEqual(caps.people, body.people);

  const [devStatus, dev] = s.handle('GET', '/people?q=dev', {}, auth);
  assert.equal(devStatus, 200);
  assert.deepEqual(dev.people, [{ id: 'person-7', name: 'Dev Sharma' }]);

  const [, accented] = s.handle('GET', `/people?q=${encodeURIComponent('martín')}`, {}, auth);
  assert.deepEqual(accented.people.map(p => p.name), ['Rosa Martín']);
  const [, plain] = s.handle('GET', '/people?q=martin', {}, auth);
  assert.deepEqual(plain.people, []);

  const [, partial] = s.handle('GET', '/people?q=more', {}, auth);
  assert.deepEqual(partial.people.map(p => p.name), ['Luca Moretti']);
});

test('GET /people?q= returns at most 10 even when more match', () => {
  const { s, auth } = connected();
  const [status, body] = s.handle('GET', '/people?q=har', {}, auth);
  assert.equal(status, 200);
  assert.equal(body.people.length, 10);
  for (let i = 1; i < body.people.length; i++) {
    const order = body.people[i - 1].name.localeCompare(body.people[i].name, 'en', { sensitivity: 'base' });
    assert.ok(order <= 0, `not in name order: ${body.people[i - 1].name} before ${body.people[i].name}`);
  }
  for (const person of body.people) {
    assert.ok(
      person.name.toLowerCase().split(/\s+/).some(w => w.startsWith('har')),
      `no word starts with har: ${person.name}`,
    );
  }
});

test('GET /people?q= returns two people with the same name, each with their company', () => {
  const { s, auth } = connected();
  const [status, body] = s.handle('GET', '/people?q=sam', {}, auth);
  assert.equal(status, 200);
  assert.deepEqual(body.people, [
    { id: 'person-1', name: 'Sam Rivers', company_id: 'company-1', company_name: 'Marlow Law' },
    { id: 'person-2', name: 'Sam Rivers', company_id: 'company-2', company_name: 'Kauri Accounting' },
  ]);
});

test('GET /people?q= matches the whole text at the start of the name or a later word, ignoring capitals only', () => {
  const { s, auth } = connected();
  const [rivStatus, riv] = s.handle('GET', '/people?q=riv', {}, auth);
  assert.equal(rivStatus, 200);
  assert.deepEqual(riv.people.map(p => p.name), ['Sam Rivers', 'Sam Rivers']);
  const [iversStatus, ivers] = s.handle('GET', '/people?q=ivers', {}, auth);
  assert.equal(iversStatus, 200);
  assert.deepEqual(ivers.people, []);
  const [, caps] = s.handle('GET', '/people?q=RIVERS', {}, auth);
  assert.deepEqual(caps.people, riv.people);
  const [, accented] = s.handle('GET', `/people?q=${encodeURIComponent('martín')}`, {}, auth);
  assert.deepEqual(accented.people.map(p => p.name), ['Rosa Martín']);
  const [, plain] = s.handle('GET', '/people?q=martin', {}, auth);
  assert.deepEqual(plain.people, []);
  const [, josePlain] = s.handle('GET', '/people?q=Jose', {}, auth);
  assert.deepEqual(josePlain.people, []);
  const [, joseAccented] = s.handle('GET', `/people?q=${encodeURIComponent('José')}`, {}, auth);
  assert.deepEqual(joseAccented.people.map(p => p.name), ['José Alvarez']);
});

test('GET /people?q= with several words compares the whole text, not word by word', () => {
  const { s, auth } = connected();
  const [, both] = s.handle('GET', `/people?q=${encodeURIComponent('sam riv')}`, {}, auth);
  assert.deepEqual(both.people.map(p => p.name), ['Sam Rivers', 'Sam Rivers']);
  const [doubleSpaceStatus, doubleSpace] = s.handle('GET', `/people?q=${encodeURIComponent('sam  riv')}`, {}, auth);
  assert.equal(doubleSpaceStatus, 200);
  assert.deepEqual(doubleSpace.people, []);
  const [, reversed] = s.handle('GET', `/people?q=${encodeURIComponent('riv sam')}`, {}, auth);
  assert.deepEqual(reversed.people, []);
  const [, one] = s.handle('GET', `/people?q=${encodeURIComponent('nina h')}`, {}, auth);
  assert.deepEqual(one.people.map(p => p.name), ['Nina Hart']);
  const [missStatus, miss] = s.handle('GET', `/people?q=${encodeURIComponent('sam x')}`, {}, auth);
  assert.equal(missStatus, 200);
  assert.deepEqual(miss.people, []);
  const [, middle] = s.handle('GET', `/people?q=${encodeURIComponent('sam ivers')}`, {}, auth);
  assert.deepEqual(middle.people, []);
  const [, leeM] = s.handle('GET', `/people?q=${encodeURIComponent('lee m')}`, {}, auth);
  assert.deepEqual(leeM.people.map(p => p.name), ['Ann Lee Moore', 'Lee Moore']);
  const [, leeMCaps] = s.handle('GET', `/people?q=${encodeURIComponent('LEE M')}`, {}, auth);
  assert.deepEqual(leeMCaps.people, leeM.people);
  const [trimmedStatus, leeMTrimmed] = s.handle('GET', `/people?q=${encodeURIComponent('  lee m  ')}`, {}, auth);
  assert.equal(trimmedStatus, 200);
  assert.deepEqual(leeMTrimmed.people.map(p => p.name), ['Ann Lee Moore', 'Lee Moore']);
  const [, mooreLee] = s.handle('GET', `/people?q=${encodeURIComponent('moore lee')}`, {}, auth);
  assert.deepEqual(mooreLee.people, []);
});

test('GET /people?q= accepts 80 characters and answers 422 for 81', () => {
  const { s, auth } = connected();
  const longName = 'Ashcombe-Brightwater-Castleford-Dunmore-Everleigh-Fairhaven-Glenwood-Harrowgates';
  assert.equal(longName.length, 80);
  const [status, body] = s.handle('GET', `/people?q=${encodeURIComponent(longName)}`, {}, auth);
  assert.equal(status, 200);
  assert.deepEqual(body.people.map(p => p.name), [longName]);
  const [tooLong, problem] = s.handle('GET', `/people?q=${encodeURIComponent(longName + 'x')}`, {}, auth);
  assert.equal(tooLong, 422);
  assert.equal(problem.code, 'invalid');
  const [otherStatus, other] = s.handle('GET', `/people?q=${'z'.repeat(80)}`, {}, auth);
  assert.equal(otherStatus, 200);
  assert.deepEqual(other.people, []);
});

test('GET /people?q=har caps the answer at 10 in name order from at least 11 matching people', () => {
  const { s, auth } = connected();
  s.handle('POST', '/', { action: 'people', value: 'list' }, origin);
  const [, list] = s.handle('GET', '/people', {}, auth);
  const matching = list.people
    .filter(p => p.name.toLowerCase().split(/\s+/).some(w => w.startsWith('har')))
    .map(p => p.name);
  assert.ok(matching.length >= 11, `fixture has only ${matching.length} people matching har`);
  const [status, body] = s.handle('GET', '/people?q=har', {}, auth);
  assert.equal(status, 200);
  assert.equal(body.people.length, 10);
  assert.deepEqual(body.people.map(p => p.name), matching.slice(0, 10));
  for (let i = 1; i < body.people.length; i++) {
    const order = body.people[i - 1].name.localeCompare(body.people[i].name, 'en', { sensitivity: 'base' });
    assert.ok(order <= 0, `not in name order: ${body.people[i - 1].name} before ${body.people[i].name}`);
  }
});

test('GET /people?q= with one or two letters is 422', () => {
  const { s, auth } = connected();
  for (const q of ['a', 'ha', '', '  h ', 'x'.repeat(81)]) {
    const [status, problem] = s.handle('GET', `/people?q=${encodeURIComponent(q)}`, {}, auth);
    assert.equal(status, 422, q);
    assert.equal(problem.code, 'invalid');
  }
});

test('GET /people without q in mode list returns the listed people in name order', () => {
  const { s, auth } = connected();
  assert.equal(s.handle('POST', '/', { action: 'people', value: 'list' }, origin)[0], 303);
  const [status, body] = s.handle('GET', '/people', {}, auth);
  assert.equal(status, 200);
  assert.ok(body.people.length >= 12 && body.people.length <= 300);
  for (let i = 1; i < body.people.length; i++) {
    const order = body.people[i - 1].name.localeCompare(body.people[i].name, 'en', { sensitivity: 'base' });
    assert.ok(order <= 0, 'people are not in name order');
  }
  for (const person of body.people) {
    assert.ok(Object.keys(person).every(k =>
      ['id', 'name', 'company_id', 'company_name'].includes(k)));
  }
  const [, searched] = s.handle('GET', '/people?q=hart', {}, auth);
  assert.equal(searched.people.length, 4);
});

test('GET /people without q in mode search is 422', () => {
  const { s, auth } = connected();
  assert.equal(s.settings.people, 'search');
  const [status, problem] = s.handle('GET', '/people', {}, auth);
  assert.equal(status, 422);
  assert.equal(problem.code, 'invalid');
});

test('GET /people answers 404 when people are off, with and without q', () => {
  const { s, auth } = connected();
  assert.equal(s.handle('POST', '/', { action: 'people', value: 'off' }, origin)[0], 303);
  for (const path of ['/people', '/people?q=har']) {
    const [status, problem] = s.handle('GET', path, {}, auth);
    assert.equal(status, 404, path);
    assert.match(problem.message, /does not offer people/i);
  }
});

test('GET /people answers 404 when people mode is absent', () => {
  const { s, auth } = connected();
  delete s.settings.people;
  for (const path of ['/people', '/people?q=har']) {
    const [status, problem] = s.handle('GET', path, {}, auth);
    assert.equal(status, 404, path);
    assert.match(problem.message, /does not offer people/i);
  }
});

test('PUT /rings with person_id and a company is stored and shown on the page', () => {
  const { s, auth } = connected();
  const [status] = s.handle('PUT', '/rings/r-person', ringBody({
    company_id: 'company-1', person_id: 'person-1',
  }), auth);
  assert.equal(status, 200);
  assert.equal(s.rings.get('r-person').person_id, 'person-1');
  const html = page(s);
  assert.ok(html.includes('Sam Rivers'));
  assert.ok(html.includes('Marlow Law'));
});

test('PUT /rings with only person_id is accepted', () => {
  const { s, auth } = connected();
  const [status, state] = s.handle('PUT', '/rings/r-only', {
    person_id: 'person-7', rang_at: iso(1000), bell: 'rang',
  }, auth);
  assert.equal(status, 200);
  assert.deepEqual(state, { state: 'waiting' });
  assert.equal(s.rings.get('r-only').person_id, 'person-7');
  assert.equal(s.rings.get('r-only').company_id, undefined);
  assert.ok(page(s).includes('Dev Sharma'));
});

test('PUT /rings 404 for an unknown person', () => {
  const { s, auth } = connected();
  assert.equal(s.handle('PUT', '/rings/r1', ringBody({ person_id: 'nope' }), auth)[0], 404);
  assert.equal(s.handle('PUT', '/rings/r2', {
    person_id: 'nope', rang_at: iso(1000), bell: 'rang',
  }, auth)[0], 404);
});

test('PUT /rings 422 when neither company nor person is given', () => {
  const { s, auth } = connected();
  const [status, problem] = s.handle('PUT', '/rings/r1', {
    rang_at: iso(1000), bell: 'rang',
  }, auth);
  assert.equal(status, 422);
  assert.equal(problem.code, 'invalid');
});

test('at most one ring mail per person in five minutes, the ring is always shown', () => {
  let now = 1_000_000;
  const { s, auth } = connected({ now: () => now });
  const personRing = person => ({ person_id: person, rang_at: iso(now), bell: 'rang' });
  assert.equal(s.handle('PUT', '/rings/p1', personRing('person-7'), auth)[0], 200);
  assert.equal(s.rings.get('p1').ring_mail, true);
  now += 60_000;
  assert.equal(s.handle('PUT', '/rings/p2', personRing('person-7'), auth)[0], 200);
  assert.equal(s.rings.get('p2').ring_mail, false);
  assert.deepEqual(s.handle('GET', '/rings/p2', {}, auth)[1], { state: 'waiting' });
  const html = page(s);
  assert.ok(html.includes('ring p1'));
  assert.ok(html.includes('ring p2'));
  assert.match(html, /ring mail sent/);
  assert.match(html, /ring mail not sent/);
  assert.ok((html.match(/Dev Sharma/g) || []).length >= 2);
  assert.equal(s.rings.size, 2);
});

test('a ring mail is sent again after more than five minutes', () => {
  let now = 2_000_000;
  const { s, auth } = connected({ now: () => now });
  const personRing = () => ({ person_id: 'person-7', rang_at: iso(now), bell: 'rang' });
  assert.equal(s.handle('PUT', '/rings/a', personRing(), auth)[0], 200);
  assert.equal(s.rings.get('a').ring_mail, true);
  now += 5 * 60 * 1000 - 1;
  assert.equal(s.handle('PUT', '/rings/b', personRing(), auth)[0], 200);
  assert.equal(s.rings.get('b').ring_mail, false);
  now += 2;
  assert.equal(s.handle('PUT', '/rings/c', personRing(), auth)[0], 200);
  assert.equal(s.rings.get('c').ring_mail, true);
  now += 5 * 60 * 1000 + 1;
  assert.equal(s.handle('PUT', '/rings/d', personRing(), auth)[0], 200);
  assert.equal(s.rings.get('d').ring_mail, true);
});

test('rings for different people each get a ring mail', () => {
  let now = 3_000_000;
  const { s, auth } = connected({ now: () => now });
  const personRing = person => ({ person_id: person, rang_at: iso(now), bell: 'rang' });
  assert.equal(s.handle('PUT', '/rings/x', personRing('person-7'), auth)[0], 200);
  assert.equal(s.handle('PUT', '/rings/y', personRing('person-8'), auth)[0], 200);
  assert.equal(s.rings.get('x').ring_mail, true);
  assert.equal(s.rings.get('y').ring_mail, true);
  now += 1000;
  assert.equal(s.handle('PUT', '/rings/z', personRing('person-7'), auth)[0], 200);
  assert.equal(s.rings.get('z').ring_mail, false);
  assert.equal(s.handle('PUT', '/rings/w', personRing('person-8'), auth)[0], 200);
  assert.equal(s.rings.get('w').ring_mail, false);
});

test('company rings without a person are unchanged and each sends a ring mail', () => {
  let now = 4_000_000;
  const { s, auth } = connected({ now: () => now });
  assert.equal(s.handle('PUT', '/rings/c1', ringBody({ rang_at: iso(now) }), auth)[0], 200);
  assert.equal(s.rings.get('c1').ring_mail, true);
  now += 1000;
  assert.equal(s.handle('PUT', '/rings/c2', ringBody({ rang_at: iso(now) }), auth)[0], 200);
  assert.equal(s.rings.get('c2').ring_mail, true);
  assert.equal(s.rings.get('c2').person_id, undefined);
  assert.ok(page(s).includes('Marlow Law'));
});

test('PUT /details with person_id is accepted and shown, unknown person 404', () => {
  const { s, auth } = connected();
  const [status] = s.handle('PUT', '/details/d-person', detailBody({
    company_id: 'company-3', person_id: 'person-3',
  }), auth);
  assert.equal(status, 204);
  assert.equal(s.details.get('d-person').person_id, 'person-3');
  assert.ok(page(s).includes('Nina Hart'));
  assert.equal(s.handle('PUT', '/details/d-bad', detailBody({ person_id: 'nope' }), auth)[0], 404);
});

test('PUT /details with only person_id is accepted and shown', () => {
  const { s, auth } = connected();
  const [status] = s.handle('PUT', '/details/d-person-only', {
    person_id: 'person-7', name: 'Alex Visitor', left_at: iso(1000),
  }, auth);
  assert.equal(status, 204);
  assert.equal(s.details.get('d-person-only').person_id, 'person-7');
  assert.equal(s.details.get('d-person-only').company_id, undefined);
  assert.ok(page(s).includes('Dev Sharma'));
  assert.equal(s.handle('PUT', '/details/d-person-only', detailBody(), auth)[0], 204);
  assert.equal(s.details.get('d-person-only').person_id, 'person-7');
});

test('PUT /details 404 for an unknown person or company', () => {
  const { s, auth } = connected();
  const [personStatus, personProblem] = s.handle('PUT', '/details/d-bad-person', {
    person_id: 'nope', name: 'Alex Visitor', left_at: iso(1000),
  }, auth);
  assert.equal(personStatus, 404);
  assert.match(personProblem.message, /person/i);
  assert.equal(s.handle('PUT', '/details/d-bad-company', detailBody({
    company_id: 'gone',
  }), auth)[0], 404);
  assert.equal(s.handle('PUT', '/details/d-bad-both', detailBody({
    company_id: 'gone', person_id: 'nope',
  }), auth)[0], 404);
});

test('PUT /details 422 when neither company_id nor person_id is given', () => {
  const { s, auth } = connected();
  for (const body of [
    { name: 'Alex Visitor', left_at: iso(1000) },
    { company_id: '', name: 'Alex Visitor', left_at: iso(1000) },
    { company_id: null, person_id: null, name: 'Alex Visitor', left_at: iso(1000) },
    { person_id: 7, name: 'Alex Visitor', left_at: iso(1000) },
  ]) {
    const [status, problem] = s.handle('PUT', '/details/d-neither', body, auth);
    assert.equal(status, 422, JSON.stringify(body));
    assert.equal(problem.code, 'invalid');
  }
});

test('GET /settings carries people and the page control changes it between the three modes', () => {
  const { s, auth } = connected();
  const [, settings, { etag: before }] = s.handle('GET', '/settings', {}, auth);
  assert.equal(settings.people, 'search');
  const html = page(s);
  assert.ok(html.includes('People at the door'));
  for (const mode of ['off', 'search', 'list']) {
    assert.ok(html.includes(`<option value="${mode}"`), `missing people mode ${mode}`);
  }
  assert.ok(html.includes('<option value="search" selected>'));
  assert.equal(s.handle('POST', '/', { action: 'people', value: 'list' }, origin)[0], 303);
  assert.equal(s.settings.people, 'list');
  assert.ok(page(s).includes('<option value="list" selected>'));
  const [, , { etag: after }] = s.handle('GET', '/settings', {}, auth);
  assert.notEqual(after, before);
  assert.equal(s.handle('POST', '/', { action: 'people', value: 'off' }, origin)[0], 303);
  assert.equal(s.settings.people, 'off');
  assert.ok(page(s).includes('<option value="off" selected>'));
  assert.equal(s.handle('POST', '/', { action: 'people', value: 'sometimes' }, origin)[0], 303);
  assert.equal(s.settings.people, 'off');
  assert.equal(s.handle('POST', '/', { action: 'people', value: 'search' }, origin)[0], 303);
  assert.equal(s.settings.people, 'search');
  assert.equal(s.handle('POST', '/', { action: 'people', value: 'list' }, {})[0], 403);
});

test('GET /people?q= works over HTTP with the query string', async () => {
  const { s, auth } = connected();
  const server = await listen(createServer(s));
  try {
    const res = await fetch(`${baseUrl(server)}/people?q=hart`, { headers: auth });
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.people.length, 4);
  } finally {
    await close(server);
  }
});

/* Health */

test('PUT /health 204 accepts health', () => {
  const { s, auth } = connected();
  const health = {
    app_version: '1.0.0',
    bells: [{ bell_id: 'b1', name: 'Office bell', reachable: true }],
  };
  assert.equal(s.handle('PUT', '/health', health, auth)[0], 204);
});

test('PUT /health 401 without a live key', () => {
  const { s } = connected();
  assert.equal(s.handle('PUT', '/health', { app_version: '1', bells: [] }, {})[0], 401);
});

/* Rules */

test('keys and claim tokens are random, hashed, compared in constant time and returned once', () => {
  const s = createSystem();
  const start = s.handle('POST', '/connect')[1];
  assert.equal(s.codes.size, 1);
  const [codeHash] = [...s.codes.keys()];
  assert.equal(codeHash, crypto.createHash('sha256').update(start.claim_token).digest('hex'));
  assert.ok(!JSON.stringify([...s.codes]).includes(start.claim_token));
  assert.ok(!JSON.stringify([...s.codes.values()]).includes(start.claim_token));
  s.approve(start.code);
  const done = s.handle('POST', '/connect/claim', { claim_token: start.claim_token })[1];
  assert.equal(s.keys.size, 1);
  const [keyHash] = [...s.keys.keys()];
  assert.equal(keyHash, crypto.createHash('sha256').update(done.device_key).digest('hex'));
  assert.ok(!JSON.stringify([...s.keys]).includes(done.device_key));
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: start.claim_token })[0], 410);
  assert.equal(s.handle('GET', '/settings', {}, { authorization: `Bearer ${'0'.repeat(64)}` })[0], 401);
  const other = s.handle('POST', '/connect')[1];
  assert.notEqual(other.claim_token, start.claim_token);
  const source = fs.readFileSync(new URL('./core.mjs', import.meta.url), 'utf8');
  assert.match(source, /timingSafeEqual/);
});

test('wrong approval codes are limited to five per minute then 429', () => {
  let now = 1000000;
  const s = createSystem({ now: () => now });
  const start = s.handle('POST', '/connect')[1];
  const wrong = start.code === '000000' ? '111111' : '000000';
  for (let i = 0; i < 5; i++) {
    assert.equal(s.handle('POST', '/', { action: 'approve', code: wrong }, origin)[0], 303);
  }
  const [status, problem, extra] = s.handle('POST', '/', { action: 'approve', code: start.code }, origin);
  assert.equal(status, 429);
  assert.equal(problem.code, 'too_many');
  assert.ok(extra['retry-after'] >= 1);
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: start.claim_token })[0], 202);
  now += 60000;
  assert.equal(s.handle('POST', '/', { action: 'approve', code: start.code }, origin)[0], 303);
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: start.claim_token })[0], 200);
});

test('switching off one iPad leaves the others working, then all can be switched off', () => {
  const s = createSystem();
  const a = s.handle('POST', '/connect')[1];
  s.approve(a.code);
  const keyA = s.handle('POST', '/connect/claim', { claim_token: a.claim_token })[1].device_key;
  const b = s.handle('POST', '/connect')[1];
  s.approve(b.code);
  const keyB = s.handle('POST', '/connect/claim', { claim_token: b.claim_token })[1].device_key;
  const authA = { authorization: `Bearer ${keyA}` };
  const authB = { authorization: `Bearer ${keyB}` };
  assert.equal(s.handle('GET', '/settings', {}, authA)[0], 200);
  assert.equal(s.handle('GET', '/settings', {}, authB)[0], 200);
  const hashA = crypto.createHash('sha256').update(keyA).digest('hex');
  assert.equal(s.handle('POST', '/', { action: `off:${hashA}` }, origin)[0], 303);
  assert.equal(s.handle('GET', '/settings', {}, authA)[0], 401);
  assert.equal(s.handle('GET', '/settings', {}, authB)[0], 200);
  assert.equal(s.handle('POST', '/', { action: 'off' }, origin)[0], 303);
  assert.equal(s.handle('GET', '/settings', {}, authB)[0], 401);
});

/* Page */

test('the page shows rings, details, settings forms and iPads', () => {
  const { s, auth } = connected();
  s.handle('PUT', '/rings/r1', ringBody(), auth);
  s.handle('PUT', '/details/d1', detailBody({
    phone: '555-0100', email: 'alex@example.test', message: 'Please call',
  }), auth);
  const html = page(s);
  for (const text of [
    'Harbour House',
    'Pretend system for testing on your own network only.',
    'Rings', 'Marlow Law', 'On my way', "Can't come now",
    'Details left', 'Alex Visitor', 'phone 555-0100',
    'email alex@example.test', 'message Please call',
    'Approve', 'Notice', 'Hours', 'Questions',
    'Switch this iPad off', 'Switch all iPads off',
  ]) {
    assert.ok(html.includes(text), `page is missing ${text}`);
  }
});

test('the page approves an iPad code', () => {
  const s = createSystem();
  const start = s.handle('POST', '/connect')[1];
  const wrong = start.code === '000000' ? '111111' : '000000';
  assert.equal(s.handle('POST', '/', { action: 'approve', code: wrong }, origin)[0], 303);
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: start.claim_token })[0], 202);
  assert.equal(s.handle('POST', '/', { action: 'approve', code: start.code }, origin)[0], 303);
  assert.equal(s.handle('POST', '/connect/claim', { claim_token: start.claim_token })[0], 200);
});

test('the page changes notice, hours and questions and the settings ETag changes', () => {
  const { s, auth } = connected();
  const [, , { etag: before }] = s.handle('GET', '/settings', {}, auth);
  assert.equal(s.handle('POST', '/', { action: 'notice', value: 'Back at 9' }, origin)[0], 303);
  assert.equal(s.settings.notice, 'Back at 9');
  const [, , { etag: afterNotice }] = s.handle('GET', '/settings', {}, auth);
  assert.notEqual(afterNotice, before);
  assert.equal(s.handle('GET', '/settings', {}, { ...auth, 'if-none-match': before })[0], 200);
  assert.equal(s.handle('GET', '/settings', {}, { ...auth, 'if-none-match': afterNotice })[0], 304);

  assert.equal(s.handle('POST', '/', {
    action: 'hours', value: 'mon 09:00-17:30\nsat 10:00-14:00',
  }, origin)[0], 303);
  assert.deepEqual(s.settings.hours, [
    { day: 'mon', from: '09:00', to: '17:30' },
    { day: 'sat', from: '10:00', to: '14:00' },
  ]);
  assert.equal(s.handle('POST', '/', { action: 'hours', value: 'mon 18:00-09:00' }, origin)[0], 303);
  assert.equal(s.settings.hours.length, 2);
  assert.equal(s.handle('POST', '/', { action: 'hours', value: 'funday 09:00-10:00' }, origin)[0], 303);
  assert.equal(s.settings.hours.length, 2);
  assert.equal(s.handle('POST', '/', { action: 'hours', value: '' }, origin)[0], 303);
  assert.deepEqual(s.settings.hours, []);

  assert.equal(s.handle('POST', '/', {
    action: 'questions', enabled: '1', phone: 'required', email: 'off', message: 'optional',
  }, origin)[0], 303);
  assert.deepEqual(s.settings.ask, {
    enabled: true, phone: 'required', email: 'off', message: 'optional',
  });
  assert.equal(s.handle('POST', '/', { action: 'questions', phone: 'sometimes' }, origin)[0], 303);
  assert.equal(s.settings.ask.enabled, false);
  assert.equal(s.settings.ask.phone, 'required');
});

test('the page answers rings with On my way and Can\'t come now', () => {
  const { s, auth } = connected();
  s.handle('PUT', '/rings/r1', ringBody(), auth);
  s.handle('PUT', '/rings/r2', ringBody({ company_id: 'company-2' }), auth);
  assert.equal(s.handle('POST', '/', { action: 'answer:r1:coming' }, origin)[0], 303);
  assert.equal(s.handle('GET', '/rings/r1', {}, auth)[1].state, 'coming');
  assert.equal(s.handle('POST', '/', { action: 'answer:r2:cannot_come' }, origin)[0], 303);
  assert.equal(s.handle('GET', '/rings/r2', {}, auth)[1].state, 'cannot_come');
  assert.equal(s.handle('POST', '/', { action: 'answer:nope:coming' }, origin)[0], 303);
  assert.equal(s.handle('POST', '/', { action: 'answer:r1:maybe' }, origin)[0], 303);
  assert.equal(s.handle('GET', '/rings/r1', {}, auth)[1].state, 'coming');
});

test('forms check the Origin header', () => {
  const s = createSystem();
  for (const action of ['approve', 'off', 'answer:r1:coming', 'notice', 'hours', 'questions']) {
    assert.equal(s.handle('POST', '/', { action, value: 'x' }, {})[0], 403, action);
  }
  assert.equal(s.handle('POST', '/', { action: 'notice', value: 'x' }, { origin: 'null' })[0], 403);
  assert.equal(s.handle('POST', '/', { action: 'notice', value: 'x' }, {
    origin: 'http://evil.example', host: '127.0.0.1:8787',
  })[0], 403);
  assert.equal(s.settings.notice, 'Welcome to Harbour House');
  assert.equal(s.handle('POST', '/', { action: 'notice', value: 'New notice' }, {
    origin: 'http://127.0.0.1:8787', host: '127.0.0.1:8787',
  })[0], 303);
  assert.equal(s.settings.notice, 'New notice');
});

test('page output is escaped', () => {
  const { s, auth } = connected();
  s.handle('POST', '/', { action: 'notice', value: '<script>alert(1)</script>' }, origin);
  s.handle('PUT', '/rings/<svg>', ringBody(), auth);
  s.handle('PUT', '/details/d1', detailBody({
    name: '<img src=x onerror=alert(2)>', phone: '"\'&', message: '<b>hi</b>',
  }), auth);
  const html = page(s);
  assert.ok(!html.includes('<script>alert(1)</script>'));
  assert.ok(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
  assert.ok(!html.includes('<img src=x onerror=alert(2)>'));
  assert.ok(html.includes('&lt;img src=x onerror=alert(2)&gt;'));
  assert.ok(!html.includes('<svg>'));
  assert.ok(html.includes('&lt;svg&gt;'));
  assert.ok(html.includes('&lt;b&gt;hi&lt;/b&gt;'));
  assert.ok(html.includes('&quot;&#39;&amp;'));
  assert.equal(escapeHtml('<script>"x"&\''), '&lt;script&gt;&quot;x&quot;&amp;&#39;');
});

/* HTTP server rules */

test('system listens on port 8787 and 127.0.0.1 unless --lan is given', async () => {
  assert.equal(PORT, 8787);
  assert.equal(hostFor([]), '127.0.0.1');
  assert.equal(hostFor(['--lan']), '0.0.0.0');
  for (const [args, expected] of [[[], '127.0.0.1'], [['--lan'], '0.0.0.0']]) {
    const server = createServer();
    await new Promise(resolve => server.listen(0, hostFor(args), resolve));
    assert.equal(server.address().address, expected);
    await close(server);
  }
});

test('replies send Cache-Control: no-store', async () => {
  const s = createSystem();
  const server = await listen(createServer(s));
  try {
    const base = baseUrl(server);
    const cases = [
      ['/', {}],
      ['/connect', { method: 'POST' }],
      ['/settings', {}],
      ['/nope', {}],
    ];
    for (const [path, init] of cases) {
      const res = await fetch(`${base}${path}`, init);
      assert.equal(res.headers.get('cache-control'), 'no-store', path);
      await res.arrayBuffer();
    }
    const res = await fetch(`${base}/`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded', origin: base },
      body: 'action=notice&value=Hi',
      redirect: 'manual',
    });
    assert.equal(res.status, 303);
    assert.equal(res.headers.get('cache-control'), 'no-store');
  } finally {
    await close(server);
  }
});

test('page form posts through the server check Origin', async () => {
  const s = createSystem();
  const server = await listen(createServer(s));
  try {
    const base = baseUrl(server);
    let res = await fetch(`${base}/`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded', origin: 'http://evil.example' },
      body: 'action=notice&value=Bad',
      redirect: 'manual',
    });
    assert.equal(res.status, 403);
    assert.equal(s.settings.notice, 'Welcome to Harbour House');
    res = await fetch(`${base}/`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded', origin: base },
      body: 'action=notice&value=Good',
      redirect: 'manual',
    });
    assert.equal(res.status, 303);
    assert.equal(s.settings.notice, 'Good');
  } finally {
    await close(server);
  }
});

test('request bodies up to 64 KB are accepted and larger ones get 413', async () => {
  const { s, auth } = connected();
  const server = await listen(createServer(s));
  try {
    const base = baseUrl(server);
    const bodyOfSize = n => {
      const empty = JSON.stringify({ app_version: '1', bells: [], pad: '' });
      const body = JSON.stringify({
        app_version: '1', bells: [], pad: 'x'.repeat(n - Buffer.byteLength(empty)),
      });
      assert.equal(Buffer.byteLength(body), n);
      return body;
    };
    let res = await fetch(`${base}/health`, {
      method: 'PUT',
      headers: { ...json, ...auth },
      body: bodyOfSize(65536),
    });
    assert.equal(res.status, 204);
    res = await fetch(`${base}/health`, {
      method: 'PUT',
      headers: { ...json, ...auth },
      body: bodyOfSize(65537),
    });
    assert.equal(res.status, 413);
    assert.equal(res.headers.get('cache-control'), 'no-store');
    await res.arrayBuffer();
  } finally {
    await close(server);
  }
});

test('system.mjs starts on 127.0.0.1:8787, warns and never logs visitor details', async () => {
  const script = new URL('./system.mjs', import.meta.url).pathname;
  const child = spawn(process.execPath, [script], { stdio: ['ignore', 'pipe', 'pipe'] });
  let output = '';
  child.stdout.on('data', chunk => { output += chunk.toString(); });
  child.stderr.on('data', chunk => { output += chunk.toString(); });
  try {
    let up = false;
    for (let i = 0; i < 60; i++) {
      if (output.includes('http://127.0.0.1:8787')) { up = true; break; }
      if (child.exitCode !== null) break;
      await new Promise(resolve => setTimeout(resolve, 50));
    }
    assert.ok(up, `system did not start: ${output}`);
    assert.match(output, /testing on your own network only/i);
    const base = 'http://127.0.0.1:8787';
    const start = await (await fetch(`${base}/connect`, { method: 'POST' })).json();
    const approved = await fetch(`${base}/`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded', origin: base },
      body: new URLSearchParams({ action: 'approve', code: start.code }),
      redirect: 'manual',
    });
    assert.equal(approved.status, 303);
    const done = await (await fetch(`${base}/connect/claim`, {
      method: 'POST',
      headers: json,
      body: JSON.stringify({ claim_token: start.claim_token }),
    })).json();
    const secret = 'Secret Visitor 7f3a';
    const put = await fetch(`${base}/details/00000000-0000-4000-8000-000000000001`, {
      method: 'PUT',
      headers: { ...json, authorization: `Bearer ${done.device_key}` },
      body: JSON.stringify({
        company_id: 'company-1',
        name: secret,
        left_at: new Date().toISOString(),
        phone: '555-0100',
        email: 'secret@example.test',
        message: 'private note 9f3a',
      }),
    });
    assert.equal(put.status, 204);
    await new Promise(resolve => setTimeout(resolve, 100));
    for (const hidden of [secret, '555-0100', 'secret@example.test', 'private note 9f3a']) {
      assert.ok(!output.includes(hidden), `console logged visitor detail: ${hidden}`);
    }
  } finally {
    child.kill();
    await new Promise(resolve => {
      if (child.exitCode !== null || child.signalCode !== null) resolve();
      else child.once('exit', resolve);
    });
  }
});

test('a body that is not an object is refused, never a crash', () => {
  for (const body of [null, [], 'text', 7]) {
    assert.equal(createSystem().handle('POST', '/connect/claim', body)[0], 410);
  }
});

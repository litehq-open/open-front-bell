import http from 'node:http';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createSystem, escapeHtml, page } from './core.mjs';

export const PORT = 8787;
export const hostFor = args => args.includes('--lan') ? '0.0.0.0' : '127.0.0.1';
const LIMIT = 65536;

const readBody = req => new Promise(resolve => {
  if (Number(req.headers['content-length']) > LIMIT) {
    req.resume();
    resolve({ tooLarge: true });
    return;
  }
  const chunks = [];
  let size = 0;
  let over = false;
  const onData = chunk => {
    size += chunk.length;
    if (size > LIMIT) {
      over = true;
      req.off('data', onData);
      req.resume();
      resolve({ tooLarge: true });
      return;
    }
    chunks.push(chunk);
  };
  req.on('data', onData);
  req.on('end', () => { if (!over) resolve({ raw: Buffer.concat(chunks).toString('utf8') }); });
  req.on('error', () => { if (!over) resolve({ raw: '' }); });
});

export function createServer(system = createSystem()) {
  return http.createServer(async (req, res) => {
    res.setHeader('Cache-Control', 'no-store');
    const { raw = '', tooLarge } = await readBody(req);
    if (tooLarge) {
      res.writeHead(413, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ code: 'too_large', message: 'Request body too large' }));
      return;
    }
    let body = {};
    if (raw) {
      try {
        body = (req.headers['content-type'] || '').includes('application/json')
          ? JSON.parse(raw)
          : Object.fromEntries(new URLSearchParams(raw));
      } catch {
        res.writeHead(400, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ code: 'bad_request', message: 'Bad request' }));
        return;
      }
    }
    const headers = { ...req.headers };
    // Only the real address counts: a caller must not dodge the limits with a header.
    headers['x-forwarded-for'] = req.socket.remoteAddress || '';
    delete headers['x-real-ip'];
    const url = new URL(req.url, 'http://localhost');
    const path = url.pathname;
    if (path === '/') {
      if (req.method === 'GET') {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(page(system));
        return;
      }
      if (req.method === 'POST') {
        const [status, out, extra = {}] = system.handle('POST', '/', body, headers);
        if (status === 303) {
          res.writeHead(status, extra);
          res.end();
          return;
        }
        const message = escapeHtml(out.message || 'Not allowed');
        res.writeHead(status, { 'Content-Type': 'text/html; charset=utf-8', ...extra });
        res.end(`<!doctype html><meta charset="utf-8"><p>${message}</p><p><a href="/">Back</a></p>`);
        return;
      }
      res.writeHead(404, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ code: 'not_found', message: 'Not found' }));
      return;
    }
    const [status, out, extra = {}] = system.handle(req.method, url.pathname + url.search, body, headers);
    res.writeHead(status, { 'Content-Type': 'application/json', ...extra });
    res.end(status === 204 || status === 304 ? '' : JSON.stringify(out));
  });
}

export function start({ args = process.argv.slice(2), system = createSystem() } = {}) {
  const host = hostFor(args);
  const server = createServer(system);
  server.listen(PORT, host, () => {
    console.log(`Pretend system for testing on your own network only: http://${host}:${PORT}`);
  });
  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) start();

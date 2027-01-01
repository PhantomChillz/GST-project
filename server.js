import { createServer } from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { stat } from 'node:fs/promises';
import { extname, resolve, sep } from 'node:path';
import { normalizeGstin, validGstin } from './public/gstin.js';
import { createAppyflowRegistry, createGstinApiRegistry, createIndiaCosRegistry, createRegistry } from './registry.js';

const root = import.meta.dirname;
const assetRoots = {
  '/ocr/main/': resolve(root, 'node_modules/tesseract.js/dist'),
  '/ocr/core/': resolve(root, 'node_modules/tesseract.js-core'),
  '/ocr/lang/': resolve(root, 'node_modules/@tesseract.js-data/eng/4.0.0_best_int'),
};
const webRoot = resolve(root, 'mobile/build/web');
const mime = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm',
  '.gz': 'application/octet-stream',
  '.json': 'application/json',
  '.png': 'image/png',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.mjs': 'text/javascript; charset=utf-8',
  '.bin': 'application/octet-stream',
};
const port = Number(process.env.PORT || 3000);
const host = process.env.HOST || '127.0.0.1';
const pilotToken = process.env.GST_PILOT_TOKEN?.trim();
const indiaCosKey = process.env.INDIACOS_API_KEY?.trim();
const gstinApiKey = process.env.GSTIN_API_KEY?.trim();
const appyflowKey = process.env.APPYFLOW_API_KEY?.trim();
const registry = gstinApiKey ? createGstinApiRegistry({ key: gstinApiKey })
  : indiaCosKey ? createIndiaCosRegistry({ key: indiaCosKey })
  : appyflowKey ? createAppyflowRegistry({ key: appyflowKey })
  : createRegistry({ key: process.env.SANDBOX_API_KEY, secret: process.env.SANDBOX_API_SECRET });
const lookupWindow = 60_000;
let lookupStart = Date.now();
let lookupCount = 0;

function sendJson(response, status, body) {
  response.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
  response.end(JSON.stringify(body));
}

async function route(request, response) {
  response.setHeader('X-Content-Type-Options', 'nosniff');
  const url = new URL(request.url, 'http://localhost');
  if (url.pathname === '/healthz' && request.method === 'GET') {
    return sendJson(response, 200, { ok: true });
  }
  if (pilotToken) {
    // The hosted pilot exposes only the two registry endpoints. The provider
    // credential remains on the server; the pilot token can be revoked.
    if (!['/api/config', '/api/verify'].includes(url.pathname)) {
      return sendJson(response, 404, { error: 'Not found' });
    }
    const supplied = Buffer.from(request.headers.authorization || '');
    const expected = Buffer.from(`Bearer ${pilotToken}`);
    if (supplied.length !== expected.length || !timingSafeEqual(supplied, expected)) {
      return sendJson(response, 401, { outcome: 'unavailable', message: 'This pilot build is not authorized for live lookup.' });
    }
  }
  if (url.pathname === '/api/config' && request.method === 'GET') {
    return sendJson(response, 200, { liveLookup: registry.configured });
  }

  if (url.pathname === '/api/verify' && request.method === 'POST') {
    if (request.headers['sec-fetch-site'] === 'cross-site' || !request.headers['content-type']?.startsWith('application/json')) {
      return sendJson(response, 415, { outcome: 'unavailable', message: 'Send a same-origin JSON request.' });
    }
    let raw = '';
    for await (const chunk of request) {
      raw += chunk;
      if (raw.length > 1024) {
        sendJson(response, 413, { outcome: 'invalid', message: 'The lookup request was too large.' });
        return;
      }
    }
    let gstin;
    try {
      gstin = normalizeGstin(JSON.parse(raw)?.gstin);
    } catch {
      return sendJson(response, 400, { outcome: 'invalid', message: 'Enter a 15-character GSTIN.' });
    }
    if (!validGstin(gstin)) {
      return sendJson(response, 400, { outcome: 'invalid', message: 'Check the characters printed on the bill.' });
    }
    if (!registry.configured) {
      return sendJson(response, 503, { outcome: 'unavailable', gstin, message: 'Live GST search is not connected in this build.' });
    }
    if (Date.now() - lookupStart >= lookupWindow) {
      lookupStart = Date.now();
      lookupCount = 0;
    }
    if (lookupCount >= 30) {
      response.setHeader('Retry-After', Math.ceil((lookupWindow - (Date.now() - lookupStart)) / 1000));
      return sendJson(response, 429, { outcome: 'unavailable', gstin, message: 'Too many GST searches. Try again in a minute.', retryable: true });
    }
    lookupCount++;
    try {
      const result = await registry.lookup(gstin);
      return sendJson(response, result.outcome === 'unavailable' ? 503 : 200, result);
    } catch {
      return sendJson(response, 502, { outcome: 'unavailable', gstin, message: 'The lookup provider could not verify this GSTIN right now.', retryable: true });
    }
  }

  if (!['GET', 'HEAD'].includes(request.method)) return sendJson(response, 404, { error: 'Not found' });
  const name = url.pathname === '/' ? 'index.html' : decodeURIComponent(url.pathname.slice(1));
  let path = resolve(webRoot, name);
  if (!path.startsWith(webRoot + sep)) return sendJson(response, 404, { error: 'Not found' });
  for (const [prefix, directory] of Object.entries(assetRoots)) {
    const asset = url.pathname.slice(prefix.length);
    if (url.pathname.startsWith(prefix) && /^[\w.-]+\.(?:js|wasm|gz)$/.test(asset)) {
      path = resolve(directory, asset);
      break;
    }
  }
  const file = await stat(path).catch(() => null);
  if (!file?.isFile()) {
    if (url.pathname === '/') {
      return sendJson(response, 503, { error: 'Build the web app from mobile/ with flutter build web.' });
    }
    return sendJson(response, 404, { error: 'Not found' });
  }
  response.writeHead(200, {
    'Content-Type': mime[extname(path)] ?? 'application/octet-stream',
    'Content-Length': file.size,
    'Cache-Control': path.includes('/node_modules/') ? 'public, max-age=86400' : 'no-cache',
  });
  if (request.method === 'HEAD') return response.end();
  const stream = createReadStream(path);
  stream.on('error', () => response.destroy());
  stream.pipe(response);
}

createServer((request, response) => {
  route(request, response).catch(() => {
    if (response.headersSent) return response.destroy();
    return sendJson(response, 500, { outcome: 'unavailable', message: 'The lookup could not be completed.' });
  });
}).listen(port, host, () => console.log(`GST Check is running at http://${host}:${port}`));

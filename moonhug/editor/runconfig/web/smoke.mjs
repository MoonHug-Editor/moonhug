// Opens a browser build in headless Chrome and checks it: the page starts,
// logs no warning or error, and its frame matches a stored image.
//
//   node smoke.mjs <url or page folder> [--shot=<png>] [--expect=<png>] [--seconds=<n>] [--tolerance=<n>]
//
// - A folder is served from this process on a free port for the run.
// - Chrome is driven over its debugging port with Node's own WebSocket and
//   fetch, so nothing is installed. CHROME names the browser's executable.
// - --shot writes the frame. --expect compares the frame with a stored image:
//   the mean difference per colour channel (0 to 255) must stay under
//   --tolerance (4 by default), which allows for a different GPU.
// - Exit code 0 when everything holds, 1 otherwise, with the reason printed.
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { inflateSync } from 'node:zlib';

const args = process.argv.slice(2);
let url = args.find((a) => !a.startsWith('--'));
const flag = (name, fallback) => {
  const hit = args.find((a) => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : fallback;
};
if (!url) {
  console.error('usage: node smoke.mjs <url or page folder> [--shot=<png>] [--expect=<png>] [--seconds=<n>] [--tolerance=<n>]');
  process.exit(2);
}
const seconds = Number(flag('seconds', '8'));
const tolerance = Number(flag('tolerance', '4'));
const WIDTH = 800, HEIGHT = 600;

const chrome = process.env.CHROME || [
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
].find(existsSync);
if (!chrome) {
  console.error('smoke: no Chrome found, set CHROME to its executable');
  process.exit(1);
}

// PNG to RGBA rows. Chrome writes 8-bit RGB or RGBA, not interlaced.
function decode(png) {
  let at = 8, width = 0, height = 0, channels = 4;
  const parts = [];
  while (at < png.length) {
    const size = png.readUInt32BE(at), type = png.toString('latin1', at + 4, at + 8);
    const body = png.subarray(at + 8, at + 8 + size);
    if (type === 'IHDR') {
      width = body.readUInt32BE(0); height = body.readUInt32BE(4);
      if (body[8] !== 8 || (body[9] !== 2 && body[9] !== 6) || body[12] !== 0) throw new Error('unsupported PNG kind');
      channels = body[9] === 6 ? 4 : 3;
    }
    if (type === 'IDAT') parts.push(body);
    at += size + 12;
  }
  const raw = inflateSync(Buffer.concat(parts)), stride = width * channels;
  const out = Buffer.alloc(height * stride);
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)], line = y * (stride + 1) + 1, row = y * stride;
    for (let x = 0; x < stride; x++) {
      const a = x >= channels ? out[row + x - channels] : 0;
      const b = y > 0 ? out[row - stride + x] : 0;
      const c = x >= channels && y > 0 ? out[row - stride + x - channels] : 0;
      let v = raw[line + x];
      if (filter === 1) v += a;
      else if (filter === 2) v += b;
      else if (filter === 3) v += (a + b) >> 1;
      else if (filter === 4) { const p = a + b - c, pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c); v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c; }
      out[row + x] = v;
    }
  }
  return { width, height, channels, data: out };
}

function difference(a, b) {
  if (a.width !== b.width || a.height !== b.height) return Infinity;
  let sum = 0;
  for (let i = 0, n = a.width * a.height; i < n; i++) {
    for (let k = 0; k < 3; k++) sum += Math.abs(a.data[i * a.channels + k] - b.data[i * b.channels + k]);
  }
  return sum / (a.width * a.height * 3);
}

let server = null;
if (!/^https?:/.test(url)) {
  const folder = url;
  const types = { html: 'text/html', js: 'text/javascript', wasm: 'application/wasm' };
  server = createServer((req, res) => {
    const name = decodeURIComponent(req.url.split('?')[0]).replace(/^\/+/, '') || 'index.html';
    const path = join(folder, name);
    if (name.includes('..') || !existsSync(path)) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'Content-Type': types[name.split('.').pop()] || 'application/octet-stream' });
    res.end(readFileSync(path));
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  url = `http://127.0.0.1:${server.address().port}/index.html`;
}

const profile = mkdtempSync(join(tmpdir(), 'mh-smoke-'));
const browser = spawn(chrome, [
  '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, `--window-size=${WIDTH},${HEIGHT}`,
  '--enable-unsafe-webgpu', '--enable-features=WebAssemblyExperimentalJSPI', '--no-first-run', '--mute-audio', '--hide-scrollbars', 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });

let failures = [];
try {
  // Chrome prints the port it took.
  const port = await new Promise((resolve, reject) => {
    let text = '';
    browser.stderr.on('data', (d) => {
      text += d;
      const hit = /DevTools listening on ws:\/\/[^:]+:(\d+)\//.exec(text);
      if (hit) resolve(hit[1]);
    });
    browser.on('exit', () => reject(new Error('Chrome stopped before it listened')));
    setTimeout(() => reject(new Error('Chrome did not listen in 20 s')), 20000);
  });
  const pages = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
  const ws = new WebSocket(pages.find((p) => p.type === 'page').webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
  let next = 1;
  const waiting = new Map();
  ws.onmessage = (m) => {
    const msg = JSON.parse(m.data);
    if (msg.id && waiting.has(msg.id)) { waiting.get(msg.id)(msg); waiting.delete(msg.id); }
  };
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    const id = next++;
    waiting.set(id, (msg) => msg.error ? reject(new Error(`${method}: ${msg.error.message}`)) : resolve(msg.result));
    ws.send(JSON.stringify({ id, method, params }));
  });
  const evaluate = async (expression) => (await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true })).result.value;

  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: WIDTH, height: HEIGHT, deviceScaleFactor: 1, mobile: false });
  await send('Page.navigate', { url });
  await new Promise((r) => setTimeout(r, seconds * 1000));

  const state = JSON.parse(await evaluate(`JSON.stringify({
    errors: typeof mhErrors === 'undefined' ? ['the page has no mhErrors: it is not a MoonHug page, or it did not load'] : mhErrors,
    status: (document.getElementById('status') || {}).textContent || '',
    canvas: (() => { const c = document.getElementById('canvas'); return c ? [c.width, c.height] : null; })(),
  })`));
  for (const e of state.errors) failures.push(`the page logged: ${e.slice(0, 600)}`);
  if (state.status) failures.push(`the page still says: ${state.status}`);
  if (!state.canvas) failures.push('the page has no canvas');

  const shot = Buffer.from((await send('Page.captureScreenshot', { format: 'png' })).data, 'base64');
  if (flag('shot')) writeFileSync(flag('shot'), shot);
  const frame = decode(shot);
  // A page that never drew is one flat colour.
  let flat = true;
  for (let i = frame.channels; i < frame.data.length && flat; i += frame.channels * 97) {
    for (let k = 0; k < 3; k++) if (Math.abs(frame.data[i + k] - frame.data[k]) > 2) flat = false;
  }
  if (flat) failures.push('the frame is one flat colour: nothing drew');
  if (flag('expect')) {
    const d = difference(frame, decode(readFileSync(flag('expect'))));
    console.log(`smoke: the frame differs from ${flag('expect')} by ${d.toFixed(2)} per channel (limit ${tolerance})`);
    if (!(d <= tolerance)) failures.push(`the frame differs from the stored image by ${d.toFixed(2)} per channel, over the limit of ${tolerance}`);
  }
  ws.close();
} catch (e) {
  failures.push(String(e && e.message || e));
} finally {
  browser.kill();
  await new Promise((r) => browser.once('exit', r));
  // Chrome's helpers can still be writing as it stops: retry, and a profile
  // left in the temp folder is no failure of the page.
  try { rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 }); } catch {}
  if (server) server.close();
}

if (failures.length) {
  for (const f of failures) console.error(`smoke: ${f}`);
  process.exit(1);
}
console.log('smoke: the page started, logged nothing and drew');

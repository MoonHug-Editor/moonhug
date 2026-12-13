// Times a browser build's frame in headless Chrome, with render steps of its
// pipeline turned off or on for the run, so the cost of one step can be read
// as the difference from the unchanged pipeline.
//
//   node measure.mjs <page folder> [<step>=mute|on ...] [--size=<w>x<h>] [--seconds=<n>]
//                    [--pipeline=<path of the .renderpipeline in the page's data>]
//
//   node measure.mjs builds/rendering_sample_web
//   node measure.mjs builds/rendering_sample_web scene_taa=mute
//   node measure.mjs builds/rendering_sample_web scene_ssao=on scene_ssr=on
//
// - Chrome runs with its frame rate uncapped, and the page is 2560x1440 by
//   default, large enough that the GPU sets the frame time. It prints
//   milliseconds per frame over the last 5 seconds of the run.
// - A step is changed in the page's own copy of the pipeline asset, before
//   the game starts: nothing is exported again and no file changes on disk.
// - One run varies by about half a millisecond. Run the unchanged pipeline
//   beside each change, several times, on a machine doing nothing else.
// - The time is the whole frame, the CPU side included.
// - CHROME names the browser's executable.
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const args = process.argv.slice(2);
const flag = (name, fallback) => {
  const hit = args.find((a) => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : fallback;
};
const plain = args.filter((a) => !a.startsWith('--'));
const folder = plain[0], edits = plain.slice(1);
if (!folder || !existsSync(join(folder, 'index.html')) || edits.some((e) => !/^\w+=(mute|on)$/.test(e))) {
  console.error('usage: node measure.mjs <page folder> [<step>=mute|on ...] [--size=<w>x<h>] [--seconds=<n>] [--pipeline=<path in the data>]');
  process.exit(2);
}
const [width, height] = flag('size', '2560x1440').split('x').map(Number);
const seconds = Number(flag('seconds', '12'));
const pipeline = '/data/' + flag('pipeline', 'packages/essentials/assets/resources/rendering/Default.renderpipeline');

const chrome = process.env.CHROME || [
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
  'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
].find(existsSync);
if (!chrome) {
  console.error('measure: no Chrome found, set CHROME to its executable');
  process.exit(1);
}

const types = { html: 'text/html', js: 'text/javascript', wasm: 'application/wasm' };
const server = createServer((req, res) => {
  const name = decodeURIComponent(req.url.split('?')[0]).replace(/^\/+/, '') || 'index.html';
  const path = join(folder, name);
  if (name.includes('..') || !existsSync(path)) { res.writeHead(404); res.end(); return; }
  res.writeHead(200, { 'Content-Type': types[name.split('.').pop()] || 'application/octet-stream' });
  res.end(readFileSync(path));
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
const url = `http://127.0.0.1:${server.address().port}/index.html`;

// Runs in the page before its own scripts. The page's `var Module = {...}`
// lands in the setter, which adds the edit of the pipeline asset: the files
// are in place when the runtime is ready and the game has not started. Each
// frame asks the GPU queue when its work is done, one request at a time, and
// the time between two answers over the frames between them is the frame time.
const inject = `(() => {
  const edits = ${JSON.stringify(edits)}, path = ${JSON.stringify(pipeline)};
  let real;
  window.mhMeasure = { done: [], frames: 0, applied: [], problem: '' };
  Object.defineProperty(window, 'Module', { configurable: true, get: () => real, set: (v) => {
    real = v;
    v.onRuntimeInitialized = () => {
      try {
        const doc = JSON.parse(FS.readFile(path, { encoding: 'utf8' }));
        for (const e of edits) {
          const [name, how] = e.split('=');
          for (const s of doc.steps) if (s.step === name) { s.muted = how === 'mute'; mhMeasure.applied.push(e); }
        }
        FS.writeFile(path, JSON.stringify(doc));
      } catch (err) { mhMeasure.problem = 'cannot edit ' + path + ': ' + err; }
    };
  }});
  let queue = null, busy = false;
  const submit = GPUQueue.prototype.submit;
  GPUQueue.prototype.submit = function (...a) { queue = this; return submit.apply(this, a); };
  const tick = () => {
    mhMeasure.frames++;
    if (queue && !busy) {
      busy = true;
      const frame = mhMeasure.frames;
      queue.onSubmittedWorkDone().then(() => { mhMeasure.done.push([performance.now(), frame]); busy = false; });
    }
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
})();`;

const profile = mkdtempSync(join(tmpdir(), 'mh-measure-'));
const browser = spawn(chrome, [
  '--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, `--window-size=${width},${height}`,
  '--enable-unsafe-webgpu', '--disable-frame-rate-limit', '--disable-gpu-vsync', '--no-first-run', '--mute-audio', 'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe'] });

let code = 0;
const label = (edits.join(' ') || 'unchanged').padEnd(28);
try {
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
  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });
  await send('Page.addScriptToEvaluateOnNewDocument', { source: inject });
  await send('Page.navigate', { url });
  await new Promise((r) => setTimeout(r, seconds * 1000));
  const reply = await send('Runtime.evaluate', { returnByValue: true, expression: `(() => {
    const now = performance.now(), d = mhMeasure.done.filter((x) => x[0] > now - 5000);
    const c = document.getElementById('canvas');
    const span = d.length > 1 ? d[d.length - 1][0] - d[0][0] : 0, frames = d.length > 1 ? d[d.length - 1][1] - d[0][1] : 0;
    return JSON.stringify({ ms: frames ? span / frames : 0, canvas: c ? [c.width, c.height] : [0, 0], applied: mhMeasure.applied, problem: mhMeasure.problem,
      errors: typeof mhErrors === 'undefined' ? ['the page did not load'] : mhErrors.map((e) => e.slice(0, 300)) });
  })()` });
  const out = JSON.parse(reply.result.value);
  const problems = [...out.errors.map((e) => `the page logged: ${e}`)];
  if (out.problem) problems.push(out.problem);
  for (const e of edits) if (!out.applied.includes(e)) problems.push(`the pipeline has no step ${e.split('=')[0]}`);
  if (!out.ms) problems.push('no frame was timed');
  if (problems.length) {
    for (const p of problems) console.error(`measure: ${label.trim()}: ${p}`);
    code = 1;
  } else {
    console.log(`${label} ${out.ms.toFixed(2)} ms a frame at ${out.canvas.join('x')}`);
  }
  ws.close();
} catch (e) {
  console.error(`measure: ${String(e && e.message || e)}`);
  code = 1;
} finally {
  browser.kill();
  await new Promise((r) => browser.once('exit', r));
  try { rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 200 }); } catch {}
  server.close();
}
process.exit(code);

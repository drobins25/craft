// annotate-probe.mjs - drive the real annotate loop in headless Chrome, in real
// time, and print one JSON verdict for annotate-check.sh to judge.
//
// Usage: node annotate-probe.mjs <chrome> <profile-dir> <chrome-pid-file>
//          <annotate-run.sh> <annotate-channel.py> <project-root> <session-id> <page-url> <api-port>
//
// The page runs its own render loop exactly as it does for a user, and the
// overlay is operated through real mouse and keyboard input so its own handlers
// run. The CLI steps (begin, loader, watch, apply, announce) are the real verbs,
// spawned from here so page and CLI steps interleave in one ordered script.
// Every value compared against a verb's output is read from the page through
// Runtime.evaluate or from the session's files, never from that output. No
// packages: Chrome is driven over its DevTools protocol with node's built-in
// WebSocket. The verdict is printed even when something goes wrong; this
// script exits 0 unless its own arguments are missing.

import { spawn, execFileSync } from 'node:child_process';
import { request as httpRequest } from 'node:http';
import { readFileSync, writeFileSync, existsSync, statSync, readdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { pathToFileURL } from 'node:url';

const [chromeBin, profileDir, chromePidFile, runSh, channelPy, root, session, pageUrl, apiPort] = process.argv.slice(2);
if (!apiPort) {
  console.error('usage: node annotate-probe.mjs <chrome> <profile-dir> <chrome-pid-file> <annotate-run.sh> <annotate-channel.py> <root> <session> <page-url> <api-port>');
  process.exit(2);
}

const WIDTH = 1400;
const HEIGHT = 900;
const HARD_CAP_MS = 170000;
const QUIET_MS = 1500;
const sleep = ms => new Promise(r => setTimeout(r, ms));
const sessionDir = join(root, '.craft', 'annotations', session);
const asserts = [];
const watches = [];
let verdictError = null;
let chrome = null;
let ws = null;
// Tabs opened after the first, each with its own protocol connection.
const extraTabs = [];

const finish = () => {
  try { if (ws) ws.close(); } catch (e) { /* already closed */ }
  for (const t of extraTabs) { try { t.socket.close(); } catch (e) { /* already closed */ } }
  for (const w of watches) { try { w.proc.kill('SIGKILL'); } catch (e) { /* already gone */ } }
  try { if (chrome) process.kill(-chrome.pid, 'SIGKILL'); } catch (e) { /* already gone */ }
  console.log(JSON.stringify({ error: verdictError, asserts }));
  process.exit(0);
};
setTimeout(() => { verdictError = verdictError || 'probe exceeded ' + HARD_CAP_MS + 'ms'; finish(); }, HARD_CAP_MS).unref();

const check = (n, text, ok, detail) => { asserts.push({ n, text, ok: !!ok, detail: ok ? '' : String(detail || '') }); };

// --- launch Chrome on a debugging port it chooses itself ----------------------
chrome = spawn(chromeBin, [
  '--headless=new', '--disable-gpu', '--no-sandbox', '--no-first-run',
  // macOS: never touch the user's keychain. With a home folder that has none (the test suite runs with a
  // home of its own) Chrome otherwise waits on it and the page never answers.
  '--use-mock-keychain',
  '--remote-debugging-port=0', '--user-data-dir=' + profileDir,
  // A name that is not local, served by this machine: lets the run open a page on a foreign origin.
  '--host-resolver-rules=MAP external.test 127.0.0.1',
  '--window-size=' + WIDTH + ',' + HEIGHT, 'about:blank'
], { stdio: 'ignore', detached: true });
chrome.on('error', e => { verdictError = 'chrome did not start: ' + e.message; finish(); });
if (chrome.pid) writeFileSync(chromePidFile, String(chrome.pid));

const portFile = join(profileDir, 'DevToolsActivePort');
let port = null;
// 30s at 100 ms: a cold CI runner can take more than 10s to start Chrome.
const PORT_WAIT_POLLS = 300;
for (let i = 0; i < PORT_WAIT_POLLS && !port; i++) {
  if (existsSync(portFile)) port = readFileSync(portFile, 'utf8').split('\n')[0].trim() || null;
  if (!port) await sleep(100);
}
if (!port) { verdictError = 'chrome never opened its debugging port'; finish(); }

let target = null;
for (let i = 0; i < 50 && !target; i++) {
  try {
    const list = await (await fetch('http://127.0.0.1:' + port + '/json')).json();
    target = list.find(t => t.type === 'page') || null;
  } catch (e) { /* not listening yet */ }
  if (!target) await sleep(100);
}
if (!target) { verdictError = 'no page target in chrome'; finish(); }

ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; })
  .catch(() => { verdictError = 'could not attach to the page'; finish(); });
// Every address the page asked for, from the protocol's own record of its requests.
const requested = [];
// One protocol connection per tab. Every page helper below drives the tab in `tab`, which is the
// first tab except inside withTab, so a second tab is operated by the very same helpers.
const attach = socket => {
  let nextId = 0;
  const pending = new Map();
  socket.onmessage = m => {
    const d = JSON.parse(m.data);
    if (pending.has(d.id)) { pending.get(d.id)(d); pending.delete(d.id); }
    if (d.method === 'Network.requestWillBeSent') requested.push(d.params.request.url);
  };
  return { socket, call: (method, params = {}) => new Promise(resolve => {
    const id = ++nextId;
    pending.set(id, resolve);
    socket.send(JSON.stringify({ id, method, params }));
  }) };
};
const firstTab = attach(ws);
let tab = firstTab;
const send = (method, params = {}) => tab.call(method, params);
const withTab = async (other, fn) => {
  const was = tab;
  tab = other;
  try { return await fn(); } finally { tab = was; }
};
const listTargets = async () => (await fetch('http://127.0.0.1:' + port + '/json')).json();
// A second tab opened by the page itself, as "Duplicate tab" does: the new tab starts with a copy of
// the first tab's sessionStorage. A marker set just before proves the copy happened.
const openCopy = async () => {
  const before = new Set((await listTargets()).map(t => t.id));
  await send('Runtime.evaluate', { expression: `sessionStorage.setItem('ca-probe-copied', 'yes'); window.open(location.href, '_blank'); true`,
    userGesture: true, returnByValue: true });
  let found = null;
  await until(async () => { found = (await listTargets()).find(t => t.type === 'page' && !before.has(t.id)) || null; return !!found; }, 5000);
  if (!found) throw new Error('the page opened no second tab');
  const socket = new WebSocket(found.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });
  const other = attach(socket);
  extraTabs.push(other);
  return other;
};
const evaluate = async expr => {
  const r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true });
  if (r.result && r.result.exceptionDetails) throw new Error(r.result.exceptionDetails.text + ' ' + (r.result.exceptionDetails.exception?.description || ''));
  return r.result && r.result.result ? r.result.result.value : undefined;
};
// waitFor <expr> <capMs> - polls a page expression until truthy; ms waited or -1. A page that is
// mid-navigation throws; that is just "not yet".
const waitFor = async (expr, capMs) => {
  const start = Date.now();
  while (Date.now() - start < capMs) {
    try { if (await evaluate(expr)) return Date.now() - start; } catch (e) { /* context gone: retry */ }
    await sleep(50);
  }
  return -1;
};
const until = async (fn, capMs) => {
  const start = Date.now();
  while (Date.now() - start < capMs) {
    if (await fn()) return true;
    await sleep(50);
  }
  return false;
};

// --- the real verbs -----------------------------------------------------------
const verb = (args, input = '') => new Promise(resolve => {
  const proc = spawn('bash', [runSh, ...args, '--root', root, '--session', session], { stdio: ['pipe', 'pipe', 'pipe'] });
  let out = '';
  let err = '';
  const timer = setTimeout(() => proc.kill('SIGKILL'), 30000);
  proc.stdout.on('data', d => { out += d; });
  proc.stderr.on('data', d => { err += d; });
  proc.on('close', code => { clearTimeout(timer); resolve({ code, out, err }); });
  proc.stdin.end(input);
});

const startWatch = (extra = []) => {
  const proc = spawn('bash', [runSh, 'watch', '--root', root, '--session', session, ...extra], { stdio: ['ignore', 'pipe', 'ignore'] });
  const w = { proc, lines: [], buf: '', exited: null };
  proc.stdout.on('data', d => {
    w.buf += d;
    let i;
    while ((i = w.buf.indexOf('\n')) >= 0) { w.lines.push(w.buf.slice(0, i)); w.buf = w.buf.slice(i + 1); }
  });
  proc.on('close', code => { w.exited = code; });
  watches.push(w);
  return w;
};
const lineFor = (w, prefix) => w.lines.find(l => l.startsWith(prefix));
const waitLine = async (w, prefix, capMs) => (await until(() => !!lineFor(w, prefix), capMs)) ? lineFor(w, prefix) : null;

// --- reads that never go through the verbs' output ---------------------------
const listenerBase = () => 'http://127.0.0.1:' + readFileSync(join(sessionDir, 'port'), 'utf8').trim();
// The listener's own session code, read from the file it writes (never from a verb's output).
const sessionCode = () => { try { return readFileSync(join(sessionDir, 'session-code'), 'utf8').trim(); } catch (e) { return ''; } };
const withCode = path => path + (path.includes('?') ? '&' : '?') + 'code=' + encodeURIComponent(sessionCode());
const healthClients = async () => (await (await fetch(listenerBase() + withCode('/health'))).json()).clients;
const postSheet = async id => (await (await fetch(listenerBase() + withCode('/sheet'), {
  method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ id, measure: [], targets: [] })
})).json()).delivered;
// A listener check made from the page with the page's own stamps, the same request SEND makes.
const inPageCheck = () => "const base = 'http://127.0.0.1:' + window.__craftAnnotatePort; "
  + "return fetch(base + '/health?code=' + encodeURIComponent(window.__craftAnnotateCode)).then((response) => response.status);";
const readJson = name => { try { return JSON.parse(readFileSync(join(sessionDir, name), 'utf8')); } catch (e) { return null; } };
const readText = name => { try { return readFileSync(join(sessionDir, name), 'utf8'); } catch (e) { return ''; } };
const logSize = () => { try { return statSync(join(sessionDir, 'changes.jsonl')).size; } catch (e) { return 0; } };

// --- page reads and real input ------------------------------------------------
const rectOf = sel => evaluate(`(() => { const e = document.querySelector(${JSON.stringify(sel)}); if (!e) return null;
  const r = e.getBoundingClientRect(); return { l: r.left, t: r.top, w: r.width, h: r.height }; })()`);
const pageBox = sel => evaluate(`(() => { const e = document.querySelector(${JSON.stringify(sel)}); if (!e) return null;
  const r = e.getBoundingClientRect(); return { x: Math.round(r.left + window.scrollX), y: Math.round(r.top + window.scrollY),
  w: Math.round(r.width), h: Math.round(r.height), count: document.querySelectorAll(${JSON.stringify(sel)}).length }; })()`);
const computed = (sel, prop) => evaluate(`(() => { const e = document.querySelector(${JSON.stringify(sel)}); return e ? getComputedStyle(e).getPropertyValue(${JSON.stringify(prop)}) : null; })()`);
const renders = () => evaluate('window.__renders');

const click = async (x, y) => {
  await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x, y });
  // Press and release go out back to back, so a re-render cannot land between them
  // and turn the click into one on a common ancestor.
  await Promise.all([
    send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 }),
    send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 })
  ]);
};
const clickEl = async sel => {
  const r = await rectOf(sel);
  if (!r) throw new Error('nothing to click: ' + sel);
  await click(r.l + r.w / 2, r.t + r.h / 2);
};
const clickText = async (scope, text) => {
  const r = await evaluate(`(() => { const b = Array.from(document.querySelectorAll(${JSON.stringify(scope + ' button')})).find(x => x.textContent === ${JSON.stringify(text)});
    if (!b) return null; const r = b.getBoundingClientRect(); return { l: r.left, t: r.top, w: r.width, h: r.height }; })()`);
  if (!r) throw new Error('no ' + text + ' button in ' + scope);
  await click(r.l + r.w / 2, r.t + r.h / 2);
};

const storeKey = () => evaluate(`'ca-annotations:' + location.pathname`);
const storedPins = async () => evaluate(`JSON.parse(localStorage.getItem('ca-annotations:' + location.pathname) || '[]')`);

// Drops a pin through the overlay's own controls: comment mode on, a click on the element at
// (dx, dy) from its top-left (or its center), the text typed, Enter to save. Returns the stored pin.
const makePin = async (sel, at, text) => {
  if (!(await evaluate(`document.body.classList.contains('ca-mode')`))) await clickEl('#ca-toggle');
  const r = await rectOf(sel);
  if (!r) throw new Error('no element for ' + sel);
  const x = at ? r.l + at[0] : r.l + r.w / 2;
  const y = at ? r.t + at[1] : r.t + r.h / 2;
  const before = await evaluate(`document.querySelectorAll('.ca-pin').length`);
  await click(x, y);
  if ((await waitFor(`!!document.querySelector('.ca-box textarea')`, 3000)) < 0) throw new Error('no comment box opened for ' + sel);
  await send('Input.insertText', { text });
  await send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 });
  if ((await waitFor(`document.querySelectorAll('.ca-pin').length === ${before + 1}`, 3000)) < 0) throw new Error('the pin for ' + sel + ' was not saved');
  const pin = (await storedPins()).find(p => p.text === text);
  if (!pin) throw new Error('the pin for ' + sel + ' is not in storage');
  return pin;
};

// SEND TO CLAUDE through the real button; true once the page shows RETURNED.
const sendPins = async () => {
  await evaluate(`document.getElementById('ca-status').textContent = ''`);
  await clickEl('#ca-send');
  return (await waitFor(`document.getElementById('ca-status').textContent === 'RETURNED'`, 5000)) >= 0;
};

// --- apply output, parsed -----------------------------------------------------
const block = (key, css) => `/* annotate-key ${key} */\n${css}\n`;
const parseApply = out => {
  const lines = out.split('\n').filter(Boolean);
  const head = /^APPLIED \S+ view (-?\d+),(-?\d+) (\d+)x(\d+) page (\d+)x(\d+)$/.exec(lines[0] || '');
  const rules = lines.filter(l => !l.startsWith('APPLIED') && !l.startsWith('SHOT') && !l.startsWith('FAILED ') && !l.startsWith('NO RECEIPT ') && !l.endsWith(' dropped')).map(l => {
    const m = /^(\S+) (\S+) x(\d+)(?: box (-?\d+),(-?\d+) (\d+)x(\d+))?(?: (.*))?$/.exec(l);
    if (!m) return { raw: l };
    let rest = m[8] || '';
    let visibility = null;
    const vm = /^(visible|not checked|out of view|covered by .+?): (.*)$/.exec(rest);
    if (vm) { visibility = vm[1]; rest = vm[2]; }
    const values = {};
    rest.split('; ').filter(Boolean).forEach(p => { const i = p.indexOf(' '); values[p.slice(0, i)] = p.slice(i + 1); });
    return { raw: l, key: m[1], selector: m[2], matched: Number(m[3]),
      box: m[4] === undefined ? null : { x: Number(m[4]), y: Number(m[5]), w: Number(m[6]), h: Number(m[7]) }, visibility, values };
  });
  return { lines, view: head ? { x: +head[1], y: +head[2], w: +head[3], h: +head[4] } : null, rules,
    shots: lines.filter(l => l.startsWith('SHOT ')) };
};
const sameBox = (a, b) => !!a && !!b && a.x === b.x && a.y === b.y && a.w === b.w && a.h === b.h;
const fmtBox = b => b ? `${b.x},${b.y} ${b.w}x${b.h}` : 'none';

// What the page itself holds for one selector: count, rect plus scroll, computed values.
const pageFacts = async (sel, props) => {
  const box = await pageBox(sel);
  const values = {};
  for (const p of props) values[p] = await computed(sel, p);
  return { box, values, count: box ? box.count : 0 };
};
const equalsPage = (rule, facts) => {
  if (!rule || rule.matched !== facts.count || !sameBox(rule.box, facts.box)) return false;
  return Object.keys(facts.values).every(p => rule.values[p] === facts.values[p]);
};

// --- the run ------------------------------------------------------------------
let current = 1;
const step = async (n, text, fn) => {
  current = n;
  try {
    const result = await fn();
    check(n, text, result === true || (result && result.ok), result && result.detail ? result.detail : 'condition not met');
  } catch (e) {
    check(n, text, false, String(e && e.message || e));
  }
};

try {
  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: WIDTH, height: HEIGHT, deviceScaleFactor: 1, mobile: false });
  await send('Page.navigate', { url: pageUrl });
  if ((await waitFor(`document.readyState === 'complete' && window.__renders > 0`, 10000)) < 0) throw new Error('the fixture page did not load');

  const begun = await verb(['begin', '--subject', 'annotate check']);
  if (begun.code !== 0) throw new Error('begin failed: ' + begun.err);
  const loader = await verb(['loader', '--page', pageUrl, '--run']);
  if (loader.code !== 0 || !loader.out.trim()) throw new Error('loader printed nothing: ' + loader.err);
  const loaderLine = loader.out.trim();
  const runId = (() => { const r = readJson('run.json'); return r ? `${r.start_seq}@${r.started_at}` : null; })();
  const loadPage = async () => evaluate(`(${loaderLine})()`);
  const original = { name: null };

  // 1. the page holds /changes while /health stays at zero clients
  await step(1, 'the page holds /changes', async () => {
    const status = await loadPage();
    if (status !== 'LOADED') return { ok: false, detail: 'loader returned ' + status };
    let delivered = 0;
    const held = await until(async () => { delivered = await postSheet('probe-held'); return delivered === 1; }, 6000);
    const clients = await healthClients();
    return { ok: held && clients === 0, detail: `POST /sheet delivered ${delivered}, /health clients ${clients}` };
  });
  if (!asserts[0].ok) throw new Error('the overlay never held its change stream; nothing after this can be trusted');

  original.name = await computed('.name', 'color');
  const watch = startWatch();
  let live = watch;
  let tsA, tsB, tsC;
  let pinA;

  // 2. SEND carries the probe, the pin resolves on receipt
  await step(2, 'SEND carried the probe and the pin resolved on receipt', async () => {
    pinA = await makePin('.name', null, 'make the name red');
    tsA = pinA.ts;
    if (!pinA.selector.includes('.name')) return { ok: false, detail: 'the pin landed on ' + pinA.selector };
    if (!(await sendPins())) return { ok: false, detail: 'SEND never showed RETURNED' };
    const line = await waitLine(watch, `ADDED ${tsA} `, 8000);
    if (!line) return { ok: false, detail: 'the watch printed no ADDED line for ' + tsA + '; saw: ' + watch.lines.join(' | ') };
    const probes = readJson('probes.json') || {};
    const resolutions = readJson('resolutions.json') || {};
    const mapped = Object.values(resolutions.pins || {}).some(by => by && Object.prototype.hasOwnProperty.call(by, String(tsA)));
    const source = (/ source (".*")$/.exec(line) || [])[1] || '';
    return { ok: String(tsA) in probes && source.includes('app.css') && mapped,
      detail: `probes.json has ts: ${String(tsA) in probes}; source ${source}; resolutions.json maps ts: ${mapped}` };
  });

  // 3. two quick SENDs give two changes, a resent SEND gives none
  await step(3, 'two quick SENDs gave two changes and a resent SEND gave none', async () => {
    const pinB = await makePin('.badge', [4, 4], 'badge needs more contrast');
    const pinC = await makePin('.panel', [4, 4], 'panel feels cramped');
    tsB = pinB.ts; tsC = pinC.ts;
    const started = Date.now();
    const sentB = await sendPins();
    const sentC = await sendPins();
    const elapsed = Date.now() - started;
    const gotB = await waitLine(watch, `ADDED ${tsB} `, 8000);
    const gotC = await waitLine(watch, `ADDED ${tsC} `, 8000);
    if (!sentB || !sentC || !gotB || !gotC) return { ok: false, detail: `sent ${sentB}/${sentC}, ADDED ${!!gotB}/${!!gotC}; saw: ${watch.lines.join(' | ')}` };
    await sleep(QUIET_MS);
    const sizeBefore = logSize();
    const linesBefore = watch.lines.length;
    const resent = await sendPins();
    await sleep(QUIET_MS);
    return { ok: resent && elapsed < 1000 && logSize() === sizeBefore && watch.lines.length === linesBefore,
      detail: `two SENDs took ${elapsed}ms; log ${sizeBefore} -> ${logSize()} bytes after the resend; the watch printed ${watch.lines.length - linesBefore} more lines` };
  });

  // 4. a change written while no watch ran arrives on restart through watch --once
  await step(4, 'a change sent while no watch ran arrived when the watch restarted', async () => {
    watch.proc.kill('SIGKILL');
    await until(() => watch.exited !== null, 3000);
    const pinD = await makePin('.card', [330, 4], 'card needs a shadow');
    const tsD = pinD.ts;
    const grew = logSize();
    if (!(await sendPins())) return { ok: false, detail: 'SEND never showed RETURNED' };
    await until(() => logSize() > grew, 3000);
    const once = startWatch(['--once']);
    const exited = await until(() => once.exited !== null, 15000);
    const mine = once.lines.filter(l => l.startsWith(`ADDED ${tsD} `));
    const second = startWatch();
    await sleep(QUIET_MS);
    live = second;
    return { ok: exited && once.exited === 0 && mine.length === 1 && once.lines.length === 1 && second.lines.length === 0,
      detail: `--once exit ${once.exited}, printed ${once.lines.length} lines (${mine.length} for the new pin); the restarted watch printed ${second.lines.length} lines` };
  });

  // 5. apply's report equals the page, and still does after re-renders
  await step(5, "apply's report equals the page", async () => {
    const applied = parseApply((await verb(['apply'], block(tsA, '.name { color: rgb(200, 16, 46); }'))).out);
    const rule = applied.rules.find(r => r.selector === '.name');
    if (!rule) return { ok: false, detail: 'no .name line: ' + applied.lines.join(' | ') };
    const facts = await pageFacts('.name', ['color']);
    const now = await renders();
    const first = equalsPage(rule, facts) && rule.values.color === 'rgb(200, 16, 46)';
    await waitFor(`window.__renders >= ${now + 4}`, 5000);
    const later = await pageFacts('.name', ['color']);
    return { ok: first && equalsPage(rule, later) && applied.shots.length === 0,
      detail: `printed ${rule.raw}; page ${JSON.stringify(facts)}, after re-renders ${JSON.stringify(later)}; SHOT lines: ${applied.shots.join(' | ') || 'none'}` };
  });

  // 6. a covered element is reported covered
  await step(6, 'a covered element was reported covered', async () => {
    const applied = parseApply((await verb(['apply'], block(tsB, '.badge { color: rgb(1, 2, 3); }'))).out);
    const rule = applied.rules.find(r => r.selector === '.badge');
    const cover = await evaluate(`(() => { const e = document.querySelector('.cover'); return e.tagName.toLowerCase() + '.' + Array.from(e.classList).slice(0, 2).join('.'); })()`);
    const shot = applied.shots.some(l => l.startsWith(`SHOT ${tsB} `) && l.includes('covered'));
    return { ok: !!rule && rule.visibility === `covered by ${cover}` && shot,
      detail: `printed ${rule ? rule.raw : applied.lines.join(' | ')}; the cover is ${cover}; SHOT lines: ${applied.shots.join(' | ') || 'none'}` };
  });

  // 7. a container background shows its true height
  await step(7, 'a container background showed its true height', async () => {
    const applied = parseApply((await verb(['apply'], block(tsC, '.panel { background-color: rgb(230, 240, 255); }'))).out);
    const rule = applied.rules.find(r => r.selector === '.panel');
    const facts = await pageBox('.panel');
    const shot = applied.shots.some(l => l.startsWith(`SHOT ${tsC} `) && l.includes('stacking'));
    const ok = !!rule && !!rule.box && !!applied.view && rule.box.h === facts.h && rule.box.h < applied.view.h && shot;
    return { ok, detail: `printed ${rule ? rule.raw : applied.lines.join(' | ')}; page height ${facts.h}, view ${applied.view ? applied.view.h : 'none'}; SHOT lines: ${applied.shots.join(' | ') || 'none'}` };
  });

  // 8. a change below the fold is flagged out of view and the page never scrolls
  await step(8, 'a change below the fold was flagged out of view', async () => {
    const scrolledBefore = await evaluate('window.scrollY');
    const applied = parseApply((await verb(['apply'], block('below', '.below { color: rgb(0, 100, 0); }'))).out);
    const rule = applied.rules.find(r => r.selector === '.below');
    const facts = await pageBox('.below');
    const scrolledAfter = await evaluate('window.scrollY');
    const shot = applied.shots.some(l => l.startsWith('SHOT below ') && l.includes('out of view'));
    return { ok: scrolledBefore === 0 && scrolledAfter === 0 && !!rule && rule.visibility === 'out of view' && sameBox(rule.box, facts) && shot,
      detail: `printed ${rule ? rule.raw : applied.lines.join(' | ')}; page box ${fmtBox(facts)}; scrollY ${scrolledBefore} -> ${scrolledAfter}; SHOT lines: ${applied.shots.join(' | ') || 'none'}` };
  });

  // 9. DELETE then SEND undoes the change; CLEAR PINS undoes nothing
  await step(9, 'DELETE then SEND undid the change; CLEAR undid nothing', async () => {
    const badgeColor = await computed('.badge', 'color');
    await clickEl(`.ca-pin[title="make the name red"]`);
    if ((await waitFor(`!!document.querySelector('.ca-popover')`, 3000)) < 0) return { ok: false, detail: 'the pin popover did not open' };
    await clickText('.ca-popover', 'DELETE');
    if (!(await sendPins())) return { ok: false, detail: 'SEND never showed RETURNED' };
    const undone = await waitLine(live, `UNDONE ${tsA} `, 10000);
    const sheet = readText('session.css');
    const nameBack = (await waitFor(`getComputedStyle(document.querySelector('.name')).color === ${JSON.stringify(original.name)}`, 5000)) >= 0;
    const survives = sheet.includes(`annotate-key ${tsB} `) && (await computed('.badge', 'color')) === badgeColor;
    if (!undone || sheet.includes(`annotate-key ${tsA} `) || !nameBack || !survives) {
      return { ok: false, detail: `UNDONE line ${undone}; key left sheet ${!sheet.includes(`annotate-key ${tsA} `)}; name color back ${nameBack}; other change survives ${survives}` };
    }
    const sheetBefore = readText('session.css');
    const linesBefore = live.lines.length;
    await clickEl('#ca-clear');
    const cleared = await waitFor(`document.getElementById('ca-status').textContent === 'CLEARED'`, 3000);
    await sleep(QUIET_MS);
    const stillShows = (await computed('.badge', 'color')) === badgeColor;
    return { ok: cleared >= 0 && live.lines.length === linesBefore && readText('session.css') === sheetBefore && stillShows,
      detail: `CLEARED ${cleared >= 0}; the watch printed ${live.lines.length - linesBefore} lines; sheet unchanged ${readText('session.css') === sheetBefore}; badge still styled ${stillShows}` };
  });

  // 10 and 11. a reload is restored by the loader line alone; a stale sent pin drops, an unsent pin stays
  const seeded = (n, text, ts, extra) => Object.assign({ n, text, x: 40 + n * 30, y: 300, selector: '#app', nearText: '', ts,
    page: pageUrl, box: { x: 0, y: 0, width: 10, height: 10 }, component: null }, extra);
  const stale = seeded(1, 'stale sent pin', 1700000000001, { sent: true, sentRun: '0@2000-01-01T00:00:00Z' });
  const unsent = seeded(2, 'unsent pin', 1700000000002, { sent: false });
  const mine = seeded(3, 'sent this run', 1700000000003, { sent: true, sentRun: runId });
  await evaluate(`localStorage.setItem(${JSON.stringify(await storeKey())}, ${JSON.stringify(JSON.stringify([stale, unsent, mine]))})`);
  const sheetOnDisk = readText('session.css');
  const colorsBefore = { badge: await computed('.badge', 'color'), panel: await computed('.panel', 'background-color'), below: await computed('.below', 'color') };
  await send('Page.reload');
  await waitFor(`document.readyState === 'complete' && window.__renders > 0`, 10000);
  const reloaded = await loadPage();

  await step(10, 'reload restored every change through the loader line alone', async () => {
    const synced = await waitFor(`(() => { const s = document.getElementById('ca-session-css'); return !!s && s.textContent === ${JSON.stringify(sheetOnDisk)}; })()`, 5000);
    const colorsAfter = { badge: await computed('.badge', 'color'), panel: await computed('.panel', 'background-color'), below: await computed('.below', 'color') };
    return { ok: reloaded === 'LOADED' && sheetOnDisk.length > 0 && synced >= 0 && JSON.stringify(colorsAfter) === JSON.stringify(colorsBefore),
      detail: `loader returned ${reloaded}; page sheet equals file ${synced >= 0}; colors before ${JSON.stringify(colorsBefore)} after ${JSON.stringify(colorsAfter)}` };
  });

  await step(11, 'a stale sent pin dropped and an unsent pin stayed', async () => {
    const titles = await evaluate(`Array.from(document.querySelectorAll('.ca-pin')).map(p => p.title).sort()`);
    const stored = (await storedPins()).map(p => p.text).sort();
    const want = ['sent this run', 'unsent pin'];
    return { ok: JSON.stringify(titles) === JSON.stringify(want) && JSON.stringify(stored) === JSON.stringify(want),
      detail: `pins on the page: ${JSON.stringify(titles)}; pins in storage: ${JSON.stringify(stored)}` };
  });

  // 12. announce never reaches the annotate page
  await step(12, 'announce never reached the annotate page', async () => {
    await evaluate(`window.__annotateMarker = 'still here'`);
    const reply = await verb(['announce']);
    await sleep(QUIET_MS);
    const marker = await evaluate('window.__annotateMarker');
    const clients = await healthClients();
    return { ok: /"delivered": 0\b/.test(reply.out) && marker === 'still here' && clients === 0,
      detail: `announce printed ${reply.out.trim()}; marker ${marker}; /health clients ${clients}` };
  });

  // 13. the canonical clear leaves nothing behind
  await step(13, 'the canonical clear left nothing behind', async () => {
    const clearScript = execFileSync('python3', [channelPy, '--print-clear'], { encoding: 'utf8' });
    await evaluate(clearScript);
    const left = await evaluate(`({ sheet: !!document.getElementById('ca-session-css'), marked: document.querySelectorAll('[data-craft-annotate-injected]').length,
      pins: document.querySelectorAll('.ca-pin').length })`);
    let delivered = -1;
    const quiet = await until(async () => { delivered = await postSheet('probe-after-clear'); return delivered === 0; }, 6000);
    return { ok: !left.sheet && left.marked === 0 && left.pins === 0 && quiet,
      detail: `left on the page: ${JSON.stringify(left)}; POST /sheet delivered ${delivered}` };
  });

  // 14 and 15 start from a clean page: no stored pins, a fresh load, the overlay back through the loader line.
  const freshPage = async () => {
    await evaluate(`localStorage.removeItem(${JSON.stringify(await storeKey())})`);
    await send('Page.reload');
    await waitFor(`document.readyState === 'complete' && window.__renders > 0`, 10000);
    return loadPage();
  };
  const pinState = title => evaluate(`(() => { const n = document.querySelector('.ca-pin[title=' + JSON.stringify(${JSON.stringify(title)}) + ']');
    return n ? { detached: n.classList.contains('ca-detached'), sent: n.classList.contains('ca-sent') } : null; })()`);

  // 14. a pin under a utility-class section with no id above it stays attached
  await step(14, 'a pin under a utility-class section stayed attached after comment mode off and after a reload', async () => {
    if ((await freshPage()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    const pin = await makePin('.lede', null, 'utility pin');
    const want = 'html > body > section.md\\:flex.w-1\\/2 > p.lede';
    if (pin.selector !== want) return { ok: false, detail: `the pin selector is ${pin.selector}, expected ${want}` };
    await clickEl('#ca-toggle');
    const resolves = () => evaluate(`(() => { try { return document.querySelectorAll(${JSON.stringify(pin.selector)}).length === 1; } catch (e) { return false; } })()`);
    const offResolves = await resolves();
    await send('Page.reload');
    await waitFor(`document.readyState === 'complete' && window.__renders > 0`, 10000);
    const reloaded = await loadPage();
    const back = await waitFor(`!!document.querySelector('.ca-pin[title="utility pin"]')`, 5000);
    await sleep(500);
    const state = await pinState('utility pin');
    return { ok: offResolves && reloaded === 'LOADED' && back >= 0 && !!state && !state.detached && (await resolves()),
      detail: `selector ${pin.selector}; resolves with comment mode off ${offResolves}; after reload loader ${reloaded}, pin ${JSON.stringify(state)}` };
  });

  // 15. a pin saved, and a pin edited, while a SEND is in flight are not marked sent
  await step(15, 'a pin saved and a pin edited while a SEND was in flight were not marked sent', async () => {
    if ((await freshPage()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    await evaluate(`(() => { const real = window.fetch; window.fetch = (url, opts) => { const out = real.call(window, url, opts);
      return String(url).includes('/pins') ? out.then(res => new Promise(done => setTimeout(() => done(res), 3000))) : out; }; })()`);
    await makePin('.name', null, 'in flight A');
    const listed = await makePin('.badge', [100, 4], 'listed before the send');
    await evaluate(`document.getElementById('ca-status').textContent = ''`);
    await clickEl('#ca-send');
    await makePin('.badge', [4, 4], 'saved in flight B');
    // Edit the already-listed pin through its own popover while the request is still out.
    await clickEl(`.ca-pin[title="listed before the send"]`);
    if ((await waitFor(`!!document.querySelector('.ca-popover')`, 3000)) < 0) return { ok: false, detail: 'the pin popover did not open' };
    await clickText('.ca-popover', 'EDIT');
    if ((await waitFor(`!!document.querySelector('.ca-popover textarea')`, 3000)) < 0) return { ok: false, detail: 'EDIT opened no text box' };
    await evaluate(`document.querySelector('.ca-popover textarea').select()`);
    await send('Input.insertText', { text: 'edited in flight' });
    await send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 });
    await send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 });
    const edited = await waitFor(`!!document.querySelector('.ca-pin[title="edited in flight"]')`, 3000);
    // Both changes must land before the reply, or the step proves nothing.
    const inFlight = await evaluate(`document.getElementById('ca-send').classList.contains('ca-lift') && document.getElementById('ca-status').textContent !== 'RETURNED'`);
    const returned = await waitFor(`document.getElementById('ca-status').textContent === 'RETURNED'`, 8000);
    const stored = await storedPins();
    const a = stored.find(p => p.text === 'in flight A');
    const b = stored.find(p => p.text === 'saved in flight B');
    const e = stored.find(p => p.ts === listed.ts);
    const nodeA = await pinState('in flight A');
    const nodeB = await pinState('saved in flight B');
    const nodeE = await pinState('edited in flight');
    return { ok: returned >= 0 && edited >= 0 && inFlight === true && !!a && a.sent === true && !!nodeA && nodeA.sent && !!b && !b.sent && !!nodeB && !nodeB.sent
        && !!e && e.text === 'edited in flight' && !e.sent && !!nodeE && !nodeE.sent,
      detail: `RETURNED ${returned >= 0}; edit saved ${edited >= 0}; both changes landed while the SEND was in flight ${inFlight}; stored A sent ${a && a.sent}, stored B sent ${b && b.sent}, stored edited pin ${JSON.stringify(e ? { text: e.text, sent: e.sent } : null)}; nodes A ${JSON.stringify(nodeA)} B ${JSON.stringify(nodeB)} edited ${JSON.stringify(nodeE)}` };
  });

  // 16. the listener refuses a page that does not hold the session's code
  await step(16, "the listener refused a request without the code, an in-page check was accepted with the page's code and refused with it changed or removed, and the strip said NOT ARMED for a stale code and for none at all", async () => {
    if ((await freshPage()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    const probeHealth = query => evaluate(`fetch('http://127.0.0.1:' + window.__craftAnnotatePort + '/health${query}')
      .then(async res => ({ status: res.status, body: await res.text() })).catch(e => ({ error: String(e) }))`);
    const bare = await probeHealth('');
    const stamped = await probeHealth('?code=' + sessionCode());
    const realCode = await evaluate('window.__craftAnnotateCode');
    const check = inPageCheck();
    const runCheck = () => evaluate(`(() => { ${check} })()`).catch(e => 'rejected: ' + e.message);
    const own = await runCheck();
    const changed = String(realCode).replace(/[0-9a-f]/g, c => '0123456789abcdef'[(parseInt(c, 16) + 1) % 16]);
    await evaluate(`window.__craftAnnotateCode = ${JSON.stringify(changed)}`);
    const withChanged = await runCheck();
    await evaluate(`delete window.__craftAnnotateCode`);
    const withRemoved = await runCheck();
    await evaluate(`window.__craftAnnotateCode = ${JSON.stringify(realCode)}`);
    await makePin('.name', null, 'refused pin');
    await evaluate(`window.__craftAnnotateCode = 'stale'; document.getElementById('ca-status').textContent = ''`);
    await clickEl('#ca-send');
    const shown = await waitFor(`document.getElementById('ca-status').textContent !== ''`, 5000);
    const strip = await evaluate(`document.getElementById('ca-status').textContent`);
    // A page baked before session codes existed: the global is gone, not set to some value.
    await evaluate(`delete window.__craftAnnotateCode; document.getElementById('ca-status').textContent = ''`);
    const absent = await evaluate(`!('__craftAnnotateCode' in window)`);
    await clickEl('#ca-send');
    const shownNone = await waitFor(`document.getElementById('ca-status').textContent !== ''`, 5000);
    const stripNone = await evaluate(`document.getElementById('ca-status').textContent`);
    await evaluate(`window.__craftAnnotateCode = ${JSON.stringify(realCode)}`);
    return { ok: bare.status === 403 && /"forbidden"/.test(bare.body || '') && stamped.status === 200 && realCode === sessionCode()
        && own === 200 && withChanged === 403 && withRemoved === 403
        && shown >= 0 && strip === 'NOT ARMED - no craft session listening'
        && absent && shownNone >= 0 && stripNone === 'NOT ARMED - no craft session listening',
      detail: `without the code ${JSON.stringify(bare)}; with it ${stamped.status}; the in-page check answered ${own} with the page's code, ${withChanged} with it changed, ${withRemoved} with it removed; stale-code SEND showed "${strip}"; with no code at all (global gone ${absent}) SEND showed "${stripNone}"` };
  });

  // 17. a page file baked by `bake`, opened over file://, holds its stream and a SEND returns RETURNED
  await step(17, 'a baked page opened over file:// held its stream and its SEND returned', async () => {
    const bakedFile = join(root, 'baked.html');
    writeFileSync(bakedFile, '<!doctype html>\n<html><head><meta charset="utf-8"><title>baked</title></head>\n<body><p id="target" style="margin:40px">baked page</p>\n</body></html>\n');
    const baked = await verb(['bake', '--file', bakedFile]);
    if (baked.code !== 0) return { ok: false, detail: 'bake failed: ' + baked.err };
    await send('Page.navigate', { url: pathToFileURL(bakedFile).href });
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send')`, 10000)) < 0) return { ok: false, detail: 'the baked overlay never installed' };
    const held = await until(async () => (await healthClients()) >= 1, 6000);
    const pin = await makePin('#target', null, 'baked page pin');
    const returned = await sendPins();
    const added = await waitLine(live, `ADDED ${pin.ts} `, 8000);
    return { ok: held && returned && !!added && (await evaluate('location.protocol')) === 'file:',
      detail: `stream held ${held}; SEND RETURNED ${returned}; watch ADDED line ${added ? 'seen' : 'missing'}` };
  });

  // 37. a mockup's tweak (apply --no-run) lands on the open baked page, survives a refresh, and is gone
  // once dropped; the annotate run's own sheet never shows there
  await step(37, 'a tweak landed on the open baked page, survived a refresh, and was gone after it was dropped', async () => {
    const plain = await computed('#target', 'color');
    const annotateSheet = readFileSync(join(sessionDir, 'session.css'), 'utf8');
    const tweak = await verb(['apply', '--no-run'], block('tw-live', '#target { color: rgb(1, 99, 1); }'));
    const landed = await waitFor(`getComputedStyle(document.getElementById('target')).color === 'rgb(1, 99, 1)'`, 5000);
    const own = await pageFacts('#target', ['color']);
    const report = parseApply(tweak.out);
    const rule = report.rules.find(r => r.key === 'tw-live');
    await send('Page.reload');
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send')`, 10000)) < 0) return { ok: false, detail: 'the baked overlay never came back after the refresh' };
    const kept = await waitFor(`getComputedStyle(document.getElementById('target')).color === 'rgb(1, 99, 1)'`, 5000);
    const annotateShown = await evaluate(`!!document.getElementById('ca-session-css')`);
    const dropped = await verb(['apply', '--no-run', '--drop', 'tw-live']);
    const gone = await waitFor(`getComputedStyle(document.getElementById('target')).color === ${JSON.stringify(plain)}`, 5000);
    const sheet = readFileSync(join(sessionDir, 'session.css'), 'utf8');
    return { ok: tweak.code === 0 && landed >= 0 && tweak.out.startsWith('APPLIED ' + pathToFileURL(join(root, 'baked.html')).href + ' view ')
        && !!rule && rule.matched === own.count && sameBox(rule.box, own.box) && rule.values.color === 'rgb(1, 99, 1)'
        && kept >= 0 && annotateSheet.trim() !== '' && annotateShown === false && sheet === annotateSheet
        && dropped.code === 0 && dropped.out.split('\n').includes('tw-live dropped') && gone >= 0,
      detail: `apply ${JSON.stringify(tweak.out + tweak.err)} (exit ${tweak.code}); landed ${landed >= 0}; page holds ${JSON.stringify(own)}; kept over a refresh ${kept >= 0}; annotate sheet empty ${annotateSheet.trim() === ''}, shown on the mockup ${annotateShown}, session.css untouched ${sheet === annotateSheet}; drop ${JSON.stringify(dropped.out + dropped.err)}; gone ${gone >= 0}` };
  });

  // 38. strip then announce: the open baked tab reloads with no sheet on it
  await step(38, 'strip then announce left the open tab with no sheet', async () => {
    const stripped = await verb(['strip', '--file', join(root, 'baked.html')]);
    const announced = await verb(['announce']);
    const clean = await waitFor(`document.readyState === 'complete' && !document.getElementById('ca-strip') && !window.__craftAnnotateInstalled && !!document.getElementById('target')`, 8000);
    const delivered = (() => { try { return JSON.parse(announced.out).delivered; } catch (e) { return null; } })();
    return { ok: stripped.out.trim() === 'STRIPPED 1' && delivered >= 1 && clean >= 0,
      detail: `strip ${JSON.stringify(stripped.out + stripped.err)}; announce ${JSON.stringify(announced.out)}; clean ${clean >= 0}` };
  });

  // 18. an outside site opened at a door takes the sheet, its pins reach Claude tagged EXTERNAL, and the
  // door refuses a request that names it by that outside name
  await step(18, 'an outside site opened at a door took the sheet, its pin arrived EXTERNAL, and a foreign Host was refused', async () => {
    const site = new URL(pageUrl);
    const outside = 'http://external.test:' + site.port;
    const opened = await verb(['open', '--page', outside + '/index.html', '--no-show']);
    const address = (opened.out.split('\n').find(l => l.startsWith('OPEN ')) || '').slice('OPEN '.length);
    if (!/^http:\/\/127\.0\.0\.1:\d+\/index\.html$/.test(address)) return { ok: false, detail: 'open printed ' + JSON.stringify(opened.out + opened.err) };
    const notice = opened.out.split('\n').some(l => l.startsWith('NOTICE This page is outside your project'));
    // The fixture app stands in for one of the user's own, at 127.0.0.1 with a cookie.
    await send('Page.navigate', { url: pageUrl });
    await waitFor(`location.href === ${JSON.stringify(pageUrl)}`, 5000);
    await evaluate(`document.cookie = 'mine=1; path=/'`);
    await send('Page.navigate', { url: address + '#here' });
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send') && window.__renders > 0`, 10000)) < 0) return { ok: false, detail: 'the sheet never came up at ' + address };
    const apart = await evaluate(`/^craft-[0-9a-f]{12}\\.localhost$/.test(location.hostname) && document.cookie === '' && location.hash === '#here'`);
    const pin = await makePin('.name', null, 'outside page pin');
    const returned = await sendPins();
    const added = await waitLine(live, `EXTERNAL ADDED ${pin.ts} `, 8000);
    const doorPort = Number(new URL(address).port);
    const refused = await new Promise(done => {
      const req = httpRequest({ host: '127.0.0.1', port: doorPort, path: '/index.html', headers: { Host: 'external.test:' + doorPort } },
        res => { res.resume(); done(res.statusCode); });
      req.on('error', e => done(String(e)));
      req.end();
    });
    return { ok: notice && apart && returned && !!added && refused === 403,
      detail: `NOTICE printed ${notice}; at its own name with none of the user's cookies ${apart}; SEND RETURNED ${returned}; EXTERNAL ADDED line ${added ? 'seen' : 'missing; saw: ' + live.lines.join(' | ')}; the door asked by its outside name answered ${refused}` };
  });

  // 19-25 run at a door: the app's own pages through the listener, the sheet put on by the door.
  const site = 'http://localhost:' + new URL(pageUrl).port;
  await verb(['clear']);
  const opened = await verb(['begin', '--subject', 'door check', '--page', site + '/index.html', '--no-show']);
  const openLine = opened.out.split('\n').find(l => l.startsWith('OPEN ')) || '';
  const doorUrl = openLine.slice('OPEN '.length);
  const door = doorUrl ? new URL(doorUrl).origin : '';
  const atDoor = async (path, ready) => {
    await send('Page.navigate', { url: door + path });
    return (await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send')${ready ? ' && ' + ready : ''}`, 10000)) >= 0;
  };

  // 19. the resting page at a door
  await step(19, 'a page opened at a door rests with the sheet on, comment mode off, 0 marks, and no request to 127.0.0.1', async () => {
    if (!/^http:\/\/localhost:\d+\/index\.html$/.test(doorUrl)) return { ok: false, detail: 'begin --page printed ' + JSON.stringify(opened.out + opened.err) };
    await send('Network.enable');
    requested.length = 0;
    if (!(await atDoor('/index.html', 'window.__renders > 0'))) return { ok: false, detail: 'the sheet never came up at ' + doorUrl };
    await sleep(QUIET_MS);
    const rest = await evaluate(`({ toggle: document.getElementById('ca-toggle').textContent, readout: document.getElementById('ca-readout').textContent,
      mode: document.body.classList.contains('ca-mode'), origin: location.origin })`);
    const loopback = requested.filter(u => u.includes('127.0.0.1'));
    await send('Network.disable');
    // The snippet removed itself; a framed page of the same door carries no second sheet; the page's
    // stylesheet addresses name the real site, so pin-to-source still finds the file.
    const leftover = await evaluate(`Array.from(document.scripts).some(s => s.textContent.includes('__craftAnnotateBase'))`);
    const framed = await evaluate(`new Promise(done => { const f = document.createElement('iframe'); f.src = '/based.html';
      f.onload = () => setTimeout(() => { const r = { base: f.contentWindow.__craftAnnotateBase || null, strip: !!f.contentDocument.getElementById('ca-strip') };
      f.remove(); done(r); }, 500); document.body.appendChild(f); })`);
    const hrefs = await evaluate(`window.__craftAnnotateProbe([{ page: ${JSON.stringify(site + '/index.html')}, ts: 1, selector: '.name', component: null }])[0].rules.map(r => r.href)`);
    return { ok: rest.toggle === 'COMMENT MODE: OFF' && rest.readout === 'MARKUP - 0 marks' && !rest.mode && rest.origin === door && loopback.length === 0 && requested.length > 0
        && leftover === false && framed.base === null && framed.strip === false && hrefs.length > 0 && hrefs.every(h => h === site + '/app.css'),
      detail: `strip ${JSON.stringify(rest)}; ${requested.length} requests, to 127.0.0.1: ${JSON.stringify(loopback)}; snippet left in the page ${leftover}; framed page ${JSON.stringify(framed)}; probe hrefs ${JSON.stringify(hrefs)}` };
  });

  // 20. a page whose app forbids everything still sends
  await step(20, "SEND from a door page whose app sends a policy of default-src 'none' returned RETURNED", async () => {
    if (!(await atDoor('/policy.html'))) return { ok: false, detail: 'the sheet never came up on the policy page' };
    const pin = await makePin('.name', null, 'policy page pin');
    const returned = await sendPins();
    const stored = (readJson('current.json') || {}).pins || [];
    return { ok: returned && stored.some(p => p.ts === pin.ts && p.page === site + '/policy.html'),
      detail: `RETURNED ${returned}; stored pages ${JSON.stringify(stored.map(p => p.page))}` };
  });

  // 21. a page with a <base href> elsewhere still sends
  await step(21, 'SEND from a door page with a <base href> elsewhere returned RETURNED', async () => {
    if (!(await atDoor('/based.html'))) return { ok: false, detail: 'the sheet never came up on the based page' };
    await makePin('.name', null, 'based page pin');
    const returned = await sendPins();
    return { ok: returned, detail: `RETURNED ${returned}; status ${await evaluate(`document.getElementById('ca-status').textContent`)}` };
  });

  // 22. an API that allows only the app's own address answers the page at the door
  await step(22, "an API on another local port that allows only the app's own address answered the door page", async () => {
    if (!(await atDoor('/index.html', 'window.__renders > 0'))) return { ok: false, detail: 'the sheet never came up' };
    const answer = await evaluate(`fetch('http://localhost:${apiPort}/api/hello').then(r => r.json()).catch(e => ({ error: String(e) }))`);
    // Live updates from that API, on the page and in a frame of the same door, which carries no sheet.
    const live = `(w => Promise.all([
      new Promise(done => { const s = new w.EventSource('http://localhost:${apiPort}/live'); s.onmessage = m => { s.close(); done(m.data); }; s.onerror = () => { s.close(); done('error'); }; }),
      new Promise(done => { const s = new w.WebSocket('ws://localhost:${apiPort}/socket'); s.onmessage = m => { s.close(); done(m.data); }; s.onerror = () => done('error'); })]).then(r => r.join()))`;
    const onPage = await evaluate(live + '(window)');
    const inFrame = await evaluate(`new Promise(done => { const f = document.createElement('iframe'); f.src = '/based.html';
      f.onload = () => ${live}(f.contentWindow).then(r => { f.remove(); done(r); }); document.body.appendChild(f); })`);
    await evaluate(`navigator.sendBeacon('http://localhost:${apiPort}/beacon', 'beacon')`);
    const beacon = await waitFor(`fetch('http://localhost:${apiPort}/api/hello').then(r => r.json()).then(r => r.beacons.includes('beacon'))`, 3000) >= 0;
    // The page's own calls and links aimed at the app's real address come to the door instead: the
    // fixture app sends no allow-origin header, so only a same-address call can read it.
    const own = await evaluate(`fetch(${JSON.stringify(site + '/app.css')}).then(r => r.status).catch(e => String(e))`);
    const xhr = await evaluate(`new Promise(done => { const x = new XMLHttpRequest(); x.open('GET', ${JSON.stringify(site + '/app.css')});
      x.onload = () => done(x.status); x.onerror = () => done('error'); x.send(); })`);
    // An app that writes its own full address as the page's <base>: its short addresses come to the door too.
    const based = await evaluate(`(() => { const b = document.createElement('base'); b.href = ${JSON.stringify(site + '/')}; document.head.prepend(b);
      const x = new XMLHttpRequest(); x.open('GET', 'app.css');
      return Promise.all([fetch('app.css').then(r => r.status).catch(e => String(e)),
        new Promise(done => { x.onload = () => done(x.status); x.onerror = () => done('error'); x.send(); })]).then(r => { b.remove(); return r.join(); }); })()`);
    await evaluate(`(() => { const a = document.createElement('a'); a.id = 'door-link'; a.textContent = 'policy'; a.href = ${JSON.stringify(site + '/policy.html')};
      a.style.cssText = 'position:fixed;left:10px;top:10px;z-index:2147483647;padding:10px;background:#fff'; document.body.appendChild(a); })()`);
    await clickEl('#door-link');
    const followed = await waitFor(`location.origin === ${JSON.stringify(door)} && location.pathname === '/policy.html'`, 5000);
    const landed = await evaluate('location.href').catch(() => '?');
    await atDoor('/index.html', 'window.__renders > 0');
    return { ok: answer && answer.api === 'hello' && answer.origin === site && onPage === 'live,socket' && inFrame === 'live,socket' && beacon && own === 200 && xhr === 200 && based === '200,200' && followed >= 0,
      detail: `API ${JSON.stringify(answer)}; live updates on the page ${onPage}, in a frame ${inFrame}; beacon arrived ${beacon}; fetch to the site ${own}; XMLHttpRequest to the site ${xhr}; both under the app's own <base> ${based}; the link landed at ${landed}` };
  });

  // 39. an app whose service worker opens it from a saved copy, and saves everything else. Six loads,
  // because a browser that installs a new version of the worker does so a load or two later.
  await step(39, 'a page whose service worker saves everything kept the sheet over six loads, showed each change, still framed a page the worker builds, and got its answer for an API on another port', async () => {
    if (!(await atDoor('/worker/'))) return { ok: false, detail: 'the sheet never came up on the first load' };
    const inCharge = await waitFor('!!navigator.serviceWorker.controller', 8000);
    const kept = [true];
    while (kept.length < 6) {
      await send('Page.reload');
      await sleep(500);
      kept.push((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send')`, 5000)) >= 0);
    }
    const shown = [];
    for (const color of ['rgb(200, 0, 0)', 'rgb(0, 150, 0)']) {
      await verb(['apply'], block('worker', `.name { color: ${color}; }`));
      shown.push((await waitFor(`getComputedStyle(document.querySelector('.name')).color === '${color}'`, 3000)) >= 0);
    }
    await verb(['apply', '--drop', 'worker']);
    const frame = page => evaluate(`new Promise(done => { const f = document.createElement('iframe'); f.src = '${page}';
      f.onload = () => done(f.contentDocument.body.innerText.trim()); document.body.appendChild(f); })`);
    const framed = [await frame('built.html'), await frame('framed.html')];
    const api = await evaluate(`fetch('http://localhost:${apiPort}/from-worker').then(r => r.text()).catch(e => String(e))`);
    const alone = await atDoor('/worker/framed.html');
    await atDoor('/index.html', 'window.__renders > 0');
    return { ok: inCharge >= 0 && kept.every(Boolean) && shown.every(Boolean) && framed[0] === 'built by the worker' && framed[1] === 'framed page' && api === 'answered by the worker' && alone,
      detail: `worker in charge ${inCharge >= 0}; sheet on each load ${JSON.stringify(kept)}; each change shown ${JSON.stringify(shown)}; frames read ${JSON.stringify(framed)}; the other port answered ${JSON.stringify(api)}; the framed page opened by itself had the sheet ${alone}` };
  });

  // 40. Firefox runs a module worker's imports before craft's line, and only the line's capture listener
  // puts it ahead of theirs. Chrome orders a worker's listeners by when they were added, so the served
  // script runs here against an element, where Chrome puts capture first as Firefox does in a worker.
  await step(40, "craft's line in a worker script ran ahead of a page-load handler added before it", async () => {
    const script = await new Promise((done, fail) => {
      const req = httpRequest({ host: 'localhost', port: new URL(door).port, path: '/worker/sw.js', headers: { 'Service-Worker': 'script' } }, res => {
        let text = '';
        res.on('data', piece => { text += piece; });
        res.on('end', () => done(text));
      });
      req.on('error', fail);
      req.end();
    });
    const reached = await evaluate(`(() => { const worker = document.createElement('i'); const reached = [];
      worker.addEventListener('fetch', e => reached.push(e.request.destination));
      new Function('self', ${JSON.stringify(script)})(worker);
      for (const destination of ['document', 'image']) {
        const e = new Event('fetch');
        e.request = { destination, url: location.href, method: 'POST' };
        worker.dispatchEvent(e);
      }
      return reached; })()`);
    return { ok: JSON.stringify(reached) === '["image"]', detail: `the handler added first was handed ${JSON.stringify(reached)}` };
  });

  // 23. a listener killed and restarted serves the same address, and unsent pins are still on the page
  await step(23, 'a listener killed and restarted served the same door address, and unsent pins were still on the page', async () => {
    await makePin('.name', null, 'unsent through a restart');
    const pid = Number(readText('listener.pid').trim());
    try { process.kill(pid, 'SIGKILL'); } catch (e) { return { ok: false, detail: 'no listener to kill: ' + e.message }; }
    await until(() => { try { process.kill(pid, 0); return false; } catch (e) { return true; } }, 3000);
    await evaluate(`document.getElementById('ca-status').textContent = ''`);
    await clickEl('#ca-send');
    const down = await waitFor(`document.getElementById('ca-status').textContent === "CAN'T REACH CRAFT - PINS SAVED ON THIS PAGE"`, 5000);
    const ensured = await verb(['ensure']);
    await send('Page.reload');
    const back = await waitFor(`window.__craftAnnotateInstalled === true && !!document.querySelector('.ca-pin[title="unsent through a restart"]')`, 10000);
    const origin = await evaluate('location.origin');
    const returned = back >= 0 && (await sendPins());
    return { ok: down >= 0 && /^REARMED PORT /.test(ensured.out) && !/MOVED/.test(ensured.out) && origin === door && back >= 0 && returned,
      detail: `SEND while down said CAN'T REACH ${down >= 0}; ensure printed ${JSON.stringify(ensured.out)}; origin ${origin} (door ${door}); pin back ${back >= 0}; RETURNED ${returned}` };
  });

  // 24. a cut-short run picked up while its page is open
  await step(24, 'a cut-short run picked up with the page already open showed the saved changes, and the page answered apply', async () => {
    const before = await computed('.name', 'color');
    const applied = await verb(['apply'], block('kept', '.name { color: rgb(1, 99, 1); }'));
    if (!applied.out.startsWith('APPLIED')) return { ok: false, detail: 'apply printed ' + JSON.stringify(applied.out) };
    await evaluate(`window.__beforeCut = true`);
    // The run is cut short: a new begin files it as an open record, and the next begin picks it up.
    await verb(['begin', '--subject', 'after the cut']);
    const records = readdirSync(join(root, '.craft', 'annotations')).filter(name => {
      try { return /^status: open$/m.test(readFileSync(join(root, '.craft', 'annotations', name, 'record.md'), 'utf8')); } catch (e) { return false; }
    });
    const record = records.find(name => readFileSync(join(root, '.craft', 'annotations', name, 'session.css'), 'utf8').includes('annotate-key kept'));
    if (!record) return { ok: false, detail: 'no open record holds the change; records: ' + JSON.stringify(records) };
    const resumed = await verb(['begin', '--subject', 'picked up', '--resume', record]);
    const runNow = (() => { const r = readJson('run.json'); return r ? `${r.start_seq}@${r.started_at}` : null; })();
    const reloaded = await waitFor(`window.__beforeCut !== true && window.__craftAnnotateRun === ${JSON.stringify(runNow)} && getComputedStyle(document.querySelector('.name')).color === 'rgb(1, 99, 1)'`, 10000);
    const again = await verb(['apply'], block('after', '.name { background-color: rgb(250, 250, 200); }'));
    return { ok: resumed.code === 0 && reloaded >= 0 && before !== 'rgb(1, 99, 1)' && again.out.startsWith('APPLIED ' + site + '/index.html'),
      detail: `resume printed ${JSON.stringify(resumed.out)}; page reloaded with the run and the change ${reloaded >= 0}; apply printed ${JSON.stringify(again.out.split('\n')[0])}` };
  });

  // 27. a tab keeps its id over a reload; a tab opened as a copy of it is told apart
  let copy = null;
  const viewNow = () => evaluate(`sessionStorage.getItem('ca-view')`);
  await step(27, 'a tab kept its view over a reload, and a duplicated tab got its own', async () => {
    if (!(await atDoor('/index.html', 'window.__renders > 0'))) return { ok: false, detail: 'the sheet never came up' };
    await sleep(QUIET_MS);
    const first = await viewNow();
    await send('Page.reload');
    await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send') && window.__renders > 0`, 10000);
    // Long enough for the listener to have handed out a new id, had it wrongly taken the reload for a copy.
    await sleep(QUIET_MS);
    const again = await viewNow();
    copy = await openCopy();
    const copied = await withTab(copy, async () => {
      const up = await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send')`, 10000);
      const fresh = await waitFor(`/^[0-9a-f]{32}$/.test(sessionStorage.getItem('ca-view') || '') && sessionStorage.getItem('ca-view') !== ${JSON.stringify(first)}`, 5000);
      return { up: up >= 0, marker: await evaluate(`sessionStorage.getItem('ca-probe-copied')`), view: await evaluate(`sessionStorage.getItem('ca-view')`), fresh: fresh >= 0 };
    });
    await sleep(QUIET_MS);
    const stillFirst = await viewNow();
    return { ok: /^[0-9a-f]{32}$/.test(first || '') && again === first && copied.up && copied.marker === 'yes' && copied.fresh && stillFirst === first,
      detail: `first tab ${first}, after reload ${again}, after the copy opened ${stillFirst}; copy ${JSON.stringify(copied)}` };
  });

  // 28. with two tabs of one page at different widths, the numbers come from the tab that sent the pin,
  // even when the other tab answers first
  await step(28, "two tabs of one page at different widths: apply printed the sending tab's numbers", async () => {
    if (!copy) return { ok: false, detail: 'no second tab' };
    const narrow = 900;
    const sentFrom = await withTab(copy, async () => {
      await send('Emulation.setDeviceMetricsOverride', { width: narrow, height: HEIGHT, deviceScaleFactor: 1, mobile: false });
      await waitFor(`window.innerWidth === ${narrow}`, 3000);
      const pin = await makePin('.name', null, 'narrow tab pin');
      const sent = await sendPins();
      await evaluate(`(() => { const real = window.fetch; window.fetch = (url, opts) => String(url).includes('/applied')
        ? new Promise(done => setTimeout(done, 1500)).then(() => real.call(window, url, opts)) : real.call(window, url, opts); })()`);
      return { pin, sent };
    });
    const out = (await verb(['apply'], block(sentFrom.pin.ts, '.name { color: rgb(9, 99, 9); }'))).out;
    const applied = parseApply(out);
    const rule = applied.rules.find(r => r.selector === '.name');
    const narrowFacts = await withTab(copy, () => pageFacts('.name', ['color']));
    const wideWidth = await evaluate('window.innerWidth');
    await withTab(copy, () => evaluate('window.close()').catch(() => null));
    return { ok: sentFrom.sent && wideWidth !== narrow && !!applied.view && applied.view.w === narrow && equalsPage(rule, narrowFacts)
        && applied.lines.filter(l => l.startsWith('APPLIED ')).length === 1,
      detail: `SEND from the narrow tab ${sentFrom.sent}; apply printed ${JSON.stringify(out)}; narrow tab ${JSON.stringify(narrowFacts)}; wide tab ${wideWidth}px` };
  });

  // 29. style asks the user's own page: its computed value comes back, null for no match, and a selector
  // holding quotes and script text reaches the page only as a selector, so nothing in it runs
  await step(29, "style printed the page's own computed value and null for no match, and a selector holding quotes and script text ran nothing on the page", async () => {
    await evaluate(`window.__styleRan = false`);
    const real = await computed('.name', 'color');
    const got = await verb(['style', '--selector', '.name', '--props', 'color']);
    const missing = await verb(['style', '--selector', '.nothing-here', '--props', 'color']);
    const hostile = `a[title="x"]'); window.__styleRan = true; ('</script><img src=x onerror="window.__styleRan = true">`;
    const bad = await verb(['style', '--selector', hostile, '--props', 'color']);
    await sleep(300);
    const ran = await evaluate('window.__styleRan');
    const images = await evaluate(`document.querySelectorAll('img[src="x"]').length`);
    let parsed = null;
    try { parsed = JSON.parse(got.out); } catch (e) { parsed = null; }
    return { ok: got.code === 0 && !!parsed && parsed.color === real && missing.out.trim() === 'null'
        && bad.code === 0 && bad.out.trim() === 'null' && ran === false && images === 0,
      detail: `page color ${real}; style printed ${JSON.stringify(got.out)} (exit ${got.code}); no match printed ${JSON.stringify(missing.out)}; the hostile selector printed ${JSON.stringify(bad.out)} (exit ${bad.code}), ran ${ran}, images added ${images}` };
  });

  // 25. clear sends the tab back to the app's own address and the door stops answering
  await step(25, "clear returned the tab to the app's own address and the door stopped answering", async () => {
    const cleared = await verb(['clear']);
    const home = await waitFor(`location.origin === ${JSON.stringify(site)} && location.pathname === '/index.html' && document.readyState === 'complete'`, 10000);
    const sheet = await evaluate(`!!document.getElementById('ca-strip')`).catch(() => null);
    let doorAnswers = true;
    try { await fetch(door + '/index.html'); } catch (e) { doorAnswers = false; }
    return { ok: cleared.code === 0 && home >= 0 && sheet === false && !doorAnswers,
      detail: `clear exit ${cleared.code}; tab at ${await evaluate('location.href').catch(() => '?')}; sheet still on ${sheet}; door answers ${doorAnswers}` };
  });

  // 26. a page from a file keeps its address when the run ends; the sheet and its changes leave in place
  await step(26, 'a page opened from a file at a door kept its address when the run ended, and the sheet and its changes left it', async () => {
    const fileUrl = pathToFileURL(join(root, 'site', 'policy.html')).href;
    const begun = await verb(['begin', '--subject', 'file check', '--page', fileUrl, '--no-show']);
    const line = begun.out.split('\n').find(l => l.startsWith('OPEN ')) || '';
    const address = line.slice('OPEN '.length);
    if (!/^http:\/\/127\.0\.0\.1:\d+\//.test(address)) return { ok: false, detail: 'begin --page printed ' + JSON.stringify(begun.out + begun.err) };
    await send('Page.navigate', { url: address });
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send')`, 10000)) < 0) return { ok: false, detail: 'the sheet never came up at ' + address };
    const plain = await computed('.name', 'color');
    const applied = await verb(['apply'], block('filed', '.name { color: rgb(3, 77, 3); }'));
    const styled = await computed('.name', 'color');
    await verb(['clear']);
    const gone = await waitFor(`!document.getElementById('ca-strip') && !document.getElementById('ca-session-css') && getComputedStyle(document.querySelector('.name')).color === ${JSON.stringify(plain)}`, 5000);
    const where = await evaluate('location.href');
    return { ok: applied.out.startsWith('APPLIED file://') && styled === 'rgb(3, 77, 3)' && gone >= 0 && where === address,
      detail: `apply printed ${JSON.stringify(applied.out.split('\n')[0])}; color ${plain} -> ${styled}; sheet and change gone ${gone >= 0}; tab at ${where} (opened ${address})` };
  });

  // 30-36 run at a dial door: the dial page script on the user's own tab, asked through dial.
  const dialVerb = (args, input = '') => verb(['dial', ...args], input);
  const answerOf = r => { try { return JSON.parse(r.out); } catch (e) { return null; } };
  const dialOpened = await verb(['open', '--page', site + '/dial.html', '--flow', 'dial', '--no-show']);
  const dialUrl = (dialOpened.out.split('\n').find(l => l.startsWith('OPEN ')) || '').slice('OPEN '.length);
  const dialUp = async () => (await waitFor(`window.__craftDialInstalled === true && document.readyState === 'complete'`, 10000)) >= 0;
  const panelUp = letter => waitFor(`!!document.getElementById('craft-dial-panel') && document.documentElement.dataset.craftDial === ${JSON.stringify(letter)}`, 5000);
  const candidates = (extra = {}) => JSON.stringify(Object.assign({
    css: 'html[data-craft-dial="a"] .row { gap: 6px; }\nhtml[data-craft-dial="b"] .row { gap: 24px; }\nhtml[data-craft-dial="c"] .row { gap: 32px; }',
    positions: [{ letter: 'a', word: 'current', detail: '6px' }, { letter: 'b', word: 'looser', detail: 'gap-md · 24px' },
      { letter: 'c', word: 'retry button', detail: '32px' }],
    nodes: [{ letter: 'b', into: '.name', html: '<span class="badge-b">B</span>' },
      { letter: 'c', into: '.slot', html: '<button type="button" class="added-c">Retry</button>' }],
    readout: null
  }, extra));

  // 30. a show, a letter clicked in the page, a reload: the letter is still on stage and READ agrees
  await step(30, 'show, click B in the page, reload: B is still on stage and READ agrees', async () => {
    if (!/^http:\/\/localhost:\d+\/dial\.html$/.test(dialUrl)) return { ok: false, detail: 'open printed ' + JSON.stringify(dialOpened.out + dialOpened.err) };
    await send('Page.navigate', { url: dialUrl });
    if (!(await dialUp())) return { ok: false, detail: 'the dial page script never ran at ' + dialUrl };
    const strip = await evaluate(`!!document.getElementById('ca-strip')`);
    const shown = await dialVerb(['--show'], candidates());
    if (shown.code !== 0 || (await panelUp('a')) < 0) return { ok: false, detail: 'show printed ' + JSON.stringify(shown.out + shown.err) };
    await clickText('#craft-dial-panel', 'B');
    const switched = await waitFor(`document.documentElement.dataset.craftDial === 'b'`, 3000);
    await sleep(300);
    await send('Page.reload');
    if (!(await dialUp())) return { ok: false, detail: 'the dial page script never came back after the reload' };
    const kept = await panelUp('b');
    const read = answerOf(await dialVerb(['--read', 'b']));
    const bold = await evaluate(`getComputedStyle(document.querySelector('#craft-dial-panel [data-craft-dial-letter="b"]')).fontWeight`);
    return { ok: strip === false && switched >= 0 && kept >= 0 && !!read && read.active === 'b' && read.readable === true && read.rules.length > 0 && bold === '700',
      detail: `comment strip on the plain dial page ${strip}; B clicked ${switched >= 0}; B after the reload ${kept >= 0}; letter in bold ${bold}; READ ${JSON.stringify(read)}` };
  });

  // 31. measure reads the visible element, never the hidden mobile copy that comes first in the page
  await step(31, 'measure skipped a hidden mobile copy and reported the visible element', async () => {
    const got = answerOf(await dialVerb(['--measure', '.cta', '--props', 'padding-top']));
    const visible = await evaluate(`(() => { const e = document.querySelector('.cta.desktop'); const r = e.getBoundingClientRect();
      return { pad: getComputedStyle(e).paddingTop, x: r.x, y: r.y, w: r.width, h: r.height, first: document.querySelector('.cta').className }; })()`);
    return { ok: !!got && got.found === 1 && got.value === visible.pad && got.values['padding-top'] === visible.pad
        && got.rect.x === visible.x && got.rect.y === visible.y && got.rect.w === visible.w && got.rect.h === visible.h && visible.first === 'cta mobile',
      detail: `measure printed ${JSON.stringify(got)}; the visible copy ${JSON.stringify(visible)}` };
  });

  // 32. a candidate that lost a specificity fight is read back as what the page showed, not what was sent
  await step(32, 'a landed candidate that lost a specificity fight read back what the page showed, not what was sent', async () => {
    const live = await computed('#root .row', 'column-gap');
    const measured = answerOf(await dialVerb(['--measure', '.row', '--props', 'column-gap']));
    const read = answerOf(await dialVerb(['--read', 'b']));
    const rule = read && read.rules.find(r => r.selector === '.row');
    return { ok: live === '10px' && !!measured && measured.value === '10px' && !!rule && /gap: 24px/.test(rule.declarations)
        && !!rule.showed && rule.showed['column-gap'] === '10px',
      detail: `page column-gap ${live}; measure ${JSON.stringify(measured)}; READ rule ${JSON.stringify(rule)}` };
  });

  // 36. READ returns every field the dial-to-story reference acts on
  await step(36, 'every READ field story-from-dial.md names is returned', async () => {
    const reference = readFileSync(join(dirname(channelPy), '..', '..', 'commands', 'references', 'story-from-dial.md'), 'utf8');
    const top = ['readable', 'rules', 'added', 'unlettered', 'strays', 'nested', 'keyframes'];
    const perRule = ['condition', 'applies', 'matched', 'visible', 'showed'];
    const perAdded = ['seen', 'inside'];
    const unnamed = [...top, ...perRule, ...perAdded].filter(f => !reference.includes('`' + f + '`'));
    const read = answerOf(await dialVerb(['--read', 'b']));
    const missing = [];
    if (!read) missing.push('no answer');
    else {
      top.forEach(f => { if (!(f in read)) missing.push(f); });
      const rule = read.rules && read.rules[0];
      perRule.forEach(f => { if (!rule || !(f in rule)) missing.push('rules.' + f); });
      const added = read.added && read.added[0];
      perAdded.forEach(f => { if (!added || !(f in added)) missing.push('added.' + f); });
    }
    return { ok: unnamed.length === 0 && missing.length === 0 && read.added[0].seen === true && read.added[0].inside === 'p',
      detail: `fields the reference does not name ${JSON.stringify(unnamed)}; fields READ left out ${JSON.stringify(missing)}; READ ${JSON.stringify(read)}` };
  });

  // 34. a detail and a readout holding markup are drawn as text, and nothing in them runs
  await step(34, 'a detail holding <img onerror> is drawn as text', async () => {
    await evaluate(`window.__dialRan = false`);
    const hostile = '<img src=x onerror="window.__dialRan = true">';
    const shown = await dialVerb(['--show'], candidates({
      positions: [{ letter: 'a', word: hostile, detail: hostile }, { letter: 'b', word: 'looser', detail: hostile },
        { letter: 'c', word: 'retry button', detail: '32px' }], readout: hostile }));
    await waitFor(`document.getElementById('craft-dial-panel').textContent.includes('onerror')`, 3000);
    await sleep(300);
    const drawn = await evaluate(`({ ran: window.__dialRan, images: document.querySelectorAll('#craft-dial-panel img').length,
      text: document.getElementById('craft-dial-panel').textContent })`);
    const count = drawn.text.split(hostile).length - 1;
    await dialVerb(['--show'], candidates());
    return { ok: shown.code === 0 && drawn.ran === false && drawn.images === 0 && count === 4,
      detail: `show exit ${shown.code}; ran ${drawn.ran}; images in the panel ${drawn.images}; the markup appears as text ${count} times in ${JSON.stringify(drawn.text)}` };
  });

  // 35. with the comment sheet on, a pin made while B is on stage carries candidate B, with no extra step
  await step(35, 'a pin sent on B carries candidate B with no extra step', async () => {
    const sheet = answerOf(await dialVerb(['--comments']));
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-send')`, 5000)) < 0) return { ok: false, detail: 'comments printed ' + JSON.stringify(sheet) };
    await clickText('#craft-dial-panel', 'B');
    await waitFor(`document.documentElement.dataset.craftDial === 'b'`, 3000);
    const modeBefore = await evaluate(`document.body.classList.contains('ca-mode')`);
    const pin = await makePin('.name', null, 'pin on b');
    const returned = await sendPins();
    const stored = ((readJson('current.json') || {}).pins || []).find(p => p.ts === pin.ts);
    return { ok: !!sheet && sheet.comments === true && modeBefore === false && returned && !!stored && stored.candidate === 'B',
      detail: `comments printed ${JSON.stringify(sheet)}; comment mode before the letter click ${modeBefore}; RETURNED ${returned}; stored pin ${JSON.stringify(stored)}` };
  });

  // 33. a real button added by C shows only while C is on stage, survives a re-render, and is gone after the dial clear
  await step(33, 'a real button added by C is seen only on C and is gone after clear', async () => {
    if ((await evaluate(`document.body.classList.contains('ca-mode')`))) await clickEl('#ca-toggle');
    const onC = answerOf(await dialVerb(['--letter', 'c']));
    const seenOnC = await waitFor(`(() => { const b = document.querySelector('.slot .added-c'); return !!b && b.getClientRects().length > 0
      && b.getAttribute('data-craft-dial-injected') === 'c'; })()`, 3000);
    // The app re-renders .slot on a timer: the button is put back after each one.
    const rerendered = await evaluate(`window.__slotRenders`);
    await sleep(700);
    const back = await waitFor(`window.__slotRenders > ${rerendered} && !!document.querySelector('.slot .added-c')`, 3000);
    await dialVerb(['--letter', 'a']);
    const hiddenOnA = await waitFor(`(() => { const b = document.querySelector('.slot .added-c'); return !!b && b.getClientRects().length === 0; })()`, 3000);
    await dialVerb(['--letter', 'c']);
    const cleared = answerOf(await dialVerb(['--clear']));
    const gone = await waitFor(`!document.querySelector('[data-craft-dial-injected]') && !document.getElementById('craft-dial-panel')
      && !document.getElementById('craft-dial-style') && !document.documentElement.dataset.craftDial`, 3000);
    await sleep(700);
    const stillGone = await evaluate(`!document.querySelector('.added-c')`);
    await send('Page.reload');
    await dialUp();
    await sleep(QUIET_MS);
    const plainAfterReload = await evaluate(`!document.getElementById('craft-dial-panel') && !document.querySelector('.added-c')`);
    const empty = await dialVerb(['--read', 'c']);
    // A new dial after the clear starts on its first position, not on the letter this tab had before.
    await dialVerb(['--show'], candidates());
    const freshOnA = await panelUp('a');
    // The dial ends: dial.json goes, the tab returns to the app's own address and the door stops answering.
    const ended = await verb(['clear']);
    const home = await waitFor(`location.origin === ${JSON.stringify(site)} && location.pathname === '/dial.html' && document.readyState === 'complete'`, 10000);
    const panelAtHome = await evaluate(`!!document.getElementById('craft-dial-panel')`).catch(() => null);
    let doorAnswers = true;
    try { await fetch(new URL(dialUrl).origin + '/dial.html'); } catch (e) { doorAnswers = false; }
    return { ok: !!onC && onC.active === 'c' && seenOnC >= 0 && back >= 0 && hiddenOnA >= 0 && !!cleared && cleared.cleared === true && gone >= 0
        && stillGone && plainAfterReload && empty.code === 1 && empty.err.trim() === 'annotate-run: nothing is on the dial' && freshOnA >= 0
        && ended.code === 0 && !existsSync(join(sessionDir, 'dial.json')) && home >= 0 && panelAtHome === false && !doorAnswers,
      detail: `letter c ${JSON.stringify(onC)}; seen on C ${seenOnC >= 0}; back after a re-render ${back >= 0}; hidden on A ${hiddenOnA >= 0}; clear ${JSON.stringify(cleared)}; gone ${gone >= 0}, still gone ${stillGone}; plain after a reload ${plainAfterReload}; READ after clear ${JSON.stringify(empty.err)} (exit ${empty.code}); a new dial started on A ${freshOnA >= 0}; clear exit ${ended.code}, tab at ${await evaluate('location.href').catch(() => '?')}, panel there ${panelAtHome}, door answers ${doorAnswers}` };
  });
} catch (e) {
  verdictError = `step ${current}: ${String(e && e.message || e)}`;
}
finish();

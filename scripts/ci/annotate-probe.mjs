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
const HARD_CAP_MS = 300000;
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
  // A desktop has a mouse: a headless browser on a machine with no input devices would report none.
  '--blink-settings=primaryHoverType=2,availableHoverTypes=2,primaryPointerType=4,availablePointerTypes=4',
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
    if (pending.has(d.id)) { pending.get(d.id).resolve(d); pending.delete(d.id); }
    if (d.method === 'Network.requestWillBeSent') requested.push(d.params.request.url);
  };
  // A tab that closes before it answers never answers, so its open calls fail here instead of hanging the run.
  socket.onclose = () => { for (const p of pending.values()) p.reject(new Error('the tab closed')); pending.clear(); };
  return { socket, call: (method, params = {}) => new Promise((resolve, reject) => {
    if (socket.readyState !== 1) { reject(new Error('the tab closed')); return; }
    const id = ++nextId;
    pending.set(id, { resolve, reject });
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

// The circle and its window, read from the page and operated by real clicks.
const windowOpen = () => evaluate(`(() => { const c = document.querySelector('#ca-strip .ca-card'); return !!c && !c.hidden; })()`);
const openWindow = async () => { if (!(await windowOpen())) await clickEl('#ca-circle'); };
const closeWindow = async () => { if (await windowOpen()) await clickEl('#ca-circle'); };
const commentOn = () => evaluate(`document.body.classList.contains('ca-mode')`);
const setComment = async on => {
  if ((await commentOn()) === on) return;
  await openWindow();
  await clickEl('#ca-toggle');
  await closeWindow();
};
const attr = name => evaluate(`document.getElementById('ca-strip').getAttribute(${JSON.stringify(name)})`);
const sendOff = () => evaluate(`document.getElementById('ca-send').disabled`);
const messageShown = () => evaluate(`(() => { const w = document.querySelector('#ca-strip .ca-cstat'); return w.hidden ? '' : w.innerText; })()`);
const FAILURE = "Couldn't send\nYour pins are saved. Tell Claude, then try again.";
// Drops a pin through the overlay's own controls: comment mode on, a click on the element at
// (dx, dy) from its top-left (or its center), the text typed, Enter to save. Returns the stored pin.
const makePin = async (sel, at, text) => {
  await setComment(true);
  await closeWindow();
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

// Send to Claude through the window's own button. True once the listener confirmed: nothing is left to send, the
// request is over and no failure is named.
const sendPins = async () => {
  await openWindow();
  if (await sendOff()) return false;
  await clickEl('#ca-send');
  const ok = (await waitFor(`document.getElementById('ca-send').disabled && document.getElementById('ca-strip').getAttribute('data-phase') !== 'sending'
    && !document.getElementById('ca-strip').getAttribute('data-note')`, 5000)) >= 0;
  await closeWindow();
  return ok;
};

// Takes a sent pin back through its own box, sends, and returns the line the watch printed for it.
const undoAndSend = async (title, ts, watcher) => {
  await clickEl(`.ca-pin[title="${title}"]`);
  if ((await waitFor(`!!document.querySelector('.ca-box[data-kind="view"]')`, 3000)) < 0) return 'the pin box did not open';
  await clickText('.ca-box', 'Undo');
  if (!(await sendPins())) return 'the send was never confirmed';
  return (await waitLine(watcher, `UNDONE ${ts} `, 8000)) || 'no UNDONE line; the watch saw: ' + watcher.lines.join(' | ');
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
    if (!(await sendPins())) return { ok: false, detail: 'the send was never confirmed' };
    const line = await waitLine(watch, `ADDED ${tsA} `, 8000);
    if (!line) return { ok: false, detail: 'the watch printed no ADDED line for ' + tsA + '; saw: ' + watch.lines.join(' | ') };
    const probes = readJson('probes.json') || {};
    const resolutions = readJson('resolutions.json') || {};
    const mapped = Object.values(resolutions.pins || {}).some(by => by && Object.prototype.hasOwnProperty.call(by, String(tsA)));
    const source = (/ source (".*") send \d+$/.exec(line) || [])[1] || '';
    return { ok: String(tsA) in probes && source.includes('app.css') && mapped,
      detail: `probes.json has ts: ${String(tsA) in probes}; source ${source}; resolutions.json maps ts: ${mapped}` };
  });

  // 3. two quick SENDs give two changes, a resent SEND gives none
  await step(3, 'two quick SENDs gave two changes and with nothing left to send the muted button gave none', async () => {
    const pinB = await makePin('.badge', [4, 4], 'badge needs more contrast');
    tsB = pinB.ts;
    const started = Date.now();
    const sentB = await sendPins();
    const pinC = await makePin('.panel', [4, 4], 'panel feels cramped');
    tsC = pinC.ts;
    const sentC = await sendPins();
    const elapsed = Date.now() - started;
    const gotB = await waitLine(watch, `ADDED ${tsB} `, 8000);
    const gotC = await waitLine(watch, `ADDED ${tsC} `, 8000);
    if (!sentB || !sentC || !gotB || !gotC) return { ok: false, detail: `sent ${sentB}/${sentC}, ADDED ${!!gotB}/${!!gotC}; saw: ${watch.lines.join(' | ')}` };
    await sleep(QUIET_MS);
    const sizeBefore = logSize();
    const linesBefore = watch.lines.length;
    await openWindow();
    const muted = await sendOff();
    await clickEl('#ca-send');
    await closeWindow();
    await sleep(QUIET_MS);
    return { ok: muted && elapsed < 1000 && logSize() === sizeBefore && watch.lines.length === linesBefore,
      detail: `the SENDs took ${elapsed}ms; with nothing left to send the button was muted ${muted}; log ${sizeBefore} -> ${logSize()} bytes after a tap on it; the watch printed ${watch.lines.length - linesBefore} more lines` };
  });

  // 4. a change written while no watch ran arrives on restart through watch --once
  await step(4, 'a change sent while no watch ran arrived when the watch restarted', async () => {
    watch.proc.kill('SIGKILL');
    await until(() => watch.exited !== null, 3000);
    const pinD = await makePin('.card', [330, 4], 'card needs a shadow');
    const tsD = pinD.ts;
    const grew = logSize();
    if (!(await sendPins())) return { ok: false, detail: 'the send was never confirmed' };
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

  // 9. Undo then SEND undoes the change, and leaves the others
  await step(9, 'Undo then SEND undid the change and no other', async () => {
    const badgeColor = await computed('.badge', 'color');
    await clickEl(`.ca-pin[title="make the name red"]`);
    if ((await waitFor(`!!document.querySelector('.ca-box[data-kind="view"]')`, 3000)) < 0) return { ok: false, detail: 'the pin box did not open' };
    await clickText('.ca-box', 'Undo');
    if (!(await sendPins())) return { ok: false, detail: 'the send was never confirmed' };
    const undone = await waitLine(live, `UNDONE ${tsA} `, 10000);
    const sheet = readText('session.css');
    const nameBack = (await waitFor(`getComputedStyle(document.querySelector('.name')).color === ${JSON.stringify(original.name)}`, 5000)) >= 0;
    const survives = sheet.includes(`annotate-key ${tsB} `) && (await computed('.badge', 'color')) === badgeColor;
    if (!undone || sheet.includes(`annotate-key ${tsA} `) || !nameBack || !survives) {
      return { ok: false, detail: `UNDONE line ${undone}; key left sheet ${!sheet.includes(`annotate-key ${tsA} `)}; name color back ${nameBack}; other change survives ${survives}` };
    }
    return true;
  });

  // 10 and 11. a reload is restored by the loader line alone; a stale sent pin drops, an unsent pin stays
  const seeded = (n, text, ts, extra) => Object.assign({ n, text, x: 40 + n * 30, y: 300, selector: '#app', nearText: '', ts,
    page: pageUrl, box: { x: 0, y: 0, width: 10, height: 10 }, component: null }, extra);
  const stale = seeded(1, 'stale sent pin', 4000000000001, { sent: true, sentRun: '0@2000-01-01T00:00:00Z' });
  const unsent = seeded(2, 'unsent pin', 4000000000002, { sent: false });
  const mine = seeded(3, 'sent this run', 4000000000003, { sent: true, sentRun: runId });
  const staleDone = seeded(4, 'finished in another run', 4000000000004, { sent: true, sentRun: '0@2000-01-01T00:00:00Z', done: true });
  await evaluate(`localStorage.setItem(${JSON.stringify(await storeKey())}, ${JSON.stringify(JSON.stringify([stale, unsent, mine, staleDone]))})`);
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

  // 44-69 are the circle and its window: where it rests, what a press does, what the window holds.
  const geometry = () => evaluate(`(() => {
    const box = e => { if (!e || !e.getClientRects().length) return null; const r = e.getBoundingClientRect();
      return { l: r.left, t: r.top, r: r.right, b: r.bottom, w: r.width, h: r.height }; };
    return { W: document.documentElement.clientWidth, H: document.documentElement.clientHeight, circle: box(document.getElementById('ca-circle')),
      card: box(document.querySelector('#ca-strip .ca-card')), pill: box(document.querySelector('#ca-strip .ca-pill')) };
  })()`);
  const near = (a, b) => Math.abs(a - b) <= 1;
  const onPage = () => waitFor(`document.readyState === 'complete' && window.__renders > 0`, 10000);
  const again = async () => { await send('Page.reload'); await onPage(); const r = await loadPage(); await sleep(150); return r; };
  // A page as a first visit finds it: nothing stored for this site.
  const blank = async () => { await evaluate('localStorage.clear(); window.scrollTo(0, 0)'); return again(); };
  const still = async on => send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: on ? 'reduce' : 'no-preference' }] });
  const viewport = async (width, height, phone) => {
    await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: phone });
    await send('Emulation.setTouchEmulationEnabled', { enabled: phone, maxTouchPoints: phone ? 1 : 5 });
    await waitFor(`window.innerWidth === ${width} && window.innerHeight === ${height}`, 3000);
    await sleep(150);
  };
  const desktop = () => viewport(WIDTH, HEIGHT, false);
  const centre = async () => { const g = (await geometry()).circle; return [g.l + g.w / 2, g.t + g.h / 2]; };
  const mouseDrag = async (from, to) => {
    const at = (type, p, held) => send('Input.dispatchMouseEvent', { type, x: p[0], y: p[1], button: 'left', buttons: held, clickCount: 1 });
    await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: from[0], y: from[1] });
    await at('mousePressed', from, 1);
    for (const f of [0.34, 0.67, 1]) await at('mouseMoved', [from[0] + (to[0] - from[0]) * f, from[1] + (to[1] - from[1]) * f], 1);
    await at('mouseReleased', to, 0);
    await sleep(100);
  };
  const touch = (type, p) => send('Input.dispatchTouchEvent', { type, touchPoints: p ? [{ x: p[0], y: p[1] }] : [] });
  const touchDrag = async (from, to) => {
    await touch('touchStart', from);
    for (const f of [0.25, 0.5, 0.75, 1]) await touch('touchMove', [from[0] + (to[0] - from[0]) * f, from[1] + (to[1] - from[1]) * f]);
    await touch('touchEnd');
    await sleep(100);
  };
  const tap = async p => { await touch('touchStart', p); await touch('touchEnd'); await sleep(100); };
  // What a button shows: a hidden count is not part of its words.
  const SHOWN = `(e => Array.from(e.childNodes).filter(n => n.nodeType === 3 || n.getClientRects().length).map(n => n.textContent).join(''))`;
  // What the window shows, top to bottom (side by side reads left to right).
  const inWindow = () => evaluate(`Array.from(document.querySelectorAll('#ca-strip .ca-card :is(.ca-name, .ca-btn)')).filter(e => e.getClientRects().length)
    .map(e => ({ e, r: e.getBoundingClientRect() })).sort((a, b) => a.r.top - b.r.top || a.r.left - b.r.left).map(x => ${SHOWN}(x.e))`);
  const pinsShown = () => evaluate(`Array.from(document.querySelectorAll('.ca-pin')).filter(p => p.getClientRects().length).length`);
  const holdSends = ms => evaluate(`(() => { const real = window.fetch; window.fetch = (url, opts) => { const out = real.call(window, url, opts);
    return String(url).includes('/pins') ? out.then(res => new Promise(done => setTimeout(() => done(res), ${ms}))) : out; }; })()`);
  // A pin on an element outside the part of the page that re-renders, so it can be taken away.
  const extra = (id, css) => evaluate(`(() => { const e = document.createElement('p'); e.id = ${JSON.stringify(id)}; e.textContent = ${JSON.stringify(id)};
    e.style.cssText = ${JSON.stringify(css)}; document.body.appendChild(e); window.__extra = e; })()`);
  const pinBox = async (title, action) => {
    await clickEl(`.ca-pin[title="${title}"]`);
    await clickText('.ca-box', action);
  };

  // The open box: where it is, what it says, and whether its corners and center are its own.
  const boxed = () => evaluate(`(() => { const b = document.querySelector('.ca-box'); if (!b) return null; const r = b.getBoundingClientRect();
    const own = [[r.left + 12, r.top + 12], [r.right - 12, r.top + 12], [r.left + 12, r.bottom - 12], [r.right - 12, r.bottom - 12], [r.left + r.width / 2, r.top + r.height / 2]]
      .every(p => b.contains(document.elementFromPoint(p[0], p[1])));
    const shown = e => e && e.getClientRects().length ? e.textContent : '';
    return { l: r.left, t: r.top, r: r.right, b: r.bottom, w: r.width, h: r.height, own, kind: b.dataset.kind,
      title: shown(b.querySelector('.ca-title')), flag: shown(b.querySelector('.ca-flag')), hint: shown(b.querySelector('.ca-keys')),
      buttons: Array.from(b.querySelectorAll('button')).filter(x => x.getClientRects().length).map(x => x.textContent) }; })()`);
  const overlap = (a, c) => a.l < c.r && a.r > c.l && a.t < c.b && a.b > c.t;
  // An element of the page's own at a given place, outside the part that re-renders.
  const at = (id, css) => extra(id, css + ';margin:0;overflow:hidden;background:#ddd');
  const middle = sel => rectOf(sel).then(r => [r.l + r.w / 2, r.t + r.h / 2]);
  const enter = async (more = {}) => {
    for (const type of ['keyDown', 'keyUp']) await send('Input.dispatchKeyEvent', Object.assign({ type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 }, type === 'keyDown' ? more : {}));
  };
  const typed = () => evaluate(`(() => { const t = document.querySelector('.ca-box textarea'); return t && t.getClientRects().length ? t.value : null; })()`);
  const pinCount = () => storedPins().then(p => p.length);
  const seed = async pins => {
    await evaluate(`localStorage.setItem(${JSON.stringify(await storeKey())}, ${JSON.stringify(JSON.stringify(pins))})`);
    await again();
  };

  await still(true);

  await step(44, 'at 390 wide the circle is 56px, 20px from the right, and the window fits with 20px clear', async () => {
    await viewport(390, 844, true);
    if ((await blank()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    const width = await evaluate('window.innerWidth');
    const rest = await geometry();
    await openWindow();
    const g = await geometry();
    const ok = width === 390 && rest.circle.w === 56 && rest.circle.h === 56 && near(rest.W - rest.circle.r, 20)
      && !!g.card && g.card.l >= 20 && g.card.t >= 20 && g.card.r <= g.W - 20 && g.card.b <= g.H - 20;
    await desktop();
    return { ok, detail: `innerWidth ${width}; circle ${JSON.stringify(rest.circle)} in ${rest.W}; window ${JSON.stringify(g.card)} in ${g.W}x${g.H}` };
  });

  await step(45, 'opening a page shows the circle and no window, also after a reload with the window open', async () => {
    await blank();
    const first = await geometry();
    await openWindow();
    const opened = await geometry();
    await again();
    const after = await geometry();
    return { ok: !!first.circle && !first.card && !!opened.card && !!after.circle && !after.card,
      detail: `on arrival ${JSON.stringify(first)}; opened ${JSON.stringify(opened.card)}; after a reload ${JSON.stringify(after)}` };
  });

  await step(46, 'a drag by mouse and by touch settles at the nearest side, at the height it was left, and is there after a reload and on another route', async () => {
    await blank();
    const route = () => evaluate(`history.pushState(null, '', '#/other'); true`);
    const back = () => evaluate(`history.pushState(null, '', location.pathname); true`);
    await mouseDrag(await centre(), [300, 300]);
    const m = (await geometry()).circle;
    await again();
    const mReload = (await geometry()).circle;
    await route();
    await sleep(150);
    const mRoute = (await geometry()).circle;
    await back();
    await send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 1 });
    await touchDrag(await centre(), [1100, 500]);
    const t = await geometry();
    await again();
    const tReload = (await geometry()).circle;
    await send('Emulation.setTouchEmulationEnabled', { enabled: false });
    const left = r => near(r.l, 20) && near(r.t, 272);
    const right = r => near(t.W - r.r, 20) && near(r.t, 472);
    return { ok: left(m) && left(mReload) && left(mRoute) && right(t.circle) && right(tReload),
      detail: `mouse ${JSON.stringify([m, mReload, mRoute])}; touch ${JSON.stringify([t.circle, tReload])} in ${t.W}` };
  });

  await step(47, 'dropped in each corner, the circle rests 20px from both edges', async () => {
    await blank();
    const { W, H } = await geometry();
    const got = [];
    for (const [x, y, sides] of [[2, 2, 'lt'], [W - 2, 2, 'rt'], [2, H - 2, 'lb'], [W - 2, H - 2, 'rb']]) {
      await mouseDrag(await centre(), [x, y]);
      const c = (await geometry()).circle;
      const gap = { l: c.l, t: c.t, r: W - c.r, b: H - c.b };
      got.push({ sides, ok: near(gap[sides[0]], 20) && near(gap[sides[1]], 20), gap });
    }
    return { ok: got.every(g => g.ok), detail: JSON.stringify(got) };
  });

  await step(48, 'a place saved at 900px tall is still 20px clear at 500px tall; a broken saved place gives the default', async () => {
    await blank();
    await mouseDrag(await centre(), [WIDTH - 2, HEIGHT - 2]);
    await viewport(WIDTH, 500, false);
    const live = await geometry();
    await again();
    const loaded = await geometry();
    await desktop();
    const broken = [];
    for (const saved of ['{not json', '{"desk":{"side":"up","y":"x"}}', 'null']) {
      await evaluate(`localStorage.setItem('ca-spot', ${JSON.stringify(saved)})`);
      await again();
      const g = await geometry();
      broken.push({ right: g.W - g.circle.r, top: g.circle.t, H: g.H });
    }
    return { ok: near(live.H - live.circle.b, 20) && near(loaded.H - loaded.circle.b, 20) && broken.every(b => near(b.right, 20) && near(b.top, 0.66 * b.H)),
      detail: `resized ${JSON.stringify(live.circle)} in ${live.H}; loaded ${JSON.stringify(loaded.circle)}; broken ${JSON.stringify(broken)}` };
  });

  await step(49, 'a 5px move opens the window and a 6px move does not', async () => {
    await blank();
    const from = await centre();
    await mouseDrag(from, [from[0] - 5, from[1]]);
    const five = await windowOpen();
    await closeWindow();
    const at = await centre();
    await mouseDrag(at, [at[0] - 6, at[1]]);
    const six = await windowOpen();
    return { ok: five === true && six === false, detail: `open after 5px ${five}, after 6px ${six}` };
  });

  await step(50, 'a drag over a link in comment mode drops no pin and does not scroll the page', async () => {
    await viewport(390, 844, true);
    await blank();
    await evaluate(`(() => { const a = document.createElement('a'); a.id = 'under'; a.href = '/policy.html'; a.textContent = 'leave';
      a.style.cssText = 'position:fixed;left:0;top:80px;width:100%;height:300px;background:#eee'; document.body.appendChild(a); })()`);
    await setComment(true);
    await touchDrag(await centre(), [60, 150]);
    const got = await evaluate(`({ y: window.scrollY, box: !!document.querySelector('.ca-box'), pins: document.querySelectorAll('.ca-pin').length, path: location.pathname })`);
    const g = await geometry();
    await desktop();
    return { ok: got.y === 0 && !got.box && got.pins === 0 && got.path === '/index.html' && near(g.circle.l, 20),
      detail: `${JSON.stringify(got)}; circle ${JSON.stringify(g.circle)}` };
  });

  await step(51, 'with 1 undo and 2 unsent pins, one of them detached, the window reads Comment, Clear undos 1, Send to Claude 3, the detached pin, Hide pins, Tuck away', async () => {
    await blank();
    await makePin('.lede', null, 'sent then undone');
    if (!(await sendPins())) return { ok: false, detail: 'the send was never confirmed' };
    await pinBox('sent then undone', 'Undo');
    await makePin('.badge', [4, 4], 'still here');
    await extra('leaving', 'position:fixed;left:20px;top:300px;width:200px');
    await makePin('#leaving', [4, 4], 'its element goes');
    await evaluate('window.__extra.remove()');
    await setComment(false);
    await sleep(150);
    await openWindow();
    const read = await inWindow();
    const badge = await evaluate(`document.querySelector('#ca-strip .ca-badge').textContent`);
    const want = ['Craft Annotate', 'Comment', 'Clear undos1', 'Send to Claude3', 'Detached 2: its element goes', 'Hide pins', 'Tuck away'];
    return { ok: JSON.stringify(read) === JSON.stringify(want) && badge === '3', detail: `window ${JSON.stringify(read)}; circle count ${badge}` };
  });

  await step(52, 'with nothing to send, Send is muted and shows no message', async () => {
    await blank();
    await openWindow();
    const got = { off: await sendOff(), note: await attr('data-note'), message: await messageShown(), pill: (await geometry()).pill };
    await closeWindow();
    await makePin('.name', null, 'then nothing again');
    await sendPins();
    await openWindow();
    const after = { off: await sendOff(), note: await attr('data-note'), message: await messageShown() };
    return { ok: got.off && got.note === '' && got.message === '' && !got.pill && after.off && after.note === '' && after.message === '',
      detail: `fresh ${JSON.stringify(got)}; after a send ${JSON.stringify(after)}` };
  });

  await step(53, 'what sits beside the circle is 9px from its ring with Comment off and on', async () => {
    await blank();
    await makePin('.name', null, 'something to send');
    await setComment(false);
    const gaps = async () => {
      await sleep(150);
      const closed = await geometry();
      await openWindow();
      const open = await geometry();
      await closeWindow();
      return [closed.circle.l - closed.pill.r, open.circle.l - open.card.r];
    };
    const off = await gaps();
    await setComment(true);
    const on = await gaps();
    return { ok: off.every(g => near(g, 1 + 9)) && on.every(g => near(g, 7 + 9)), detail: `[beside, window] gaps with Comment off ${JSON.stringify(off)}, on ${JSON.stringify(on)}` };
  });

  await step(54, 'Drop a pin for your first change shows once, turns Comment on, and is gone after a reload', async () => {
    await blank();
    const read = () => evaluate(`(() => { const p = document.querySelector('#ca-strip .ca-pill'); return p.getClientRects().length ? p.innerText.trim() : ''; })()`);
    const first = await read();
    await clickEl('#ca-strip .ca-pill button:not([hidden])');
    const mode = await commentOn();
    const after = await read();
    await again();
    const reloaded = await read();
    return { ok: first === 'Drop a pin for your first change' && mode && after === '' && reloaded === '' && !(await commentOn()),
      detail: `first ${JSON.stringify(first)}; Comment on ${mode}; then ${JSON.stringify(after)}; after a reload ${JSON.stringify(reloaded)}` };
  });

  await step(55, 'Tuck away slides the circle 42px over the edge and one tap brings it back', async () => {
    await blank();
    const got = [];
    for (const side of ['right', 'left']) {
      if (side === 'left') await mouseDrag(await centre(), [100, 500]);
      const before = (await geometry()).circle;
      await openWindow();
      await clickText('#ca-strip', 'Tuck away');
      await sleep(150);
      const g = await geometry();
      const x = side === 'right' ? g.W - 2 : 2;
      const reaches = await evaluate(`document.elementFromPoint(${x}, ${g.circle.t + 28}).id`);
      await click(x, g.circle.t + 28);
      await sleep(150);
      const back = await geometry();
      got.push({ side, moved: g.circle.l - before.l, reaches, back: side === 'right' ? back.W - back.circle.r : back.circle.l, open: await windowOpen() });
    }
    return { ok: got.every(g => near(g.moved, g.side === 'right' ? 42 : -42) && g.reaches === 'ca-circle' && near(g.back, 20) && !g.open), detail: JSON.stringify(got) };
  });

  await step(56, 'Hide pins reads Show pins; turning Comment on brings the pins back', async () => {
    await blank();
    await makePin('.name', null, 'one to hide');
    await setComment(false);
    await openWindow();
    await clickText('#ca-strip', 'Hide pins');
    const hiddenNow = await pinsShown();
    const reads = (await inWindow()).includes('Show pins');
    await clickEl('#ca-toggle');
    const shownNow = await pinsShown();
    const readsAfter = (await inWindow()).includes('Hide pins');
    return { ok: hiddenNow === 0 && reads && shownNow === 1 && readsAfter, detail: `hidden: ${hiddenNow} shown, reads Show pins ${reads}; Comment on: ${shownNow} shown, reads Hide pins ${readsAfter}` };
  });

  await step(57, 'Clear undos brings the pin back and both counts drop', async () => {
    await blank();
    await makePin('.name', null, 'brought back');
    await sendPins();
    await setComment(false);
    await pinBox('brought back', 'Undo');
    await openWindow();
    const before = await inWindow();
    await clickEl('#ca-strip .ca-undo');
    const after = await inWindow();
    const pins = await pinsShown();
    return { ok: before.includes('Clear undos1') && before.includes('Send to Claude1') && after.includes('Send to Claude') && !after.some(t => t.startsWith('Clear undos')) && pins === 1 && (await sendOff()),
      detail: `before ${JSON.stringify(before)}; after ${JSON.stringify(after)}; pins ${pins}` };
  });

  await step(58, 'while a send is out the button reads Sending, and it and Clear undos are muted', async () => {
    await blank();
    await makePin('.name', null, 'undone before the send');
    await sendPins();
    await setComment(false);
    await pinBox('undone before the send', 'Undo');
    await holdSends(2000);
    await openWindow();
    await clickEl('#ca-send');
    const inside = await evaluate(`({ text: ${SHOWN}(document.getElementById('ca-send')), off: document.getElementById('ca-send').disabled, undos: document.querySelector('#ca-strip .ca-undo').disabled })`);
    await closeWindow();
    const beside = await evaluate(`Array.from(document.querySelectorAll('#ca-strip .ca-pill button')).filter(b => b.getClientRects().length).map(b => [${SHOWN}(b), b.disabled])`);
    await waitFor(`document.getElementById('ca-strip').getAttribute('data-phase') !== 'sending'`, 5000);
    return { ok: inside.text === 'Sending' && inside.off && inside.undos && JSON.stringify(beside) === '[["Sending",true]]', detail: `window ${JSON.stringify(inside)}; beside ${JSON.stringify(beside)}` };
  });

  await step(59, 'with the reply held for 3 seconds the circle does not say Sent until it arrives', async () => {
    await blank();
    await makePin('.name', null, 'held');
    await setComment(false);
    await holdSends(3000);
    await openWindow();
    await clickEl('#ca-send');
    const circle = () => evaluate(`[document.getElementById('ca-circle').textContent, document.getElementById('ca-strip').getAttribute('data-phase')]`);
    await sleep(2000);
    const held = await circle();
    await waitFor(`document.getElementById('ca-strip').getAttribute('data-phase') !== 'sending'`, 5000);
    const arrived = await circle();
    return { ok: JSON.stringify(held) === '["C","sending"]' && JSON.stringify(arrived) === '["Sent","work"]', detail: `after 2s ${JSON.stringify(held)}; after the reply ${JSON.stringify(arrived)}` };
  });

  await step(60, 'Send with a comment box open carries the comment being typed', async () => {
    await blank();
    await setComment(true);
    const r = await rectOf('.name');
    await click(r.l + 4, r.t + 4);
    await send('Input.insertText', { text: 'still being typed' });
    await clickEl('#ca-circle');
    await clickEl('#ca-send');
    const got = await until(() => ((readJson('current.json') || {}).pins || []).some(p => p.text === 'still being typed'), 5000);
    return { ok: got, detail: `the listener holds ${JSON.stringify(((readJson('current.json') || {}).pins || []).map(p => p.text))}` };
  });

  await step(61, "removing a pin's element moves it to a Detached row, putting it back returns the pin", async () => {
    await blank();
    await extra('comes-and-goes', 'position:fixed;left:20px;top:300px;width:200px');
    await makePin('#comes-and-goes', [4, 4], 'follows its element');
    await setComment(false);
    await openWindow();
    const read = async () => ({ pins: await pinsShown(), rows: (await inWindow()).filter(t => t.startsWith('Detached')) });
    await evaluate('window.__extra.remove()');
    await sleep(200);
    const gone = await read();
    await clickText('#ca-strip .ca-det', 'Detached 1: follows its element');
    const opened = await evaluate(`(() => { const p = document.querySelector('.ca-box .ca-text'); return p ? p.textContent : null; })()`);
    await evaluate('document.body.appendChild(window.__extra)');
    await sleep(200);
    await openWindow();
    const back = await read();
    return { ok: gone.pins === 0 && gone.rows.length === 1 && opened === 'follows its element' && back.pins === 1 && back.rows.length === 0,
      detail: `removed ${JSON.stringify(gone)}; the row opened ${JSON.stringify(opened)}; put back ${JSON.stringify(back)}` };
  });

  await step(62, '30 detached pins at 390 by 600 leave Send to Claude and Tuck away on screen', async () => {
    await viewport(390, 600, true);
    await blank();
    const many = Array.from({ length: 30 }, (_, i) => seeded(i + 1, i === 0 ? 'w'.repeat(200) : 'detached comment ' + (i + 1), 4000000001000 + i, { selector: '#nothing', sent: false }));
    await evaluate(`localStorage.setItem(${JSON.stringify(await storeKey())}, ${JSON.stringify(JSON.stringify(many))})`);
    await again();
    await openWindow();
    const got = await evaluate(`(() => { const seen = e => { const r = e.getBoundingClientRect(); const hit = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
        return { on: r.left >= 0 && r.top >= 0 && r.right <= innerWidth && r.bottom <= innerHeight && e.contains(hit), r: [r.left, r.top, r.right, r.bottom] }; };
      const list = document.querySelector('#ca-strip .ca-det');
      return { send: seen(document.getElementById('ca-send')), tuck: seen(Array.from(document.querySelectorAll('#ca-strip button')).find(b => b.textContent === 'Tuck away')),
        rows: list.children.length, scrolls: list.scrollHeight > list.clientHeight, wide: list.scrollWidth > list.clientWidth }; })()`);
    await desktop();
    return { ok: got.send.on && got.tuck.on && got.rows === 30 && got.scrolls && !got.wide, detail: JSON.stringify(got) };
  });

  await step(64, 'a box opened at the bottom right of a desktop window is 20px clear and nothing covers it', async () => {
    await blank();
    await mouseDrag(await centre(), [WIDTH - 2, HEIGHT - 2]);
    await setComment(true);
    const { W, H } = await geometry();
    await click(W - 100, H - 40);
    const got = await boxed();
    const circle = (await geometry()).circle;
    for (const type of ['keyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27, nativeVirtualKeyCode: 27 });
    // A real Escape leaves headless Chrome's tab hidden, where no frame is drawn and every mouse move waits five seconds.
    await send('Page.bringToFront');
    const gone = await boxed();
    return { ok: !!got && got.own && got.l >= 20 && got.t >= 20 && got.r <= W - 20 && got.b <= H - 20 && !!circle && !overlap(got, circle) && gone === null,
      detail: `box ${JSON.stringify(got)} in ${W}x${H}; circle while open ${JSON.stringify(circle)}; after Esc ${JSON.stringify(gone)}` };
  });

  await step(65, 'an app that styles button, svg, p, span, textarea and [hidden] leaves the circle 56px and the closed window unseen', async () => {
    await blank();
    await evaluate(`(() => { const s = document.createElement('style'); s.textContent = 'button, svg, p, span, textarea { display: block; position: static; width: 300px; height: 90px; min-height: 100px;'
      + ' padding: 30px; margin: 20px; border: 5px solid red; font-size: 40px; transform: scale(2); } [hidden] { display: block; }'; document.head.appendChild(s); })()`);
    await makePin('.name', null, 'hostile');
    await setComment(false);
    await sleep(150);
    const shut = await geometry();
    await openWindow();
    const open = await geometry();
    const send_ = await rectOf('#ca-send');
    await closeWindow();
    await clickEl('.ca-pin');
    const pinned = await rectOf('.ca-pin');
    const box = await boxed();
    const inside = await evaluate(`Array.from(document.querySelectorAll('.ca-box button')).filter(b => b.getClientRects().length).map(b => b.getBoundingClientRect().height)`);
    return { ok: shut.circle.w === 56 && shut.circle.h === 56 && !shut.card && near(shut.W - shut.circle.r, 20) && open.card.w === 244 && send_.h === 40
        && pinned.w === 44 && pinned.h === 44 && !!box && box.w === 292 && JSON.stringify(inside) === '[40,40,40]',
      detail: `closed ${JSON.stringify(shut)}; open ${JSON.stringify(open.card)}; send ${JSON.stringify(send_)}; pin ${JSON.stringify(pinned)}; box ${JSON.stringify(box)}; its buttons ${JSON.stringify(inside)}` };
  });

  await step(87, 'every button is 40px tall by mouse in a wide window and 44px in a phone-sized one and by touch, its words sit in its middle, and what ends a button lines up', async () => {
    // One line of words: the button's height, how far the words sit from its middle, and the room right of what ends it.
    const grab = () => evaluate(`Array.from(document.querySelectorAll('#ca-strip .ca-btn, .ca-box .ca-btn')).filter(b => b.getClientRects().length).map(b => {
      const r = b.getBoundingClientRect(), words = document.createTreeWalker(b, NodeFilter.SHOW_TEXT).nextNode(), range = document.createRange();
      range.selectNodeContents(words);
      const w = range.getBoundingClientRect(), end = Array.from(b.querySelectorAll('.ca-due, i, svg')).find(e => e.getClientRects().length);
      return { name: words.textContent, h: r.height, off: Math.abs((w.top + w.bottom) / 2 - (r.top + r.bottom) / 2),
        room: end ? r.right - end.getBoundingClientRect().right : null };
    })`);
    const walk = async (width, height) => {
      await viewport(width, height, false);
      await blank();
      const seen = { first: await grab() };
      await makePin('.lede', null, 'sent');
      if (!(await sendPins())) return null;
      await clickEl('.ca-pin[title="sent"]');
      seen.read = await grab();
      await clickText('.ca-box', 'Edit');
      seen.edit = await grab();
      await clickText('.ca-box', 'Cancel');
      if (await boxed()) await clickText('.ca-box', 'Close');
      await pinBox('sent', 'Undo');
      await extra('leaving', 'position:fixed;left:20px;top:300px;width:200px');
      await makePin('#leaving', [4, 4], 'gone');
      await evaluate('window.__extra.remove()');
      await setComment(false);
      await sleep(150);
      seen.beside = await grab();
      await openWindow();
      seen.off = await grab();
      await clickEl('#ca-toggle');
      await openWindow();
      seen.on = await grab();
      return seen;
    };
    const wide = await walk(WIDTH, HEIGHT);
    const phone = await walk(390, 844);
    // A tablet: a wide window, worked by touch.
    await viewport(1024, 768, true);
    await blank();
    const tablet = { first: await grab() };
    await openWindow();
    tablet.off = await grab();
    await desktop();
    if (!wide || !phone) return { ok: false, detail: 'the send was never confirmed' };
    const wrong = [];
    const names = new Set();
    for (const [size, seen] of [[40, wide], [44, phone], [44, tablet]]) {
      for (const [state, list] of Object.entries(seen)) {
        if (!list.length) wrong.push([size, state, 'no buttons']);
        for (const b of list) {
          names.add(b.name);
          const lines = b.name.startsWith('Drop a pin') && b.h > size;
          if ((b.h !== size && !lines) || b.off > 0.5 || (b.room !== null && (Math.abs(b.room - (size - 22) / 2) > 0.5 || b.room !== list.find(x => x.room !== null).room))) wrong.push([size, state, b]);
        }
      }
    }
    const want = ['Comment', 'Send to Claude', 'Clear undos', 'Hide pins', 'Tuck away', 'Undo', 'Edit', 'Close', 'Cancel', 'Save', 'Detached 1: gone', 'Drop a pin for your first change'];
    const missing = want.filter(n => !names.has(n));
    return { ok: !wrong.length && !missing.length, detail: `wrong ${JSON.stringify(wrong)}; not seen ${JSON.stringify(missing)}; seen ${JSON.stringify([...names])}` };
  });

  await still(false);

  await step(66, 'reduced motion leaves no running animation or transition', async () => {
    await blank();
    await setComment(true);
    await openWindow();
    const moving = () => evaluate(`(() => { const mine = document.getAnimations().filter(a => { const t = a.effect && a.effect.target; return t && t.closest('#ca-strip,#ca-sheet'); }).map(a => a.animationName || a.transitionProperty);
      const durations = ['ca-strip', 'ca-circle'].map(id => getComputedStyle(document.getElementById(id)).transitionDuration);
      return { running: mine, durations, glow: getComputedStyle(document.getElementById('ca-sheet'), '::before').animationName }; })()`);
    const moves = await moving();
    await still(true);
    const calm = await moving();
    await still(false);
    return { ok: moves.glow === 'ca-a-glow' && moves.running.includes('ca-a-glow') && calm.glow === 'none' && calm.running.length === 0 && calm.durations.every(d => d === '0s'),
      detail: `with motion ${JSON.stringify(moves)}; reduced ${JSON.stringify(calm)}` };
  });

  await step(68, 'a clear then a second install leaves one circle and one set of handlers', async () => {
    await blank();
    await evaluate(execFileSync('python3', [channelPy, '--print-clear'], { encoding: 'utf8' }));
    const gone = await evaluate(`document.querySelectorAll('#ca-strip, #ca-circle, #ca-sheet').length`);
    await loadPage();
    const count = await evaluate(`['#ca-strip', '#ca-circle', '#ca-sheet'].map(s => document.querySelectorAll(s).length)`);
    await clickEl('#ca-circle');
    const opened = await windowOpen();
    await clickEl('#ca-toggle');
    await click(200, 500);
    const boxes = await evaluate(`[document.querySelectorAll('.ca-box').length, document.querySelectorAll('.ca-pin').length]`);
    return { ok: gone === 0 && JSON.stringify(count) === '[1,1,1]' && opened && JSON.stringify(boxes) === '[1,1]', detail: `left after the clear ${gone}; after the second install ${JSON.stringify(count)}; one tap opened ${opened}; one click made [boxes, pins] ${JSON.stringify(boxes)}` };
  });

  await step(69, 'the overlay requests no font', async () => {
    await send('Network.enable');
    requested.length = 0;
    await blank();
    await makePin('.name', null, 'font check');
    await openWindow();
    await sleep(QUIET_MS);
    const fonts = requested.filter(u => /\.(woff2?|ttf|otf|eot)([?#]|$)|fonts\.(googleapis|gstatic)/i.test(u));
    await send('Network.disable');
    return { ok: requested.length > 0 && fonts.length === 0, detail: `${requested.length} requests; fonts ${JSON.stringify(fonts)}` };
  });

  // 70-79 are the pins and the one comment box, by mouse and by thumb.
  await step(70, 'a pin near each of the four edges at 390 wide opens its box fully on screen and window.scrollY is unchanged', async () => {
    await viewport(390, 844, true);
    await blank();
    await evaluate('window.scrollTo(0, 100)');
    const spots = { top: [195, 8], bottom: [195, 836], left: [4, 420], right: [386, 420] };
    for (const [name, [x, y]] of Object.entries(spots)) await at('edge-' + name, `position:absolute;left:${x - 4}px;top:${100 + y - 4}px;width:8px;height:8px`);
    await setComment(true);
    for (const name of Object.keys(spots)) {
      await evaluate('window.scrollTo(0, 100)');
      await tap(await middle('#edge-' + name));
      await send('Input.insertText', { text: name });
      await clickText('.ca-box', 'Save');
    }
    const got = [];
    await setComment(false);
    await evaluate('window.scrollTo(0, 100)');
    await sleep(150);
    const before = await evaluate('window.scrollY');
    for (const [name, [, y]] of Object.entries(spots)) {
      await tap(await middle(`.ca-pin[title="${name}"]`));
      await sleep(100);
      const box = await boxed();
      const seen = await evaluate('({ y: window.scrollY, wide: document.documentElement.scrollWidth })');
      got.push({ name, box, y: seen.y, wide: seen.wide, on: !!box && box.kind === 'view' && box.own && box.l >= 0 && box.t >= 0 && box.r <= 390 && box.b <= 844,
        beside: !!box && (near(box.t, y + 24) || near(box.b, y - 24)) });
      await clickText('.ca-box', 'Close');
    }
    await desktop();
    return { ok: before === 100 && got.every(g => g.on && g.beside && g.y === before && g.wide === 390), detail: `scrollY before ${before}; ${JSON.stringify(got)}` };
  });

  await step(71, 'with a 300px keyboard the new-comment box and the tapped element are both in the space above it', async () => {
    await viewport(390, 844, true);
    await blank();
    await at('low', 'position:absolute;left:40px;top:700px;width:200px;height:30px');
    await setComment(true);
    await tap(await middle('#low'));
    // Chrome raises no keyboard here: the visual viewport is told it lost 300px, as a phone would tell it.
    await evaluate(`(() => { Object.defineProperty(window.visualViewport, 'height', { configurable: true, get: () => window.innerHeight - 300 });
      window.visualViewport.dispatchEvent(new Event('resize')); })()`);
    await sleep(200);
    const box = await boxed();
    const low = await rectOf('#low');
    const y = await evaluate('window.scrollY');
    await desktop();
    const el = { l: low.l, t: low.t, r: low.l + low.w, b: low.t + low.h };
    return { ok: !!box && box.kind === 'new' && box.own && near(box.t, 20) && box.b <= 544 && el.t >= 0 && el.b <= 544 && !overlap(box, el) && y > 0,
      detail: `box ${JSON.stringify(box)}; element ${JSON.stringify(el)}; scrollY ${y}` };
  });

  await step(72, 'a tap in a fixed bottom bar opens the box in the top half and does not scroll the page', async () => {
    await viewport(390, 844, true);
    await blank();
    await evaluate('window.scrollTo(0, 100)');
    await at('bar', 'position:fixed;left:0;bottom:0;width:100%;height:60px');
    await setComment(true);
    await tap([80, 820]);
    await sleep(200);
    const box = await boxed();
    const y = await evaluate('window.scrollY');
    await desktop();
    return { ok: !!box && box.own && near(box.t, 20) && box.b <= 422 && box.hint === '' && y === 100, detail: `box ${JSON.stringify(box)}; scrollY ${y}` };
  });

  await step(73, 'at 420 wide with a mouse, Enter saves; with touch, Enter makes a new line', async () => {
    await viewport(420, 900, false);
    await blank();
    await setComment(true);
    await click(200, 500);
    await send('Input.insertText', { text: 'one' });
    await enter({ modifiers: 8, text: '\r' });
    const shifted = await typed();
    await enter({ text: '\r' });
    const mouse = { shifted, left: await typed(), pins: await pinCount() };
    await viewport(420, 900, true);
    await blank();
    await setComment(true);
    await tap([200, 500]);
    await send('Input.insertText', { text: 'two' });
    await enter({ text: '\r' });
    const touched = { left: await typed(), pins: await pinCount() };
    await desktop();
    return { ok: mouse.shifted === 'one\n' && mouse.left === null && mouse.pins === 1 && touched.left === 'two\n' && touched.pins === 0,
      detail: `mouse ${JSON.stringify(mouse)}; touch ${JSON.stringify(touched)}` };
  });

  await step(74, 'Enter while composing a Japanese word does not save', async () => {
    await blank();
    await setComment(true);
    await click(200, 500);
    await evaluate(`(() => { window.__composing = []; document.querySelector('.ca-box textarea').addEventListener('keydown', e => window.__composing.push(e.isComposing), true); })()`);
    await send('Input.imeSetComposition', { text: 'にほん', selectionStart: 3, selectionEnd: 3 });
    await enter();
    const during = { composing: await evaluate('window.__composing'), left: await typed(), pins: await pinCount() };
    await send('Input.insertText', { text: '日本' });
    const written = await typed();
    await enter();
    const after = { left: await typed(), texts: (await storedPins()).map(p => p.text) };
    // A composition leaves headless Chrome's tab hidden, where every later mouse move waits five seconds.
    await send('Page.bringToFront');
    return { ok: during.composing[0] === true && during.left === 'にほん' && during.pins === 0 && after.left === null && JSON.stringify(after.texts) === JSON.stringify([written]),
      detail: `during ${JSON.stringify(during)}; after ${JSON.stringify(after)}` };
  });

  await step(75, 'saving keeps Comment on; saving empty text adds no pin', async () => {
    await blank();
    await setComment(true);
    await click(200, 500);
    await clickText('.ca-box', 'Save');
    const empty = { box: await boxed(), pins: await pinCount(), drawn: await pinsShown(), mode: await commentOn() };
    await click(200, 500);
    await send('Input.insertText', { text: 'kept words' });
    await clickText('.ca-box', 'Save');
    const saved = { pins: await pinCount(), mode: await commentOn() };
    await clickEl('.ca-pin');
    await clickText('.ca-box', 'Edit');
    await evaluate(`document.querySelector('.ca-box textarea').value = '   '`);
    await clickText('.ca-box', 'Save');
    const edited = (await storedPins()).map(p => p.text);
    return { ok: empty.box === null && empty.pins === 0 && empty.drawn === 0 && empty.mode && saved.pins === 1 && saved.mode && JSON.stringify(edited) === '["kept words"]',
      detail: `empty ${JSON.stringify(empty)}; saved ${JSON.stringify(saved)}; after an empty edit ${JSON.stringify(edited)}` };
  });

  await step(76, "a sent pin's box says Undo, Edit, Close; Undo closes it and Clear undos reads 1", async () => {
    await blank();
    await makePin('.name', null, 'sent and then taken back');
    if (!(await sendPins())) return { ok: false, detail: 'the send was never confirmed' };
    await clickEl('.ca-pin');
    const box = await boxed();
    await clickText('.ca-box', 'Undo');
    const after = await boxed();
    await openWindow();
    const read = await inWindow();
    return { ok: !!box && box.title === 'Pin 1' && box.flag === 'Sent' && JSON.stringify(box.buttons) === '["Undo","Edit","Close"]' && after === null && read.includes('Clear undos1'),
      detail: `box ${JSON.stringify(box)}; after ${JSON.stringify(after)}; window ${JSON.stringify(read)}` };
  });

  await step(77, "a comment holding <img onerror> shows as typed, in the box, the pin's label and a detached row", async () => {
    await blank();
    const hostile = '<img src=x onerror="window.__ran = true">';
    await at('going', 'position:fixed;left:20px;top:300px;width:200px');
    await makePin('#going', [4, 4], hostile);
    await setComment(false);
    await clickEl('.ca-pin');
    const view = await evaluate(`(() => { const p = document.querySelector('.ca-box .ca-text'); return p ? p.textContent : null; })()`);
    const label = await evaluate(`document.querySelector('.ca-pin').getAttribute('aria-label')`);
    await clickText('.ca-box', 'Close');
    await evaluate('window.__extra.remove()');
    await sleep(200);
    await openWindow();
    const rows = (await inWindow()).filter(t => t.startsWith('Detached'));
    const ran = await evaluate(`({ ran: window.__ran === true, images: document.querySelectorAll('img').length })`);
    return { ok: view === hostile && label === 'Pin 1: ' + hostile && JSON.stringify(rows) === JSON.stringify(['Detached 1: ' + hostile]) && !ran.ran && ran.images === 0,
      detail: `box ${JSON.stringify(view)}; label ${JSON.stringify(label)}; rows ${JSON.stringify(rows)}; ${JSON.stringify(ran)}` };
  });

  await step(78, 'a 5,000-character comment scrolls inside its box and Undo, Edit and Close stay on screen', async () => {
    const long = 'w'.repeat(1000) + ' ' + 'word '.repeat(800);
    const got = [];
    for (const [width, height, phone] of [[390, 600, true], [WIDTH, HEIGHT, false]]) {
      await viewport(width, height, phone);
      await blank();
      await seed([seeded(1, long, 4000000002001, { sent: false })]);
      await clickEl('.ca-pin');
      const box = await boxed();
      const text = await evaluate(`(() => { const p = document.querySelector('.ca-box .ca-text');
        return p ? { tall: p.clientHeight, full: p.scrollHeight, wide: p.scrollWidth > p.clientWidth, chars: p.textContent.length } : null; })()`);
      got.push({ height, box, text, ok: !!box && !!text && box.own && box.l >= 0 && box.t >= 0 && box.r <= width && box.b <= height
        && JSON.stringify(box.buttons) === '["Undo","Edit","Close"]' && text.full > text.tall && text.tall <= 0.3 * height + 1 && !text.wide && text.chars >= 5000 });
    }
    await desktop();
    return { ok: got.every(g => g.ok), detail: JSON.stringify(got) };
  });

  await step(79, 'a done pin shows its number and its check after a reload', async () => {
    await blank();
    await seed([seeded(1, 'finished one', 4000000002002, { sent: true, sentRun: runId, done: true }), seeded(2, 'waiting one', 4000000002003, { sent: true, sentRun: runId })]);
    const pins = await evaluate(`Array.from(document.querySelectorAll('.ca-pin')).map(p => { const mark = p.querySelector('.ca-mark path'); const face = p.querySelector('b');
      return { label: p.getAttribute('aria-label'), ts: p.dataset.ts, number: face ? face.textContent : null, face: face ? face.getBoundingClientRect().width : 0,
        check: mark && mark.getClientRects().length ? mark.getAttribute('d') : null }; })`);
    await clickEl('.ca-pin');
    const box = await boxed();
    const [one, two] = pins;
    return { ok: pins.length === 2 && one.number === '1' && one.check === 'M3 7.5l2.7 2.7L11 4.5' && one.face === 28 && one.ts === '4000000002002'
        && one.label === 'Pin 1, done: finished one' && two.number === '2' && two.check === null && two.label === 'Pin 2, sent: waiting one' && !!box && box.flag === 'Done',
      detail: `pins ${JSON.stringify(pins)}; box ${JSON.stringify(box)}` };
  });

  // 43. a pin answered in chat, with no change on the page, is stored done, and a reload keeps it
  await step(43, 'a pin named with apply --done was stored done, and still was after a reload', async () => {
    if ((await freshPage()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    const pin = await makePin('.name', null, 'only a question');
    if (!(await sendPins())) return { ok: false, detail: 'the send was never confirmed' };
    if (!(await waitLine(live, `ADDED ${pin.ts} `, 8000))) return { ok: false, detail: 'the watch printed no ADDED line' };
    const named = await verb(['apply', '--done', String(pin.ts)]);
    const storedDone = async () => (await storedPins()).some(p => p.ts === pin.ts && p.sent === true && p.done === true);
    const marked = await until(storedDone, 5000);
    await send('Page.reload');
    await waitFor(`document.readyState === 'complete' && window.__renders > 0`, 10000);
    // Read before the overlay is back, so the listener cannot have told this document anything.
    const kept = await storedDone();
    const reloaded = await loadPage();
    await sleep(500);
    const still = await storedDone();
    return { ok: named.out.trim() === `DONE ${pin.ts}` && marked && kept && reloaded === 'LOADED' && still,
      detail: `apply printed ${JSON.stringify(named.out + named.err)}; stored done ${marked}; kept over a reload ${kept}; after the overlay came back ${still}` };
  });

  // 80-86: after a send, what the circle plays. Every change of phase, check and count the page shows is noted as it
  // happens, so nothing depends on when this side looks.
  const NOTE_CIRCLE = `(() => { window.__seen = []; const note = () => { const s = document.getElementById('ca-strip'); if (!s) return;
    const b = s.querySelector('.ca-badge');
    const now = [s.getAttribute('data-phase'), document.getElementById('ca-circle').classList.contains('ca-checked') ? 'check-drawn' : '', b.hidden ? '' : b.textContent,
      document.querySelectorAll('.ca-pin.ca-done').length].join('|');
    if (window.__seen[window.__seen.length - 1] !== now) window.__seen.push(now); };
    new MutationObserver(note).observe(document, { subtree: true, childList: true, attributes: true, characterData: true }); note(); })()`;
  const circleNow = () => evaluate(`(() => { const s = document.getElementById('ca-strip'); const b = s.querySelector('.ca-badge'); const c = document.getElementById('ca-circle');
    return { phase: s.getAttribute('data-phase'), note: s.getAttribute('data-note'), text: c.textContent, badge: b.hidden ? '' : b.textContent,
      done: document.querySelectorAll('.ca-pin.ca-done').length, pins: document.querySelectorAll('.ca-pin').length, open: !s.querySelector('.ca-card').hidden,
      turning: getComputedStyle(s.querySelector('.ca-wait')).animationName }; })()`);
  const allDone = texts => until(async () => { const pins = await storedPins(); return texts.every(t => pins.some(p => p.text === t && p.done === true)); }, 5000);
  const sentPins = async texts => {
    const pins = [];
    for (const [i, text] of texts.entries()) pins.push(await makePin(i ? '.badge' : '.name', i ? [4, 4] : null, text));
    await setComment(false);
    if (!(await sendPins())) throw new Error('the send was never confirmed');
    for (const pin of pins) if (!(await waitLine(live, `ADDED ${pin.ts} `, 8000))) throw new Error('the watch printed no ADDED line for ' + pin.text);
    return pins;
  };

  await step(80, 'a pin answered with apply --done got the same check as one that changed the page', async () => {
    if ((await freshPage()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    const [changed, answered] = await sentPins(['changes the page', 'only a question to answer']);
    await evaluate(NOTE_CIRCLE);
    const applied = (await verb(['apply'], block(changed.ts, '.name { color: rgb(3, 40, 5); }'))).out;
    await verb(['apply', '--done', String(answered.ts)]);
    const ended = await waitFor(`window.__seen.some(x => x.startsWith('check|')) && document.getElementById('ca-strip').getAttribute('data-phase') === ''`, 9000);
    const seen = await evaluate('window.__seen');
    const marks = await evaluate(`Array.from(document.querySelectorAll('.ca-pin')).map(p => [p.getAttribute('aria-label'), p.querySelector('.ca-mark path').getAttribute('d')])`);
    const rest = await circleNow();
    const check = 'M3 7.5l2.7 2.7L11 4.5';
    // The count plays 2, 1, gone, then the closed line, the check and the letter.
    const played = seen.map(x => x.split('|')).filter((x, i, all) => !i || x.join() !== all[i - 1].join()).map(x => x.join('|'));
    const want = ['work||2|0', 'work||1|1', 'full|||2', 'check|check-drawn||2', '|||2'];
    return { ok: applied.startsWith('APPLIED') && ended >= 0 && JSON.stringify(played.slice(-5)) === JSON.stringify(want)
        && JSON.stringify(marks) === JSON.stringify([['Pin 1, done: changes the page', check], ['Pin 2, done: only a question to answer', check]]) && rest.text === 'C' && rest.badge === '',
      detail: `apply ${JSON.stringify(applied.split('\n')[0])}; seen ${JSON.stringify(seen)}; pins ${JSON.stringify(marks)}; circle ${JSON.stringify(rest)}` };
  });

  await step(81, 'a pin whose change matched nothing stayed unchecked and the circle stayed on Sent, then said Nothing back yet once three minutes had passed', async () => {
    if ((await freshPage()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    const [pin] = await sentPins(['a change that misses']);
    const applied = (await verb(['apply'], block(pin.ts, '#nothing-here { color: red; }'))).out;
    // Longer than one pin's turn in the count.
    await sleep(2600);
    const held = await circleNow();
    // The same page, three minutes and more after the last news.
    await evaluate(`localStorage.setItem(${JSON.stringify(await storeKey())}, JSON.stringify(JSON.parse(localStorage.getItem(${JSON.stringify(await storeKey())})).map(p => Object.assign(p, { since: Date.now() - 181000 }))))`);
    await again();
    const late = await circleNow();
    const beside = await evaluate(`(() => { const p = document.querySelector('#ca-strip .ca-pill'); return p.hidden ? '' : p.innerText; })()`);
    const said = await evaluate(`document.querySelector('.ca-said').textContent`);
    const words = 'Nothing back yet. Check on Claude.';
    return { ok: /^FAILED /m.test(applied) && held.phase === 'work' && held.text === 'Sent' && held.done === 0 && held.badge === '1' && held.turning === 'ca-a-turn'
        && late.phase === 'stuck' && late.note === 'stuck' && late.text === 'Sent' && late.turning === 'none' && beside === words && said === words,
      detail: `apply ${JSON.stringify(applied)}; held ${JSON.stringify(held)}; later ${JSON.stringify(late)}; beside ${JSON.stringify(beside)}; said ${JSON.stringify(said)}` };
  });

  await step(82, 'a reload in the middle of a count showed every finished pin checked, circle closed', async () => {
    if ((await freshPage()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    const pins = await sentPins(['first of two', 'second of two']);
    await verb(['apply', '--done', String(pins[0].ts), '--done', String(pins[1].ts)]);
    const saved = await allDone(pins.map(p => p.text));
    const during = await circleNow();
    await again();
    const after = await circleNow();
    await sleep(500);
    const still = await circleNow();
    const resting = x => x.done === 2 && x.phase === '' && x.text === 'C' && x.badge === '' && !x.open;
    return { ok: saved && during.done === 0 && during.badge === '2' && resting(after) && resting(still),
      detail: `saved ${saved}; during ${JSON.stringify(during)}; after the reload ${JSON.stringify(after)}, later ${JSON.stringify(still)}` };
  });

  // 14. a pin under a utility-class section with no id above it stays attached
  await step(14, 'a pin under a utility-class section stayed attached after comment mode off and after a reload', async () => {
    if ((await freshPage()) !== 'LOADED') return { ok: false, detail: 'the loader did not load the overlay' };
    const pin = await makePin('.lede', null, 'utility pin');
    const want = 'html > body > section.md\\:flex.w-1\\/2 > p.lede';
    if (pin.selector !== want) return { ok: false, detail: `the pin selector is ${pin.selector}, expected ${want}` };
    await setComment(false);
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
    await openWindow();
    await clickEl('#ca-send');
    await makePin('.badge', [4, 4], 'saved in flight B');
    // Edit the already-listed pin through its own box while the request is still out.
    await clickEl(`.ca-pin[title="listed before the send"]`);
    if ((await waitFor(`!!document.querySelector('.ca-box[data-kind="view"]')`, 3000)) < 0) return { ok: false, detail: 'the pin box did not open' };
    await clickText('.ca-box', 'Edit');
    if ((await waitFor(`!!document.querySelector('.ca-box[data-kind="edit"] textarea')`, 3000)) < 0) return { ok: false, detail: 'Edit opened no text box' };
    await evaluate(`document.querySelector('.ca-box textarea').select()`);
    await send('Input.insertText', { text: 'edited in flight' });
    await send('Input.dispatchKeyEvent', { type: 'keyDown', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 });
    await send('Input.dispatchKeyEvent', { type: 'keyUp', key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 });
    const edited = await waitFor(`!!document.querySelector('.ca-pin[title="edited in flight"]')`, 3000);
    // Both changes must land before the reply, or the step proves nothing.
    const inFlight = (await attr('data-phase')) === 'sending';
    const returned = await waitFor(`document.getElementById('ca-strip').getAttribute('data-phase') !== 'sending' && !document.getElementById('ca-strip').getAttribute('data-note')`, 8000);
    const stored = await storedPins();
    const a = stored.find(p => p.text === 'in flight A');
    const b = stored.find(p => p.text === 'saved in flight B');
    const e = stored.find(p => p.ts === listed.ts);
    const nodeA = await pinState('in flight A');
    const nodeB = await pinState('saved in flight B');
    const nodeE = await pinState('edited in flight');
    return { ok: returned >= 0 && edited >= 0 && inFlight === true && !!a && a.sent === true && !!nodeA && nodeA.sent && !!b && !b.sent && !!nodeB && !nodeB.sent
        && !!e && e.text === 'edited in flight' && !e.sent && !!nodeE && !nodeE.sent,
      detail: `confirmed ${returned >= 0}; edit saved ${edited >= 0}; both changes landed while the SEND was in flight ${inFlight}; stored A sent ${a && a.sent}, stored B sent ${b && b.sent}, stored edited pin ${JSON.stringify(e ? { text: e.text, sent: e.sent } : null)}; nodes A ${JSON.stringify(nodeA)} B ${JSON.stringify(nodeB)} edited ${JSON.stringify(nodeE)}` };
  });

  // 16. the listener refuses a page that does not hold the session's code
  await step(16, "the listener refused a request without the code, an in-page check was accepted with the page's code and refused with it changed or removed, and the window showed the same failure words for a stale code and for none at all, every pin kept", async () => {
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
    await evaluate(`window.__craftAnnotateCode = 'stale'`);
    await openWindow();
    await clickEl('#ca-send');
    const shown = await waitFor(`document.getElementById('ca-strip').getAttribute('data-note') === 'failed'`, 5000);
    const strip = await messageShown();
    // A page baked before session codes existed: the global is gone, not set to some value.
    await evaluate(`delete window.__craftAnnotateCode`);
    const absent = await evaluate(`!('__craftAnnotateCode' in window)`);
    await clickEl('#ca-send');
    const shownNone = await waitFor(`document.getElementById('ca-strip').getAttribute('data-note') === 'failed' && document.getElementById('ca-strip').getAttribute('data-phase') !== 'sending'`, 5000);
    const stripNone = await messageShown();
    const keptPins = (await storedPins()).map(p => [p.text, p.sent]);
    await evaluate(`window.__craftAnnotateCode = ${JSON.stringify(realCode)}`);
    await closeWindow();
    return { ok: bare.status === 403 && /"forbidden"/.test(bare.body || '') && stamped.status === 200 && realCode === sessionCode()
        && own === 200 && withChanged === 403 && withRemoved === 403
        && shown >= 0 && strip === FAILURE
        && absent && shownNone >= 0 && stripNone === FAILURE && JSON.stringify(keptPins) === '[["refused pin",false]]',
      detail: `without the code ${JSON.stringify(bare)}; with it ${stamped.status}; the in-page check answered ${own} with the page's code, ${withChanged} with it changed, ${withRemoved} with it removed; stale-code SEND showed "${strip}"; with no code at all (global gone ${absent}) SEND showed "${stripNone}"; pins ${JSON.stringify(keptPins)}` };
  });

  // 17. a page file baked by `bake`, opened over file://, holds its stream and its SEND is confirmed
  await step(17, 'a baked page opened over file:// held its stream and its SEND returned', async () => {
    const bakedFile = join(root, 'baked.html');
    writeFileSync(bakedFile, '<!doctype html>\n<html><head><meta charset="utf-8"><title>baked</title></head>\n<body><p id="target" style="margin:40px">baked page</p>\n</body></html>\n');
    const baked = await verb(['bake', '--file', bakedFile]);
    if (baked.code !== 0) return { ok: false, detail: 'bake failed: ' + baked.err };
    await send('Page.navigate', { url: pathToFileURL(bakedFile).href });
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')`, 10000)) < 0) return { ok: false, detail: 'the baked overlay never installed' };
    const held = await until(async () => (await healthClients()) >= 1, 6000);
    const pin = await makePin('#target', null, 'baked page pin');
    const returned = await sendPins();
    const added = await waitLine(live, `ADDED ${pin.ts} `, 8000);
    return { ok: held && returned && !!added && (await evaluate('location.protocol')) === 'file:',
      detail: `stream held ${held}; send confirmed ${returned}; watch ADDED line ${added ? 'seen' : 'missing'}` };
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
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')`, 10000)) < 0) return { ok: false, detail: 'the baked overlay never came back after the refresh' };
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

  // 41. a sent pin undone on a mockup page reaches Claude, with no run on the page
  await step(41, 'undoing a sent pin on a baked page printed UNDONE in the watch', async () => {
    const pin = (await storedPins()).find(p => p.text === 'baked page pin');
    if (!pin) return { ok: false, detail: 'the sent pin was not on the baked page' };
    const line = await undoAndSend(pin.text, pin.ts, live);
    return { ok: line === `UNDONE ${pin.ts} no change on the page`, detail: line };
  });

  const mockupFile = join(root, 'baked.html');
  const mockupUp = async () => {
    const up = (await waitFor(`window.__reloading !== true && window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')`, 10000)) >= 0;
    // An announce reaches only a page whose stream is open.
    return up && until(async () => (await healthClients()) >= 1, 6000);
  };
  const reloading = async fn => { await evaluate('window.__reloading = true'); await fn(); return mockupUp(); };
  const mockupSent = async text => {
    await evaluate('localStorage.clear()');
    await reloading(() => send('Page.reload'));
    const pin = await makePin('#target', null, text);
    await setComment(false);
    if (!(await sendPins())) throw new Error('the send was never confirmed');
    return pin;
  };

  await step(83, 'a new mockup version showed the check then C, the sent pins gone and a pin dropped after Send still there', async () => {
    await mockupSent('for this round');
    await makePin('#target', [2, 2], 'for the next round');
    await setComment(false);
    const script = (await send('Page.addScriptToEvaluateOnNewDocument', { source: NOTE_CIRCLE })).result.identifier;
    const up = await reloading(async () => { await verb(['bake', '--file', mockupFile]); await verb(['announce']); });
    await send('Page.removeScriptToEvaluateOnNewDocument', { identifier: script });
    await waitFor(`document.getElementById('ca-strip').getAttribute('data-phase') === ''`, 4000);
    const phases = (await evaluate('window.__seen')).map(x => x.split('|').slice(0, 2).join('|')).filter((x, i, all) => x !== all[i - 1]);
    const left = await evaluate(`Array.from(document.querySelectorAll('.ca-pin')).map(p => p.title)`);
    const rest = await circleNow();
    return { ok: up && JSON.stringify(phases) === JSON.stringify(['check|check-drawn', '|']) && JSON.stringify(left) === '["for the next round"]' && rest.text === 'C' && rest.badge === '1',
      detail: `page back ${up}; phases ${JSON.stringify(phases)}; pins ${JSON.stringify(left)}; circle ${JSON.stringify(rest)}` };
  });

  await step(84, 'a refresh, an announce of a kept change and a re-bake with --same-version each left the circle on Sent', async () => {
    await mockupSent('waits for the next version');
    const got = [];
    for (const [name, reload] of [['refresh', () => send('Page.reload')], ['announce', () => verb(['announce'])],
      ['same version', async () => { await verb(['bake', '--file', mockupFile, '--same-version']); await verb(['announce']); }]]) {
      const up = await reloading(reload);
      const c = await circleNow();
      got.push([name, up, c.phase, c.text, c.pins, c.badge]);
    }
    const want = ['refresh', 'announce', 'same version'].map(name => [name, true, 'work', 'Sent', 1, '1']);
    return { ok: JSON.stringify(got) === JSON.stringify(want), detail: JSON.stringify(got) };
  });

  await step(85, 'on a mockup page, apply --done without a new version checked the pin', async () => {
    const pin = await mockupSent('answered in chat');
    const named = await verb(['apply', '--done', String(pin.ts)]);
    const checked = await waitFor(`!!document.querySelector('.ca-pin.ca-done .ca-mark')`, 4000);
    const c = await circleNow();
    return { ok: named.out.trim() === `DONE ${pin.ts}` && checked >= 0 && c.pins === 1 && c.done === 1 && c.badge === '',
      detail: `apply ${JSON.stringify(named.out + named.err)}; checked ${checked >= 0}; circle ${JSON.stringify(c)}` };
  });

  await step(86, 'with reduced motion the line did not turn and the phases still passed', async () => {
    await still(true);
    const pin = await mockupSent('with movement off');
    const working = await circleNow();
    const moving = await evaluate(`document.getAnimations().filter(a => a.effect && a.effect.target && a.effect.target.closest('#ca-strip')).length`);
    await evaluate(NOTE_CIRCLE);
    await verb(['apply', '--done', String(pin.ts)]);
    await waitFor(`window.__seen.some(x => x.startsWith('check|')) && document.getElementById('ca-strip').getAttribute('data-phase') === ''`, 6000);
    const phases = (await evaluate('window.__seen')).map(x => x.split('|')[0]).filter((x, i, all) => x !== all[i - 1]);
    await still(false);
    return { ok: working.phase === 'work' && working.turning === 'none' && moving === 0 && JSON.stringify(phases) === JSON.stringify(['work', 'full', 'check', '']),
      detail: `working ${JSON.stringify(working)}; animations ${moving}; phases ${JSON.stringify(phases)}` };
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
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle') && window.__renders > 0`, 10000)) < 0) return { ok: false, detail: 'the sheet never came up at ' + address };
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
      detail: `NOTICE printed ${notice}; at its own name with none of the user's cookies ${apart}; send confirmed ${returned}; EXTERNAL ADDED line ${added ? 'seen' : 'missing; saw: ' + live.lines.join(' | ')}; the door asked by its outside name answered ${refused}` };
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
    return (await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')${ready ? ' && ' + ready : ''}`, 10000)) >= 0;
  };

  // 19. the resting page at a door
  await step(19, 'a page opened at a door rests as the circle alone, comment mode off, no pins, and no request to 127.0.0.1', async () => {
    if (!/^http:\/\/localhost:\d+\/index\.html$/.test(doorUrl)) return { ok: false, detail: 'begin --page printed ' + JSON.stringify(opened.out + opened.err) };
    await send('Network.enable');
    requested.length = 0;
    if (!(await atDoor('/index.html', 'window.__renders > 0'))) return { ok: false, detail: 'the sheet never came up at ' + doorUrl };
    await sleep(QUIET_MS);
    const rest = await evaluate(`({ window: !document.querySelector('#ca-strip .ca-card').hidden, circle: document.getElementById('ca-circle').getClientRects().length,
      pins: document.querySelectorAll('.ca-pin').length, mode: document.body.classList.contains('ca-mode'), origin: location.origin })`);
    const loopback = requested.filter(u => u.includes('127.0.0.1'));
    await send('Network.disable');
    // The snippet removed itself; a framed page of the same door carries no second sheet; the page's
    // stylesheet addresses name the real site, so pin-to-source still finds the file.
    const leftover = await evaluate(`Array.from(document.scripts).some(s => s.textContent.includes('__craftAnnotateBase'))`);
    const framed = await evaluate(`new Promise(done => { const f = document.createElement('iframe'); f.src = '/based.html';
      f.onload = () => setTimeout(() => { const r = { base: f.contentWindow.__craftAnnotateBase || null, strip: !!f.contentDocument.getElementById('ca-strip') };
      f.remove(); done(r); }, 500); document.body.appendChild(f); })`);
    const hrefs = await evaluate(`window.__craftAnnotateProbe([{ page: ${JSON.stringify(site + '/index.html')}, ts: 1, selector: '.name', component: null }])[0].rules.map(r => r.href)`);
    return { ok: !rest.window && rest.circle === 1 && rest.pins === 0 && !rest.mode && rest.origin === door && loopback.length === 0 && requested.length > 0
        && leftover === false && framed.base === null && framed.strip === false && hrefs.length > 0 && hrefs.every(h => h === site + '/app.css'),
      detail: `at rest ${JSON.stringify(rest)}; ${requested.length} requests, to 127.0.0.1: ${JSON.stringify(loopback)}; snippet left in the page ${leftover}; framed page ${JSON.stringify(framed)}; probe hrefs ${JSON.stringify(hrefs)}` };
  });

  // 20. a page whose app forbids everything still sends
  await step(20, "SEND from a door page whose app sends a policy of default-src 'none' was confirmed", async () => {
    if (!(await atDoor('/policy.html'))) return { ok: false, detail: 'the sheet never came up on the policy page' };
    const pin = await makePin('.name', null, 'policy page pin');
    const returned = await sendPins();
    const stored = (readJson('current.json') || {}).pins || [];
    return { ok: returned && stored.some(p => p.ts === pin.ts && p.page === site + '/policy.html'),
      detail: `send confirmed ${returned}; stored pages ${JSON.stringify(stored.map(p => p.page))}` };
  });

  // 21. a page with a <base href> elsewhere still sends
  await step(21, 'SEND from a door page with a <base href> elsewhere was confirmed', async () => {
    if (!(await atDoor('/based.html'))) return { ok: false, detail: 'the sheet never came up on the based page' };
    await makePin('.name', null, 'based page pin');
    const returned = await sendPins();
    return { ok: returned, detail: `send confirmed ${returned}; message ${JSON.stringify(await messageShown())}` };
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
      kept.push((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')`, 5000)) >= 0);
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
  await step(23, 'a stopped listener showed the failure words and kept every pin, and restarted it served the same door address with the unsent pin still on the page', async () => {
    await makePin('.name', null, 'unsent through a restart');
    const pid = Number(readText('listener.pid').trim());
    try { process.kill(pid, 'SIGKILL'); } catch (e) { return { ok: false, detail: 'no listener to kill: ' + e.message }; }
    await until(() => { try { process.kill(pid, 0); return false; } catch (e) { return true; } }, 3000);
    await openWindow();
    await clickEl('#ca-send');
    await waitFor(`document.getElementById('ca-strip').getAttribute('data-note') === 'failed'`, 5000);
    const down = (await messageShown()) === FAILURE && (await storedPins()).some(p => p.text === 'unsent through a restart' && !p.sent);
    const ensured = await verb(['ensure']);
    await send('Page.reload');
    const back = await waitFor(`window.__craftAnnotateInstalled === true && !!document.querySelector('.ca-pin[title="unsent through a restart"]')`, 10000);
    const origin = await evaluate('location.origin');
    const returned = back >= 0 && (await sendPins());
    return { ok: down && /^REARMED PORT /.test(ensured.out) && !/MOVED/.test(ensured.out) && origin === door && back >= 0 && returned,
      detail: `SEND while down showed the failure words ${down}; ensure printed ${JSON.stringify(ensured.out)}; origin ${origin} (door ${door}); pin back ${back >= 0}; send confirmed ${returned}` };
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
    await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle') && window.__renders > 0`, 10000);
    // Long enough for the listener to have handed out a new id, had it wrongly taken the reload for a copy.
    await sleep(QUIET_MS);
    const again = await viewNow();
    copy = await openCopy();
    const copied = await withTab(copy, async () => {
      const up = await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')`, 10000);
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
      // The circle slides to its place in the narrower window; it is pressed once it has arrived.
      await sleep(500);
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
    // Headless Chrome leaves this tab hidden, where no frame is drawn and every mouse move waits five seconds.
    await send('Page.bringToFront');
    return { ok: sentFrom.sent && wideWidth !== narrow && !!applied.view && applied.view.w === narrow && equalsPage(rule, narrowFacts)
        && applied.lines.filter(l => l.startsWith('APPLIED ')).length === 1,
      detail: `SEND from the narrow tab ${sentFrom.sent}; apply printed ${JSON.stringify(out)}; narrow tab ${JSON.stringify(narrowFacts)}; wide tab ${wideWidth}px` };
  });

  // 63. a fifth tab of one browser takes the oldest tab's stream
  await step(63, 'a fifth tab shows Too many tabs open. Reload to use this one. on the tab it cut off', async () => {
    const shade = await computed('.name', 'color');
    const others = [];
    for (let i = 0; i < 4; i++) others.push(await openCopy());
    const cut = await waitFor(`document.getElementById('ca-strip').getAttribute('data-note') === 'paused'`, 8000);
    await openWindow();
    const last = await withTab(others[3], () => attr('data-note'));
    for (const other of others) await withTab(other, () => evaluate('window.close()').catch(() => null));
    await send('Page.bringToFront');
    await openWindow();
    const words = await messageShown();
    // This tab's stream was cut: load it again for the steps after. The page puts the run's changes back
    // a moment after it loads, so wait for the applied color too.
    await send('Page.reload');
    const restored = await waitFor(`document.readyState === 'complete' && window.__craftAnnotateInstalled === true
      && getComputedStyle(document.querySelector('.name')).color === ${JSON.stringify(shade)}`, 10000);
    return { ok: restored >= 0 && cut >= 0 && words === 'Too many tabs open. Reload to use this one.' && last === '', detail: `cut off ${cut >= 0}; the window reads ${JSON.stringify(words)}; the newest tab's note ${JSON.stringify(last)}; ${shade} back after the reload ${restored >= 0}` };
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
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')`, 10000)) < 0) return { ok: false, detail: 'the sheet never came up at ' + address };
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
    if ((await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')`, 5000)) < 0) return { ok: false, detail: 'comments printed ' + JSON.stringify(sheet) };
    await clickText('#craft-dial-panel', 'B');
    await waitFor(`document.documentElement.dataset.craftDial === 'b'`, 3000);
    const modeBefore = await evaluate(`document.body.classList.contains('ca-mode')`);
    const pin = await makePin('.name', null, 'pin on b');
    const returned = await sendPins();
    const stored = ((readJson('current.json') || {}).pins || []).find(p => p.ts === pin.ts);
    return { ok: !!sheet && sheet.comments === true && modeBefore === false && returned && !!stored && stored.candidate === 'B',
      detail: `comments printed ${JSON.stringify(sheet)}; comment mode before the letter click ${modeBefore}; send confirmed ${returned}; stored pin ${JSON.stringify(stored)}` };
  });

  // 67. craft's own browser draws none of it, and dial's reading of the page leaves it out
  await step(67, "craft's hidden copy shows no overlay, and dial still tells the overlay from the page", async () => {
    const count = async sel => (answerOf(await dialVerb(['--measure', sel, '--props', 'color'])) || {}).found;
    const found = { circle: await count('#ca-circle'), buttons: await count('#ca-strip button'), lines: await count('p'), shown: await evaluate(`document.getElementById('ca-circle').getClientRects().length`) };
    await evaluate(`sessionStorage.setItem('ca-look', '1')`);
    await send('Page.reload');
    await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle')`, 10000);
    const hiddenCopy = await evaluate(`Array.from(document.querySelectorAll('#ca-strip, #ca-circle, #ca-sheet, .ca-pin')).filter(e => e.getClientRects().length).length`);
    await evaluate(`sessionStorage.removeItem('ca-look')`);
    await send('Page.reload');
    await waitFor(`window.__craftAnnotateInstalled === true && !!document.getElementById('ca-circle') && window.__craftDialInstalled === true`, 10000);
    return { ok: found.circle === 0 && found.buttons === 0 && found.lines === 1 && found.shown === 1 && hiddenCopy === 0,
      detail: `dial found ${JSON.stringify(found)}; drawn in the hidden copy ${hiddenCopy}` };
  });

  // 42. the same on a dial page, watched as the dial flow watches
  await step(42, 'undoing a sent pin on a dial page printed UNDONE in the watch', async () => {
    const pin = (await storedPins()).find(p => p.text === 'pin on b');
    if (!pin) return { ok: false, detail: 'the sent pin was not on the dial page' };
    const line = await undoAndSend(pin.text, pin.ts, startWatch(['--no-run']));
    return { ok: line === `UNDONE ${pin.ts} no change on the page`, detail: line };
  });

  // 33. a real button added by C shows only while C is on stage, survives a re-render, and is gone after the dial clear
  await step(33, 'a real button added by C is seen only on C and is gone after clear', async () => {
    await setComment(false);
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

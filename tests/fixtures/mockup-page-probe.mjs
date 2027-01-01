// mockup-page-probe.mjs - write small mockups, put Craft's bar on them the way
// the bake does (and the answers the way a page is made), drive them in headless Chrome, and print one line per check:
//   ok <tab> test name <tab> check
//   bad <tab> test name <tab> check <tab> expected ... got ...
//
// Usage: node mockup-page-probe.mjs <chrome-binary> <work-dir> <bar-file> <comment-sheet-script> <answers-file> <stripped-mockup>
//
// No packages: Chrome is driven over its DevTools protocol with node's built-in
// WebSocket, and clicks and keys are real input events, not synthetic ones.

import { spawn } from 'node:child_process';
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const [chromeBin, workDir, barFile, sheetFile, answersFile, strippedFile] = process.argv.slice(2);
if (!chromeBin || !workDir || !barFile || !sheetFile || !answersFile || !strippedFile) {
  console.error('usage: node mockup-page-probe.mjs <chrome-binary> <work-dir> <bar-file> <comment-sheet-script> <answers-file> <stripped-mockup>');
  process.exit(2);
}
const BAR = existsSync(barFile) ? readFileSync(barFile, 'utf8') : '';
const ANSWERS = existsSync(answersFile) ? readFileSync(answersFile, 'utf8') : '';
const sleep = ms => new Promise(r => setTimeout(r, ms));
const HARD_CAP_MS = 240000;

// --- Chrome -----------------------------------------------------------------
const profile = join(workDir, 'chrome-profile');
const chrome = spawn(chromeBin, [
  '--headless=new', '--disable-gpu', '--no-sandbox', '--no-first-run',
  '--use-mock-keychain', '--hide-scrollbars',
  '--remote-debugging-port=0', '--user-data-dir=' + profile, 'about:blank'
], { stdio: 'ignore', detached: true });
const stopChrome = async () => {
  if (!chrome.pid) return;
  const gone = chrome.exitCode !== null || chrome.signalCode !== null
    ? Promise.resolve()
    : new Promise(resolve => chrome.once('exit', resolve));
  try { process.kill(-chrome.pid, 'SIGKILL'); } catch (e) { chrome.kill('SIGKILL'); }
  await Promise.race([gone, sleep(5000)]);
};
// Chrome runs in a group of its own, so an interrupted run has to take it down itself.
for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) process.once(signal, () => stopChrome().then(() => process.exit(1)));
const die = async message => {
  console.log(['bad', 'the probe', 'runs', message].join('\t'));
  await stopChrome();
  process.exit(1);
};
chrome.on('error', e => die('chrome did not start: ' + e.message));
setTimeout(() => die('exceeded ' + HARD_CAP_MS + 'ms'), HARD_CAP_MS).unref();

const portFile = join(profile, 'DevToolsActivePort');
let port = null;
for (let i = 0; i < 300 && !port; i++) {
  if (existsSync(portFile)) port = readFileSync(portFile, 'utf8').split('\n')[0].trim() || null;
  if (!port) await sleep(100);
}
if (!port) await die('chrome never opened its debugging port');
let target = null;
for (let i = 0; i < 50 && !target; i++) {
  try {
    const list = await (await fetch('http://127.0.0.1:' + port + '/json')).json();
    target = list.find(t => t.type === 'page') || null;
  } catch (e) { /* not listening yet */ }
  if (!target) await sleep(100);
}
if (!target) await die('no page target in chrome');
const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; })
  .catch(() => die('could not attach to the page'));
let nextId = 0;
const pending = new Map();
let requests = [];
let errors = [];
ws.onmessage = m => {
  const d = JSON.parse(m.data);
  if (pending.has(d.id)) { pending.get(d.id)(d); pending.delete(d.id); return; }
  if (d.method === 'Network.requestWillBeSent') requests.push(d.params.request.url);
  if (d.method === 'Runtime.exceptionThrown') errors.push(d.params.exceptionDetails.exception?.description || d.params.exceptionDetails.text);
};
const send = (method, params = {}) => new Promise(resolve => {
  const id = ++nextId;
  pending.set(id, resolve);
  ws.send(JSON.stringify({ id, method, params }));
});
const ev = async expr => {
  const r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true });
  if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description || r.result.exceptionDetails.text);
  return r.result?.result?.value;
};
await send('Page.enable');
await send('Runtime.enable');
await send('Network.enable');

// --- pages ------------------------------------------------------------------
const settle = () => sleep(250);
// Waits for a step's own state rather than a fixed time; gives up quietly, so the check says what it saw.
const until = async ready => {
  for (let i = 0; i < 200; i++) {
    try { if (await ready()) return; } catch (e) { /* not there yet */ }
    await sleep(50);
  }
};
const loaded = async () => {
  for (let i = 0; i < 100; i++) {
    try { if (await ev('document.readyState === "complete"')) break; } catch (e) { /* between pages */ }
    await sleep(50);
  }
  await settle();
};
const size = (width, height) => send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });
let fileNo = 0;
const page = (body, { head = '', bodyAttrs = '' } = {}) =>
  '<!doctype html>\n<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
  '<style>body{margin:0;font:16px/1.4 system-ui,sans-serif}</style>' + head + '</head>\n<body ' + bodyAttrs + '>\n' + body + '\n</body></html>\n';
// The bar goes right before the closing body tag, where the bake puts it.
const withBar = (html, copies = 1) => {
  const at = html.lastIndexOf('</body>');
  return html.slice(0, at) + BAR.repeat(copies) + html.slice(at);
};
const open = async (html, { width = 1280, height = 800, bar = 1, name } = {}) => {
  const file = join(workDir, name || 'mockup-' + (++fileNo) + '.html');
  writeFileSync(file, bar ? withBar(html, bar) : html);
  await size(width, height);
  errors = [];
  await send('Page.navigate', { url: 'about:blank' });
  requests = [];
  await send('Page.navigate', { url: pathToFileURL(file).href });
  await loaded();
  return file;
};

// --- reading the page -------------------------------------------------------
const SHADOW = 'document.getElementById("craft-bar-host")?.shadowRoot';
const tabs = () => ev(`(() => { const r = ${SHADOW}; return r ? [...r.querySelectorAll('[role=tab]')].map(t => t.getAttribute('aria-label') || t.textContent.trim()) : []; })()`);
const selected = () => ev(`(() => { const r = ${SHADOW}; return r ? [...r.querySelectorAll('[role=tab][aria-selected=true]')].map(t => t.dataset.v).join() : ''; })()`);
const rect = selector => ev(`(() => { const e = document.querySelector(${JSON.stringify(selector)}); if (!e) return null; const b = e.getBoundingClientRect(); return { top: Math.round(b.top), bottom: Math.round(b.bottom), height: Math.round(b.height), width: Math.round(b.width) }; })()`);
const top = async selector => (await rect(selector))?.top;
const shown = selector => ev(`(() => { const e = document.querySelector(${JSON.stringify(selector)}); return !!e && e.checkVisibility({ visibilityProperty: true }); })()`);
const mouse = async (x, y) => {
  for (const type of ['mousePressed', 'mouseReleased']) await send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 });
};
const tab = async v => {
  const at = await ev(`(() => { const t = ${SHADOW}?.querySelector('[data-v="${v}"]'); if (!t) return null; const b = t.getBoundingClientRect(); return { x: b.left + b.width / 2, y: b.top + b.height / 2 }; })()`);
  if (!at) throw new Error('no tab ' + v);
  await mouse(at.x, at.y);
  await settle();
};
const KEYS = { ArrowRight: 39, ArrowLeft: 37, Home: 36, End: 35, Tab: 9, a: 65, b: 66, ' ': 32, Enter: 13, c: 67, Delete: 46 };
const key = async k => {
  const text = k === 'Enter' ? '\r' : k.length === 1 ? k : undefined;
  await send('Input.dispatchKeyEvent', { type: 'keyDown', key: k, windowsVirtualKeyCode: KEYS[k], text });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', key: k, windowsVirtualKeyCode: KEYS[k] });
  await sleep(100);
};
const scrollTo = async y => { await ev(`window.scrollTo(0, ${y})`); await settle(); };

// --- checks -----------------------------------------------------------------
let current = '';
const check = (what, expected, actual) => {
  const want = JSON.stringify(expected);
  const got = JSON.stringify(actual === undefined ? null : actual);
  console.log(want === got ? ['ok', current, what].join('\t') : ['bad', current, what, ('expected ' + want + ' got ' + got).replace(/[\t\n]/g, ' ').slice(0, 400)].join('\t'));
};
const test = async (name, run) => {
  current = name;
  try {
    await run();
    check('the page throws nothing', [], errors.slice(0, 3));
  } catch (e) {
    console.log(['bad', name, 'runs', String(e && e.message || e).replace(/[\t\n]/g, ' ').slice(0, 400)].join('\t'));
  }
};

// --- mockups ----------------------------------------------------------------
const option = (letter, name, inner, attrs = '') =>
  '<div id="option-' + letter + '"' + (name === null ? '' : ' data-name="' + name + '"') + (letter === 'a' ? '' : ' hidden') + ' ' + attrs + '>' + inner + '</div>';
const three = (inner = l => '<p>Option ' + l + '</p>', names = ['Plain', 'Pile', 'Line']) =>
  ['a', 'b', 'c'].map((l, i) => option(l, names[i], inner(l))).join('\n');
const tall = '<div style="height:2000px"></div>';

// ----------------------------------------------------------------------------
await test("a design's own top bar sits right under Craft's", async () => {
  const head = '<style>.fx{position:fixed;top:0;left:0;right:0;height:50px;background:#ccc}.st{position:sticky;top:0;height:40px;background:#ddd}.sub{position:fixed;top:50px;left:0;right:0;height:30px}</style>';
  await open(page(
    option('a', 'Plain', '<div class="fx" id="fx">fixed</div><div class="sub" id="sub">under it</div>' + tall) +
    option('b', 'Pile', '<div class="st" id="st">sticky</div>' + tall) +
    option('c', 'Line', '<div id="late"></div>' + tall) +
    '<script>document.addEventListener("craft-option", e => { const l = document.getElementById("late"); if (e.detail === "c" && !l.firstChild) { setTimeout(() => { l.innerHTML = \'<div class="fx" id="drawn">drawn when shown</div>\'; }, 30); } });</script>', { head }));
  check('the room Craft takes is 64px', 64, (await rect('#craft-bar-host'))?.height);
  check('a fixed bar starts at 64', 64, await top('#fx'));
  check('a second bar pinned under the first moves with it', 114, await top('#sub'));
  await scrollTo(600);
  check('the fixed bar is still at 64 after scrolling', 64, await top('#fx'));
  check("Craft's bar is still at 0", 0, await top('#craft-bar-host'));
  await scrollTo(0);
  await tab('b');
  check('a sticky bar starts at 64', 64, await top('#st'));
  await scrollTo(700);
  check('the sticky bar stays at 64 while scrolling', 64, await top('#st'));
  await scrollTo(0);
  await tab('c');
  check('a bar drawn when its option is shown sits at 64', 64, await top('#drawn'));
  await scrollTo(500);
  check('the drawn bar is still at 64 after scrolling', 64, await top('#drawn'));
});

await test("a bar pinned inside a scrolling panel doesn't move", async () => {
  const head = '<style>.panel{height:300px;overflow:auto;margin-top:100px}.st{position:sticky;top:0;height:30px;background:#ccc}</style>';
  const panel = '<div class="panel" id="panel"><div class="st" id="st">pinned in the panel</div>' + tall + '</div>' + tall;
  await open(page(option('a', 'Plain', panel) + option('b', 'Pile', 'b'), { head }));
  check('the panel starts under the bar', 164, await top('#panel'));
  check('its pinned bar is at the top of the panel', 164, await top('#st'));
  await ev('document.getElementById("panel").scrollTop = 500');
  await settle();
  check('and stays there while the panel scrolls', 164, await top('#st'));
});

await test('a bar pinned to the bottom stays at the bottom', async () => {
  const head = '<style>.foot{position:fixed;left:0;right:0;bottom:0;height:60px;background:#ccc}.sheet{position:fixed;left:0;right:0;bottom:0;height:96vh}</style>';
  const body = option('a', 'Plain', '<div class="foot" id="foot">foot</div>' + tall) + option('b', 'Pile', '<div class="sheet" id="sheet">tall sheet</div>');
  for (const [width, height] of [[1280, 800], [390, 844]]) {
    await open(page(body, { head }), { width, height });
    check('its foot is at the window foot at ' + width, [height - 60, height], [await top('#foot'), (await rect('#foot')).bottom]);
    await scrollTo(400);
    check('still there after scrolling at ' + width, height - 60, await top('#foot'));
  }
  await tab('b');
  check('a tall sheet on the bottom edge keeps to it, and stops under the bar', [64, 844], [await top('#sheet'), (await rect('#sheet')).bottom]);
});

await test('each tab shows its option and only that', async () => {
  const head = '<style>#option-a,#option-b,#option-c{display:grid;min-height:100px}</style>';
  const visible = async () => [await shown('#option-a'), await shown('#option-b'), await shown('#option-c')];
  await open(page(three(), { head }));
  check('a tab for each option, by name', ['A, Plain', 'B, Pile', 'C, Line'], await tabs());
  check('the first shows at the start', [true, false, false], await visible());
  check('and its tab is selected', 'a', await selected());
  await tab('b');
  check('B shows alone', [false, true, false], await visible());
  check('B is selected', 'b', await selected());
  await tab('c');
  check('C shows alone', [false, false, true], await visible());
  await tab('a');
  check('A shows alone again', [true, false, false], await visible());
  check('the hidden ones carry hidden', [false, true, true], await ev('[...document.querySelectorAll("[id^=option-]")].map(e => e.hidden)'));
  await open(page(option('a', null, 'one') + option('b', null, 'two'), { head }));
  check('two options, no names: the letters alone', ['A', 'B'], await tabs());
  const byClass = '<style>.option{display:none}.option.on{display:block}</style>';
  await open(page('<div id="option-a" class="option on">a</div><div id="option-b" class="option">b</div>', { head: byClass }));
  await tab('b');
  check('an older mockup that hides by a class of its own still switches', [false, true], [await shown('#option-a'), await shown('#option-b')]);
  await tab('a');
  check('and switches back', [true, false], [await shown('#option-a'), await shown('#option-b')]);
});

await test('a script that draws on craft-option draws the option shown at the start', async () => {
  const script = '<script>window.seen = []; const draw = e => { window.seen.push(e.detail); const box = document.getElementById("option-" + e.detail); if (box) box.textContent = "drawn " + e.detail; };' +
    'document.addEventListener("craft-option", draw);' +
    'window.late = []; document.addEventListener("DOMContentLoaded", () => document.addEventListener("craft-option", e => window.late.push(e.detail)));</script>';
  await open(page(three(() => '') + script));
  check('one event at the start, for A', ['a'], await ev('window.seen'));
  check('a listener added when the page is ready hears it too', ['a'], await ev('window.late'));
  check('A is drawn', 'drawn a', await ev('document.getElementById("option-a").textContent'));
  const address = await ev('location.href');
  await tab('b');
  check('one more for B', ['a', 'b'], await ev('window.seen'));
  check('B is drawn', 'drawn b', await ev('document.getElementById("option-b").textContent'));
  await tab('b');
  check('pressing the tab already showing sends nothing', ['a', 'b'], await ev('window.seen'));
  check('the address never changes', address, await ev('location.href'));
});

const bare = () => ev(`({ host: !!document.getElementById('craft-bar-host'), room: getComputedStyle(document.documentElement).borderTopWidth })`);
const listener = '<script>window.seen = []; document.addEventListener("craft-option", e => window.seen.push(e.detail));</script>';

await test('stacked options, one option and no container draw no bar in the live flow', async () => {
  const cases = {
    'three stacked': '<div id="option-a">a</div><div id="option-b">b</div><div id="option-c">c</div>',
    'one option': '<div id="option-a">a</div>',
    'no container': '<main>the mockup</main>'
  };
  for (const [what, body] of Object.entries(cases)) {
    await open(page(body + listener + '<header id="head" style="position:fixed;top:0">x</header>'));
    check(what + ': no bar and no room taken', { host: false, room: '0px' }, await bare());
    check(what + ': a pinned header stays at the top', 0, await top('#head'));
    check(what + ': a script still hears what is showing', ['mockup'], await ev('window.seen'));
  }
  await open(page(three()));
  check('while page-scale options do get one', true, (await bare()).host);
});

const answers = '<div id="craft-answer" data-title="T" data-round="1"><div>answer here</div></div>';

await test('with answers on the page, Your answer is a tab and hides everything else', async () => {
  const head = '<style>body{overflow:hidden;display:grid;height:100%}html{height:100%}</style>';
  await open(page(three(() => tall) + '<header id="head">design header</header>' + listener + answers, { head: '<style>#head{position:fixed;top:0}</style>' }));
  check('the options and then Your answer', ['A, Plain', 'B, Pile', 'C, Line', 'Your answer'], await tabs());
  check('the answer part is hidden on an option', false, await shown('#craft-answer'));
  await tab('b');
  await scrollTo(500);
  await tab('answer');
  check('it shows on Your answer', true, await shown('#craft-answer'));
  check('the options and the header are hidden', [false, false], [await shown('#option-b'), await shown('#head')]);
  check('it starts under the bar', 64, await top('#craft-answer'));
  await tab('b');
  check('the mockup comes back where it was left', 500, await ev('Math.round(window.scrollY)'));
  await ev('document.dispatchEvent(new CustomEvent("craft-show", { detail: "c" }))');
  await settle();
  check('craft-show switches from outside', ['c', true], [await selected(), await shown('#option-c')]);
  await ev('document.dispatchEvent(new CustomEvent("craft-show", { detail: "answer" }))');
  await settle();
  check('and to the answers', 'answer', await selected());
  check('each switch was told', ['a', 'b', 'answer', 'b', 'c', 'answer'], await ev('window.seen'));
  const stacked = ['a', 'b', 'c'].map(l => '<div id="option-' + l + '" style="height:900px">' + l + '</div>').join('');
  await open(page(stacked + listener + answers, { head }));
  check('stacked options: the mockup and Your answer', ['The mockup', 'Your answer'], await tabs());
  check('a page that cannot scroll in its design still has the answers tab', true, await ev('!!document.getElementById("craft-bar-host")'));
  await open(page(stacked + listener + answers));
  await tab('answer');
  await ev('document.dispatchEvent(new CustomEvent("craft-show", { detail: "b" }))');
  await settle();
  check('asking for B shows the mockup and scrolls B under the bar', ['mockup', 64], [await selected(), await top('#option-b')]);
});

// A switcher a mockup drew for itself: a pinned grey strip, and a script that shows one option.
const oldScript = '<script>window.ran = []; const show = v => { window.ran.push(v); document.querySelectorAll("[id^=option-]").forEach(o => { o.hidden = o.id !== "option-" + v; }); };' +
  'document.querySelectorAll("[data-v]").forEach(b => b.addEventListener("click", () => show(b.dataset.v)));</script>';
const toolbarCss = '<style>body{padding-top:44px}.tools{position:fixed;top:0;left:0;right:0;height:44px;background:#888;display:flex;gap:4px}</style>';
const unnamed = () => ['a', 'b', 'c'].map(l => option(l, null, '<div>' + l + '</div>')).join('');

await test('a mockup with its own switcher shows one bar', async () => {
  const forms = {
    'A Name': l => l + ' Name' + l,
    'A. Name': l => l + '. Name' + l,
    'A \u00b7 Name': l => l + ' \u00b7 Name' + l,
    '<b>A</b>Name': l => '<b>' + l + '</b>Name' + l,
    'the bare letter': l => l
  };
  for (const [form, words] of Object.entries(forms)) {
    const strip = '<div class="tools" id="tools">' + ['A', 'B', 'C'].map(l => '<button data-v="' + l.toLowerCase() + '">' + words(l) + '</button>').join('') + '</div>';
    await open(page(strip + unnamed() + oldScript, { head: toolbarCss }));
    const named = form !== 'the bare letter';
    check(form + ': the bar takes the names', named ? ['A, NameA', 'B, NameB', 'C, NameC'] : ['A', 'B', 'C'], await tabs());
    check(form + ': and writes them on the options', named ? ['NameA', 'NameB', 'NameC'] : [null, null, null], await ev('[...document.querySelectorAll("[id^=option-]")].map(e => e.getAttribute("data-name"))'));
    check(form + ': the old strip is hidden', false, await shown('#tools'));
    check(form + ': no empty band under the bar', 64, await top('#option-a'));
    await tab('b');
    check(form + ': the old script runs on a switch', 'b', await ev('window.ran[window.ran.length - 1]'));
    check(form + ': B shows, right under the bar', [true, 64], [await shown('#option-b'), await top('#option-b')]);
  }
  const abc = '<button data-v="a">A</button><button data-v="b">B</button><button data-v="c">C</button>';
  // Room held by a pinned stage instead of body padding, and a control that is not a tab.
  const stage = '<style>.tools{position:fixed;top:0;left:0;right:0;height:44px}#stage{position:fixed;top:44px;left:0;right:0;bottom:0}</style>';
  await open(page('<div class="tools" id="tools">' + abc + '<button id="replay">Replay</button></div><div id="stage">' + unnamed() + '</div>' + oldScript, { head: stage }));
  check('other controls stay, right under the bar', [true, 64], [await shown('#replay'), await top('#tools')]);
  check('the old tabs do not', false, await shown('.tools [data-v="a"]'));
  check('what the strip held room for starts right under the strip', [108, 800], [await top('#stage'), (await rect('#stage')).bottom]);
  await open(page('<div class="tools" id="tools">' + abc + '</div><div id="stage">' + unnamed() + '</div>' + oldScript, { head: stage }));
  check('a strip that goes entirely leaves its stage right under the bar', 64, await top('#stage'));
  // A strip that sits in the page's flow holds no room once it is gone.
  await open(page('<nav id="tools">' + abc + '</nav>' + unnamed() + oldScript));
  check('a strip in the flow: the option starts under the bar', 64, await top('#option-a'));
  const links = '<ul id="tools"><li><a href="#a" data-v="a">A</a></li><li><a href="#b" data-v="b">B</a></li><li><a href="#c" data-v="c">C</a></li></ul>';
  await open(page(links + unnamed() + oldScript));
  const address = await ev('location.href');
  await tab('b');
  check('tabs that are links: the script runs', 'b', await ev('window.ran[window.ran.length - 1]'));
  check('and the address never changes', address, await ev('location.href'));
});

await test('words starting with A, B and C inside a design are left alone', async () => {
  const inside = '<div id="inside"><button>A Basic</button><button>B Plus</button><button>C Max</button></div>';
  const nav = '<nav><a id="about">About</a><a id="blog">Blog</a><a id="contact">Contact</a></nav>';
  const apart = '<div><button id="one">A day pass</button></div><section><div><p><button id="two">B side</button></p></div></section><footer><a id="three">C major</a></footer>';
  const lower = '<div><button id="x">a little</button><button id="y">b more</button><button id="z">c you</button></div>';
  await open(page(nav + apart + lower + option('a', null, inside) + option('b', null, 'b') + option('c', null, 'c')));
  check('the bar is there, with letters alone', ['A', 'B', 'C'], await tabs());
  const all = ['#about', '#blog', '#contact', '#one', '#two', '#three', '#x', '#y', '#z', '#inside button'];
  const visible = [];
  for (const s of all) visible.push(await shown(s));
  check('every one of them still shows', all.map(() => true), visible);
  check('no name was taken from them', [null, null, null], await ev('[...document.querySelectorAll("[id^=option-]")].map(e => e.getAttribute("data-name"))'));
});

await test('a reload stays on B; new names start on A', async () => {
  const reload = async () => { await send('Page.reload'); await sleep(100); await loaded(); };
  const file = await open(page(three()), { name: 'reload.html' });
  await tab('b');
  await reload();
  check('the reload is on B', ['b', true], [await selected(), await shown('#option-b')]);
  writeFileSync(file, withBar(page(three(l => '<p>new ' + l + '</p>', ['Other', 'Names', 'Now']))));
  await reload();
  check('a round with other names starts on A', ['a', true], [await selected(), await shown('#option-a')]);
  const blocked = await send('Page.addScriptToEvaluateOnNewDocument', { source: 'Object.defineProperty(window, "sessionStorage", { get() { throw new DOMException("blocked", "SecurityError"); } });' });
  try {
    await open(page(three()), { name: 'blocked.html' });
    await tab('b');
    await reload();
    check('with storage blocked it starts on A', ['a', true], [await selected(), await shown('#option-a')]);
  } finally {
    await send('Page.removeScriptToEvaluateOnNewDocument', { identifier: blocked.result.identifier });
  }
});

const long = 'The pile with every note kept on it and then a few more word';
const row = () => ev(`(() => { const r = ${SHADOW}; const bar = r.querySelector('.bar'); const all = [...r.querySelectorAll('[role=tab]')];
  const inside = (c, p) => { const a = c.getBoundingClientRect(), b = p.getBoundingClientRect(); return a.left >= b.left - 0.5 && a.right <= b.right + 0.5; };
  return {
    barHeight: Math.round(bar.getBoundingClientRect().height),
    overflow: bar.scrollWidth > bar.clientWidth,
    rows: new Set(all.map(t => Math.round(t.getBoundingClientRect().top + t.getBoundingClientRect().height / 2 + (t.getAttribute('aria-selected') === 'true' || t.dataset.v === 'answer' ? 1 : 0)))).size <= 2,
    offScreen: all.filter(t => { const b = t.getBoundingClientRect(); return b.left < 0 || b.right > innerWidth + 0.5; }).map(t => t.dataset.v),
    cut: all.flatMap(t => [...t.querySelectorAll('b, span:not(.nm)')].filter(e => e.scrollWidth > e.clientWidth + 1 || !inside(e, t)).map(() => t.dataset.v)),
    small: all.filter(t => t.offsetHeight < 44 || t.offsetWidth < 44).map(t => t.dataset.v)
  }; })()`);
const whole = { barHeight: 64, overflow: false, rows: true, offScreen: [], cut: [], small: [] };

await test('one row, nothing cut but the name, at 360, 390, 599, 600 and 1280', async () => {
  check('the name is 60 characters', 60, long.length);
  for (const width of [360, 390, 599, 600, 1280]) {
    await open(page(three(undefined, ['Plain footer', long, 'One line']) + answers), { width, height: 800 });
    check(width + ' on A', whole, await row());
    await tab('b');
    check(width + ' on the long name', whole, await row());
    await tab('answer');
    check(width + ' on Your answer', whole, await row());
  }
  for (const width of [360, 600, 700]) {
    await open(page(three(undefined, [long, long, long]) + answers), { width, height: 800 });
    check(width + ' with three long names', whole, await row());
  }
  await open(page(three(undefined, ['Plain footer', long, 'One line'])), { width: 390, height: 800 });
  check('on a phone only the showing option is named', ['', 'none', 'none'], await ev(`[...${SHADOW}.querySelectorAll('.nm')].map(n => getComputedStyle(n).display === 'none' ? 'none' : '')`));
});

const looks = () => ev(`(() => { const host = document.getElementById('craft-bar-host'); const r = host.shadowRoot;
  const read = (e, keys) => { const s = getComputedStyle(e); return keys.map(k => s.getPropertyValue(k)); };
  const keys = ['background-color', 'color', 'font-size', 'font-family', 'letter-spacing', 'text-transform', 'margin-top', 'padding-left', 'border-top-width', 'opacity', 'visibility', 'display'];
  return { host: read(host, ['display', 'position', 'visibility', 'opacity']), height: host.getBoundingClientRect().height,
    parts: [...r.querySelectorAll('.bar, [role=tab], b, .nm')].map(e => read(e, keys).concat(e.getBoundingClientRect().width)) }; })()`);

await test('a hostile mockup changes nothing on the bar', async () => {
  await open(page(three()));
  const clean = await looks();
  const hostile = '<style>button{background:red !important}*{letter-spacing:9px !important;text-transform:uppercase !important;margin:7px !important}' +
    'div{opacity:.2 !important;visibility:hidden !important;display:inline !important;position:static !important;border:3px solid red !important}' +
    ':root{--ink:red;--wall:red;--display:cursive;--space-2:40px}html{font-size:40px}b,span{color:lime !important;font:700 30px cursive !important}</style>';
  await open(page(three(), { head: hostile }));
  check('every part looks as it does on a plain mockup', clean, await looks());
  check('the bar is 64px', 64, (await looks()).height);
});

await test('arrow keys move between tabs and reach no mockup shortcut', async () => {
  const keys = '<script>window.heard = []; ["keydown","keyup","keypress"].forEach(t => { document.addEventListener(t, e => window.heard.push("d:" + e.key)); window.addEventListener(t, e => window.heard.push("w:" + e.key)); document.addEventListener(t, e => window.heard.push("c:" + e.key), true); });</script>';
  await open(page('<button id="inpage">in the mockup</button>' + three() + keys + answers));
  await key('Tab');
  check('the first Tab on the page reaches the bar', 'a', await ev(`${SHADOW}.activeElement?.dataset.v ?? null`));
  // That Tab was pressed in the page, before focus got to the bar.
  await ev('window.heard = []');
  await ev(`${SHADOW}.querySelector('[data-v="a"]').focus()`);
  const at = async k => { await key(k); return selected(); };
  check('right goes to B', 'b', await at('ArrowRight'));
  check('left goes back', 'a', await at('ArrowLeft'));
  check('left from the first wraps to Your answer', 'answer', await at('ArrowLeft'));
  check('Home goes to the first', 'a', await at('Home'));
  check('End goes to the last', 'answer', await at('End'));
  await key('Home');
  await key('a');
  await key(' ');
  check('focus follows, with a ring', ['a', 'solid'], await ev(`(() => { const e = ${SHADOW}.activeElement; return [e.dataset.v, getComputedStyle(e).outlineStyle]; })()`));
  check('the mockup heard nothing', [], await ev('window.heard'));
  await key('Tab');
  check('one tab stop for the options: Tab leaves the row', null, await ev(`${SHADOW}.activeElement ? ${SHADOW}.activeElement.dataset.v : null`));
});

await test('the page makes no request', async () => {
  const file = await open(page(three()), { name: 'quiet.html' });
  await tab('b');
  check('only the file itself is loaded', [pathToFileURL(file).href], requests.filter(u => !u.startsWith('data:')));
  check('and the letters are in', 'loaded', await ev('(async () => { await document.fonts.ready; return [...document.fonts].find(f => f.family.includes("craft-bar-letters"))?.status; })()'));
});

await test('a second copy of the bar does nothing, and the bar leaves no names behind', async () => {
  const names = () => ev('Object.getOwnPropertyNames(window).sort()');
  await open(page(three()), { bar: 0 });
  const before = await names();
  await open(page(three()), { bar: 2 });
  check('one bar, one style', [1, 1], await ev('[document.querySelectorAll("#craft-bar-host").length, document.querySelectorAll("#craft-bar-style").length]'));
  check('the same names on the window as without it', before, await names());
  check('what it adds is named craft-bar-', ['craft-bar-host', 'craft-bar-style'], await ev('[...document.querySelectorAll("[id^=craft-]")].map(e => e.id).filter(i => i !== "craft-bar").sort()'));
});

await test("the comment sheet's own elements are not moved, and the bar stacks below them", async () => {
  const sheet = '<div id="ca-sheet" style="position:fixed;top:0;left:0;width:10px;height:10px"></div><div data-craft-annotate-injected class="x" style="position:fixed;top:4px"></div>';
  await open(page(three() + sheet));
  check('they stay where the sheet put them', [0, 4], [await top('#ca-sheet'), await top('.x')]);
  check('the bar is under 2147482990', true, await ev('Number(getComputedStyle(document.getElementById("craft-bar-host")).zIndex) < 2147482990'));
});

await test('options that fill the window end at its foot', async () => {
  const fixed = '<style>html,body{height:100%;overflow:hidden}#option-a,#option-b{position:fixed;inset:0}</style>';
  await open(page(option('a', 'Plain', 'a') + option('b', 'Pile', 'b'), { head: fixed }));
  check('pinned options start under the bar', [64, 800], [await top('#option-a'), (await rect('#option-a')).bottom]);
  for (const tallness of ['100vh', '100%']) {
    const flow = '<style>html,body{height:100%;overflow:hidden}#option-a,#option-b{height:' + tallness + ';display:flex;flex-direction:column;justify-content:flex-end}</style>';
    await open(page(option('a', 'Plain', '<div id="foot">its own foot</div>') + option('b', 'Pile', 'b'), { head: flow }));
    check(tallness + ' tall: its foot is in the window', [64, 800], [await top('#option-a'), (await rect('#foot')).bottom]);
  }
  const absolute = '<style>.h{position:absolute;top:0;left:0;height:30px}</style>';
  await open(page(option('a', 'Plain', '<div class="h" id="h">placed from the page top</div>') + option('b', 'Pile', 'b'), { head: absolute }));
  check('something placed from the top of the page starts under the bar too', 64, await top('#h'));
  const filled = '<style>html,body{height:100%;overflow:hidden}#option-a,#option-b{position:absolute;inset:0}</style>';
  await open(page(option('a', 'Plain', 'a') + option('b', 'Pile', 'b'), { head: filled }));
  check('options placed to fill the page run from the bar to the foot', [64, 800], [await top('#option-a'), (await rect('#option-a')).bottom]);
});

// The comment sheet as a bake leaves it, pointed at a port nothing listens on.
const SHEET = '<script id="ca-overlay">\nwindow.__craftAnnotatePort = 1;\nwindow.__craftAnnotateBaked = true;\nwindow.__craftAnnotateCode = "x";\n' +
  'window.__craftAnnotateVersion = "0123456789abcdef";\nwindow.__craftAnnotateThrough = 0;\n' + readFileSync(sheetFile, 'utf8') + '</script>\n';
const commentAt = async (x, y) => {
  await ev('document.body.classList.contains("ca-mode") || document.getElementById("ca-toggle").click()');
  await mouse(x, y);
  await settle();
  const at = await ev('(() => { const p = document.querySelector(".ca-pin.ca-draft"); if (!p) return null; const b = p.getBoundingClientRect(); return [Math.round(b.left + b.width / 2), Math.round(b.top + b.height / 2)]; })()');
  await key('Escape');
  await settle();
  return at;
};

await test('with the real comment sheet, a pin lands where the tap was', async () => {
  const body = withBar(page(three(() => '<div style="height:2000px">tall</div>')));
  const at = body.lastIndexOf('</body>');
  await open(body.slice(0, at) + SHEET + body.slice(at), { bar: 0 });
  check('on the first screen', [300, 300], await commentAt(300, 300));
  await scrollTo(700);
  check('after scrolling', [400, 350], await commentAt(400, 350));
  await scrollTo(0);
  await tab('b');
  check('on the second option', [500, 420], await commentAt(500, 420));
});

await test("what a design places from the page's edges lands as it does without the bar", async () => {
  const head = '<style>.low{position:absolute;left:0;bottom:0;width:80px;height:20px}.mid{position:absolute;left:100px;top:300px}</style>';
  const html = page('<div class="low" id="low">foot</div><div class="mid" id="mid">mid</div>' + option('a', 'Plain', tall) + option('b', 'Pile', tall), { head });
  await open(html, { bar: 0 });
  const plain = [await rect('#low'), await rect('#mid')];
  await open(html);
  check('held to the foot of the first screen, and placed well down the page: unmoved', plain, [await rect('#low'), await rect('#mid')]);
});

await test("a pinned drawer's own slide is left to finish", async () => {
  const head = '<style>.drawer{position:fixed;top:0;bottom:0;left:0;width:200px;background:#ccc;transform:translateX(-200px);transition:all 2000ms linear}.drawer.open{transform:none}</style>';
  await open(page(option('a', 'Plain', '<div class="drawer" id="drawer">menu</div>') + option('b', 'Pile', 'b'), { head }));
  // Read inside the page, once the slide has visibly started: a busy machine cannot sample too late.
  const half = await ev('new Promise(done => { const d = document.getElementById("drawer"); d.classList.add("open"); const look = () => { const left = d.getBoundingClientRect().left; if (left > -150) done(Math.round(left)); else requestAnimationFrame(look); }; look(); })');
  check('part way through, it is still sliding', true, half > -200 && half < 0);
  const where = '(() => { const b = document.getElementById("drawer").getBoundingClientRect(); return [Math.round(b.left), Math.round(b.top)]; })()';
  await until(async () => String(await ev(where)) === '0,64');
  check('it ends open, under the bar', [0, 64], await ev(where));
});

// --- the answers, joined the way a page is made: mockup, answers, bar ----------
const fill = (title, round) => ANSWERS.replace(/<div id="craft-answer" data-title="[^"]*" data-round="[^"]*">/,
  () => '<div id="craft-answer" data-title="' + escape(title) + '" data-round="' + round + '">');
const escape = s => String(s).replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');
const join3 = (html, { title = 'The footer', round = 1 } = {}) => html + fill(title, round) + BAR;
const openAnswers = (html, { title, round, ...rest } = {}) => open(join3(html, { title, round }), { bar: 0, ...rest });
const inAnswers = expr => ev(`(() => { const r = document.getElementById('craft-answer')?.shadowRoot; if (!r) return null; ${expr} })()`);
const press = async selector => {
  const at = await inAnswers(`const e = r.querySelector(${JSON.stringify(selector)}); if (!e) return null; e.scrollIntoView({ block: 'center', behavior: 'instant' }); const b = e.getBoundingClientRect(); return { x: b.left + Math.min(b.width / 2, 60), y: b.top + b.height / 2 };`);
  if (!at) throw new Error('no control ' + selector);
  await mouse(at.x, at.y);
  await sleep(100);
};
const write = async (k, text) => {
  await press('[data-note="' + k + '"]');
  await ev(`document.getElementById('craft-answer').shadowRoot.querySelector('[data-note="${k}"]').select()`);
  if (text) await send('Input.insertText', { text });
  else await key('Delete');
  await sleep(50);
};
const says = () => inAnswers(`return r.querySelector('[role=status]').textContent;`);
const attr = (selector, name) => inAnswers(`return r.querySelector(${JSON.stringify(selector)})?.getAttribute(${JSON.stringify(name)}) ?? null;`);
const text = selector => inAnswers(`return [...r.querySelectorAll(${JSON.stringify(selector)})].map(e => e.textContent.replace(/\\s+/g, ' ').trim());`);
const notes = () => inAnswers(`return [...r.querySelectorAll('[data-note]')].map(e => e.value);`);
const picked = () => inAnswers(`return [...r.querySelectorAll('[aria-pressed=true]')].map(e => e.dataset.k || 'thats');`);
const off = selector => attr(selector, 'aria-disabled');
const copied = () => ev('window.__copied[window.__copied.length - 1] ?? null');
const copy = async () => { await press('.copy'); await sleep(100); return copied(); };
const lines = (...l) => l.join('\n');
const withScript = async (source, run) => {
  const added = await send('Page.addScriptToEvaluateOnNewDocument', { source });
  try { await run(); } finally { await send('Page.removeScriptToEvaluateOnNewDocument', { identifier: added.result.identifier }); }
};
// A clipboard of our own, so a run reads the exact words and leaves the computer's alone.
const CLIPBOARD = 'window.__copied = []; Object.defineProperty(navigator, "clipboard", { configurable: true, get: () => ({ writeText: s => { window.__copied.push(s); return Promise.resolve(); } }) });';
await send('Network.setBlockedURLs', { urls: ['*fonts.googleapis.com*', '*fonts.gstatic.com*'] });
const clip = await send('Page.addScriptToEvaluateOnNewDocument', { source: CLIPBOARD });

const two = () => option('a', 'Plain', 'one') + option('b', 'Pile', 'two');
const stackedThree = ['a', 'b', 'c'].map((l, i) => '<div id="option-' + l + '" data-name="' + ['Plain', 'Pile', 'Line'][i] + '" style="height:900px">' + l + '</div>').join('');
const one = '<div id="option-a" data-name="Plain">the finalist</div>';
const none = '<main>the mockup</main>';

await test('the page opens on the mockup, with Your answer in the bar', async () => {
  const cases = {
    'three page-scale options': [three(), ['A, Plain', 'B, Pile', 'C, Line', 'Your answer'], '#option-a'],
    'three stacked': [stackedThree, ['The mockup', 'Your answer'], '#option-a'],
    'one option': [one, ['The mockup', 'Your answer'], '#option-a'],
    'no container': [none, ['The mockup', 'Your answer'], 'main']
  };
  for (const [what, [body, names, mock]] of Object.entries(cases)) {
    await openAnswers(page(body));
    check(what + ': the tabs', names, await tabs());
    check(what + ': the mockup shows and the answers do not', [true, false], [await shown(mock), await shown('#craft-answer')]);
    await tab('answer');
    check(what + ': Your answer shows the answers alone', [false, true], [await shown(mock), await shown('#craft-answer')]);
    check(what + ': under the title', ['The footer'], await text('h1'));
    check(what + ': it asks', [what.startsWith('three') ? 'Which one do we keep going from?' : 'Is this the one?'], await text('h2'));
  }
  await openAnswers(page(three()));
  await tab('answer');
  check('each option: its letter and name', ['A. Plain', 'B. Pile', 'C. Line'], await text('.pick'));
  check('a way back to each', ['See A', 'See B', 'See C'], await text('.see'));
  check('a box for each', ['Notes on A, or a mix', 'Notes on B, or a mix', 'Notes on C, or a mix'], await inAnswers(`return [...r.querySelectorAll('[data-note]')].map(e => e.labels[0].textContent);`));
  check('nothing is picked for the user', [[], ['', '', '']], [await picked(), await notes()]);
  check('and nothing is recommended, with no other button', ['A. Plain', 'See A', 'B. Pile', 'See B', 'C. Line', 'See C', 'Copy all answers'], await text('button'));
  await press('.pick[data-k="b"]');
  check('a press picks', ['b'], await picked());
  check('and the circle stays its size, picked or not', ['20px', '20px', '20px'], await inAnswers(`return [...r.querySelectorAll('.pick')].map(e => getComputedStyle(e, '::before').boxSizing === 'border-box' ? getComputedStyle(e, '::before').width : 'grows');`));
  await press('.pick[data-k="c"]');
  check('one pick at a time', ['c'], await picked());
  await press('.pick[data-k="c"]');
  check('a second press takes it back', [], await picked());
  // An older mockup names its options only on its own switcher, which the bar reads before the answers are drawn.
  const old = '<div><button>A Plain</button><button>B Pile</button></div>' + option('a', null, 'a') + option('b', null, 'b');
  await openAnswers(page(old));
  await tab('answer');
  check('names the bar filled in are the ones asked about', ['A. Plain', 'B. Pile'], await text('.pick'));
  await openAnswers(page(one));
  await tab('answer');
  check("one option: That's it, a box, and copy", [["That's it", 'Copy all answers'], ['What would you change?']], [await text('button'), await inAnswers(`return [...r.querySelectorAll('[data-note]')].map(e => e.labels[0].textContent);`)]);
});

await test('the mockup looks as it does alone', async () => {
  const head = '<style>body{display:flex;flex-direction:column;gap:12px;color:#234;margin:0 auto;padding:18px 22px;max-width:700px;border:2px solid #789}.card{padding:12px;border:1px solid #456;border-radius:6px}button{font:inherit;padding:4px 9px}</style>';
  const body = option('a', 'Plain', '<div class="card">card<button>go</button></div><p>text</p>') + option('b', 'Pile', 'two');
  const look = () => ev(`['body', '.card', 'button', 'p'].map(s => { const e = document.querySelector(s); const c = getComputedStyle(e); const b = e.getBoundingClientRect(); return [c.fontFamily, c.fontSize, c.lineHeight, c.color, c.backgroundColor, c.paddingTop, c.paddingLeft, c.marginTop, c.borderTopWidth, c.borderRadius, c.display, c.letterSpacing, b.width, s === 'body' ? 0 : b.height, s === 'body' ? 0 : b.top]; })`);
  await open(page(body, { head }));
  const alone = await look();
  await openAnswers(page(body, { head }));
  check('the same on the page as alone', alone, await look());
  await tab('answer');
  check('which does carry the answers', true, await shown('#craft-answer'));
  await tab('a');
  check('and the same again on the way back', alone, await look());
});

const answerLooks = () => inAnswers(`const host = document.getElementById('craft-answer'); const h = getComputedStyle(host);
  return [[h.opacity, h.visibility, h.position, h.transform, host.getBoundingClientRect().width]].concat([...r.querySelectorAll('h1, h2, .pick, .see, label, textarea, .copy, [role=status], .wrap')].map(e => { const c = getComputedStyle(e); const b = e.getBoundingClientRect();
    return [c.display, c.visibility, c.opacity, c.color, c.backgroundColor, c.fontSize, c.fontWeight, c.letterSpacing, c.textTransform, c.marginTop, c.paddingLeft, c.borderTopWidth, c.direction, c.textAlign, Math.round(b.left), Math.round(b.width), Math.round(b.height)]; }));`);

await test("a mockup's own styles don't reach the answers", async () => {
  await openAnswers(page(three()), { width: 390, height: 844 });
  await tab('answer');
  const clean = await answerLooks();
  const hostile = '<style>:root{--ink:red;--wall:red;--sky:red;--text:cursive;--radius:0}button{background:red !important;color:lime !important}textarea{display:none !important}' +
    '*{letter-spacing:9px;text-transform:uppercase;margin:7px}div{opacity:.2 !important;visibility:hidden !important;transform:rotate(3deg) !important;position:fixed !important;width:40px !important;border:3px solid red !important}' +
    'html{font-size:40px;text-align:right}body{width:1200px !important;min-width:1100px;max-width:200px;zoom:2;opacity:.3;filter:invert(1);user-select:none;pointer-events:none}h1,h2,label,p{display:none !important;color:lime}</style>';
  await openAnswers(page(three(), { head: hostile }), { width: 390, height: 844 });
  await tab('answer');
  check('every part looks as it does on a plain mockup', clean, await answerLooks());
  check('the notes boxes show', 3, await inAnswers(`return [...r.querySelectorAll('textarea[data-note]')].filter(e => e.checkVisibility()).length;`));
  check('and the page is no wider than the screen', 390, await ev('document.documentElement.scrollWidth'));
  await tab('a');
  check('while the answers stay off the mockup', false, await shown('#craft-answer'));
});

const fullyVisible = selector => inAnswers(`const e = r.querySelector(${JSON.stringify(selector)}); const b = e.getBoundingClientRect();
  return b.width > 0 && b.left >= 0 && b.right <= innerWidth && b.top >= 64 && b.bottom <= innerHeight && r.elementFromPoint(b.left + b.width / 2, b.top + b.height / 2) === e;`);

await test('a bar pinned to the bottom is gone on Your answer and back after', async () => {
  const head = '<style>.foot{position:fixed;left:0;right:0;bottom:0;height:70px;background:#ccc;z-index:2147483647}</style>';
  for (const [width, height] of [[1280, 800], [360, 640]]) {
    await openAnswers(page(three() + '<nav class="foot" id="foot">the app bar</nav>', { head }), { width, height });
    check(width + ': the app bar is at the foot of the mockup', [true, height], [await shown('#foot'), (await rect('#foot')).bottom]);
    await tab('answer');
    check(width + ': gone on Your answer', false, await shown('#foot'));
    check(width + ': Copy all answers is fully visible', true, await fullyVisible('.copy'));
    await scrollTo(100000);
    check(width + ': still so at the end of the answers', true, await fullyVisible('.copy'));
    check(width + ': and the copy bar covers no note', true, await inAnswers(`const all = r.querySelectorAll('textarea[data-note]'); return all[all.length - 1].getBoundingClientRect().bottom <= r.querySelector('.bar').getBoundingClientRect().top;`));
    await tab('a');
    check(width + ': back on the mockup', [true, false], [await shown('#foot'), await shown('#craft-answer')]);
  }
});

await test('a mockup as tall as the window leaves no band under the copy bar', async () => {
  const head = '<style>html,body{min-height:100vh;background:#111}</style>';
  await openAnswers(page(one, { head }), { width: 390, height: 844 });
  await tab('answer');
  await scrollTo(100000);
  check('nothing to scroll, and the copy bar ends at the foot', [844, 844], [await ev('document.documentElement.scrollHeight'), await inAnswers(`return Math.round(r.querySelector('.bar').getBoundingClientRect().bottom);`)]);
});

await test('a page made from a baked and stripped mockup has one bar', async () => {
  const stripped = readFileSync(strippedFile, 'utf8');
  check('the mockup was stripped', false, /craft-bar|ca-overlay/.test(stripped));
  await openAnswers(stripped);
  check('one bar script, one bar', [1, 1], await ev('[document.querySelectorAll("script#craft-bar").length, document.querySelectorAll("#craft-bar-host").length]'));
  check('with Your answer on it', ['A', 'B', 'Your answer'], await tabs());
});

await test('nothing is wider than the screen at 360 and 390', async () => {
  const spaced = 'The pile with every note kept on it and then a great many more words to make it a long one';
  check('the name is 90 characters', 90, spaced.length);
  for (const name of [spaced, 'x'.repeat(90)]) {
    for (const width of [360, 390]) {
      for (const [what, body] of [['several', three(undefined, ['Plain', name, 'Line'])], ['one', '<div id="option-a" data-name="' + name + '">a</div>']]) {
        await openAnswers(page(body), { width, height: 800, title: 'y'.repeat(70) });
        await tab('answer');
        if (what === 'several') await press('.pick[data-k="b"]'); else await press('.that');
        check(what + ' at ' + width + ': no sideways scroll, nothing past the edge', [width, []], [await ev('document.documentElement.scrollWidth'),
          await inAnswers(`return [...r.querySelectorAll('h1, h2, button, textarea, label, .choice, [role=status], .bar')].filter(e => { const b = e.getBoundingClientRect(); return b.width && (b.left < -0.5 || b.right > innerWidth + 0.5); }).map(e => e.tagName + e.className);`)]);
      }
    }
  }
});

await test('See B shows B', async () => {
  await openAnswers(page(three(l => '<p>Option ' + l + '</p>' + tall)));
  await tab('answer');
  await press('.see[data-k="b"]');
  await settle();
  check('by its tab', ['b', true, false], [await selected(), await shown('#option-b'), await shown('#craft-answer')]);
  await openAnswers(page(stackedThree));
  await tab('answer');
  await press('.see[data-k="b"]');
  await settle();
  check('stacked: the mockup, scrolled to B', ['mockup', 64, false], [await selected(), await top('#option-b'), await shown('#craft-answer')]);
});

await test("typing abc in a note fires none of the mockup's shortcuts", async () => {
  const keys = '<script>window.heard = []; ["keydown","keyup","keypress"].forEach(t => { document.addEventListener(t, e => window.heard.push("d:" + e.key)); window.addEventListener(t, e => window.heard.push("w:" + e.key)); document.addEventListener(t, e => window.heard.push("c:" + e.key), true); });' +
    'window.touched = 0; ["click","mousedown","pointerdown"].forEach(t => document.addEventListener(t, e => { window.touched++; e.preventDefault(); }));</script>';
  await openAnswers(page(three() + keys));
  await tab('answer');
  await ev('window.heard = []; window.touched = 0');
  await press('[data-note="a"]');
  for (const k of ['a', 'b', 'c']) await key(k);
  check('the note reads abc', ['abc', '', ''], await notes());
  check('the mockup heard no key', [], await ev('window.heard'));
  check('and no press', 0, await ev('window.touched'));
  await mouse(5, 300);
  await key('a');
  check('nor a key pressed with nothing focused on Your answer', [], await ev('window.heard'));
  await tab('a');
  await ev('window.heard = []; document.body.focus()');
  await mouse(300, 300);
  await key('a');
  check('on the mockup its shortcuts work as before', true, (await ev('window.heard')).includes('d:a'));
});

await test('the copied text is exactly the format', async () => {
  await openAnswers(page(three()), { round: 2 });
  await tab('answer');
  await press('.pick[data-k="b"]');
  await write('b', 'Keep the pile.\n\n  But A\'s footer.');
  check('three options', lines('The footer, round 2', '', 'Which one do we keep going from?', 'B. Pile', '', 'Notes on A. Plain', '(blank)', '', 'Notes on B. Pile', "Keep the pile.\n\n  But A's footer.", '', 'Notes on C. Line', '(blank)'), await copy());
  await openAnswers(page(two()));
  await tab('answer');
  await write('a', 'warmer');
  check('two options, no pick', lines('The footer, round 1', '', 'Which one do we keep going from?', '(blank)', '', 'Notes on A. Plain', 'warmer', '', 'Notes on B. Pile', '(blank)'), await copy());
  await openAnswers(page(option('a', null, 'a') + option('b', null, 'b')));
  await tab('answer');
  await press('.pick[data-k="a"]');
  check('options with no names go by their letters', lines('The footer, round 1', '', 'Which one do we keep going from?', 'A', '', 'Notes on A', '(blank)', '', 'Notes on B', '(blank)'), await copy());
  await openAnswers(page(one), { round: 3 });
  await tab('answer');
  await press('.that');
  check("one option with a name: That's it", lines('The footer, round 3', '', 'Is this the one?', "That's it: A. Plain", '', 'What would you change?', '(blank)'), await copy());
  await press('.that');
  await write('one', 'smaller');
  check('one option, a change asked for', lines('The footer, round 3', '', 'Is this the one?', '(blank)', '', 'What would you change?', 'smaller'), await copy());
  await openAnswers(page(none));
  await tab('answer');
  await press('.that');
  check("no container: That's it alone", lines('The footer, round 1', '', 'Is this the one?', "That's it", '', 'What would you change?', '(blank)'), await copy());
});

await test('a note with spaces only is (blank)', async () => {
  await openAnswers(page(two()));
  await tab('answer');
  await write('a', '   \n  ');
  check('which is no answer yet', 'true', await off('.copy'));
  await press('.pick[data-k="b"]');
  check('blank in the copy', lines('The footer, round 1', '', 'Which one do we keep going from?', 'B. Pile', '', 'Notes on A. Plain', '(blank)', '', 'Notes on B. Pile', '(blank)'), await copy());
  await openAnswers(page(one));
  await tab('answer');
  await press('.that');
  await write('one', '    ');
  check("and leaves That's it pressed", [['thats'], 'false'], [await picked(), await off('.that')]);
  check('with the change blank', lines('The footer, round 1', '', 'Is this the one?', "That's it: A. Plain", '', 'What would you change?', '(blank)'), await copy());
});

await test("a note releases That's it", async () => {
  await openAnswers(page(one));
  await tab('answer');
  await press('.that');
  check('pressed', ['thats'], await picked());
  await write('one', 'no, the footer');
  check('released and off', [[], 'true'], [await picked(), await off('.that')]);
  check('and it says why', true, await inAnswers(`const why = r.getElementById(r.querySelector('.that').getAttribute('aria-describedby')); return why.checkVisibility() && why.textContent === 'Clear your note to press this.';`));
  await press('.that');
  check('a press does nothing while the note is there', [], await picked());
  check('the copy has (blank) over the note', lines('The footer, round 1', '', 'Is this the one?', '(blank)', '', 'What would you change?', 'no, the footer'), await copy());
  await write('one', '');
  check('cleared, it can be pressed again, and is not pressed by itself', [[], 'false', false], [await picked(), await off('.that'), await inAnswers(`return r.querySelector('.why').checkVisibility();`)]);
});

await test('nothing answered means the copy button is off and says why', async () => {
  for (const [body, why] of [[two(), 'Pick one or leave a note first.'], [one, "Press That's it or leave a note first."]]) {
    await openAnswers(page(body));
    await tab('answer');
    check(why + ' off, and said', ['true', why], [await off('.copy'), await says()]);
    await press('.copy');
    check(why + ' a press copies nothing', null, await copied());
    await press(body === one ? '.that' : '.pick[data-k="a"]');
    check(why + ' on once answered', 'false', await off('.copy'));
    await press('.copy');
    await sleep(100);
    check(why + ' says it copied', 'Copied. Paste it in our chat.', await says());
    await tab(body === one ? 'mockup' : 'a');
    await tab('answer');
    check(why + ' and still after a look at the mockup', 'Copied. Paste it in our chat.', await says());
    await write(body === one ? 'one' : 'b', 'z');
    check(why + ' until an answer changes', '', await says());
  }
});

await test('a name with <b>, quotes and & shows and copies as typed', async () => {
  const name = '<b>Bold</b> "quoted" & \'it\'s\' &amp; <img src=x onerror=window.ran=1>';
  const title = 'Menu <script>window.ran=1</script> & "co"';
  await openAnswers(page(option('a', escape(name), 'a') + option('b', 'Pile', 'b')), { title });
  await tab('answer');
  check('the title as typed', [title], await text('h1'));
  check('the name as typed', 'A. ' + name, (await text('.pick'))[0]);
  await press('.pick[data-k="a"]');
  check('and both copy as typed', lines(title + ', round 1', '', 'Which one do we keep going from?', 'A. ' + name, '', 'Notes on A. ' + name, '(blank)', '', 'Notes on B. Pile', '(blank)'), await copy());
  check('nothing in them became markup', [0, null], [await inAnswers(`return r.querySelectorAll('img, b b, h1 script').length;`), await ev('window.ran ?? null')]);
});

const reload = async () => { await send('Page.reload'); await sleep(100); await loaded(); };

await test('a reload keeps the pick and notes, and round 2 starts empty', async () => {
  const file = await openAnswers(page(three()), { name: 'kept.html' });
  await tab('answer');
  await press('.pick[data-k="c"]');
  await write('a', 'keep\nthis');
  await reload();
  check('the reload is on Your answer', 'answer', await selected());
  check('with the pick and the note', [['c'], ['keep\nthis', '', '']], [await picked(), await notes()]);
  check('and copy ready', 'false', await off('.copy'));
  writeFileSync(file, join3(page(three()), { round: 2 }));
  await reload();
  check('round 2 opens on the new look', ['a', true], [await selected(), await shown('#option-a')]);
  await tab('answer');
  check('round 2 starts empty', [[], ['', '', '']], [await picked(), await notes()]);
  await openAnswers(page(one), { name: 'kept-one.html' });
  await tab('answer');
  await press('.that');
  await reload();
  check("That's it is kept too", ['thats'], await picked());
});

await test('broken kept data leaves the page working', async () => {
  const file = await openAnswers(page(three()), { name: 'broken.html' });
  await tab('answer');
  await press('.pick[data-k="c"]');
  const keys = await ev('Object.keys(localStorage).filter(k => k.startsWith("craft-answer") && k.includes("broken.html"))');
  check('one key, holding the path, title and round', [1, true, true, true], [keys.length, keys[0]?.includes('broken.html'), keys[0]?.includes('The footer'), keys[0]?.endsWith(',"1"]')]);
  for (const kept of ['{', 'null', '7', '"x"', '[]', '{"pick":7,"notes":"no","done":"yes"}', '{"pick":"z","notes":{"a":5,"b":null}}', '{"notes":null}']) {
    await ev(`localStorage.setItem(${JSON.stringify(keys[0])}, ${JSON.stringify(kept)})`);
    await reload();
    check(kept + ': empty answers', [[], ['', '', '']], [await picked(), await notes()]);
    await press('.pick[data-k="b"]');
    check(kept + ': and a working page', ['b'], await picked());
  }
  await press('.pick[data-k="b"]');
  await press('.pick[data-k="c"]');
  writeFileSync(file, join3(page(two())));
  await reload();
  check('a kept pick for an option that is gone is dropped', [[], 'true'], [await picked(), await off('.copy')]);
  for (const [what, source] of [['throws', 'Object.defineProperty(window, "localStorage", { get() { throw new DOMException("blocked", "SecurityError"); } });'],
    ['is missing', 'Object.defineProperty(window, "localStorage", { value: undefined });']]) {
    await withScript(source, async () => {
      await openAnswers(page(two()));
      await tab('answer');
      await press('.pick[data-k="b"]');
      check('storage that ' + what + ': still picks and copies', [['b'], true], [await picked(), (await copy() || '').includes('\nB. Pile\n')]);
    });
  }
});

await test('in a sandboxed frame the text comes up selected', async () => {
  await send('Page.removeScriptToEvaluateOnNewDocument', { identifier: clip.result.identifier });
  try {
    // The frame has an origin of its own, so it is asked and answers by message.
    const relay = '<script>addEventListener("message", e => parent.postMessage({ got: eval(e.data) }, "*"));</script>';
    const framed = join3(page(two() + relay));
    const outer = '<!doctype html><html><body style="margin:0"><iframe sandbox="allow-scripts" style="border:0;width:390px;height:800px;display:block"></iframe></body></html>';
    writeFileSync(join(workDir, 'framed.html'), outer);
    await size(390, 800);
    errors = [];
    await send('Page.navigate', { url: pathToFileURL(join(workDir, 'framed.html')).href });
    await loaded();
    await ev(`new Promise(done => { const f = document.querySelector('iframe'); f.onload = done; f.srcdoc = ${JSON.stringify(framed)}; })`);
    const ask = expr => ev(`new Promise((done, fail) => { setTimeout(() => fail(new Error('the frame never answered')), 15000); addEventListener('message', e => done(e.data.got), { once: true }); document.querySelector('iframe').contentWindow.postMessage(${JSON.stringify(expr)}, '*'); })`);
    const R = 'document.getElementById("craft-answer").shadowRoot';
    // Each press waits for what it is meant to change.
    const click = async (root, selector, done) => {
      const at = await ask(`(() => { const e = ${root}.querySelector(${JSON.stringify(selector)}); e.scrollIntoView({ block: "center", behavior: "instant" }); const b = e.getBoundingClientRect(); return { x: b.left + Math.min(b.width / 2, 60), y: b.top + b.height / 2 }; })()`);
      await mouse(at.x, at.y);
      await until(() => ask(done));
    };
    await until(() => ask(`!!document.getElementById("craft-bar-host") && !!${R}`));
    check('storage is refused there', 'SecurityError', await ask('(() => { try { localStorage.length; return "open"; } catch (e) { return e.name; } })()'));
    await click('document.getElementById("craft-bar-host").shadowRoot', '[data-v="answer"]', 'document.documentElement.getAttribute("data-craft-tab") === "answer"');
    await click(R, '.pick[data-k="b"]', `${R}.querySelector('.pick[data-k="b"]').getAttribute("aria-pressed") === "true"`);
    // A browser may still allow the old copy command in a frame; refuse it, so no way to copy is left.
    await ask('(document.execCommand = () => false, 1)');
    await click(R, '.copy', `${R}.querySelector(".byhand").checkVisibility()`);
    const want = lines('The footer, round 1', '', 'Which one do we keep going from?', 'B. Pile', '', 'Notes on A. Plain', '(blank)', '', 'Notes on B. Pile', '(blank)');
    check('it says to copy by hand', 'Copying is blocked here. The text is selected, so copy it by hand.', await ask(`${R}.querySelector("[role=status]").textContent`));
    check('over the text, selected from end to end', [true, want, 0, want.length, true], await ask(`(() => { const t = ${R}.querySelector(".byhand"); return [t.checkVisibility(), t.value, t.selectionStart, t.selectionEnd, ${R}.activeElement === t]; })()`));
    check('the words come before it', true, await ask(`${R}.querySelector("[role=status]").getBoundingClientRect().bottom <= ${R}.querySelector(".byhand").getBoundingClientRect().top`));
    check('it reads from its first line, right under the words', [0, true], await ask(`(() => { const t = ${R}.querySelector(".byhand"); const gap = t.getBoundingClientRect().top - ${R}.querySelector("[role=status]").getBoundingClientRect().bottom; return [t.scrollTop, gap >= 0 && gap <= 12]; })()`));
    await click(R, '.pick[data-k="a"]', `!${R}.querySelector(".byhand").checkVisibility()`);
    check('a changed answer puts the old text away', false, await ask(`${R}.querySelector(".byhand").checkVisibility()`));
  } finally {
    Object.assign(clip, await send('Page.addScriptToEvaluateOnNewDocument', { source: CLIPBOARD }));
  }
});

const fontLinks = () => ev('[...document.querySelectorAll("link[href*=fonts]")].map(l => l.getAttribute("href"))');
const FRAUNCES = 'https://fonts.googleapis.com/css2?family=Fraunces:opsz,wght,SOFT@9..144,300..600,100&display=swap';
const INTER = 'https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&display=swap';

await test("the mockup's fonts are left alone", async () => {
  await openAnswers(page(three()));
  check('a mockup naming neither gets both', [FRAUNCES, INTER], await fontLinks());
  await openAnswers(page(three(), { head: '<style>body{font-family:inter,sans-serif}</style>' }));
  check('no Inter link when the mockup names Inter', [FRAUNCES], await fontLinks());
  await openAnswers(page(three(), { head: '<style>h1{font-family:"Fraunces",serif}</style>' }));
  check('no Fraunces link when it names Fraunces', [INTER], await fontLinks());
  await openAnswers(page(three() + '<p style="font-family:Fraunces">a</p><p style="font-family:Inter">b</p>'));
  check('neither when it names both', [], await fontLinks());
  await openAnswers(page(three() + '<p>An Interface for the pointer at intervals</p>'));
  check('a word that only starts the same is not a name', [FRAUNCES, INTER], await fontLinks());
});

await test('every control is reached and worked from the keyboard, and big enough', async () => {
  for (const body of [two(), one]) {
    await openAnswers(page(body), { width: 360, height: 700 });
    await tab('answer');
    check('44px tall at least', [], await inAnswers(`return [...r.querySelectorAll('button, textarea')].filter(e => e.checkVisibility() && e.offsetHeight < 44).map(e => e.className);`));
    await inAnswers(`r.querySelector('button, textarea').focus({ focusVisible: false });`);
    await ev(`${SHADOW}.querySelector('[data-v="answer"]').focus()`);
    const reached = [];
    for (let i = 0; i < 12; i++) {
      await key('Tab');
      const at = await inAnswers(`const e = r.activeElement; return e && [e.dataset.note || (e.classList.contains('see') ? 'see ' : '') + (e.dataset.k || e.classList[0]), getComputedStyle(e).outlineStyle, getComputedStyle(e).outlineWidth];`);
      if (!at) { if (reached.length) break; continue; }
      reached.push(at);
    }
    check('Tab reaches every control, in order', body === one ? ['that', 'one', 'copy'] : ['a', 'see a', 'a', 'b', 'see b', 'b', 'copy'], reached.map(r => r[0]));
    check('each with a ring', [], reached.filter(r => r[1] !== 'solid' || parseFloat(r[2]) < 2));
  }
  await openAnswers(page(two()));
  await tab('answer');
  await inAnswers(`r.querySelector('.pick[data-k="b"]').focus();`);
  await key(' ');
  check('space picks', ['b'], await picked());
  await inAnswers(`r.querySelector('.copy').focus();`);
  await key('Enter');
  await sleep(100);
  check('enter copies', 'Copied. Paste it in our chat.', await says());
});

await test('a lone option still marked hidden is shown', async () => {
  const lone = '<div id="option-b" data-name="Pile" hidden><p id="only">only B</p></div>';
  await open(page(lone));
  check('with the bar alone', true, await shown('#only'));
  await open(page(lone + answers));
  check('and on a page with answers', true, await shown('#only'));
});

await test('an open dialog never locks the bar', async () => {
  const dialog = '<dialog id="dlg"><p>Delete this?</p><button id="close">Close</button></dialog>';
  const script = '<script>const d = document.getElementById("dlg"); document.getElementById("close").onclick = () => d.close(); document.addEventListener("craft-option", e => { if (e.detail === "a" && !d.open && !window.once) { window.once = 1; d.showModal(); } });</script>';
  await open(page(option('a', 'Dialog', dialog) + option('b', 'Inline', 'b') + answers + script), { width: 390, height: 700 });
  const open_ = () => ev('document.getElementById("dlg").matches(":modal")');
  check('the dialog opens', true, await open_());
  await tab('b');
  check('B is reached while it is open', 'b', await selected());
  await tab('a');
  check('and it is open again back on A', [true, 'a'], [await open_(), await selected()]);
  await tab('answer');
  check('Your answer is reached too', ['answer', false], [await selected(), await open_()]);
  await tab('a');
  await ev('document.getElementById("close").click()');
  await settle();
  check('closed by the mockup, the bar is still at the top', [false, 0], [await open_(), await top('#craft-bar-host')]);
  await tab('b');
  check('and still switches', 'b', await selected());
});

await test('a mockup one window tall keeps its own bottom bar on screen', async () => {
  const head = '<style>.app{height:100vh;display:flex;flex-direction:column}.app main{flex:1;overflow:auto}.app nav{height:56px}</style>';
  const app = l => '<div class="app"><main>' + '<p>row</p>'.repeat(30) + '</main><nav id="nav-' + l + '">Home</nav></div>';
  await open(page(option('a', 'Plain', app('a')) + option('b', 'Pile', app('b')), { head }), { width: 390, height: 700 });
  check('its foot is at the window foot', 700, (await rect('#nav-a')).bottom);
  await tab('b');
  check('on the next option too', 700, (await rect('#nav-b')).bottom);
});

await test('a header the design hides and shows by its style stays under the bar', async () => {
  const head = '<style>.hd{position:fixed;top:0;left:0;right:0;height:50px;background:#ccc}</style>';
  await open(page(option('a', 'Plain', '<div class="hd" id="hd">head</div>' + tall) + option('b', 'Pile', 'b'), { head }));
  await ev('document.getElementById("hd").style.top = "-50px"');
  await settle();
  check('hidden, it is behind the bar', true, (await rect('#hd')).bottom <= 64);
  await ev('document.getElementById("hd").style.top = "0px"');
  await settle();
  check('shown again, it is under the bar', 64, await top('#hd'));
});

await test('an old switcher that says Option A is taken over', async () => {
  const head = '<style>.sw{position:fixed;top:0;left:0;display:flex}[id^=option-].on{display:grid}</style>';
  const old = '<div class="sw" id="sw"><button>Option A</button><button>Option B</button><button>Option C</button></div>';
  const boxes = '<div id="option-a" class="on">a</div><div id="option-b" hidden>b</div><div id="option-c" hidden>c</div>';
  const script = '<script>[...document.querySelectorAll("#sw button")].forEach((btn, i) => btn.onclick = () => ["a","b","c"].forEach((l, j) => document.getElementById("option-" + l).classList.toggle("on", i === j)));</script>';
  await open(page(old + boxes + script, { head }));
  check('the old switcher is gone', false, await shown('#sw'));
  await tab('b');
  check('B keeps its own layout', 'grid', await ev('getComputedStyle(document.getElementById("option-b")).display'));
});

await test('a wrapper that is invisible while loading hides no stacked option', async () => {
  const stacked = '<div id="wrap" style="visibility:hidden"><div id="option-a">a</div><div id="option-b">b</div></div><script>addEventListener("load", () => { document.getElementById("wrap").style.visibility = ""; });</script>';
  await open(page(stacked));
  check('no bar, both showing', [[], true, true], [await tabs(), await shown('#option-a'), await shown('#option-b')]);
  await open(page('<div id="option-a">a</div><div id="option-b" style="visibility:hidden">b</div>'));
  check('an option hidden by its own visibility still gets tabs', 2, (await tabs()).length);
  await tab('b');
  check('and shows', true, await shown('#option-b'));
});

await test('the answers scroll when the mockup pins its page', async () => {
  const head = '<style>html{position:fixed;width:100%;height:100%;overflow:hidden}</style>';
  await openAnswers(page(three(), { head }), { width: 390, height: 600 });
  await tab('answer');
  await inAnswers(`r.querySelector('[data-note="c"]').scrollIntoView({ block: 'center', behavior: 'instant' });`);
  await sleep(200);
  check('the last note box can be reached', true, await inAnswers(`return r.querySelector('[data-note="c"]').getBoundingClientRect().bottom <= innerHeight;`));
});

await test('a mockup that cancels mousedown leaves the notes typable', async () => {
  await openAnswers(page(three() + '<script>document.addEventListener("mousedown", e => e.preventDefault(), true);</script>'));
  await tab('answer');
  await press('[data-note="a"]');
  await send('Input.insertText', { text: 'hello' });
  await sleep(100);
  check('the note took the words', 'hello', (await notes())[0]);
});

await test('an overlay the mockup puts on every div does not cover the controls', async () => {
  const head = '<style>div::after{content:"";position:fixed;inset:0}</style>';
  await openAnswers(page(three(), { head }));
  await tab('b');
  check('B is reached', 'b', await selected());
  await tab('answer');
  await press('.pick[data-k="b"]');
  check('and a pick lands', ['b'], await picked());
});

await test('while the comment sheet measures, the bar steps back', async () => {
  const head = '<style>.hd{position:fixed;top:0;left:0;right:0;height:50px;transition:top 1s}</style>';
  await open(page(option('a', 'Plain', '<div class="hd" id="hd">head</div>') + option('b', 'Pile', 'b'), { head }));
  const seen = '[getComputedStyle(document.getElementById("hd")).top, document.getElementById("craft-bar-host").hasAttribute("data-craft-annotate-injected")]';
  check('under the bar before', ['64px', false], await ev(seen));
  const during = await ev('(() => { document.dispatchEvent(new Event("craft-measure")); const s = ' + seen + '; document.dispatchEvent(new Event("craft-measured")); return s; })()');
  check("the design's own value, and the bar out of the sheet's sight", ['0px', true], during);
  await sleep(1500);
  check('then back under the bar', ['64px', false], await ev(seen));
});

await test('while the comment sheet measures a mockup with no bar, nothing moves', async () => {
  const header = '<header id="head" style="position:fixed;top:0;height:50px;overflow:hidden">head</header>';
  await open(page('<div id="option-a">a</div><div id="option-b">b</div>' + header));
  await ev('document.dispatchEvent(new Event("craft-measure")); document.dispatchEvent(new Event("craft-measured"))');
  await settle();
  await sleep(300);
  check('no room taken', { host: false, room: '0px' }, await bare());
  check('the header keeps its place and its height', [0, 50], [await top('#head'), await ev('document.getElementById("head").offsetHeight')]);
});

await stopChrome();
process.exit(0);

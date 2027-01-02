// options-page-probe.mjs - drive options pages in headless Chrome for
// tests/test-options-page.sh and print one line a check:
// "ok<TAB>name" or "bad<TAB>name<TAB>what was seen", then "done".
//
// Everything comes in through the environment: CHROME, PROFILE (an empty folder),
// PAGE_SH, FILL, the pages THREE, FOUR, HOSTILE and TALL, and HOSTILE_TITLE.
// No packages: Chrome is driven over its DevTools protocol with node's built-in
// WebSocket, on a port it picks itself.

import { spawn, execFileSync } from 'node:child_process';
import { readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const env = process.env;
const sleep = ms => new Promise(r => setTimeout(r, ms));
const HARD_CAP_MS = 120000;
let chrome = null;
let ws = null;

const stopChrome = async () => {
  if (!chrome || !chrome.pid) return;
  const gone = chrome.exitCode !== null || chrome.signalCode !== null
    ? Promise.resolve()
    : new Promise(resolve => chrome.once('exit', resolve));
  // Its own process group, so the helpers go with it and nothing else does.
  try { process.kill(-chrome.pid, 'SIGKILL'); } catch { /* already gone */ }
  await Promise.race([gone, sleep(5000)]);
};
const finish = async code => {
  try { ws?.close(); } catch { /* already closed */ }
  await stopChrome();
  process.exit(code);
};
const fail = async why => { console.log('bad\tthe probe\t' + why.replace(/\s+/g, ' ')); await finish(1); };
setTimeout(() => fail('probe exceeded ' + HARD_CAP_MS + 'ms'), HARD_CAP_MS).unref();

chrome = spawn(env.CHROME, [
  '--headless=new', '--disable-gpu', '--no-sandbox', '--no-first-run', '--use-mock-keychain',
  '--remote-debugging-port=0', '--user-data-dir=' + env.PROFILE, 'about:blank'
], { stdio: 'ignore', detached: true });
chrome.on('error', e => fail('chrome did not start: ' + e.message));

const portFile = join(env.PROFILE, 'DevToolsActivePort');
let port = null;
for (let i = 0; i < 300 && !port; i++) {
  if (existsSync(portFile)) port = readFileSync(portFile, 'utf8').split('\n')[0].trim() || null;
  if (!port) await sleep(100);
}
if (!port) await fail('chrome never opened its debugging port');
let target = null;
for (let i = 0; i < 50 && !target; i++) {
  try {
    target = (await (await fetch('http://127.0.0.1:' + port + '/json')).json()).find(t => t.type === 'page');
  } catch { /* not listening yet */ }
  if (!target) await sleep(100);
}
if (!target) await fail('no page target in chrome');

ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
let nextId = 0;
const pending = new Map();
const pageErrors = [];
const loads = [];
ws.onmessage = m => {
  const d = JSON.parse(m.data);
  if (d.method === 'Runtime.exceptionThrown') pageErrors.push(d.params.exceptionDetails.exception?.description || d.params.exceptionDetails.text);
  if (d.method === 'Page.loadEventFired') loads.splice(0).forEach(r => r());
  if (pending.has(d.id)) { pending.get(d.id)(d); pending.delete(d.id); }
};
const send = (method, params = {}) => new Promise(resolve => {
  const id = ++nextId;
  pending.set(id, resolve);
  ws.send(JSON.stringify({ id, method, params }));
});
const evaluate = async expr => {
  const r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true });
  if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description || r.result.exceptionDetails.text);
  return r.result?.result?.value;
};
const loaded = () => new Promise(r => loads.push(r));
const open = async page => {
  const done = loaded();
  await send('Page.navigate', { url: pathToFileURL(page).href });
  await done;
};
const reload = async () => { const done = loaded(); await send('Page.reload', { ignoreCache: true }); await done; };
const width = w => send('Emulation.setDeviceMetricsOverride', { width: w, height: 844, deviceScaleFactor: 1, mobile: false });
const stub = async source => (await send('Page.addScriptToEvaluateOnNewDocument', { source })).result.identifier;
const unstub = identifier => send('Page.removeScriptToEvaluateOnNewDocument', { identifier });

const check = (name, expected, actual) => {
  const want = JSON.stringify(expected), got = JSON.stringify(actual);
  console.log(want === got ? 'ok\t' + name : 'bad\t' + name + '\twanted ' + want + ' got ' + got);
};

const click = sel => evaluate(`document.querySelector(${JSON.stringify(sel)}).click()`);
const pick = i => evaluate(`document.querySelectorAll('.opts > .opt > .words > button')[${i}].click()`);
const mock = () => click('#craft-mock');
const type = words => evaluate(`(()=>{const n=document.querySelector('#craft-note');n.value=${JSON.stringify(words)};n.dispatchEvent(new Event('input',{bubbles:true}))})()`);
const state = () => evaluate(`(()=>{const q=s=>document.querySelector(s),all=[...document.querySelectorAll('.opts > .opt')];return{
  picked:all.map(o=>o.classList.contains('on')),
  buttons:all.map(o=>o.querySelector(':scope > .words > button').textContent),
  pressed:all.map(o=>o.querySelector(':scope > .words > button').getAttribute('aria-pressed')),
  mock:q('#craft-mock').textContent,mockPressed:q('#craft-mock').getAttribute('aria-pressed'),
  help:q('#craft-mocksay').textContent,label:q('#craft-noteis').textContent,words:q('#craft-note').value,
  say:q('#craft-say').textContent,all:!q('#craft-all').hidden,
  faded:all.map(o=>getComputedStyle(o.querySelector(':scope > .site')).opacity),
  ring:all.map(o=>getComputedStyle(o).boxShadow.includes('0px 0px 0px 3px'))}})()`);
const copied = async (button = '#craft-copy') => {
  await evaluate('window.__copied = null');
  await click(button);
  await sleep(30);
  return evaluate('window.__copied');
};
const settle = () => sleep(300);

try {
  await send('Page.enable');
  await send('Runtime.enable');
  await width(1280);
  const CLIPBOARD = `Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async t=>{window.__copied=t}}});`;
  await stub(CLIPBOARD);

  // --- three options: pick, mockup, undo, pick again ------------------------
  await open(env.THREE);
  let s = await state();
  check('the head, the question and the pick', ['Question 1 of 1', 'Which direction speaks to you?', 'Checkout empty state', 'Checkout empty state', ['My pick'], 'A. Slow Tide', "Why I'd pick A:"],
    await evaluate(`(()=>{const t=s=>document.querySelector(s).textContent;return[t('.count'),t('#craft-ask'),t('h1'),document.title,[...document.querySelectorAll('.mine')].map(e=>e.textContent),t('.opts h3'),t('.why b')]})()`));
  const paint = () => evaluate(`(()=>{const c=getComputedStyle(document.querySelector('.opts > .opt > .site'));return[c.backgroundColor,c.color]})()`);
  check('a drawing takes its own colors', ['rgb(8, 8, 15)', 'rgb(241, 245, 249)'], await paint());
  check('the page around it keeps the Craft look', ['rgb(244, 244, 241)', 'rgb(11, 11, 12)'], await evaluate(`[getComputedStyle(document.body).backgroundColor,getComputedStyle(document.body).color]`));
  await open(env.FOUR);
  check('a drawing left unstyled is plain gray', ['rgb(226, 226, 222)', 'rgb(91, 91, 96)'], await paint());
  await open(env.THREE);
  check('at rest: button words', ['Pick Slow Tide', 'Pick Paper Trail', 'Pick Night Shift'], s.buttons);
  check('at rest: the mockup button and its line', ['None of these, let’s mock it up', 'false', 'Press this instead of picking one, and Claude starts a mockup.', 'Or say it your way'], [s.mock, s.mockPressed, s.help, s.label]);
  check('at rest: status, all picks shown, drawings full', ['Nothing answered yet.', true, ['1', '1', '1']], [s.say, s.all, s.faded]);
  await pick(1); await settle(); s = await state();
  check('picked: words, ring and pressed', [['Pick Slow Tide', 'Picked: Paper Trail', 'Pick Night Shift'], [false, true, false], ['false', 'true', 'false']], [s.buttons, s.ring, s.pressed]);
  check('picked: status, all picks gone', ['Ready. Copy it and paste it back to Claude.', false], [s.say, s.all]);
  check('the picked button is mint with ink words', ['rgb(205, 239, 221)', 'rgb(11, 11, 12)'], await evaluate(`(()=>{const c=getComputedStyle(document.querySelector('.opt.on button'));return[c.backgroundColor,c.color]})()`));
  await mock(); await settle(); s = await state();
  check('mockup pressed: the pick is cleared and there is no ring', [[false, false, false], [false, false, false], ['Pick Slow Tide', 'Pick Paper Trail', 'Pick Night Shift']], [s.picked, s.ring, s.buttons]);
  check('mockup pressed: drawings fade to 45%', ['0.45', '0.45', '0.45'], s.faded);
  check('mockup pressed: button, line and label', ['Going to a mockup. Press to undo', 'true', 'This replaces picking A, B or C. Say what was off below, and the mockup stays away from these three.', 'What was off?'], [s.mock, s.mockPressed, s.help, s.label]);
  check('mockup pressed: status', ['Ready. Copy it and paste it back to Claude.', false], [s.say, s.all]);
  await mock(); await settle(); s = await state();
  check('pressed again: undone', ['None of these, let’s mock it up', 'false', 'Or say it your way', ['1', '1', '1'], 'Nothing answered yet.', true], [s.mock, s.mockPressed, s.label, s.faded, s.say, s.all]);
  await mock(); await pick(2); await settle(); s = await state();
  check('picking a direction undoes the mockup button', [[false, false, true], 'false', ['1', '1', '1'], 'Or say it your way'], [s.picked, s.mockPressed, s.faded, s.label]);
  await pick(2); s = await state();
  check('pressing the pick again undoes it', [[false, false, false], 'Nothing answered yet.'], [s.picked, s.say]);
  await click('.opts > .opt:nth-child(1) > .site');
  check('a press on the drawing picks too', [true, false, false], (await state()).picked);
  await click('.opts > .opt:nth-child(1) > .site');

  // --- the keyboard ----------------------------------------------------------
  await evaluate(`document.querySelector('#craft-mock').focus()`);
  for (const type_ of ['keyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type: type_, key: 'Enter', code: 'Enter', text: '\r', windowsVirtualKeyCode: 13 });
  check('Enter on the mockup button presses it', 'true', (await state()).mockPressed);
  await mock();

  // --- every paste, letter for letter ---------------------------------------
  const HEAD = 'Checkout empty state\nWhich direction speaks to you?\n';
  check('paste: nothing answered', HEAD + '(blank)', await copied());
  check('the copy button says so', 'Copied', await evaluate(`document.querySelector('#craft-copy').textContent`));
  await copied();
  await sleep(1800);
  check('a second press while it says Copied does not leave it stuck', 'Copy all answers', await evaluate(`document.querySelector('#craft-copy').textContent`));
  await pick(1);
  check('paste: a pick', HEAD + 'B. Paper Trail', await copied());
  await type('  Keep B, but\nwith the motion from A.  ');
  check('paste: a pick with two lines of words', HEAD + 'B. Paper Trail\nKeep B, but\nwith the motion from A.', await copied());
  await pick(1);
  await type('None of these land');
  check('paste: words alone', HEAD + 'None of these land', await copied());
  await mock();
  const AWAY = HEAD + 'None of these, let’s mock it up with /craft:mockup.\nStay away from: A. Slow Tide, B. Paper Trail, C. Night Shift\nWhat was off: ';
  check('paste: mockup with words', AWAY + 'None of these land', await copied());
  await type('   ');
  check('paste: mockup with no words', AWAY + '(blank)', await copied());
  await mock(); await type('');
  check('paste: all picks', 'Checkout empty state: go with all picks (A. Slow Tide).', await copied('#craft-all'));

  // --- Settings changed before copying ---------------------------------------
  await pick(0);
  await click('.craft-set > button');
  await click('.craft-set [value=always]');
  const LINE = '\n\nFrom now on, my question lists: always on a page, even one or two.';
  check('a changed setting comes last, after a blank line', HEAD + 'A. Slow Tide' + LINE, await copied());
  await pick(0);
  check('and goes with all picks too', 'Checkout empty state: go with all picks (A. Slow Tide).' + LINE, await copied('#craft-all'));
  await evaluate('localStorage.clear()');

  // --- four options ----------------------------------------------------------
  await open(env.FOUR);
  await mock(); s = await state();
  check('four options: the line under the button', 'This replaces picking A, B, C or D. Say what was off below, and the mockup stays away from these four.', s.help);
  check('four options: all four to stay away from', 'Four ways in\nWhich direction speaks to you?\nNone of these, let’s mock it up with /craft:mockup.\nStay away from: A. Slow Tide, B. Paper Trail, C. Night Shift, D. Open Door\nWhat was off: (blank)', await copied());
  await mock();
  check('four options: all picks names the marked one', 'Four ways in: go with all picks (B. Paper Trail).', await copied('#craft-all'));

  // --- a reason typed without its label ---------------------------------------
  await open(env.BARE);
  check('a bare reason gets the label and keeps its own words', "Why I'd pick A: it keeps one thing loud.", await evaluate(`document.querySelector('.why').textContent.trim()`));
  await pick(0);
  check('and the page still picks', [true, false, false], (await state()).picked);
  await pick(0);

  // --- words that try to be markup -------------------------------------------
  const names = ['<b>Bold</b> & "Co"', "It's 🎯", '</script><script>window.__bad=1</script>'];
  await open(env.HOSTILE);
  s = await state();
  check('hostile: the title as typed, on the page and the tab', [env.HOSTILE_TITLE, env.HOSTILE_TITLE, 0], await evaluate(`[document.querySelector('h1').textContent,document.title,document.querySelector('h1').children.length]`));
  check('hostile: the names as typed', names.map(n => 'Pick ' + n), s.buttons);
  await pick(2);
  check('hostile: pasted as typed', env.HOSTILE_TITLE + '\nWhich direction speaks to you?\nC. ' + names[2], await copied());
  await pick(2); await mock();
  check('hostile: all of them to stay away from', env.HOSTILE_TITLE + '\nWhich direction speaks to you?\nNone of these, let’s mock it up with /craft:mockup.\nStay away from: A. ' + names[0] + ', B. ' + names[1] + ', C. ' + names[2] + '\nWhat was off: (blank)', await copied());
  check('hostile: nothing from a name ran', null, await evaluate('window.__bad ?? null'));
  await mock();

  // --- reload, then a new round ----------------------------------------------
  await open(env.THREE);
  await pick(1); await type('kept words');
  await reload(); s = await state();
  check('reload: the answer is still there', [[false, true, false], 'kept words', 'Ready. Copy it and paste it back to Claude.'], [s.picked, s.words, s.say]);
  await pick(1); await mock(); await reload(); s = await state();
  check('reload: the mockup press is still there', ['true', ['0.45', '0.45', '0.45']], [s.mockPressed, s.faded]);
  execFileSync('bash', [env.PAGE_SH, 'round', env.THREE], { stdio: 'pipe' });
  execFileSync('python3', [env.FILL, env.THREE, JSON.stringify({ names: ['Warm Hello', 'Plain Door', 'Short List'] })]);
  await reload(); s = await state();
  check('new round: nothing picked, no words', [[false, false, false], 'false', '', 'Nothing answered yet.', ['Pick Warm Hello', 'Pick Plain Door', 'Pick Short List']], [s.picked, s.mockPressed, s.words, s.say, s.buttons]);

  // --- copying blocked, then storage blocked ----------------------------------
  const noCopy = await stub(`Object.defineProperty(navigator,'clipboard',{configurable:true,value:{writeText:async()=>{throw new Error('blocked')}}});`);
  await reload();
  await pick(0); await click('#craft-copy'); await sleep(50);
  const WANT = 'Checkout empty state\nWhich direction speaks to you?\nA. Warm Hello';
  check('copying blocked: the text appears, selected', [false, WANT, WANT, 'craft-out', 'Copying is blocked here. The text is selected, so copy it by hand.'],
    await evaluate(`(()=>{const o=document.querySelector('#craft-out');return[o.hidden,o.value,o.value.slice(o.selectionStart,o.selectionEnd),document.activeElement.id,document.querySelector('#craft-say').textContent]})()`));
  await pick(1);
  check('a changed answer takes the old text away', true, await evaluate(`document.querySelector('#craft-out').hidden`));
  await pick(1);
  await unstub(noCopy);
  await evaluate('localStorage.clear()');
  const noStore = await stub(`Object.defineProperty(window,'localStorage',{configurable:true,get(){throw new Error('blocked')}});`);
  await reload();
  await pick(2);
  check('storage blocked: picking still works', [false, false, true], (await state()).picked);
  check('storage blocked: copying still works', 'Checkout empty state\nWhich direction speaks to you?\nC. Short List', await copied());
  await unstub(noStore);

  // --- every width ------------------------------------------------------------
  await open(env.TALL);
  await evaluate('document.fonts.ready.then(()=>1)');
  const layout = () => evaluate(`(()=>{const bad=[];
    if(document.documentElement.scrollWidth>document.documentElement.clientWidth)bad.push('page wider');
    document.querySelectorAll('.opts > .opt > .site').forEach((d,i)=>{const R=d.getBoundingClientRect();
      if(d.scrollHeight>d.clientHeight+1||d.scrollWidth>d.clientWidth+1)bad.push('drawing '+i+' cut');
      d.querySelectorAll('*').forEach(e=>{const r=e.getBoundingClientRect();if(r.bottom>R.bottom+1||r.right>R.right+1||e.scrollWidth>e.clientWidth+1&&e.clientWidth)bad.push('drawing '+i+' cut at '+e.tagName)})});
    document.querySelectorAll('.opt, .opt h3, h1').forEach(e=>{if(e.scrollWidth>e.clientWidth+1)bad.push('words cut in '+e.tagName)});
    document.querySelectorAll('button,textarea').forEach(e=>{const r=e.getBoundingClientRect();if(!r.height)return;if(r.height<44)bad.push('short '+e.textContent.slice(0,20));if(e.scrollWidth>e.clientWidth+1)bad.push('squeezed '+e.textContent.slice(0,20))});
    return [...new Set(bad)]})()`);
  const sweep = async () => {
    const seen = {};
    for (let w = 320; w <= 1440; w += 10) {
      await width(w);
      for (const x of await layout()) (seen[x] ??= []).push(w);
    }
    return Object.entries(seen).map(([k, v]) => k + ' ' + v[0] + '-' + v.at(-1));
  };
  check('every width, nothing pressed', [], await sweep());
  await mock();
  await click('.craft-set > button');
  check('every width, mockup pressed and Settings open', [], await sweep());
  check('a drawing twice as tall made its window at least twice as tall', true, await evaluate(`document.querySelector('.opts .site').getBoundingClientRect().height >= 660`));
  await mock();
  await width(1280);

  // --- motion -----------------------------------------------------------------
  const motion = () => evaluate(`['.opts > .opt','.opts > .opt > .site'].map(s=>{const c=getComputedStyle(document.querySelector(s));return[c.transitionProperty,c.transitionDuration,c.transitionTimingFunction]})`);
  await open(env.THREE);
  check('motion: the ring and the fade settle in 200ms', [['box-shadow', '0.2s', 'cubic-bezier(0.25, 1, 0.5, 1)'], ['opacity', '0.2s', 'cubic-bezier(0.25, 1, 0.5, 1)']], await motion());
  check('motion: nothing is running on load', 0, await evaluate('document.getAnimations().length'));
  await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: 'reduce' }] });
  check('reduced motion: no transition', ['0s', '0s'], (await motion()).map(m => m[1]));
  check('no script errors on any page', [], pageErrors);
  console.log('done');
  await finish(0);
} catch (e) {
  await fail(String(e?.message || e));
}

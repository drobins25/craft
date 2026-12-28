#!/bin/bash
# test-annotate-overlay-data.sh - What the overlay remembers about each pin.
#
# The overlay's storage, send, undo and news functions are cut from the one
# reference file that carries its source and run under node against an in-memory
# localStorage, a stubbed fetch and a stubbed clock. The storage-failure case runs
# the whole source against a small stand-in page instead, so "still installs" is
# the install itself.
# Usage: bash tests/test-annotate-overlay-data.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

REF="$PLUGIN_ROOT/commands/references/annotate-overlay.md"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

if ! command -v node >/dev/null 2>&1; then
  echo "  SKIP: no node binary, the overlay's data rules not evaluated"
  finish_tests "test-annotate-overlay-data"
fi

awk '$0 == "```overlay-source" {inside=1; next} inside && $0 == "```" {exit} inside {print}' "$REF" > "$TMP_DIR/overlay.js"

cat > "$TMP_DIR/cases.js" <<'JSEOF'
const fs = require('fs');
const [file, scenario] = process.argv.slice(2);
const SRC = fs.readFileSync(file, 'utf8');
const lines = SRC.split('\n');

// The top-level `const <name> = ...` of the source: one line, or a block through its closing `  };`.
const cut = name => {
  const from = lines.findIndex(l => l.startsWith('  const ' + name + ' = '));
  if (from < 0) throw new Error('the source has no ' + name);
  if (lines[from].endsWith(';')) return lines[from];
  const to = lines.findIndex((l, i) => i > from && l === '  };');
  return lines.slice(from, to + 1).join('\n');
};
const NAMES = ['hashRoute', 'storeKey', 'undoKey', 'runId', 'baked', 'sentId', 'ours', 'isPin', 'tsOf', 'went', 'stored', 'sentSession', 'carry', 'persist',
  'readUndo', 'persistUndo', 'renumber', 'adopt', 'revive', 'rehydrate', 'applyNews', 'hearNews', 'removeEntry', 'editEntry',
  'restorable', 'restore', 'currentSet', 'markSent', 'undoneSent', 'due', 'owed', 'forgetUndelivered', 'send', 'checkPath',
  'PACE', 'waiting', 'shownDone', 'counted', 'letGo', 'countIn', 'paceTo', 'phaseAt'];

let clock = 1000;
const fakeDate = { now: () => clock };
const memory = () => {
  const held = {};
  return { held, getItem: k => Object.prototype.hasOwnProperty.call(held, k) ? held[k] : null,
    setItem: (k, v) => { held[k] = String(v); }, removeItem: k => { delete held[k]; } };
};

// One page load: fresh variables over the given stamps and storage.
const load = (stamps = {}, storage = memory(), path = '/page') => {
  const window = Object.assign({}, stamps);
  const location = { pathname: path, hash: '', origin: 'http://localhost', href: 'http://localhost' + path, search: '' };
  const sends = [];
  const fetch = (url, opts) => new Promise((ok, no) => sends.push({ body: JSON.parse(opts.body), ok, no }));
  const code = 'let entries = [], seq = 0, undo = [], news = null, sending = null, restream = null, failed = false;\n'
    + 'let renderedRoute = location.pathname, tally = [], tallyDue = 0, closing = false, closedAt = 0;\n'
    + 'const tell = () => {};\n'
    + 'const buildPin = () => ({ remove() {}, addEventListener() {}, firstChild: {} });\n'
    + 'const settle = () => {}, closeBox = () => {}, draw = () => {}, commitBox = () => {};\n'
    + 'const probeUnsent = () => [], channelUrl = p => p, base = () => "http://x";\n'
    + 'const tabFacts = () => ({ run: runId() }), looking = false;\n'
    + NAMES.map(cut).join('\n') + '\n'
    + 'return { get entries() { return entries; }, get undo() { return undo; }, sentId, rehydrate, hearNews, removeEntry, editEntry,'
    + ' restore, restorable, due, owed, send, checkPath,\n'
    + '  tick(now) { paceTo(now); return phaseAt(now); }, counted, shown: () => entries.filter(shownDone).map(en => en.d.n).join(""),\n'
    + '  add(text, ts) { const en = adopt({ n: entries.length + 1, text, x: 1, y: 2, selector: "#a", ts }, false, buildPin()); persist(); return en; } };';
  const api = new Function('window', 'document', 'location', 'localStorage', 'Date', 'fetch', code)(
    window, {}, location, storage, fakeDate, fetch);
  return Object.assign(api, { sends, storage, location, window });
};

const settled = () => new Promise(r => setImmediate(r));
// Sends and confirms, as a listener that answers 200.
const deliver = async page => { page.send(); page.sends.at(-1).ok({ ok: true }); await settled(); };
const find = (page, ts) => page.entries.find(en => en.d.ts === ts);
const facts = (page, ts) => { const en = find(page, ts); return en ? { sent: en.sent, done: en.done, since: en.since } : null; };
const texts = page => page.entries.map(en => en.d.text).join(',');
const counts = page => page.due() + '/' + page.owed();
// The circle at a moment: the numbers that show their check, the phase and the count on the circle.
const at = (page, t) => { clock = t; const phase = page.tick(t); return t + ':' + (page.shown() || '-') + ' ' + (phase || 'C') + ' ' + page.counted(); };
// A page whose first n pins were sent at time 0.
const sentAt0 = async (n, stamps = RUN) => {
  clock = 0;
  const page = load(stamps);
  for (let ts = 1; ts <= n; ts++) page.add('p' + ts, ts);
  await deliver(page);
  return page;
};
const RUN = { __craftAnnotateRun: '3@2026-12-27T00:00:00Z' };
const BAKED = v => ({ __craftAnnotateBaked: true, __craftAnnotateVersion: v });
const out = x => console.log(typeof x === 'string' ? x : JSON.stringify(x));

const cases = {
  async otherId() {
    const got = [];
    for (const [a, b] of [[RUN, { __craftAnnotateRun: '9@2026-12-28T00:00:00Z' }], [BAKED('aaaaaaaaaaaaaaaa'), BAKED('bbbbbbbbbbbbbbbb')],
      [{ __craftAnnotateBase: '/__craft__', __craftAnnotateCode: 'one' }, { __craftAnnotateBase: '/__craft__', __craftAnnotateCode: 'two' }]]) {
      const first = load(a);
      first.add('sent one', 1);
      await deliver(first);
      first.add('unsent one', 2);
      const same = texts((() => { const p = load(a, first.storage); p.rehydrate(); return p; })());
      const next = load(b, first.storage);
      next.rehydrate();
      got.push(first.sentId().split(':')[0].split('@')[0] + ' ' + same + ' -> ' + texts(next));
    }
    out(got.join('; '));
  },
  async refresh() {
    const first = load(BAKED('aaaaaaaaaaaaaaaa'));
    first.add('a', 1);
    first.add('b', 2);
    await deliver(first);
    clock = 5000;
    first.hearNews('{"1":true}');
    clock = 9000;
    const again = load(BAKED('aaaaaaaaaaaaaaaa'), first.storage);
    const report = again.rehydrate();
    again.hearNews('{"1":true}');
    out([report.answered, facts(again, 1), facts(again, 2)]);
  },
  async answered() {
    const got = [];
    for (const news of ['{"1":true}', '{"1":true,"2":true}']) {
      const first = load(BAKED('aaaaaaaaaaaaaaaa'));
      first.add('a', 1);
      first.add('b', 2);
      await deliver(first);
      first.hearNews(news);
      const next = load(BAKED('bbbbbbbbbbbbbbbb'), first.storage);
      got.push(next.rehydrate().answered + ' ' + next.entries.length);
    }
    out(got.join('; '));
  },
  async marks() {
    const page = load(RUN);
    page.add('a', 1);
    page.add('b', 2);
    await deliver(page);
    page.add('unsent', 3);
    const state = () => [1, 2, 3].map(ts => { const f = facts(page, ts); return (f.sent ? 's' : 'u') + (f.done ? 'D' : '-'); }).join(' ');
    const got = [];
    page.hearNews('{"1":true,"3":true,"99":true}');
    got.push(state());
    page.hearNews('{"2":true}');
    got.push(state());
    page.hearNews('{"1":false}');
    got.push(state());
    page.editEntry(find(page, 2), 'b, again');
    got.push(state());
    page.hearNews('{"2":true}');
    got.push(state());
    await deliver(page);
    got.push(state());
    out(got.join(' | '));
  },
  async broken() {
    const page = load(RUN);
    page.add('a', 1);
    await deliver(page);
    clock = 7000;
    for (const text of ['[true]', 'null', '{"1":tr', '"1"', '5', '', '{"1":"yes"}']) page.hearNews(text);
    const before = facts(page, 1);
    page.hearNews('{"1":true}');
    page.hearNews('[false]');
    out([before, facts(page, 1).done]);
  },
  async route() {
    const page = load(RUN);
    page.add('a', 1);
    await deliver(page);
    page.location.pathname = '/other';
    page.checkPath();
    const away = page.entries.length;
    page.hearNews('{"1":true}');
    page.location.pathname = '/page';
    page.checkPath();
    out([away, facts(page, 1).done]);
  },
  async neverSent() {
    const page = load(RUN);
    page.add('a', 1);
    page.add('b', 2);
    const got = [counts(page)];
    page.add('c', 3);
    got.push(counts(page));
    page.removeEntry(find(page, 3));
    got.push(counts(page));
    out(got.join(' ') + ' undo=' + page.undo.length);
  },
  async three() {
    const page = load(RUN);
    page.add('a', 1);
    await deliver(page);
    page.removeEntry(find(page, 1));
    page.add('b', 2);
    page.add('c', 3);
    out(counts(page));
  },
  async restore() {
    const page = load(RUN);
    [1, 2, 3].forEach(ts => page.add('p' + ts, ts));
    await deliver(page);
    page.hearNews('{"2":true}');
    page.removeEntry(find(page, 2));
    const gone = texts(page);
    const again = load(RUN, page.storage);
    again.rehydrate();
    again.restore();
    const at = again.entries.findIndex(en => en.d.ts === 2);
    const old = load(BAKED('aaaaaaaaaaaaaaaa'));
    old.add('from the last round', 1);
    await deliver(old);
    old.removeEntry(find(old, 1));
    const next = load(BAKED('bbbbbbbbbbbbbbbb'), old.storage);
    next.rehydrate();
    const owedBefore = next.owed();
    const offered = next.restorable().length;
    next.restore();
    out([gone, texts(again), at, again.entries[at].sent, again.entries[at].done, again.entries[at].d.n, again.undo.length,
      owedBefore, next.entries.length, next.undo.length, offered]);
  },
  async midSend() {
    const got = [];
    for (const ok of [true, false]) {
      const page = load(RUN);
      page.add('a', 1);
      page.add('b', 2);
      page.send();
      page.removeEntry(find(page, 1));
      page.add('late', 3);
      page.removeEntry(find(page, 3));
      page.sends[0].ok({ ok });
      await settled();
      const after = counts(page) + ' undo=' + page.undo.length;
      await deliver(page);
      got.push(after + ' next=' + JSON.stringify(page.sends[1].body.deleted));
    }
    out(got.join('; '));
  },
  async oldList() {
    const storage = memory();
    storage.setItem('ca-undo:/page', '[1700000000001,1700000000002]');
    const page = load(RUN, storage);
    page.rehydrate();
    const before = counts(page);
    page.restore();
    page.send();
    const body = page.sends[0].body;
    page.sends[0].ok({ ok: true });
    await settled();
    out([before, body.deleted, body.pins.length, 'probes' in body, page.undo.length, storage.getItem('ca-undo:/page')]);
  }
};

Object.assign(cases, {
  async pace() {
    const page = await sentAt0(3);
    page.hearNews('{"3":true,"1":true,"2":true}');
    out([0, 2199, 2200, 4399, 4400, 6599, 6600, 7199, 7200, 8299, 8300].map(t => at(page, t)).join(' | '));
  },
  async joins() {
    const page = await sentAt0(4);
    page.hearNews('{"1":true,"2":true,"3":true}');
    const got = [at(page, 3000)];
    page.hearNews('{"1":true,"2":true,"3":true,"4":true}');
    got.push(...[4400, 6600, 8799, 8800, 9399, 9400].map(t => at(page, t)));
    out(got.join(' | '));
  },
  async twoOfThree() {
    const page = await sentAt0(3);
    page.hearNews('{"1":true,"2":true}');
    out([2200, 4400, 7000, 60000].map(t => at(page, t)).join(' | '));
  },
  async lastTaken() {
    const got = [];
    for (const [when, how] of [[3000, 'undo'], [100, 'undo'], [3000, 'edit']]) {
      const page = await sentAt0(2);
      page.hearNews('{"1":true}');
      at(page, when);
      if (how === 'undo') page.removeEntry(find(page, 2));
      else page.editEntry(find(page, 2), 'other words');
      const seen = [];
      for (let t = when; t <= when + 6000; t += 100) { clock = t; seen.push(page.tick(t) || 'C'); }
      got.push(how + ' at ' + when + ': ' + seen.filter((p, i) => p !== seen[i - 1]).join('>') + ' ' + page.counted());
    }
    out(got.join('; '));
  },
  async onlyUndo() {
    const page = await sentAt0(1);
    page.hearNews('{"1":true}');
    at(page, 2200);
    at(page, 9000);
    page.removeEntry(find(page, 1));
    clock = 10000;
    await deliver(page);
    out([10000, 10599, 10600, 11699, 11700].map(t => at(page, t)).join(' | '));
  },
  async quiet() {
    const page = await sentAt0(1);
    const got = [at(page, 179999), at(page, 180000)];
    const again = load(RUN, page.storage);
    again.rehydrate();
    got.push(at(again, 180000));
    clock = 200000;
    page.hearNews('{"1":true}');
    got.push(at(page, 200000), at(page, 202200));
    out(got.join(' | '));
  },
  async moves() {
    const page = await sentAt0(2);
    clock = 170000;
    page.hearNews('{"1":true}');
    out([172200, 180000, 349999, 350000].map(t => at(page, t)).join(' | '));
  },
  async neverStuck() {
    const page = await sentAt0(1, BAKED('aaaaaaaaaaaaaaaa'));
    out([180000, 3600000].map(t => at(page, t)).join(' | '));
  }
});

// Answers the newest send as a listener does, with what it holds as done.
const answer = async (page, done) => {
  page.sends.at(-1).ok({ ok: true, json: () => Promise.resolve({ done }) });
  await settled();
  await settled();
};

Object.assign(cases, {
  async resend() {
    const page = await sentAt0(2);
    page.hearNews('{"1":true,"2":true}');
    page.editEntry(find(page, 1), 'other');
    page.editEntry(find(page, 1), 'p1');
    page.send();
    await answer(page, { 1: true, 2: false });
    const restored = [facts(page, 1).done, facts(page, 2).done];
    const lost = load(RUN);
    lost.add('a', 1);
    lost.send();
    lost.sends[0].no(new Error('reply lost'));
    await settled();
    lost.hearNews('{"1":true}');
    lost.send();
    await answer(lost, { 1: true });
    out([restored, facts(lost, 1).sent, facts(lost, 1).done]);
  }
});

// --- the whole source on a stand-in page -------------------------------------------------------
// Just enough DOM for the install and for one pin dropped through the overlay's own handlers.
const standIn = storage => {
  const made = [];
  const element = tag => {
    const listeners = {};
    const classes = new Set();
    const node = {
      tagName: String(tag).toUpperCase(), nodeType: 1, children: [], style: {}, isConnected: true, value: '', textContent: '',
      classList: { add: c => classes.add(c), remove: c => classes.delete(c), contains: c => classes.has(c),
        toggle: (c, on) => { if (on) classes.add(c); else classes.delete(c); }, [Symbol.iterator]: () => classes.values(), get length() { return classes.size; } },
      setAttribute() {}, getAttribute: () => null, hasAttribute: () => false, focus() {}, remove() {},
      appendChild(c) { this.children.push(c); return c; }, insertBefore(c) { this.children.push(c); return c; },
      get firstChild() { return this.children[0]; }, get childElementCount() { return this.children.length; },
      addEventListener(type, fn) { (listeners[type] = listeners[type] || []).push(fn); },
      fire(type, e) { (listeners[type] || []).forEach(fn => fn(e)); },
      closest: () => null, getBoundingClientRect: () => ({ left: 0, top: 0, right: 10, bottom: 10, width: 10, height: 10 })
    };
    made.push(node);
    return node;
  };
  const listeners = {};
  const document = { head: element('head'), body: element('body'), documentElement: element('html'), styleSheets: [],
    createElement: element, createElementNS: (ns, tag) => element(tag), getElementById: () => null, querySelector: () => null, querySelectorAll: () => [],
    addEventListener: (type, fn) => { (listeners[type] = listeners[type] || []).push(fn); }, removeEventListener() {} };
  const window = { addEventListener() {}, removeEventListener() {}, scrollX: 0, scrollY: 0, innerWidth: 800, innerHeight: 600 };
  const env = {
    window, document, location: { pathname: '/page', hash: '', origin: 'http://localhost', href: 'http://localhost/page', search: '' },
    MutationObserver: class { observe() {} disconnect() {} }, requestAnimationFrame: () => 1,
    sessionStorage: memory(), CSS: { escape: s => s }, crypto: require('crypto').webcrypto
  };
  Object.defineProperty(env, 'localStorage', { enumerable: true, get: storage });
  const names = Object.keys(env);
  // localStorage is read through the getter on every use, so a blocked one throws where the real one does.
  new Function('env', 'with (env) {\n' + SRC + '\n}')(env);
  const byId = id => made.find(n => n.id === id);
  const pin = text => {
    byId('ca-toggle').fire('click', { stopPropagation() {} });
    const target = element('p');
    listeners.click.forEach(fn => fn({ target, pageX: 5, pageY: 6, preventDefault() {}, stopPropagation() {} }));
    const box = made.filter(n => n.tagName === 'TEXTAREA').at(-1);
    box.value = text;
    box.fire('keydown', { key: 'Enter', shiftKey: false, preventDefault() {} });
    return made.filter(n => n.className === 'ca-pin').map(n => n.title);
  };
  // A new comment, a key pressed outside its box, then Enter in the box: a closed box saves nothing.
  const pressed = (text, key) => {
    byId('ca-toggle').fire('click', { stopPropagation() {} });
    listeners.click.forEach(fn => fn({ target: element('p'), pageX: 5, pageY: 6, preventDefault() {}, stopPropagation() {} }));
    const box = made.filter(n => n.tagName === 'TEXTAREA').at(-1);
    box.value = text;
    listeners.keydown.forEach(fn => fn(key));
    box.fire('keydown', { key: 'Enter', shiftKey: false, preventDefault() {} });
    return made.filter(n => n.className === 'ca-pin').some(n => n.title === text);
  };
  return { names, installed: () => !!byId('ca-strip') && window.__craftAnnotateInstalled === true, pin, pressed };
};

cases.storage = async () => {
  const holding = (pins, undo) => { const s = memory(); s.setItem('ca-annotations:/page', pins); s.setItem('ca-undo:/page', undo); return () => s; };
  const good = JSON.stringify({ n: 2, text: 'kept', x: 1, y: 2, ts: 5, selector: '#a', sent: false });
  const full = memory();
  full.setItem = () => { throw new Error('QuotaExceededError'); };
  const got = {};
  for (const [name, storage] of [
    ['broken', holding('[{"n":1,', '{"pin":')],
    ['nullEntry', holding('[null,7,"x",{},' + good + ']', '[null,{},{"pin":null},{"pin":{"n":1}},true]')],
    ['blocked', () => { throw new Error('SecurityError'); }],
    ['full', () => full]]) {
    try {
      const page = standIn(storage);
      got[name] = [page.installed(), page.pin('new one')];
    } catch (e) { got[name] = e.message; }
  }
  out(got);
};

cases.escape = async () => {
  const keys = [{ key: 'Escape' }, { key: 'Escape', isComposing: true }, { key: 'Escape', keyCode: 229 }];
  out(keys.map((key, i) => standIn(memory).pressed('words ' + i, key)));
};

// A version of a mockup page, baked in one session and answering the sends up to `through`.
const VERSION = (v, through, code = 'aaaaaaaa1111') => Object.assign(BAKED(v),
  { __craftAnnotateThrough: through, __craftAnnotateCode: code });
const sendAs = async (page, seq) => {
  page.send();
  page.sends.at(-1).ok({ ok: true, json: () => Promise.resolve({ seq, done: {} }) });
  await settled();
  await settled();
};
const opened = (stamps, from) => { const page = load(stamps, from.storage); page.rehydrate(); return page; };

Object.assign(cases, {
  async late() {
    const first = load(VERSION('a', 0));
    first.add('read', 1);
    await sendAs(first, 1);
    first.add('late', 2);
    await sendAs(first, 2);
    const next = opened(VERSION('b', 1), first);
    const kept = [texts(next), facts(next, 2).sent, next.owed()];
    const again = texts(opened(VERSION('b', 2), first));
    const after = texts(opened(VERSION('c', 2), first));
    out(kept.concat(again, after));
  },
  async lateOtherSession() {
    const first = load(VERSION('a', 0));
    first.add('old session', 1);
    await sendAs(first, 7);
    out(texts(opened(VERSION('b', 0, 'bbbbbbbb2222'), first)));
  },
  async lateUndone() {
    const first = load(VERSION('a', 0));
    first.add('late', 1);
    await sendAs(first, 2);
    first.removeEntry(find(first, 1));
    const next = opened(VERSION('b', 1), first);
    const offered = next.restorable().length;
    next.restore();
    out([offered, texts(next), next.undo.length]);
  }
});

cases[scenario]().catch(e => { out('THREW ' + e.message); });
JSEOF

run_case() { node "$TMP_DIR/cases.js" "$TMP_DIR/overlay.js" "$1" 2>&1; }

begin_test "a sent pin with another id drops on load, an unsent pin stays"
assert_eq "for run, version and dial ids" \
  "3 sent one,unsent one -> unsent one; v sent one,unsent one -> unsent one; d sent one,unsent one -> unsent one" "$(run_case otherId)"

begin_test "a refresh with the same version keeps sent pins and their checks"
assert_eq "not answered, the check and the wait as they were" \
  '[false,{"sent":true,"done":true,"since":5000},{"sent":true,"done":false,"since":5000}]' "$(run_case refresh)"

begin_test "a new version with an unfinished sent pin reports answered; with none it does not"
assert_eq "answered and the pins left" "true 0; false 0" "$(run_case answered)"

begin_test "news marks only the sent pins it names, false takes a check away, and an edited pin stays unmarked when old news comes again"
assert_eq "pins 1, 2 sent and 3 unsent after each step" \
  "sD s- u- | sD sD u- | s- sD u- | s- u- u- | s- u- u- | s- s- s-" "$(run_case marks)"

begin_test "news that is an array, null or broken JSON changes nothing"
assert_eq "nothing moved, and later good news still lands" '[{"sent":true,"done":false,"since":1000},true]' "$(run_case broken)"

begin_test "a pin finished while its route was closed is done when that route opens"
assert_eq "no pins away, done on return" '[0,true]' "$(run_case route)"

begin_test "undoing a never-sent pin leaves due and owed as if it was never made"
assert_eq "due/owed before, with and after" "2/2 3/3 2/2 undo=0" "$(run_case neverSent)"

begin_test "two unsent pins and one undo give due 3 and owed 3"
assert_eq "due/owed" "3/3" "$(run_case three)"

begin_test "undo then restore returns the pin at index 1 of 3 with its check"
assert_eq "place, state and number; an undo from the last mockup version is not brought back and stays to be sent" \
  '["p1,p3","p1,p2,p3",1,true,true,2,0,1,0,1,0]' "$(run_case restore)"

begin_test "a send of words already finished shows them done, also after a reply that was lost"
assert_eq "done from the reply, news already heard kept over it; the lost pin sent and done" \
  '[[true,true],true,true]' "$(run_case resend)"

begin_test "Escape outside the box, or ending a composed word, keeps what is being written"
assert_eq "the draft is saved after each of the three keys" '[true,true,true]' "$(run_case escape)"

begin_test "a pin undone while its first send is out counts after a 200 and is gone after a failure"
assert_eq "due/owed and the list after each end, and what the next send withdraws" \
  "1/2 undo=1 next=[1]; 1/1 undo=0 next=[]" "$(run_case midSend)"

begin_test "the old stored undo list of numbers still sends"
assert_eq "counted, kept by restore, sent with the run page's probe, then cleared" \
  '["2/2",[1700000000001,1700000000002],0,true,0,null]' "$(run_case oldList)"

begin_test "broken JSON, a null entry and a blocked localStorage each still install and take a pin"
assert_eq "installed, and the pins on the page" \
  '{"broken":[true,["new one"]],"nullEntry":[true,["kept","new one"]],"blocked":[true,["new one"]],"full":[true,["new one"]]}' "$(run_case storage)"

begin_test "three pins finished together get checks at 2200, 4400 and 6600ms, full until 7200, check until 8300, then C"
assert_eq "checked pins, phase and count at each edge" \
  "0:- work 3 | 2199:- work 3 | 2200:1 work 2 | 4399:1 work 2 | 4400:12 work 1 | 6599:12 work 1 | 6600:123 full 0 | 7199:123 full 0 | 7200:123 check 0 | 8299:123 check 0 | 8300:123 C 0" "$(run_case pace)"

begin_test "a fourth pin finished at 3000ms gets its check at 8800ms"
assert_eq "it joins the end of the count" \
  "3000:1 work 3 | 4400:12 work 2 | 6600:123 work 1 | 8799:123 work 1 | 8800:1234 full 0 | 9399:1234 full 0 | 9400:1234 check 0" "$(run_case joins)"

begin_test "two of three finished: count rests at 1 and phase stays work"
assert_eq "no full, no check" "2200:1 work 2 | 4400:12 work 1 | 7000:12 work 1 | 60000:12 work 1" "$(run_case twoOfThree)"

begin_test "undoing the last unfinished pin gives C and never check"
assert_eq "the phases seen for six seconds, undone or edited, after or during the count" \
  "undo at 3000: C 1; undo at 100: work>C 1; edit at 3000: C 1" "$(run_case lastTaken)"

begin_test "a send with only an undo goes full, check, C"
assert_eq "600ms then 1100ms from the confirmation" \
  "10000:- full 0 | 10599:- full 0 | 10600:- check 0 | 11699:- check 0 | 11700:- C 0" "$(run_case onlyUndo)"

begin_test "nothing for 179,999ms is work, 180,000ms is stuck, and a pin finished later resumes"
assert_eq "the edge, the same after a reload, then the count" \
  "179999:- work 1 | 180000:- stuck 1 | 180000:- stuck 1 | 200000:- work 1 | 202200:1 full 0" "$(run_case quiet)"

begin_test "news at 170,000ms for one of two pins moves the wait to 350,000ms"
assert_eq "three minutes from the last news" \
  "172200:1 work 1 | 180000:1 work 1 | 349999:1 work 1 | 350000:1 stuck 1" "$(run_case moves)"

begin_test "a baked page never goes stuck, however long"
assert_eq "at three minutes and at an hour" "180000:- work 1 | 3600000:- work 1" "$(run_case neverStuck)"

begin_test "a pin sent after the last send a new version answers stays as sent, until a version answers it"
assert_eq "kept, sent and owed; still there after a later bake of that version; cleared by the next one" \
  '["late",true,1,"late",""]' "$(run_case late)"

begin_test "a send number from another session does not keep a pin"
assert_eq "the older session's pin is cleared by the new version" "" "$(run_case lateOtherSession)"

begin_test "an undone pin the new version did not answer can still be put back"
assert_eq "offered, back on the page and off the undo list" '[1,"late",0]' "$(run_case lateUndone)"

finish_tests "test-annotate-overlay-data"

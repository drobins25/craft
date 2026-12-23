# Annotate overlay

The comment-mode overlay that lets someone point at a page and have Claude read what they said. It is one self-contained script, and every delivery installs this same source unchanged:

- **Served through a door**, the annotate flow's only delivery: `annotate-run.sh open` (or `begin --page`) gives the page's site a local address inside the listener, and every page served there carries a small snippet that stamps the page and loads `/__craft__/overlay.js` from that same address. The page opens in the user's own browser; nothing drives it.
- **Served by the listener** to a project page (localhost, 127.0.0.1 or file://) that is not behind a door: `GET /overlay.js` returns the fence below, and `annotate-run.sh loader` prints the one line that loads it. No flow here runs that line; it stays for a page that loads the sheet itself.
- **Spliced by `bake`** for a mockup round: `annotate-run.sh bake` writes the stamps and the fence into the page file, which opens from disk in the user's own browser. A baked page takes the mockup's live tweaks from the listener (see [The stamps](#the-stamps)).

The listener and `bake` read the fence below at run time, through one extractor, so every delivery is the same bytes. Nothing in the script knows which delivery it came from except two stamps the delivering flow writes into the page first (see [The stamps](#the-stamps)).

The script is the only copy. Flows reference this file and never retype, trim, or fork the block below, because a second copy drifts and a drifted overlay posts to the wrong place or leaves nodes behind.

## What the overlay does

A strip with three controls sits in a corner of the page: `COMMENT MODE: OFF` / `COMMENT MODE: ON`, `CLEAR PINS`, and `SEND TO CLAUDE`, with a `MARKUP - N marks` readout. With comment mode on, a thin red proof border frames the viewport and a click on any element opens a comment box. Saving it drops a numbered pin anchored to that element. Clicking a pin opens a popover with the full comment, plus EDIT and DELETE. `SEND TO CLAUDE` posts the full current set to the session's capture channel. `CLEAR PINS` tells the channel the set is void, then wipes the page.

The page under review stays the hero. There is no tint, dim, or shadow over the page: comment mode is carried by the border, the strip, and the pins, because the people using this judge the page pixel by pixel.

## Rules the source keeps, and what each protects

- **Install guard.** The source opens with `if (window.__craftAnnotateInstalled) return;`. A page that is re-injected after navigation, or injected twice by mistake, must not grow two strips. The canonical clear deletes the flag so a deliberate re-install still works.
- **Placement.** The style element goes in `head`; the sheet and strip go in `body` as the last children. Framework re-renders reconcile only their own root, so anything appended inside it is eventually eaten. Pins are inserted just before the strip so the strip stays last.
- **Namespaced handles.** `ca-style`, `ca-sheet`, `ca-strip` are ids; every other real node carries `data-craft-annotate-injected`. The canonical clear is total by construction because of that attribute. The overlay never sets the marker owned by the dial flow, because dial's clear runs unconditionally on arrival, while review flows clear annotate only through `review-clear`, which leaves the page alone during an open run.
- **No port in the source.** A page served through a door talks to the address it was loaded from: the channel base is `location.origin + window.__craftAnnotateBase`, so no page policy can block it and it works behind any front door that serves the page at the root of its own address. It is never a bare path, because a page's `<base>` would send it elsewhere. Any other page uses `'http://127.0.0.1:' + window.__craftAnnotatePort`: each session's listener has its own OS-assigned port, stamped into its own pages, and a literal in shared source would point every page at one session. With neither stamp SEND shows `NOT ARMED - no craft session listening` while everything else keeps working locally. A request that fails outright (the listener is down, or the browser refused to send it) shows `CAN'T REACH CRAFT - PINS SAVED ON THIS PAGE`: the pins are still in the page's local storage, and SEND works again once the listener is back.
- **Inert until asked.** An injected page makes no network request before a user gesture. The loader's one script request is the delivery itself, made by the flow and never by the overlay. Only a page stamped as baked opens the event stream, exactly once at load, and reloads itself on the `reload` event; it also fetches the mockup's own sheet, `GET /live.css`, at load, on each `live` event and when its stream reopens, and answers each `live` event with a report like a run page's, with no run. Two exceptions, because the flow's own delivery is the ask: a page stamped with a run id (see [The stamps](#the-stamps)) fetches the session sheet and holds the change stream from install, and a page served through a door holds the change stream from install with or without a run, so it can be told to reload when a run begins and to leave when it ends. A page the loader line put the sheet on, with no run, stays inert. A dropped stream retries quietly with a bounded backoff, and a change stream that never opened gives up after a few tries; a door page never gives up, retries at least every 3 seconds, and fetches the sheet again when it reconnects, because its listener may be restarting behind it. There is no polling.
- **Honest confirmation.** `RETURNED` is stamped only inside the resolved-200 branch of the SEND post, and every pin in the delivered set then gains a visible sent-stamp. A non-200 reply shows `NOT ARMED - no craft session listening` and stamps nothing. A request that fails outright is no answer from craft at all: it shows `CAN'T REACH CRAFT - PINS SAVED ON THIS PAGE` and stamps nothing. A refused code is still `NOT ARMED`. Every other channel failure is quiet; SEND alone is loud. A stamp written from a swallowed error is a lie the user acts on.
- **Send-only.** The only request carrying pins is the one inside the SEND handler. Unsent pins live in the page and in local storage and nowhere else, so a pin the user never sent can never reach the channel.
- **SEND commits first.** An open comment box is saved through the normal save path before the set is collected, so a comment mid-typing is never dropped from the set it visibly belongs to.
- **CLEAR is authoritative.** The clear post goes first, then the wipe of DOM nodes, in-memory state, the counter, and the page-path-keyed storage entry. The post does not wait on the wipe and the wipe does not wait on the post. The strip then reads `CLEARED` and `MARKUP - 0 marks`.
- **Numbers are labels.** Deleting a pin renumbers the survivors contiguously. Nothing outside the page reasons about a pin's number as an identity.
- **Detached pins.** A pin whose anchor no longer resolves after a live edit docks above the strip in a flagged detached state, keeping its number and comment. Pins are re-checked when the page changes, not only on the next overlay event. A comment never silently vanishes.
- **Text, never markup.** Comments are written with `textContent`. A comment containing `<` must render as typed, not execute.
- **Storage keyed by page path.** Pins rehydrate from local storage under a key that includes the page path, plus the hash route when the app routes with the hash: a fragment that starts with `#/` or `#!/` is a route, its own query cut off; any other fragment is an in-page anchor and changes nothing. The pin's `page` carries the same hash route, so a pin names the route it was made on. Browsers treat all local files as one storage origin, so an unkeyed store bleeds stale pins across unrelated pages. The key is read from the path and hash route at every access, so it follows client-side navigation, by path or by hash: the old path's pins are hidden and wait in storage until the user returns, and the new path's pins show without a click. Storage is best-effort: unavailable storage means memory-only pins and no error.
- **One component lookup.** The source sets `window.__craftAnnotateComponentOf = componentOf;` right after defining it, so the pin-to-source probe asks the page for the component of any element, an ancestor included, instead of carrying a second copy of the fiber walk that would drift. The rule walker is the same: the source sets `window.__craftAnnotateProbe` to the one walker that finds the stylesheet rules matching a pin's element, and the page's own probe at SEND and in its report after an apply only calls it, so the walk lives once. The annotate clear deletes neither: the next install overwrites them.
- **Measure, never guess.** On a sheet event a run-stamped page re-fetches the session sheet, waits until the change has landed, then reports to the channel what the page itself measured for each changed block: the computed values, the first matching element's box in document coordinates, the view and the page size, whether that element's center is inside the view, and what is painted on top of it. The hit test skips the overlay's own nodes, so a pin dropped where the user clicked never reads as covering the element. An element with `pointer-events: none` is not hit-tested, and a center outside the view is reported as such rather than tested. The page measures once the page's own fades and other finite animations have finished, waiting at most a second; endless animations are not waited on, and the page's motion is never changed to get a reading. The page never scrolls to measure: the user's view is theirs.
- **Receipts come from the pin's own tab.** Every page keeps a tab id in `sessionStorage`, so it survives a reload, and names it, its page and its run on the change stream, on a SEND and on its report. A duplicated tab starts with a copy of that storage; the listener sees the id already connected and sends `event: view` with a new one, which the page keeps. A route change reopens the change stream so the listener knows the page the tab is on now. The listener counts a report for a change only from the current run and the page the pin was made on, and from the tab that last sent that pin while it is connected; any other report is answered `{"ok": true, "counted": false}`. The address with its `?` part and the window size travel with a SEND and a report and are held in memory only.
- **Undo is explicit.** Deleting a pin that was sent in this run puts its timestamp on an undo list kept in local storage, posted with the next SEND so its change is withdrawn. Clearing pins empties the list and adds nothing, so a clear can never read as "undo everything". The readout names pending undos until the next SEND.
- **Stale sent pins drop.** A page stamped with a run id discards stored pins that were sent in another run, or in none; unsent pins always stay. A page without the stamp drops nothing.
- **Tabs.** A browser allows 6 connections per address and the app needs some, so a door holds at most 4 streams per browser. A fifth ends the oldest, whose strip then reads `PAUSED - TOO MANY TABS OPEN, RELOAD TO USE THIS ONE`.
- **The hidden copy.** Craft keeps a browser of its own (playwright-cli, headless, at the user's window size) on the same door, and each change goes onto it before the user's page gets it. That tab is marked by the door's look route, which only craft's own browser can open, in its `sessionStorage`, so it stays marked over every reload and move. A marked page draws no strip, sheet or pins, sends no pins and clears nothing; the listener never counts its report as a receipt, nor its stream as a page of the user's. It asks for the sheet with `look=1` and gets the last try laid over it, which no other page asks for. When the command that looks at it sends `event: go` (the address with its `?` part, the scroll and an id, over its stream only), it moves there through the look route of that door unless it is already on that address, takes the scroll, fetches the sheet again, waits for fades, then posts `/look/here` with where it arrived. Scrolling to the user's scroll is the one scroll the overlay makes, and only there: the user's own view is never moved.
- **Back to the app.** When the run ends, a door page is sent to the same path on the app's own address. A browser will not follow a link to a `file:` page, so a page from a file removes the sheet and the changes in place instead.
- **Total teardown.** Every document-level handler, the page-change observer and the stream stop themselves the moment the strip is no longer attached, so a clear followed by a re-install never leaves a ghost handler creating pins.
- **Self-styled strip.** The host page's reset is hostile by default. The strip pins `position: fixed` at `z-index: 2147483000` and sets its own font, size, line height, colour, background, and box sizing.
- **Motion.** The sheet fades in over 200ms and out over 120ms; a pin settles in 150ms; the send button lifts 4px while the request is in flight. Under `prefers-reduced-motion: reduce` every duration is 0 and the stamps still show.

## The overlay source

The whole block is one self-invoking expression: served or baked, it runs as is. The `CA` constants at the top are the only definition of the overlay's colours and geometry; they are local to this script and are not read from, or written to, any page palette or shared style source.

```overlay-source
(() => {
  if (window.__craftAnnotateInstalled) return;
  window.__craftAnnotateInstalled = true;

  const CA = {
    proofBorder: '2px solid #c8102e',
    pinMark: '#c8102e',
    pinText: '#ffffff',
    stripBg: 'rgba(16,16,19,0.95)',
    stripText: '#e8eaef',
    stripEdge: 'rgba(210,215,225,0.3)',
    stripActionHover: 'rgba(210,215,225,0.55)',
    commentSurface: '#ffffff',
    commentShadow: '0 8px 30px rgba(0,0,0,0.35)',
    commentText: '#111111',
    mono: 'ui-monospace,Menlo,Consolas,monospace',
    sans: 'system-ui,-apple-system,Segoe UI,sans-serif',
    zTop: 2147482999
  };
  const MARK = 'data-craft-annotate-injected';
  const NOT_ARMED = 'NOT ARMED - no craft session listening';
  const CANT_REACH = "CAN'T REACH CRAFT - PINS SAVED ON THIS PAGE";
  const PAUSED = 'PAUSED - TOO MANY TABS OPEN, RELOAD TO USE THIS ONE';
  // The overlay's own nodes: the clear fence's list. Measurement never counts them.
  const OWN = '#ca-style,#ca-sheet,#ca-strip,[' + MARK + '],.ca-pin,.ca-popover,.ca-box';
  // The hidden copy: craft's own browser, marked by the door's look route in this tab's sessionStorage.
  // It draws no strip or pins and sends no pins; it shows each change before the user's page gets it.
  const looking = !!window.__craftAnnotateBase && (() => {
    try { return sessionStorage.getItem('ca-look') === '1'; } catch (e) { return false; }
  })();

  const css = [
    '#ca-sheet{position:fixed;top:0;left:0;right:0;bottom:0;box-sizing:border-box;border:' + CA.proofBorder + ';pointer-events:none;opacity:0;transition:opacity 120ms ease;z-index:2147482990}',
    'body.ca-mode #ca-sheet{opacity:1;transition-duration:200ms}',
    '#ca-strip{position:fixed;right:16px;bottom:16px;z-index:2147483000;display:flex;align-items:center;gap:10px;box-sizing:border-box;padding:8px 10px;border-radius:8px;font-family:' + CA.mono + ';font-size:12px;line-height:1.2;color:' + CA.stripText + ';background:' + CA.stripBg + ';text-align:left;letter-spacing:.05em}',
    '#ca-strip *{box-sizing:border-box}',
    '#ca-strip button{margin:0;font:600 12px/1.2 ' + CA.mono + ';letter-spacing:.05em;text-transform:none;color:' + CA.stripText + ';background:transparent;border:1px solid ' + CA.stripEdge + ';border-radius:8px;padding:8px 14px;cursor:pointer;transition:transform 150ms ease,border-color 150ms ease}',
    '#ca-clear:hover,#ca-send:hover{border-color:' + CA.stripActionHover + '}',
    '#ca-send.ca-lift{transform:translateY(-4px)}',
    '#ca-toggle.on{border-color:' + CA.pinMark + ';color:' + CA.pinText + '}',
    '#ca-readout{white-space:nowrap}',
    '#ca-status{white-space:nowrap;font-weight:700}',
    '#ca-status:empty{display:none}',
    '.ca-pin{position:absolute;z-index:' + CA.zTop + ';width:22px;height:22px;margin:0;padding:0;box-sizing:border-box;border-radius:50%;border:2px solid ' + CA.pinMark + ';background:' + CA.pinMark + ';color:' + CA.pinText + ';font:700 11px/1 ' + CA.mono + ';display:flex;align-items:center;justify-content:center;cursor:pointer;transform:translate(-11px,-11px);animation:ca-settle 150ms ease}',
    '@keyframes ca-settle{from{transform:translate(-11px,-11px) scale(.6)}to{transform:translate(-11px,-11px) scale(1)}}',
    '.ca-pin.ca-sent{background:' + CA.commentSurface + ';color:' + CA.pinMark + '}',
    '.ca-pin.ca-sent::after,.ca-pin.ca-detached::after{position:absolute;top:50%;left:100%;margin-left:4px;transform:translateY(-50%);padding:1px 3px;border:1px solid ' + CA.pinMark + ';background:' + CA.commentSurface + ';color:' + CA.pinMark + ';font:700 8px/1 ' + CA.mono + ';letter-spacing:.08em;white-space:nowrap}',
    '.ca-pin.ca-sent::after{content:"SENT"}',
    '.ca-pin.ca-detached{position:fixed;transform:none;animation:none;border-style:dashed;background:' + CA.commentSurface + ';color:' + CA.pinMark + '}',
    '.ca-pin.ca-detached::after{content:"DETACHED";left:auto;right:100%;margin:0 4px 0 0}',
    '.ca-box,.ca-popover{position:absolute;z-index:' + CA.zTop + ';box-sizing:border-box;background:' + CA.commentSurface + ';color:' + CA.commentText + ';box-shadow:' + CA.commentShadow + ';border-radius:8px;padding:8px 10px;font:12.5px/1.4 ' + CA.sans + ';text-align:left}',
    '.ca-box textarea{display:block;width:240px;height:60px;margin:0;padding:0;box-sizing:border-box;background:transparent;color:' + CA.commentText + ';border:none;outline:none;font:12.5px/1.4 ' + CA.sans + ';resize:none}',
    '.ca-hint{margin-top:4px;font:10px/1.2 ' + CA.mono + ';color:#555555}',
    '.ca-popover{max-width:260px}',
    '.ca-popover b{display:block;margin-bottom:4px;font:700 11px/1.2 ' + CA.mono + ';color:' + CA.pinMark + ';letter-spacing:.05em}',
    '.ca-popover p{margin:0;white-space:pre-wrap;overflow-wrap:anywhere}',
    '.ca-popover textarea{display:block;width:240px;height:60px;margin:0;padding:4px;box-sizing:border-box;font:12.5px/1.4 ' + CA.sans + ';color:' + CA.commentText + ';background:#ffffff;border:1px solid #bbbbbb;resize:none}',
    '.ca-popover .ca-actions{display:flex;gap:8px;margin-top:8px}',
    '.ca-popover button{margin:0;padding:3px 8px;font:700 10px/1.2 ' + CA.mono + ';letter-spacing:.06em;color:' + CA.commentText + ';background:#ffffff;border:1px solid #bbbbbb;border-radius:6px;cursor:pointer}',
    'body.ca-mode,body.ca-mode *{cursor:crosshair !important}',
    'body.ca-mode #ca-strip button,body.ca-mode .ca-pin,body.ca-mode .ca-popover button{cursor:pointer !important}',
    'body.ca-mode .ca-box textarea,body.ca-mode .ca-popover textarea{cursor:text !important}',
    '@media (prefers-reduced-motion: reduce){#ca-sheet,#ca-strip button,.ca-pin{transition-duration:0ms !important;animation-duration:0ms !important}}'
  ].join('') + (looking ? '#ca-sheet,#ca-strip,.ca-pin,.ca-box,.ca-popover{display:none !important}' : '');

  const mk = (tag, cls) => {
    const el = document.createElement(tag);
    if (cls) el.className = cls;
    el.setAttribute(MARK, '');
    return el;
  };

  const style = document.createElement('style');
  style.id = 'ca-style';
  style.textContent = css;
  document.head.appendChild(style);

  const sheet = document.createElement('div');
  sheet.id = 'ca-sheet';
  document.body.appendChild(sheet);

  const strip = document.createElement('div');
  strip.id = 'ca-strip';
  const readout = mk('span');
  readout.id = 'ca-readout';
  const status = mk('span');
  status.id = 'ca-status';
  const clearBtn = mk('button');
  clearBtn.id = 'ca-clear';
  clearBtn.textContent = 'CLEAR PINS';
  const sendBtn = mk('button');
  sendBtn.id = 'ca-send';
  sendBtn.textContent = 'SEND TO CLAUDE';
  const toggle = mk('button');
  toggle.id = 'ca-toggle';
  toggle.textContent = 'COMMENT MODE: OFF';
  [readout, status, clearBtn, sendBtn, toggle].forEach(el => strip.appendChild(el));
  document.body.appendChild(strip);

  let entries = [];
  let seq = 0;
  let mode = false;
  let sending = false;
  let openBox = null;
  let openPop = null;
  let stream = null;
  let retryTimer = null;
  let undo = [];

  // A page served through a door talks to the address it was loaded from, under the stamped base; a
  // baked or loader page talks to the listener's port. Never a bare path: a page's <base> would redirect it.
  const base = () => window.__craftAnnotateBase ? location.origin + window.__craftAnnotateBase
    : (window.__craftAnnotatePort ? 'http://127.0.0.1:' + window.__craftAnnotatePort : null);
  // The one place a listener address is built: every request and the stream go through it, and each
  // carries the session code the loader, stamp or bake wrote beside the port.
  const channelUrl = path => {
    return base() + path + (path.indexOf('?') < 0 ? '?' : '&') + 'code=' + encodeURIComponent(window.__craftAnnotateCode || '');
  };
  const say = text => { status.textContent = text; };
  const paintReadout = () => {
    readout.textContent = 'MARKUP - ' + entries.length + ' marks' + (undo.length ? ' - ' + undo.length + ' to undo' : '');
  };

  // A fragment that starts with #/ or #!/ is a client-side route (its own query cut off);
  // any other fragment is an in-page anchor and does not change which pins show.
  const hashRoute = () => /^#!?\//.test(location.hash) ? location.hash.split('?')[0] : '';
  const storeKey = () => 'ca-annotations:' + location.pathname + hashRoute();
  const undoKey = () => 'ca-undo:' + location.pathname + hashRoute();
  // Where a door page really is from: its site, or for a file the disk path the door's address mirrors.
  const siteRoot = () => /^file:/.test(window.__craftAnnotateSite) ? 'file://' : window.__craftAnnotateSite;
  // The page address a pin names: path plus hash route, never query or anchor; at a door, the real site's.
  const pageNow = () => (window.__craftAnnotateSite ? siteRoot() + location.pathname : location.href.split(/[?#]/)[0]) + hashRoute();
  // A stylesheet the door served is named by the real site too, so pin-to-source finds its file.
  const sheetHref = href => href && window.__craftAnnotateSite && href.indexOf(location.origin + '/') === 0
    ? siteRoot() + href.slice(location.origin.length) : (href || null);
  // The run this page was injected for, read live; absent on dial and baked pages.
  const runId = () => window.__craftAnnotateRun || null;
  // A mockup page written to disk: it takes the mockup's own sheet (live.css), never a run's.
  const baked = !!window.__craftAnnotateBaked;

  // This tab's id. sessionStorage keeps it over a reload and is copied into a duplicated tab, so the
  // listener tells a copy whose id is already connected to take the one it hands out.
  const VIEW_KEY = 'ca-view';
  const VIEW_ID = /^[0-9a-f]{32}$/;
  const keepView = v => { try { sessionStorage.setItem(VIEW_KEY, v); } catch (e) { /* storage unavailable: the id lives as long as the page */ } return v; };
  let view = (() => {
    let v = null;
    try { v = sessionStorage.getItem(VIEW_KEY); } catch (e) { v = null; }
    if (VIEW_ID.test(v || '')) return v;
    const b = new Uint8Array(16);
    crypto.getRandomValues(b);
    return keepView(Array.from(b, x => x.toString(16).padStart(2, '0')).join(''));
  })();
  // Who and where this tab is, sent with a SEND and a report: the address keeps its ? part, which the
  // listener holds in memory only.
  const tabFacts = () => ({ view: view, page: pageNow(), run: runId(), at: location.pathname + location.search,
    size: { w: window.innerWidth, h: window.innerHeight }, scroll: { x: Math.round(window.scrollX), y: Math.round(window.scrollY) } });

  const persist = () => {
    try {
      localStorage.setItem(storeKey(), JSON.stringify(entries.map(en => Object.assign({}, en.d, { sent: en.sent, sentRun: en.sentRun }))));
    } catch (e) { /* storage unavailable: pins stay memory-only */ }
  };

  const readUndo = () => {
    try {
      const stored = JSON.parse(localStorage.getItem(undoKey()) || '[]');
      return Array.isArray(stored) ? stored.filter(t => typeof t === 'number' || typeof t === 'string') : [];
    } catch (e) { return []; }
  };

  const persistUndo = () => {
    try {
      if (undo.length) localStorage.setItem(undoKey(), JSON.stringify(undo));
      else localStorage.removeItem(undoKey());
    } catch (e) { /* storage unavailable: the list stays in memory */ }
  };

  // Registers a document-level handler that unregisters itself, and stops the stream,
  // once the strip has been removed from the page.
  const on = (target, type, fn, capture) => {
    const handler = e => {
      if (!strip.isConnected) {
        target.removeEventListener(type, handler, capture);
        stopStream();
        return;
      }
      fn(e);
    };
    target.addEventListener(type, handler, capture);
  };

  const stopStream = () => {
    clearTimeout(retryTimer);
    if (stream) { stream.close(); stream = null; }
  };

  const cssPath = el => {
    const p = [];
    while (el && el.nodeType === 1 && p.length < 5) {
      let s = el.tagName.toLowerCase();
      if (el.id) { p.unshift('#' + CSS.escape(el.id)); break; }
      // The overlay puts its own classes on the page (comment mode sets ca-mode on body); a path that
      // kept one would match nothing once the mode is off.
      const own = [...el.classList].filter(c => !c.startsWith('ca-')).slice(0, 2);
      if (own.length) s += own.map(c => '.' + CSS.escape(c)).join('');
      p.unshift(s);
      el = el.parentElement;
    }
    return p.join(' > ');
  };

  // Nearest framework component name over the target and its ancestors, else null. Never throws.
  const componentOf = el => {
    try {
      for (let hops = 0; el && hops < 12; hops++, el = el.parentElement) {
        const fk = Object.keys(el).find(k => k.startsWith('__reactFiber$') || k.startsWith('__reactInternalInstance$'));
        if (fk) {
          for (let f = el[fk], d = 0; f && d < 40; f = f.return, d++) {
            const t = f.type;
            if (typeof t === 'function') return t.displayName || t.name || null;
          }
        }
        const v3 = el.__vueParentComponent;
        if (v3 && v3.type) return v3.type.name || v3.type.__name || null;
        const v2 = el.__vue__;
        if (v2 && v2.$options && v2.$options.name) return v2.$options.name;
      }
    } catch (e) {}
    return null;
  };
  window.__craftAnnotateComponentOf = componentOf;

  // Splits s on sep where it sits outside brackets, parentheses and quotes.
  const splitTop = (s, sep) => {
    const out = [];
    let depth = 0;
    let start = 0;
    let quote = '';
    for (let i = 0; i < s.length; i++) {
      const c = s[i];
      if (quote) { if (c === quote) quote = ''; }
      else if (c === '"' || c === "'") quote = c;
      else if (c === '(' || c === '[') depth++;
      else if (c === ')' || c === ']') depth--;
      else if (c === sep && depth === 0) { out.push(s.slice(start, i)); start = i + 1; }
    }
    out.push(s.slice(start));
    return out.map(x => x.trim()).filter(Boolean);
  };

  // The last compound of a selector: what the element itself must match.
  const lastCompound = s => {
    let depth = 0;
    let start = 0;
    let quote = '';
    for (let i = 0; i < s.length; i++) {
      const c = s[i];
      if (quote) { if (c === quote) quote = ''; }
      else if (c === '"' || c === "'") quote = c;
      else if (c === '(' || c === '[') depth++;
      else if (c === ')' || c === ']') depth--;
      else if (depth === 0 && (/\s/.test(c) || '>+~'.includes(c))) start = i + 1;
    }
    return s.slice(start);
  };

  // For each target, the rules in the page's own stylesheets that match its element.
  // Never throws; a sheet the page will not let us read is named in blocked.
  const probeTargets = targets => {
    const here = pageNow();
    const sheets = [];
    const blocked = [];
    for (const sh of Array.from(document.styleSheets)) {
      const owner = sh.ownerNode;
      if (owner && owner.getAttribute && (owner.id === 'ca-style' || owner.hasAttribute(MARK))) continue;
      try { sheets.push({ sh: sh, rules: sh.cssRules }); } catch (e) { blocked.push(sh.href || 'inline'); }
    }
    return targets.map(t => {
      const item = { page: t.page, ts: t.ts, selector: t.selector, found: false, component: t.component, inline: false, blocked: blocked.slice(), rules: [] };
      try {
        if (here !== t.page) return item;
        const el = document.querySelector(t.selector);
        if (!el) return item;
        item.found = true;
        item.inline = !!el.getAttribute('style');
        item.component = componentOf(el);
        let order = 0;
        const walk = (rules, sh) => {
          for (const r of Array.from(rules)) {
            try {
              if (r.selectorText !== undefined && r.type === 1) {
                order++;
                for (const sub of splitTop(r.selectorText, ',')) {
                  if (!/[.#\[]/.test(lastCompound(sub))) continue;
                  let ok = false;
                  try { ok = el.matches(sub); } catch (e) {}
                  if (!ok) continue;
                  const o = sh.ownerNode;
                  item.rules.push({ selector: sub, href: sheetHref(sh.href), devId: (o && o.getAttribute && o.getAttribute('data-vite-dev-id')) || null,
                    order: order, matches: document.querySelectorAll(sub).length });
                }
              } else if (r.cssRules) {
                if (r.media && !window.matchMedia(r.media.mediaText).matches) continue;
                walk(r.cssRules, sh);
              }
            } catch (e) {}
          }
        };
        for (const s of sheets) walk(s.rules, s.sh);
        item.rules = item.rules.slice(-40);
      } catch (e) {}
      return item;
    });
  };
  window.__craftAnnotateProbe = probeTargets;

  // The session's style element: one per page, kept last in head so it outranks the app's own sheets.
  const sessionStyle = () => {
    let el = document.getElementById('ca-session-css');
    if (!el) {
      el = document.createElement('style');
      el.id = 'ca-session-css';
      el.setAttribute(MARK, '');
    }
    document.head.appendChild(el);
    return el;
  };

  const fetchSheet = () => {
    const root = base();
    if (!root || !runId()) return Promise.reject(new Error('page is not stamped'));
    // The hidden copy asks for the sheet with the last try laid over it; the user's pages never do.
    return fetch(channelUrl('/session.css') + (looking ? '&look=1' : ''), { cache: 'no-store' })
      .then(res => {
        if (!res.ok) throw new Error('sheet ' + res.status);
        return res.text();
      })
      .then(text => {
        sessionStyle().textContent = text;
        return text;
      });
  };

  // A baked page's tweaks: the mockup's own sheet, in a style element of its own, fetched at load and on
  // each change, so a refresh keeps them.
  const fetchLive = () => {
    if (!base() || !baked) return Promise.reject(new Error('page is not baked'));
    return fetch(channelUrl('/live.css'), { cache: 'no-store' })
      .then(res => {
        if (!res.ok) throw new Error('sheet ' + res.status);
        return res.text();
      })
      .then(text => {
        let el = document.getElementById('ca-live-css');
        if (!el) {
          el = document.createElement('style');
          el.id = 'ca-live-css';
          el.setAttribute(MARK, '');
        }
        document.head.appendChild(el);
        el.textContent = text;
        return text;
      });
  };

  // The sheet is a run of blocks, each opened by its own header line; returns {key: css}.
  const splitBlocks = text => {
    const out = {};
    let key = null;
    text.split('\n').forEach(line => {
      const m = /^\/\* annotate-key ([A-Za-z0-9_-]+) \*\/$/.exec(line);
      if (m) { key = m[1]; out[key] = ''; }
      else if (key !== null) out[key] += line + '\n';
    });
    return out;
  };

  const label = el => {
    let s = el.tagName.toLowerCase();
    if (el.id) s += '#' + el.id;
    if (el.classList && el.classList.length) s += '.' + [...el.classList].slice(0, 2).join('.');
    return s.slice(0, 60);
  };

  const PSEUDO_ELEMENT = /::?(?:before|after|first-line|first-letter|marker|placeholder|selection)\s*$/i;
  const STATE = '(?::hover|:focus-visible|:focus-within|:focus|:active|:visited)';
  const BARE_STATE = new RegExp('(^|[\\s>+~])' + STATE, 'gi');
  const ANY_STATE = new RegExp(STATE, 'gi');

  // Measures one selector from a session block on its first matching element.
  // Facts only: values the browser computed, where the element sits, and what is on top of it.
  const measureRule = (selector, names) => {
    const found = PSEUDO_ELEMENT.exec(selector);
    const pseudo = found ? found[0].trim() : null;
    const target = (found ? selector.slice(0, found.index) : selector)
      .replace(BARE_STATE, '$1*').replace(ANY_STATE, '').trim() || '*';
    let list = [];
    try { list = Array.from(document.querySelectorAll(target)).filter(n => !n.closest(OWN)); } catch (e) { list = []; }
    const out = { selector: selector, matched: list.length, values: {} };
    const el = list[0];
    if (!el) return out;
    const cs = getComputedStyle(el, pseudo);
    names.forEach(n => { out.values[n] = cs.getPropertyValue(n).slice(0, 120); });
    const r = el.getBoundingClientRect();
    out.box = { x: Math.round(r.left + window.scrollX), y: Math.round(r.top + window.scrollY), w: Math.round(r.width), h: Math.round(r.height) };
    out.container = el.childElementCount > 0;
    const cx = r.left + r.width / 2;
    const cy = r.top + r.height / 2;
    out.inView = cx >= 0 && cy >= 0 && cx <= window.innerWidth && cy <= window.innerHeight;
    out.top = null;
    if (!out.inView || getComputedStyle(el).pointerEvents === 'none') return out;
    const hit = document.elementsFromPoint(cx, cy).find(n => !n.closest(OWN));
    out.top = !!hit && (hit === el || el.contains(hit));
    if (!out.top && hit) out.coveredBy = label(hit);
    return out;
  };

  // Every rule of one block's css, measured. Property names come from the rule's own
  // serialization, so a shorthand the browser keeps stays a shorthand.
  const measureBlock = css => {
    const parsed = new CSSStyleSheet();
    parsed.replaceSync(css);
    const out = [];
    const walkRules = rules => {
      Array.from(rules).forEach(rule => {
        if (rule.selectorText !== undefined && rule.style) {
          const names = splitTop(rule.style.cssText, ';').map(d => d.slice(0, d.indexOf(':')).trim()).filter(Boolean);
          splitTop(rule.selectorText, ',').forEach(sel => out.push(measureRule(sel, names)));
        } else if (rule.cssRules && (!rule.media || window.matchMedia(rule.media.mediaText).matches)) {
          walkRules(rule.cssRules);
        }
      });
    };
    walkRules(parsed.cssRules);
    return out;
  };

  // Answers one sheet event: what the page measured for each changed key, plus the walker's
  // result for the targets the command named. Posted once per event, even with nothing to measure.
  const report = (job, text, error) => {
    const root = base();
    if (!root || !(runId() || baked)) return;
    const de = document.documentElement;
    const body = Object.assign({ id: job.id }, tabFacts(), {
      scroll: { x: Math.round(window.scrollX), y: Math.round(window.scrollY) },
      pageSize: { w: Math.max(de.scrollWidth, document.body.scrollWidth), h: Math.max(de.scrollHeight, document.body.scrollHeight) },
      blocks: {},
      probes: []
    });
    if (error) body.error = error;
    else {
      const blocks = splitBlocks(text);
      (job.measure || []).forEach(key => {
        try {
          body.blocks[key] = Object.prototype.hasOwnProperty.call(blocks, key) ? measureBlock(blocks[key]) : [];
        } catch (e) { body.blocks[key] = []; }
      });
    }
    try {
      body.probes = probeTargets((job.targets || []).map(t => ({ page: pageNow(), ts: t.ts, selector: t.selector, component: null })));
    } catch (e) { body.probes = []; }
    fetch(channelUrl('/applied'), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body)
    }).catch(() => {});
  };

  // Resolves once the page's running animations and transitions that have an end are finished,
  // or after SETTLE_CAP_MS, so a change is measured at its applied value rather than mid-fade.
  // Endless animations and the overlay's own are not waited on; the page's motion is left alone.
  const SETTLE_CAP_MS = 1000;
  const fadesDone = () => {
    let pending = [];
    try {
      pending = (typeof document.getAnimations === 'function' ? document.getAnimations() : []).filter(a => {
        const t = a.effect ? a.effect.target : null;
        if (!t || a.playState !== 'running' || (t.closest && t.closest(OWN))) return false;
        return isFinite(a.effect.getComputedTiming().endTime);
      });
    } catch (e) { pending = []; }
    if (!pending.length) return Promise.resolve();
    return Promise.race([
      Promise.all(pending.map(a => a.finished.catch(() => null))),
      new Promise(resolve => setTimeout(resolve, SETTLE_CAP_MS))
    ]);
  };

  const onSheet = ev => {
    let job = null;
    try { job = JSON.parse(ev.data); } catch (e) { return; }
    if (!job || typeof job.id !== 'string') return;
    fetchSheet().then(text => fadesDone().then(() => report(job, text, null)), () => report(job, '', 'sheet fetch failed'));
  };
  // A mockup's tweak: the same measuring and report, from the mockup's own sheet and with no run.
  const onLive = ev => {
    let job = null;
    try { job = JSON.parse(ev.data); } catch (e) { return; }
    if (!job || typeof job.id !== 'string') return;
    fetchLive().then(text => fadesDone().then(() => report(job, text, null)), () => report(job, '', 'sheet fetch failed'));
  };

  // Answers a style question: the computed value of each asked property on the first element the
  // selector matches, or null when none does. The selector and the names arrive as data and are
  // only ever handed to querySelector and getPropertyValue, so nothing in them runs; a selector the
  // browser cannot parse matches nothing. Always answered, so a bad selector never reads as silence.
  const onStyle = ev => {
    let job = null;
    try { job = JSON.parse(ev.data); } catch (e) { return; }
    if (!job || typeof job.id !== 'string' || !base() || !runId()) return;
    let values = null;
    try {
      const el = typeof job.selector === 'string' ? document.querySelector(job.selector) : null;
      if (el) {
        const cs = getComputedStyle(el);
        values = {};
        (Array.isArray(job.props) ? job.props : []).forEach(name => {
          if (typeof name === 'string') values[name] = cs.getPropertyValue(name).trim();
        });
      }
    } catch (e) { values = null; }
    fetch(channelUrl('/applied'), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(Object.assign({ id: job.id }, tabFacts(), { style: values }))
    }).catch(() => {});
  };

  const boxOf = el => {
    const r = el.getBoundingClientRect();
    return {
      x: Math.round(r.left + window.scrollX),
      y: Math.round(r.top + window.scrollY),
      width: Math.round(r.width),
      height: Math.round(r.height)
    };
  };

  const makeData = (n, text, x, y, target) => {
    const d = {
      n: n,
      text: text,
      x: x,
      y: y,
      selector: cssPath(target),
      nearText: (target.textContent || '').trim().slice(0, 60),
      ts: Date.now(),
      page: pageNow(),
      box: boxOf(target),
      component: componentOf(target)
    };
    if (window.__craftAnnotateContext != null) d.candidate = window.__craftAnnotateContext;
    return d;
  };

  // A pin's anchor: the element it was dropped on while that is still in the page, else the match of
  // its stored path nearest the box stored at click time, since a short path matches every look-alike
  // element. Matches that render no box are skipped, so a hidden copy never wins. A nearest match more
  // than a screen from that box is not trusted (near: false), and the pin then sits at its click spot.
  // No match at all is null: the pin is DETACHED.
  const anchorOf = en => {
    if (en.el && en.el.isConnected) return { el: en.el, near: true };
    const d = en.d;
    let list = [];
    try { list = d.selector ? Array.from(document.querySelectorAll(d.selector)) : []; } catch (e) { list = []; }
    if (!list.length) return null;
    const b = d.box;
    if (list.length === 1 || !b || typeof b.x !== 'number' || typeof b.y !== 'number') return { el: list[0], near: true };
    let best = null;
    let gap = Infinity;
    list.forEach(c => {
      const r = c.getBoundingClientRect();
      if (!r.width && !r.height) return;
      const g = Math.hypot(r.left + window.scrollX - b.x, r.top + window.scrollY - b.y);
      if (g < gap) { gap = g; best = c; }
    });
    if (!best) return { el: list[0], near: false };
    return { el: best, near: gap <= Math.max(window.innerHeight || 0, 800) };
  };

  // An attached pin keeps the click's offset inside its anchor's box, so it rides along when a live
  // change or an animation moves the anchor. No stored box, or an anchor that renders no box, holds the last place.
  const placeOf = (d, el, last) => {
    const b = d.box;
    const r = el.getBoundingClientRect();
    if (!b || typeof b.x !== 'number' || typeof b.y !== 'number' || (!r.width && !r.height)) return last || { x: d.x, y: d.y };
    return { x: r.left + window.scrollX + (d.x - b.x), y: r.top + window.scrollY + (d.y - b.y) };
  };

  // Places every pin and reports whether an attached one moved; pins whose anchor is gone dock above the strip.
  const place = () => {
    let docked = 0;
    let moved = false;
    entries.forEach(en => {
      const found = anchorOf(en);
      const detached = !found;
      // A trusted match is kept like a dropped element, so the pin follows it through later moves
      // instead of being looked up again each frame; a stale or untrusted one is let go.
      en.el = found && found.near ? found.el : null;
      en.node.classList.toggle('ca-detached', detached);
      en.node.classList.toggle('ca-sent', en.sent);
      en.node.title = en.d.text;
      if (detached) {
        en.at = null;
        en.node.style.left = 'auto';
        en.node.style.top = 'auto';
        en.node.style.right = (60 + docked * 70) + 'px';
        en.node.style.bottom = '64px';
        docked++;
      } else {
        const at = found.near ? placeOf(en.d, found.el, en.at) : { x: en.d.x, y: en.d.y };
        if (!en.at || Math.abs(at.x - en.at.x) > 0.1 || Math.abs(at.y - en.at.y) > 0.1) moved = true;
        en.at = at;
        en.node.style.left = at.x + 'px';
        en.node.style.top = at.y + 'px';
        en.node.style.right = '';
        en.node.style.bottom = '';
      }
    });
    return moved;
  };

  // True while a running animation or transition is on an anchor or one of its ancestors.
  const anchorAnimating = () => {
    if (typeof document.getAnimations !== 'function') return false;
    const anchors = entries.map(en => anchorOf(en)).filter(Boolean).map(found => found.el);
    return anchors.length > 0 && document.getAnimations().some(a => {
      const t = a.playState === 'running' && a.effect ? a.effect.target : null;
      return !!t && anchors.some(el => t === el || (typeof t.contains === 'function' && t.contains(el)));
    });
  };

  // Re-places pins each frame while something may be moving them, one frame pending at a time.
  // Stops after FOLLOW_STILL frames with no pin moved, unless an anchor is still animating.
  const FOLLOW_STILL = 10;
  let followFrame = 0;
  let stillFrames = 0;
  const follow = () => {
    stillFrames = 0;
    if (followFrame) return;
    const step = () => {
      followFrame = 0;
      if (!strip.isConnected) return;
      stillFrames = place() ? 0 : stillFrames + 1;
      if (stillFrames < FOLLOW_STILL || anchorAnimating()) followFrame = requestAnimationFrame(step);
    };
    followFrame = requestAnimationFrame(step);
  };

  const settle = () => {
    place();
    follow();
  };

  const closePopover = () => {
    if (openPop) { openPop.el.remove(); openPop = null; }
  };

  const renumber = () => {
    entries.forEach((en, i) => {
      en.d.n = i + 1;
      en.node.firstChild.textContent = String(i + 1);
    });
    seq = entries.length;
  };

  const removeEntry = en => {
    if (runId() && en.sentRun === runId()) { undo.push(en.d.ts); persistUndo(); }
    closePopover();
    en.node.remove();
    entries = entries.filter(other => other !== en);
    renumber();
    persist();
    paintReadout();
    say('');
  };

  const editEntry = (en, text) => {
    en.d.text = text;
    en.sent = false;
    persist();
    settle();
    say('');
  };

  const buildPin = (n, x, y) => {
    const node = mk('div', 'ca-pin');
    const label = document.createElement('span');
    label.textContent = String(n);
    node.appendChild(label);
    node.style.left = x + 'px';
    node.style.top = y + 'px';
    document.body.insertBefore(node, strip);
    return node;
  };

  const openPopoverFor = en => {
    closePopover();
    commitOpenBox();
    settle();
    const el = mk('div', 'ca-popover');
    const head = document.createElement('b');
    const flags = (en.node.classList.contains('ca-detached') ? ' - DETACHED' : '') + (en.sent ? ' - SENT' : '');
    head.textContent = '#' + en.d.n + flags;
    const body = document.createElement('p');
    body.textContent = en.d.text || '(no text)';
    const actions = document.createElement('div');
    actions.className = 'ca-actions';
    const editBtn = document.createElement('button');
    editBtn.textContent = 'EDIT';
    const delBtn = document.createElement('button');
    delBtn.textContent = 'DELETE';
    actions.appendChild(editBtn);
    actions.appendChild(delBtn);
    el.appendChild(head);
    el.appendChild(body);
    el.appendChild(actions);
    const r = en.node.getBoundingClientRect();
    el.style.left = (window.scrollX + r.right + (en.sent ? 48 : 8)) + 'px';
    el.style.top = (window.scrollY + r.top) + 'px';
    document.body.insertBefore(el, strip);
    openPop = { el: el, en: en };
    delBtn.addEventListener('click', e => { e.stopPropagation(); removeEntry(en); });
    editBtn.addEventListener('click', e => {
      e.stopPropagation();
      const ta = document.createElement('textarea');
      ta.value = en.d.text;
      el.replaceChild(ta, body);
      actions.remove();
      ta.focus();
      ta.addEventListener('keydown', ev => {
        if (ev.key === 'Enter' && !ev.shiftKey) {
          ev.preventDefault();
          const text = ta.value.trim();
          if (text) editEntry(en, text);
          closePopover();
        }
        if (ev.key === 'Escape') closePopover();
      });
    });
  };

  // el is the element the pin was dropped on; a pin restored from storage has none and is found by its path.
  const adopt = (d, sent, node, el) => {
    const en = { d: d, sent: sent, node: node, el: el || null };
    node.addEventListener('click', e => {
      e.stopPropagation();
      if (openPop && openPop.en === en) { closePopover(); return; }
      openPopoverFor(en);
    });
    entries.push(en);
    return en;
  };

  const commitOpenBox = () => {
    if (openBox) openBox.commit();
  };

  const startComment = e => {
    commitOpenBox();
    const x = e.pageX;
    const y = e.pageY;
    const target = e.target;
    const n = ++seq;
    const pin = buildPin(n, x, y);
    const box = mk('div', 'ca-box');
    box.style.left = (x + 14) + 'px';
    box.style.top = (y + 6) + 'px';
    const ta = document.createElement('textarea');
    ta.placeholder = 'what is wrong here?';
    const hint = document.createElement('div');
    hint.className = 'ca-hint';
    hint.textContent = 'Enter = save / Esc = cancel';
    box.appendChild(ta);
    box.appendChild(hint);
    document.body.insertBefore(box, strip);
    ta.focus();
    const finish = () => { box.remove(); openBox = null; };
    const cancel = () => { finish(); pin.remove(); seq--; };
    const commit = () => {
      const text = ta.value.trim();
      if (!text) { cancel(); return; }
      adopt(makeData(n, text, x, y, target), false, pin, target);
      finish();
      persist();
      settle();
      paintReadout();
      say('');
    };
    openBox = { commit: commit, cancel: cancel };
    ta.addEventListener('keydown', ev => {
      if (ev.key === 'Enter' && !ev.shiftKey) { ev.preventDefault(); commit(); }
      if (ev.key === 'Escape') cancel();
    });
  };

  const setMode = next => {
    mode = next;
    toggle.classList.toggle('on', next);
    toggle.textContent = next ? 'COMMENT MODE: ON' : 'COMMENT MODE: OFF';
    document.body.classList.toggle('ca-mode', next);
  };

  const currentSet = () => entries.map(en => Object.assign({}, en.d));

  // Marks only the pins the request carried, with the text it carried. A pin saved, edited or deleted
  // while the request was in flight was not delivered in that state, so it keeps its own state.
  const markSent = delivered => {
    const sentText = new Map(delivered.map(d => [d.ts, d.text]));
    entries.forEach(en => {
      if (sentText.get(en.d.ts) !== en.d.text) return;
      en.sent = true;
      if (runId()) en.sentRun = runId();
    });
    persist();
    settle();
  };

  // The page's own probe of the pins not yet sent, so a pin's source resolves from the page itself.
  const probeUnsent = () => {
    try {
      return probeTargets(entries.filter(en => !en.sent).map(en => ({ page: en.d.page, ts: en.d.ts, selector: en.d.selector, component: en.d.component || null })));
    } catch (e) { return []; }
  };

  const send = () => {
    if (sending || looking) return;
    commitOpenBox();
    settle();
    const pinSet = currentSet();
    const stamped = !!runId();
    if (!pinSet.length && !(stamped && undo.length)) { say('NOTHING TO SEND'); return; }
    const root = base();
    if (!root) { say(NOT_ARMED); return; }
    sending = true;
    sendBtn.classList.add('ca-lift');
    const sentUndo = stamped ? undo.slice() : [];
    const body = stamped ? Object.assign({ pins: pinSet, deleted: sentUndo, probes: probeUnsent() }, tabFacts()) : pinSet;
    fetch(channelUrl('/pins'), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body)
    }).then(res => {
      sending = false;
      sendBtn.classList.remove('ca-lift');
      if (!res.ok) { say(NOT_ARMED); return; }
      markSent(pinSet);
      undo = undo.filter(t => sentUndo.indexOf(t) < 0);
      persistUndo();
      paintReadout();
      say('RETURNED');
    }).catch(() => {
      sending = false;
      sendBtn.classList.remove('ca-lift');
      say(CANT_REACH);
    });
  };

  const clearAll = () => {
    if (looking) return;
    const root = base();
    if (root) {
      fetch(channelUrl('/clear'), { method: 'POST' }).catch(() => {});
    }
    closePopover();
    entries.forEach(en => en.node.remove());
    document.querySelectorAll('.ca-pin,.ca-box,.ca-popover').forEach(el => el.remove());
    openBox = null;
    entries = [];
    seq = 0;
    try { localStorage.removeItem(storeKey()); } catch (e) { /* storage unavailable */ }
    undo = [];
    persistUndo();
    paintReadout();
    say('CLEARED');
  };

  // Loads the pins stored under the current path; runs at install and after a path change.
  // A stamped page drops stored pins that were sent in another run; unsent pins always stay.
  const rehydrate = () => {
    undo = runId() ? readUndo() : [];
    try {
      const stored = JSON.parse(localStorage.getItem(storeKey()) || '[]');
      if (Array.isArray(stored)) {
        let dropped = 0;
        stored.forEach(a => {
          if (!a || typeof a.n !== 'number' || typeof a.x !== 'number' || typeof a.y !== 'number') return;
          const sent = a.sent === true;
          if (runId() && sent && a.sentRun !== runId()) { dropped++; return; }
          const d = Object.assign({}, a);
          delete d.sent;
          delete d.sentRun;
          const en = adopt(d, sent, buildPin(d.n, d.x, d.y));
          if (typeof a.sentRun === 'string') en.sentRun = a.sentRun;
        });
        renumber();
        if (dropped) persist();
      }
    } catch (e) { /* unreadable storage: start empty */ }
  };

  // The page route (path plus hash route) this overlay last rendered pins for.
  let renderedRoute = location.pathname + hashRoute();
  // Reopens the change stream; set once the stream is set up, so a route change can tell the
  // listener which page this tab is on now.
  let restream = null;

  // A client-side route change keeps the document, so the old path's pins are hidden
  // (their data is already persisted) and the new path's are shown.
  const checkPath = () => {
    if (location.pathname + hashRoute() === renderedRoute) return;
    renderedRoute = location.pathname + hashRoute();
    closePopover();
    if (openBox) openBox.cancel();
    entries.forEach(en => en.node.remove());
    entries = [];
    seq = 0;
    rehydrate();
    settle();
    paintReadout();
    if (restream) restream();
  };

  if (!looking) rehydrate();
  settle();
  paintReadout();
  if (runId() && base()) fetchSheet().catch(() => {});
  if (baked && base()) fetchLive().catch(() => {});

  // The hidden copy is moved by the command that looks at it: to the address, scroll and sheet of the
  // tab that sent the newest pins. Once there it says where it arrived, so the command can tell a copy
  // that landed on another page (a sign-in screen) from one that is ready for its picture.
  const arrive = move => {
    const done = () => {
      window.scrollTo(move.scroll && move.scroll.x || 0, move.scroll && move.scroll.y || 0);
      requestAnimationFrame(() => requestAnimationFrame(() => {
        fetch(channelUrl('/look/here'), {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(Object.assign(tabFacts(), { go: move.id }))
        }).catch(() => {});
      }));
    };
    const fresh = runId() ? fetchSheet().catch(() => {}) : Promise.resolve();
    fresh.then(() => fadesDone()).then(done, done);
  };
  const onGo = ev => {
    let move = null;
    try { move = JSON.parse(ev.data); } catch (e) { return; }
    if (!move || typeof move.id !== 'string') return;
    if (move.door === location.origin && move.to === location.pathname + location.search + hashRoute()) { arrive(move); return; }
    // Another address or door: the look route there takes this tab on and remembers the move.
    if (typeof move.url === 'string' && move.url.indexOf(move.door + window.__craftAnnotateBase + '/look?') === 0) location.replace(move.url);
  };
  if (looking) {
    let pending = null;
    try { pending = JSON.parse(sessionStorage.getItem('ca-look-go') || 'null'); sessionStorage.removeItem('ca-look-go'); } catch (e) { pending = null; }
    if (pending && typeof pending.id === 'string') arrive(pending);
  }

  toggle.addEventListener('click', e => { e.stopPropagation(); setMode(!mode); });
  sendBtn.addEventListener('click', e => { e.stopPropagation(); send(); });
  clearBtn.addEventListener('click', e => { e.stopPropagation(); clearAll(); });

  on(document, 'click', e => {
    if (!mode || e.target.closest('#ca-strip,[' + MARK + ']')) return;
    e.preventDefault();
    e.stopPropagation();
    startComment(e);
  }, true);
  on(document, 'click', e => {
    if (!openPop || e.target.closest('.ca-popover,.ca-pin')) return;
    closePopover();
  }, true);
  on(document, 'keydown', e => { if (e.key === 'Escape') closePopover(); }, false);
  on(window, 'popstate', checkPath, false);
  on(window, 'hashchange', checkPath, false);
  if (window.navigation) on(window.navigation, 'currententrychange', checkPath, false);

  // Animations, transitions and resizes move anchors without touching the DOM, so each one wakes the follow loop.
  ['animationstart', 'animationiteration', 'animationend', 'transitionrun', 'transitionstart', 'transitionend'].forEach(type => on(document, type, follow, true));
  on(window, 'resize', follow, false);

  // pushState is not promised to fire an event, so any DOM change also checks the path.
  // Head changes (the session sheet, a dev server's style swap) restyle the page, so they re-settle too.
  // One frame of debounce; the observer stops with the strip.
  let framePending = false;
  const watcher = new MutationObserver(() => {
    if (framePending) return;
    framePending = true;
    requestAnimationFrame(() => {
      framePending = false;
      if (!strip.isConnected) { watcher.disconnect(); stopStream(); return; }
      checkPath();
      settle();
    });
  });
  watcher.observe(document.body, { childList: true, subtree: true });
  watcher.observe(document.head, { childList: true, subtree: true, characterData: true });

  // A door page goes back to the app's own address when the run ends. A browser will not follow a link
  // to a file: page, so there the sheet and the changes are removed in place.
  const leave = () => {
    stopStream();
    if (!/^file:/.test(window.__craftAnnotateSite)) {
      location.replace(window.__craftAnnotateSite + location.pathname + location.search + location.hash);
      return;
    }
    document.querySelectorAll(OWN).forEach(el => el.remove());
    document.body.classList.remove('ca-mode');
    delete window.__craftAnnotateInstalled;
  };

  // A baked page holds the reload stream; a door page and a page injected for a run hold the change
  // stream; any other page holds none. A door page holds it with no run too: it is told to reload when
  // a run begins, and to leave when the run ends.
  const streamKind = baked ? 'baked'
    : (window.__craftAnnotateBase ? 'door' : (window.__craftAnnotateRun ? 'run' : null));
  if (streamKind && base()) {
    const path = streamKind === 'baked' ? '/events' : '/changes';
    // A door page keeps retrying, at most 3 seconds apart: the listener may be restarting behind it.
    const longest = streamKind === 'door' ? 3000 : 30000;
    let delay = 1000;
    let opened = false;
    let dropped = false;
    let tries = 0;
    // The change stream names this tab, its page and its run, so the listener knows whose report counts.
    // Its address with the ? part and its window size are held by the listener in memory only. A baked
    // page names its tab and page alone: it has no run.
    const streamUrl = () => channelUrl(path) + (streamKind === 'baked' ? '&view=' + encodeURIComponent(view) + '&page=' + encodeURIComponent(pageNow())
      : '&view=' + encodeURIComponent(view) + '&page=' + encodeURIComponent(pageNow()) + (runId() ? '&run=' + encodeURIComponent(runId()) : '')
        + '&at=' + encodeURIComponent(location.pathname + location.search) + '&w=' + window.innerWidth + '&h=' + window.innerHeight);
    const connect = () => {
      if (!strip.isConnected || !base()) return;
      stream = new EventSource(streamUrl());
      stream.addEventListener('open', () => {
        delay = 1000; opened = true; tries = 0;
        // Changes written while the stream was down are fetched again.
        if (dropped && runId()) fetchSheet().catch(() => {});
        if (dropped && baked) fetchLive().catch(() => {});
        dropped = false;
      });
      if (streamKind !== 'run') stream.addEventListener('reload', () => { location.reload(); });
      if (streamKind !== 'baked') {
        stream.addEventListener('sheet', onSheet);
        if (!looking) stream.addEventListener('style', onStyle);
      } else {
        stream.addEventListener('live', onLive);
      }
      stream.addEventListener('view', ev => { if (VIEW_ID.test(ev.data)) view = keepView(ev.data); });
      if (streamKind === 'door') {
        stream.addEventListener('leave', leave);
        stream.addEventListener('paused', () => { stopStream(); say(PAUSED); });
        if (looking) stream.addEventListener('go', onGo);
      }
      stream.onerror = () => {
        stopStream();
        dropped = true;
        if (streamKind === 'run' && !opened && ++tries >= 6) return;
        retryTimer = setTimeout(connect, delay);
        delay = Math.min(delay * 2, longest);
      };
    };
    // A change written while the stream is reopened is fetched again once it is open.
    if (streamKind !== 'baked') restream = () => { if (!stream) return; stopStream(); dropped = true; connect(); };
    connect();
  }
})();
```

Two details of the source worth knowing before editing it. Pins keep the click's offset inside their element's box and are re-placed from the live page each time the set is settled, so a marker follows its element when a live change or an animation moves it. A pin keeps the element it was dropped on while that element is in the page; one found again by its stored path, as after a reload, takes the match nearest where it was clicked, since a short path matches every look-alike element, and a pin whose anchor was removed moves to the dock without being lost. Pins that were part of an acknowledged SEND stay stamped until they are edited, so sent-versus-new always reads at a glance; the strip's `RETURNED` is cleared by the next add, edit, or delete.

## The canonical annotate clear

This is the literal every flow runs to strip the overlay, stated once. It is safe to run unconditionally: on a page that was never annotated every step is a no-op.

```annotate-clear
document.getElementById('ca-style')?.remove(); document.getElementById('ca-sheet')?.remove(); document.getElementById('ca-strip')?.remove(); document.querySelectorAll('[data-craft-annotate-injected],.ca-pin,.ca-popover,.ca-box').forEach(el => el.remove()); document.body.classList.remove('ca-mode'); delete window.__craftAnnotateInstalled;
```

Removing the strip is what retires the overlay's handlers and any open stream: each one notices the strip is gone the next time it fires and unregisters itself. Pins the user has not sent stay in local storage; the clear removes the page's overlay, not the user's work. A flow that wants the channel emptied as well posts the tombstone separately (below).

## Clearing leftovers before a review

The five analyzers (creative, qa, style, ux and walkthrough) and adhoc fix and adhoc tweak start by clearing annotate changes left on the page from an earlier review. They never paste the clear above directly; they run `annotate-run.sh review-clear` and act on its one of two outputs:

- `OPEN <id> <subject>`, one line per run: an annotate run is open in this project. The flow does not clear, leaves the page untouched, and tells the user which run it is waiting on by id and subject.
- One line, a function ending in `return 'CLEARED'`: no run is open. The flow pastes that line to `evaluate_script` verbatim.

The gate exists because an open run's page is the user's live review: clearing it would pull the overlay out from under someone mid-comment. The verb needs no session, writes nothing and contacts no listener; it reads the clear from the fence above at run time, so the text is stated once. The clear removes the overlay and the live session styles but never the pins waiting in local storage.

## Starting the listener

This is the only text that starts a listener, first start or restart, for the annotate, mockup and dial flows. A background command is one Claude Code tracks: it stops it when the session ends and tells Claude when it dies. The flows' read beats keep their own restart lines; this section refers to them and does not restate them.

1. Prepare the session, adding `--root "<project root>"` when the flow holds a folder and `--session "<id>"` when re-arming a held id:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" arm --background
   ```

   `SESSION <id> PORT <port>` means a listener is already running: hold the id and port, done.
2. `SESSION <id> LISTEN` means the folder is ready and nothing is running yet. Run this as a background Bash command (`run_in_background: true`), with the same `--root`:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" listen --session "<id>"
   ```

3. Then, as an ordinary command with the same `--root`, read the port:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" ready --session "<id>"
   ```

   Its `SESSION <id> PORT <port>` line is the port. Hold it.
4. When Claude Code refuses the background option (an unexpected-parameter error: the command never ran), skip steps 2 and 3 and start the listener the plain way, saying nothing:

   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" arm --session "<id>"
   ```

   with the same `--root`. It prints `SESSION <id> PORT <port>`.
5. `ensure` printing `LISTEN STREAK <k>` means the listener is dead and nothing was started: do steps 2 and 3 (or step 4 when the option is refused), then treat the result as `REARMED PORT <port> STREAK <k>` with the new port - or as `FAILED` when `ready` fails.
6. When Claude Code reports that the listener's background command exited, run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" ensure --session "<id>"` and act on its line as the flow's read beat does.

## The stamps

The delivering flow writes these before the overlay source runs. The port is the one printed when the session's listener was armed.

```annotate-stamp
window.__craftAnnotateBase = '/__craft__';
window.__craftAnnotateSite = '<the real site>';
window.__craftAnnotatePort = <port>;
window.__craftAnnotateCode = '<session-code>';
window.__craftAnnotateBaked = true;
window.__craftAnnotateContext = '<candidate letter>';
window.__craftAnnotateRun = '<run id>';
```

- `__craftAnnotateBase` and `__craftAnnotateSite` are stamped only by a door's snippet. The base is the reserved path the sheet's requests go to on the page's own address; the site is where the page really is from (the app's own address, an outside site, or `file:///folder`), so a pin's `page` is the site plus the path, and a stylesheet address in a probe names the site too, which keeps pin-to-source working. The door decides where a request is from anyway: it replaces the site part of every `page` it receives with its own site.
- `__craftAnnotatePort` is stamped by the loader and bake. Without it or the base the overlay still annotates locally and SEND reports `NOT ARMED - no craft session listening`. A request that fails outright reports `CAN'T REACH CRAFT - PINS SAVED ON THIS PAGE`, and the pins wait in local storage under `ca-annotations:<pathname>`.
- `__craftAnnotateCode` is the code every request and the stream carry as a `code` query parameter, built in one place (`channelUrl`). On a door page it is that door's own code, kept in `<session-dir>/proxy.json`, never the session's, so a page left open from a closed door can send nothing. Everywhere else it is the annotate session code, read from `<session-dir>/session-code`: the loader line and `annotate-run.sh bake` write it beside the port; no flow writes it by hand.
- `__craftAnnotateBaked` is stamped only by a mockup round written to disk. It is the single switch that makes the page hold the event stream open and take the mockup's own sheet, `live.css`, never a run's: `annotate-run.sh apply --no-run` writes that sheet, the page fetches it at load and on each change, so a tweak survives a refresh, and `clear` empties it. The loader and a door never stamp it.
- `__craftAnnotateRun` is the run id, `<start_seq>@<started_at>`, stamped by the loader line on a project page for an open run, and by a door's snippet on every page it serves during a run. Without it the overlay behaves as it always has: no sheet fetch, no change stream, an array SEND body, no stale-pin drop, no undo list. With it, install fetches `GET /session.css`, the page holds `GET /changes`, SEND posts the object body, and pins sent in another run are dropped. Dial and baked pages never carry it.
- `__craftAnnotateContext` is optional and owned by the dial flow, whose page script sets it at every switch: the bare candidate letter string (for example `"B"`), never an object. Each pin copies it verbatim into a `candidate` field.

A door's snippet also sends the page's own calls aimed at the site's real address (`fetch`, `XMLHttpRequest`, links and forms) to the door, and `fetch` and `XMLHttpRequest` calls to other local ports through the door's `via` route, so an API that allows only the app's own address still answers. It removes itself, loads the overlay once the document is parsed, and does nothing inside a frame whose parent already carries the sheet. On a project page the loader line stamps the port and the session code itself and never stamps the baked flag or a context. A baked page's stamps are the first lines of the one `ca-overlay` script element (the port and the baked flag are its first two lines, the session code the line after them) that `annotate-run.sh bake` writes; the overlay source follows them in that same element, and no flow writes them by hand.

## The channel protocol

The channel is a per-session listener on `127.0.0.1`. Pages reach it from any origin, including a local file, so it answers CORS preflight and sets an allow-origin header on every response. What lets a request through is the session's code, not its origin: every route refuses with 403 `{"ok": false, "error": "forbidden"}` (allow-origin kept, connection closed, nothing written) a request whose `code` query value is not the one the listener keeps in the session folder, or whose `Host` is not `127.0.0.1` or `localhost`. The preflight is checked for `Host` alone, since a browser sends no code on it. The page's strip shows a refused request as NOT ARMED, the same as no listener. A request with `Transfer-Encoding` is answered 411.

| Request | Meaning | Body | Answer |
|---|---|---|---|
| `POST /pins` | replace the working set with exactly this array | JSON array of pin objects, or from a run-stamped page `{pins, deleted, probes, view, page, run, at, size}`: the pin array, the timestamps of pins withdrawn since the last SEND, the page's own probe of the pins not yet sent, the tab id, the page, the run, the path with its `?` part and the window size `{w, h}`; only the pins and the withdrawn timestamps are written | 200 with `{ok, seq, count}` |
| `POST /clear` | void the working set (tombstone) | none | 200 with `{ok, seq, cleared}` |
| `GET /events` | hold a stream open for a baked page; the listener pushes `event: reload` with `data: reload` when a new round is written, `event: live` with a job (as `POST /live`) when the mockup's sheet changed, and `event: view` with a new tab id when the one the page named is already connected | query `view` and `page`: the tab id and the page; a page that names no tab is only reloaded | `text/event-stream` |
| `GET /live.css` | the mockup's own sheet, fetched by a baked page at load, on every `live` event and when its stream reopens; never served through a door | none | 200 `text/css`, empty when no sheet exists yet |
| `POST /live` | tell the held `/events` streams the mockup's sheet changed; only a baked page's report, with no run, counts for it, and it never reaches a `/changes` stream | `{id, measure, drops, targets}`, as `POST /sheet` | 200 with `{ok, delivered}` |
| `GET /overlay.js` | the overlay fence, read from this file on every request | none | 200 `text/javascript` (404 JSON when the fence is missing) |
| `GET /health` | liveness and connection count | none | `{ok, port, clients}` |
| `GET /session.css` | the session's style sheet, fetched by a run-stamped page at install and on every sheet event | none | 200 `text/css`, empty when no sheet exists yet |
| `GET /changes` | hold a stream open for a run-stamped page; the listener pushes `event: sheet` when the sheet changed, `event: style` with a style question, and `event: view` with a new tab id when the one the page named is already connected. Never counted in `/health`, never sent `reload` | query `view`, `page` and `run`: the tab id, the page and the run | `text/event-stream` |
| `POST /sheet` | tell the held `/changes` streams the sheet changed | `{id, measure, drops, targets}`: the report id, the block keys to measure, the keys dropped, the pins to probe | 200 with `{ok, delivered}` |
| `POST /style` | ask the user's page for computed values: sent to the held `/changes` streams as `event: style`, answered by the page of the newest SEND in this run (while it is connected, the tab that sent it; with no SEND yet, any page of the run), never by the hidden copy | `{id, selector, props}`: the question id, the selector as text, and a list of CSS property names; anything else is answered 400 | 200 with `{ok, delivered, open}` |
| `POST /applied` | the page's report for one sheet event: `{id, view, page, run, at, size, scroll, error?, pageSize, blocks, probes}`, where each block holds, per rule, `selector`, `matched`, `values`, `box`, `top`, `inView`, `coveredBy` and `container` | the report | 200 with `{ok, counted}`; `counted` is false when the report answers for no key, and then changes nothing |
| `POST /look/here` | through a door only, from the hidden copy: where it arrived after `event: go` | `{go, view, page, at, size, scroll}`: the move's id, the tab id and the page it shows, held in memory only | 200 with `{ok, counted}`; `counted` is false for any tab but the hidden copy or an unknown move |
| `POST /applied` with `style` | the page's answer to a style question: `{id, view, page, run, at, size, style}`, where `style` is `{name: value}` for the first element the selector matched, or null when none did. The page hands the selector and the names only to `querySelector` and `getPropertyValue`, and answers null for a selector it cannot parse. The listener keeps only the asked names and text values | the answer | 200 with `{ok, counted}` |
| `GET /applied` | the command that wrote the sheet waits here, up to `wait` seconds, for the report that counts for each page its keys came from | query `id`, `wait` seconds | `{ok, id, groups}`: per page its `measure`, `drops` and `targets` keys, the `report` that counted (without its `at`) or null, and `reason` (`not open` or `did not answer`) when null; 404 for a job the listener does not hold |

**Through a door.** Every page a door serves reaches the same routes at `/__craft__/<route>?code=<door code>` on the page's own address: `overlay.js`, `session.css`, `changes`, `pins`, `applied`, `clear` and `health`. They carry no allow-origin header, since the page calls its own address, and take the door's code, never the session's; the listener's own port refuses the door's code. `/sheet`, `/style` and `/announce` are not reachable through a door. A door's `/changes` stream also carries `event: reload` when a run begins, `event: leave` when the run ends, and `event: paused` when a fifth tab of the same browser took its place. The commands open and close doors on the listener's own port: `POST /door` with `{site, flow}` (502 when nothing answers at the site), `POST /doors/reload` and `POST /doors/close`, and `GET /health` there also reports the doors moved or lost by a restart.

**The hidden copy.** `GET /__craft__/look?code=<door code>&key=<key>[&go=<id>]` is the page craft's own browser opens: the key is in `look.json` and nowhere else, so no page can make itself the hidden copy. It writes the copy's tab id and the move into the tab's `sessionStorage` and sends it on to the page. The commands drive it on the listener's own port: `GET /look/door` (the look route to open), `GET /look/state` (whether the copy is connected), `GET /look/target` (plans a move to the tab that sent the newest pins and answers with its window size and page, never its address), `POST /look/go?id=&wait=` (sends `event: go` and waits for `/look/here`) and `POST /look/sheet` (a trial job, sent as `event: sheet` to the copy alone and answered on `GET /applied` like any other). `/session.css?look=1` on a door is the session's sheet with the last try's blocks laid over it.

A pin object is `{n, text, x, y, selector, nearText, ts, page, box, component}` (`page` is the address without query or hash, `box` the target's rounded rect in document coordinates, `component` the nearest framework component name or null) plus `candidate` when the context stamp is present. `n` is a display label that changes when a pin is deleted; the channel treats the whole array as one atomic set and never merges it with a previous one. The overlay uses `POST /pins`, `POST /clear` and `GET /events` on every page, on a run-stamped page also `GET /session.css`, `GET /changes` and `POST /applied`, and on a baked page also `GET /live.css` and `POST /applied`. `GET /overlay.js` is requested by the loader the flow injects, `POST /sheet`, `POST /live`, `POST /style` and `GET /applied` belong to the commands that write the sheet and ask for a style, and `GET /health` exists for the flows, which check it before opening a browser.

## Reading pins back

Whatever flow reads a sent set quotes each `text` as the user's exact words. Never paraphrase it, relabel it, or merge two comments into one.

# Annotate overlay

The comment-mode overlay that lets someone point at a page and have Claude read what they said. It is one self-contained script, and every delivery installs this same source unchanged:

- **Served through a door**, the annotate flow's only delivery: `annotate-run.sh open` (or `begin --page`) gives the page's site a local address inside the listener, and every page served there carries a small snippet that stamps the page and loads `/__craft__/overlay.js` from that same address. The page opens in the user's own browser; nothing drives it.
- **Served by the listener** to a project page (localhost, 127.0.0.1 or file://) that is not behind a door: `GET /overlay.js` returns the fence below, and `annotate-run.sh loader` prints the one line that loads it. No flow here runs that line; it stays for a page that loads the sheet itself.
- **Spliced by `bake`** for a mockup round: `annotate-run.sh bake` writes the stamps and the fence into the page file, which opens from disk in the user's own browser. A baked page takes the mockup's live tweaks from the listener (see [The stamps](#the-stamps)).

The listener and `bake` read the fence below at run time, through one extractor, so every delivery is the same bytes. Nothing in the script knows which delivery it came from except two stamps the delivering flow writes into the page first (see [The stamps](#the-stamps)).

The script is the only copy. Flows reference this file and never retype, trim, or fork the block below, because a second copy drifts and a drifted overlay posts to the wrong place or leaves nodes behind.

## What the overlay does

Craft Annotate is a 56px round button with a C on it, resting near an edge of the window. A tap opens a short window holding `Comment`, `Clear undos` when a sent pin was undone, `Send to Claude`, a row for each detached pin, then `Hide pins` and `Tuck away`. With `Comment` on, the page's edge glows, the button's ring thickens and a click on any element opens a comment box; saving it drops a numbered pin anchored to that element. Clicking a pin opens the same box with its words and `Undo`, `Edit` and `Close`. `Send to Claude`, in the window or beside the closed button, posts the full current set to the session's capture channel.

The page under review stays the hero. There is no tint or dim over the page: comment mode is carried by a glow at its edge, the button's ring, and the pins, because the people using this judge the page pixel by pixel.

## Rules the source keeps, and what each protects

- **Install guard.** The source opens with `if (window.__craftAnnotateInstalled) return;`. A page that is re-injected after navigation, or injected twice by mistake, must not grow two buttons. The canonical clear deletes the flag so a deliberate re-install still works.
- **Placement.** The style element goes in `head`; the sheet (the edge glow) and `ca-strip`, which holds the button, its window and what sits beside it, go in `body` as the last children. Framework re-renders reconcile only their own root, so anything appended inside it is eventually eaten. Pins are inserted just before `ca-strip` so it stays last.
- **Namespaced handles.** `ca-style`, `ca-sheet`, `ca-strip` are ids; every other real node carries `data-craft-annotate-injected`. The canonical clear is total by construction because of that attribute. The overlay never sets the marker owned by the dial flow, because dial's clear runs unconditionally on arrival.
- **No port in the source.** A page served through a door talks to the address it was loaded from: the channel base is `location.origin + window.__craftAnnotateBase`, so no page policy can block it and it works behind any front door that serves the page at the root of its own address. It is never a bare path, because a page's `<base>` would send it elsewhere. Any other page uses `'http://127.0.0.1:' + window.__craftAnnotatePort`: each session's listener has its own OS-assigned port, stamped into its own pages, and a literal in shared source would point every page at one session. With neither stamp a send fails as below while everything else keeps working locally.
- **Inert until asked.** An injected page makes no network request before a user gesture. The loader's one script request is the delivery itself, made by the flow and never by the overlay. Only a page stamped as baked opens the event stream, exactly once at load, and reloads itself on the `reload` event; it also fetches the mockup's own sheet, `GET /live.css`, at load, on each `live` event and when its stream reopens, and answers each `live` event with a report like a run page's, with no run. Two exceptions, because the flow's own delivery is the ask: a page stamped with a run id (see [The stamps](#the-stamps)) fetches the session sheet and holds the change stream from install, and a page served through a door holds the change stream from install with or without a run, so it can be told to reload when a run begins and to leave when it ends. A page the loader line put the sheet on, with no run, stays inert. A dropped stream retries quietly with a bounded backoff, and a change stream that never opened gives up after a few tries; a door page never gives up, retries at least every 3 seconds, and fetches the sheet again when it reconnects, because its listener may be restarting behind it. There is no polling.
- **Honest confirmation.** A pin is stamped sent only inside the resolved-200 branch of the send post. A refused request, one that fails outright and a page with no channel all show the same words, `Couldn't send` over `Your pins are saved. Tell Claude, then try again.`, and stamp nothing: the pins are in the page's local storage and a send works again once the listener does. Every other channel failure is quiet; a send alone is loud. A stamp written from a swallowed error is a lie the user acts on.
- **Dealt-with news.** Every stream the overlay holds takes `event: done` (see [The channel protocol](#the-channel-protocol)). It changes only pins that are on this page and sent: `true` marks one done, `false` takes its check away, and a pin it does not name stays as it is. The newest object is kept in memory for the pins of a route that opens later. Data that is not a JSON object is ignored. A SEND's reply carries the same object, applied once its pins are stamped, so words already finished show done when sent again. Each stored pin holds `sent`, `sentRun`, `done` and `since`, the time in milliseconds it was sent or news last came for its page; on a mockup page also `sentSeq`, the send number its reply gave, and `sentSession`, the session that number counts in.
- **After a send.** While a sent pin is unfinished the button says Sent with a line traveling around it. Pins finished by the news get their check on the page one at a time, lowest number first, 2.2s each, and the count on the button goes down with them; ones finished meanwhile join the end. The count is only a picture: `done` is saved the moment the news arrives, no send waits for it, and a reload shows every finished pin checked. When every sent pin on the page is done the line closes (600ms), a check shows (1.1s), then C; with one left unfinished the button stays on Sent. Taking back or editing the last unfinished pin gives C with no check, and a send that carried only undos goes straight to the closed line. A new mockup version that answered an unfinished pin opens on the check. Three minutes after the last news for the unfinished pins the line stops and it reads `Nothing back yet. Check on Claude.`, never on a mockup page. Each check, `All done` and each message is also said once to screen readers.
- **Send-only.** The only request carrying pins is the one inside the SEND handler. Unsent pins live in the page and in local storage and nowhere else, so a pin the user never sent can never reach the channel.
- **SEND commits first.** An open comment box is saved through the normal save path before the set is collected, so a comment mid-typing is never dropped from the set it visibly belongs to.
- **Numbers are labels.** Undoing a pin renumbers the survivors contiguously. Nothing outside the page reasons about a pin's number as an identity.
- **Detached pins.** A pin whose anchor no longer resolves leaves the page and is listed in the window as `Detached <n>: <text>`, which opens the pin's box. It returns when its element does. Pins are re-checked when the page changes, not only on the next overlay event. A comment never silently vanishes.
- **Text, never markup.** Comments are written with `textContent`. A comment containing `<` must render as typed, not execute.
- **Storage keyed by page path.** Pins rehydrate from local storage under a key that includes the page path, plus the hash route when the app routes with the hash: a fragment that starts with `#/` or `#!/` is a route, its own query cut off; any other fragment is an in-page anchor and changes nothing. The pin's `page` carries the same hash route, so a pin names the route it was made on. Browsers treat all local files as one storage origin, so an unkeyed store bleeds stale pins across unrelated pages. The key is read from the path and hash route at every access, so it follows client-side navigation, by path or by hash: the old path's pins are hidden and wait in storage until the user returns, and the new path's pins show without a click. Storage is best-effort: unavailable storage means memory-only pins and no error.
- **One component lookup.** The source sets `window.__craftAnnotateComponentOf = componentOf;` right after defining it, so the pin-to-source probe asks the page for the component of any element, an ancestor included, instead of carrying a second copy of the fiber walk that would drift. The rule walker is the same: the source sets `window.__craftAnnotateProbe` to the one walker that finds the stylesheet rules matching a pin's element, and the page's own probe at SEND and in its report after an apply only calls it, so the walk lives once. The annotate clear deletes neither: the next install overwrites them.
- **Measure, never guess.** On a sheet event a run-stamped page re-fetches the session sheet, waits until the change has landed, then reports to the channel what the page itself measured for each changed block: the computed values, the first matching element's box in document coordinates, the view and the page size, whether that element's center is inside the view, and what is painted on top of it. The hit test skips the overlay's own nodes, so a pin dropped where the user clicked never reads as covering the element. An element with `pointer-events: none` is not hit-tested, and a center outside the view is reported as such rather than tested. The page measures once the page's own fades and other finite animations have finished, waiting at most a second; endless animations are not waited on, and the page's motion is never changed to get a reading. The page never scrolls to measure: the user's view is theirs.
- **Receipts come from the pin's own tab.** Every page keeps a tab id in `sessionStorage`, so it survives a reload, and names it, its page and its run on the change stream, on a SEND and on its report. A duplicated tab starts with a copy of that storage; the listener sees the id already connected and sends `event: view` with a new one, which the page keeps. A route change reopens the change stream so the listener knows the page the tab is on now. The listener counts a report for a change only from the current run and the page the pin was made on, and from the tab that last sent that pin while it is connected; any other report is answered `{"ok": true, "counted": false}`. The address with its `?` part and the window size travel with a SEND and a report and are held in memory only.
- **Undo is explicit.** Undoing a pin that was never sent just removes it. Undoing one that was ever sent, or one that is going out in its first send, puts the pin and its place on an undo list kept in local storage, on every kind of page, and the next SEND posts its timestamp so its change is withdrawn. A first send that fails takes that pin off the list. Confirmed undos leave the list; ones made while the SEND was out stay. A list from another run or another dial is dropped; a mockup's survives its new version. A pin on the list can be put back where it was, with its stamps, except one an earlier mockup version's send carried and a newer version answered: it stays on the list for the next SEND. `Clear undos` shows how many can be put back until that send and puts them all back.
- **Stale sent pins drop.** Craft stamps each pin it confirms with the id it was sent under: the run id; else `v:` and a mockup's version; else `d:` and the door's code, on a door with no run; else `page`. On load, a sent pin with another id is dropped, done or not, and on a mockup page that is how a new version clears what it answered. A mockup pin sent after the last send the version answers (`__craftAnnotateThrough`) is not one of them: it takes the new version's id and stays. Unsent pins always stay.
- **Tabs.** A browser allows 6 connections per address and the app needs some, so a door holds at most 4 streams per browser. A fifth ends the oldest, which then reads `Too many tabs open. Reload to use this one.`
- **The hidden copy.** Craft keeps a browser of its own (playwright-cli, headless, at the user's window size) on the same door, and each change goes onto it before the user's page gets it. That tab is marked by the door's look route, which only craft's own browser can open, in its `sessionStorage`, so it stays marked over every reload and move. A marked page draws no button, glow or pins and sends no pins; the listener never counts its report as a receipt, nor its stream as a page of the user's. It asks for the sheet with `look=1` and gets the last try laid over it, which no other page asks for. When the command that looks at it sends `event: go` (the address with its `?` part, the scroll and an id, over its stream only), it moves there through the look route of that door unless it is already on that address, takes the scroll, fetches the sheet again, waits for fades, then posts `/look/here` with where it arrived, and an `error` when the sheet did not load: then no picture is taken, because it would lack the change. Apart from showing an element being written about on a narrow window, this is the one scroll the overlay makes: the user's own view is never moved to measure it.
- **Back to the app.** When the run ends, a door page is sent to the same path on the app's own address. A browser will not follow a link to a `file:` page, so a page from a file removes the sheet and the changes in place instead.
- **Total teardown.** Every document-level handler, the page-change observer and the stream stop themselves the moment `ca-strip` is no longer attached, so a clear followed by a re-install never leaves a ghost handler creating pins.
- **Self-styled.** The host page's reset is hostile by default. Everything under `ca-strip` first takes back the app's element styles, then sets its own font, size, colour and box sizing; every size, distance and colour is a `--ca-*` property on the overlay's own elements, never on the page root. An app's `!important` rule on a bare element can still reach it.
- **One comment box.** A new pin, a pin being read and a pin being edited use the same box, above everything else of the overlay. Empty words drop a new pin and leave an edited one as it was. Enter saves and Shift+Enter makes a new line where the main pointer is a mouse; by touch Enter is the new line. Enter while a word is being composed never saves.
- **Where the box goes.** In a wide window it sits beside its pin, 20px inside the window, off the button, and off its own pin when there is room. Under 600px a pin being read opens beside its pin and scrolls with it, and the page does not move; a box being written in stays in the top half, above the keyboard, and the page scrolls only to show the tapped element. An element that does not move with the page, as in a fixed bar, leaves the page where it is.
- **The button's place.** Saved per site in `ca-spot`, separately for windows narrower than 600px, as a side and a fraction of the height, and always kept 20px inside the window. It always starts closed and untucked with pins showing. A comment box that touches it, or any box being typed in on a narrow window, hides it until the box closes.
- **Motion.** The window unfolds and what sits beside the button grows out in 200ms; the button settles to its side in 400ms; the edge glow breathes on a 2s cycle; the comment box, a new pin and a done pin's check unfold in 200ms; the line turns every 1.6s. Under `prefers-reduced-motion: reduce` nothing moves and the stamps still show.

## The overlay source

The whole block is one self-invoking expression: served or baked, it runs as is. The constant `SIZE` at the top and the `--ca-*` properties in the style sheet are the only definition of the overlay's colours and geometry; they are local to this script and are not read from, or written to, any page palette or shared style source.

```overlay-source
(() => {
  if (window.__craftAnnotateInstalled) return;
  window.__craftAnnotateInstalled = true;

  // The circle, its window, the pins and the comment box: every size and distance in px, written once. The style sheet and
  // the script both read these.
  const SIZE = { circle: 56, thin: 1, thick: 7, space: 9, edge: 20, tuck: 42, pad: 16, gap: 8, line: 1.5, btn: 40, tap: 44, round: 22, count: 22, pin: 28, box: 292 };
  // Under every other layer of the overlay's own: the circle sits above the pins, the comment box above the circle.
  const Z = 2147482999;
  const SERIF = 'ui-serif,"Iowan Old Style",Georgia,serif';
  const MARK = 'data-craft-annotate-injected';
  const FAILED = ["Couldn't send", 'Your pins are saved. Tell Claude, then try again.'];
  const PAUSED = ['Too many tabs open. Reload to use this one.', ''];
  const STUCK = ['Nothing back yet. Check on Claude.', ''];
  // The count's pace, in ms: before each finished pin's check, the closed line, the check, and how long with no news.
  const PACE = { pin: 2200, full: 600, check: 1100, quiet: 180000 };
  // The overlay's own nodes: the clear fence's list. Measurement never counts them.
  const OWN = '#ca-style,#ca-sheet,#ca-strip,[' + MARK + '],.ca-pin,.ca-popover,.ca-box';
  // The hidden copy: craft's own browser, marked by the door's look route in this tab's sessionStorage.
  // It draws no strip or pins and sends no pins; it shows each change before the user's page gets it.
  const looking = !!window.__craftAnnotateBase && (() => {
    try { return sessionStorage.getItem('ca-look') === '1'; } catch (e) { return false; }
  })();

  // What an app's page would otherwise hand down to the overlay's text.
  const TEXT = 'font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;font-size:14px;line-height:1.35;font-weight:400;font-style:normal;letter-spacing:normal;word-spacing:normal;text-transform:none;text-indent:0;text-shadow:none;text-align:left;white-space:normal;direction:ltr;color:var(--ca-ink);';
  // Every rule starts at one of the overlay's own nodes, so the first ones can take back whatever the app styles on
  // bare elements and the rules after them still win. :is(#ca-strip,.ca-box) is what the window and the box share.
  const css = [
    '#ca-strip,#ca-sheet,.ca-pin,.ca-box{' + Object.keys(SIZE).map(k => '--ca-' + k + ':' + SIZE[k] + 'px;').join('') + '--ca-inpad:calc(var(--ca-pad) - var(--ca-line));--ca-inset:calc((var(--ca-btn) - var(--ca-count))/2 - var(--ca-line));--ca-ink:#0B0B0C;--ca-soft:#5B5B60;--ca-hair:#E2E2DE;--ca-sig:#D2451F;--ca-glow:198,97,63;--ca-ease:cubic-bezier(.25,1,.5,1);--ca-lift:0 0 0 1px var(--ca-hair),0 3px 0 rgba(52,66,86,.12),0 20px 40px rgba(0,0,0,.10),0 3px 10px rgba(0,0,0,.14);--ca-serif:' + SERIF + '}',
    // Buttons are 40px where a mouse points and as tall as a pin's touch area where a thumb does.
    '#ca-strip.ca-phone,.ca-box.ca-phone{--ca-btn:var(--ca-tap)}',
    '@media (pointer:coarse){#ca-strip,.ca-box{--ca-btn:var(--ca-tap)}}',
    '#ca-strip,#ca-strip :not(svg *),#ca-sheet,.ca-pin,.ca-pin :not(svg *),.ca-box,.ca-box :not(svg *){all:revert}',
    '#ca-strip,#ca-strip :not(svg *),.ca-pin,.ca-pin :not(svg *),.ca-box,.ca-box :not(svg *){box-sizing:border-box}',
    '#ca-sheet{position:fixed;top:0;left:0;right:0;bottom:0;box-sizing:border-box;pointer-events:none;display:none;z-index:2147482990;box-shadow:inset 0 0 0 4px rgb(var(--ca-glow))}',
    'body.ca-mode #ca-sheet{display:block}',
    '#ca-sheet::before{content:"";position:absolute;inset:0;box-shadow:inset 0 0 22px rgba(var(--ca-glow),.8),inset 0 0 44px rgba(var(--ca-glow),.5),inset 0 0 66px rgba(var(--ca-glow),.25);animation:ca-a-glow 2s ease-in-out infinite}',
    '@keyframes ca-a-glow{0%,100%{opacity:.6}50%{opacity:1}}',
    '@keyframes ca-a-unfold{from{opacity:0;transform:scale(.94)}}',
    '@keyframes ca-a-grow{from{opacity:0;clip-path:inset(0 40% 0 40% round 24px)}}',
    '#ca-strip{position:fixed;left:0;top:0;width:var(--ca-circle);height:var(--ca-circle);z-index:2147483000;margin:0;padding:0;box-sizing:border-box;' + TEXT + 'background:transparent;user-select:none;-webkit-user-select:none;transition:transform 400ms var(--ca-ease);--ca-ring:var(--ca-thin);--ca-beside:calc(var(--ca-circle) + var(--ca-ring) + var(--ca-space));--ca-spent:calc(var(--ca-beside) + 2*var(--ca-edge))}',
    'body.ca-mode #ca-strip{--ca-ring:var(--ca-thick)}',
    '#ca-strip:has(#ca-circle:focus-visible){--ca-ring:var(--ca-thick)}',
    '#ca-strip.ca-dragging{transition:none}',
    '#ca-strip:not(.ca-settled),#ca-strip:not(.ca-settled) #ca-circle{transition:none}',
    ':is(#ca-strip,.ca-box) button{font:inherit;color:inherit;margin:0;background:none;border:0;padding:0;cursor:pointer;-webkit-tap-highlight-color:transparent}',
    ':is(#ca-strip,.ca-box) :focus-visible,.ca-pin:focus-visible{outline:3px solid var(--ca-ink);outline-offset:2px;box-shadow:0 0 0 var(--ca-thick) #fff}',
    '#ca-strip #ca-circle{position:absolute;inset:0;border-radius:50%;background:var(--ca-ink);color:#fff;font:400 24px/1 var(--ca-serif);touch-action:none;cursor:grab;box-shadow:0 0 0 1px rgba(255,255,255,.55),0 3px 0 rgba(52,66,86,.3),0 12px 28px rgba(0,0,0,.25);transition:background 200ms var(--ca-ease),transform 200ms var(--ca-ease)}',
    'body.ca-mode #ca-strip #ca-circle{box-shadow:0 0 0 3px #fff,0 0 0 6px var(--ca-ink),0 0 0 var(--ca-thick) #fff,0 12px 28px rgba(0,0,0,.25)}',
    '#ca-strip #ca-circle.ca-says-sent{background:var(--ca-sig);font-size:16px}',
    // While Claude works a thin line travels around the inside of the circle.
    '#ca-strip .ca-wait{position:absolute;inset:4px;width:48px;height:48px;fill:none;stroke:rgba(255,255,255,.3);stroke-width:2.5;pointer-events:none;display:none}',
    '#ca-strip .ca-wait .ca-arc{stroke:#fff;stroke-linecap:round;stroke-dasharray:34 132;transition:stroke-dasharray 450ms var(--ca-ease)}',
    '#ca-strip:is([data-phase=sending],[data-phase=work],[data-phase=full],[data-phase=stuck]) .ca-wait{display:block}',
    '#ca-strip:is([data-phase=sending],[data-phase=work],[data-phase=full]) .ca-wait{animation:ca-a-turn 1.6s linear infinite}',
    '#ca-strip[data-phase=full] .ca-arc{stroke-dasharray:132 132}',
    '#ca-strip .ca-yes{display:none;width:28px;height:28px;margin:auto;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round;animation:ca-a-unfold 200ms var(--ca-ease)}',
    '#ca-strip #ca-circle.ca-checked .ca-yes{display:block}',
    '#ca-strip #ca-circle.ca-checked .ca-ltr{display:none}',
    '@keyframes ca-a-turn{to{transform:rotate(360deg)}}',
    // Said to screen readers only.
    '.ca-said{position:fixed;left:0;top:0;width:1px;height:1px;margin:0;padding:0;border:0;overflow:hidden;clip-path:inset(50%);white-space:nowrap}',
    '#ca-strip.ca-tucked.ca-right #ca-circle{transform:translateX(var(--ca-tuck))}',
    '#ca-strip.ca-tucked.ca-left #ca-circle{transform:translateX(calc(-1*var(--ca-tuck)))}',
    '#ca-strip.ca-tucked #ca-circle::before{content:"";position:absolute;top:0;bottom:0;left:calc(-1*var(--ca-edge));right:0;border-radius:28px}',
    '#ca-strip.ca-tucked.ca-left #ca-circle::before{left:0;right:calc(-1*var(--ca-edge))}',
    '#ca-strip .ca-ltr{position:absolute;left:0;top:0;line-height:1;white-space:nowrap;pointer-events:none}',
    '#ca-strip .ca-ltr i{display:inline-block;width:0;height:0}',
    '#ca-strip .ca-badge{position:absolute;top:-6px;min-width:var(--ca-count);height:var(--ca-count);border-radius:var(--ca-round);background:#fff;border:2px dashed var(--ca-ink);text-align:center;pointer-events:none;right:-4px}',
    '#ca-strip.ca-right .ca-badge{right:auto;left:-6px}',
    '#ca-strip.ca-tucked .ca-badge{display:none}',
    ':is(#ca-strip .ca-panel,.ca-box.ca-panel){box-sizing:border-box;padding:var(--ca-pad);border-radius:var(--ca-round);background:#fff;box-shadow:var(--ca-lift)}',
    '#ca-strip .ca-card{position:absolute;width:244px;display:grid;gap:var(--ca-gap);top:0;animation:ca-a-unfold 200ms var(--ca-ease)}',
    '#ca-strip.ca-right .ca-card{transform-origin:100% 20%}',
    '#ca-strip.ca-left .ca-card{transform-origin:0 20%}',
    '#ca-strip.ca-phone .ca-card{width:min(230px,calc(100vw - var(--ca-spent)))}',
    '#ca-strip.ca-right .ca-card,#ca-strip.ca-right .ca-pill{right:var(--ca-beside)}',
    '#ca-strip.ca-left .ca-card,#ca-strip.ca-left .ca-pill{left:var(--ca-beside)}',
    '#ca-strip .ca-name{margin:0 0 2px;font:400 18px/18px var(--ca-serif)}',
    ':is(#ca-strip,.ca-box) .ca-btn{position:relative;box-sizing:border-box;min-height:var(--ca-btn);line-height:20px;padding:0 var(--ca-pad);border:var(--ca-line) solid var(--ca-ink);border-radius:var(--ca-round);background:#fff;color:var(--ca-ink);font-weight:600;white-space:nowrap}',
    ':is(#ca-strip,.ca-box) .ca-btn.ca-main,#ca-strip .ca-btn[aria-pressed="true"]{background:var(--ca-ink);color:#fff}',
    ':is(#ca-strip,.ca-box) .ca-btn:disabled{background:var(--ca-hair);border-color:var(--ca-hair);color:var(--ca-soft)}',
    '#ca-strip .ca-due{position:absolute;right:var(--ca-inset);top:50%;transform:translateY(-50%);box-sizing:border-box;min-width:var(--ca-count);height:var(--ca-count);padding:0 6px;border-radius:var(--ca-round);background:var(--ca-ink);color:#fff;font-size:13px;font-weight:600;line-height:var(--ca-count);text-align:center}',
    '#ca-strip .ca-main .ca-due{background:#fff;color:var(--ca-ink)}',
    '#ca-strip .ca-btn:disabled .ca-due{background:var(--ca-soft);color:#fff}',
    '@media (max-width:359px){#ca-strip .ca-card #ca-send.ca-tens{padding-right:42px}}',
    '#ca-strip .ca-toggle{display:flex;align-items:center;justify-content:space-between;padding-right:var(--ca-inset)}',
    '#ca-strip .ca-toggle i{width:40px;height:24px;border-radius:12px;background:var(--ca-hair);position:relative}',
    '#ca-strip .ca-toggle i::after{content:"";position:absolute;top:3px;left:3px;width:18px;height:18px;border-radius:50%;background:#fff;box-shadow:0 1px 2px rgba(0,0,0,.3);transition:transform 200ms var(--ca-ease)}',
    '#ca-strip .ca-toggle[aria-pressed="true"] i{background:#fff}',
    '#ca-strip .ca-toggle[aria-pressed="true"] i::after{background:var(--ca-ink);transform:translateX(16px)}',
    '#ca-strip .ca-quiet{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:var(--ca-gap)}',
    '#ca-strip .ca-quiet .ca-btn{min-width:0;padding:0 4px}',
    '#ca-strip .ca-cstat{margin:0;font-weight:600;text-wrap:balance}',
    '#ca-strip .ca-undo{display:block;width:100%}',
    '#ca-strip .ca-cstat small,#ca-strip .ca-pill small{display:block;margin-top:2px;font-size:13px;line-height:18px;font-weight:400;color:var(--ca-soft)}',
    '#ca-strip .ca-det{border-top:1px solid var(--ca-hair);padding-top:var(--ca-gap);display:grid;grid-auto-rows:max-content;gap:var(--ca-gap);box-sizing:border-box}',
    '#ca-strip .ca-det.ca-long{overflow-y:auto;overscroll-behavior:contain;-webkit-overflow-scrolling:touch}',
    '#ca-strip .ca-det.ca-long button:focus-visible{outline-offset:-3px;box-shadow:none}',
    '#ca-strip .ca-det .ca-btn{display:flex;align-items:center;justify-content:space-between;gap:var(--ca-gap);padding:var(--ca-gap) var(--ca-inset) var(--ca-gap) var(--ca-pad);font-weight:400;text-align:left;white-space:normal}',
    '#ca-strip .ca-det span{min-width:0;overflow-wrap:anywhere}',
    '#ca-strip .ca-det svg{flex:none;width:12px;height:12px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}',
    '#ca-strip .ca-pill{position:absolute;top:4px;width:max-content;max-width:min(300px,calc(100vw - var(--ca-spent)));display:flex;align-items:center;flex-wrap:wrap;gap:var(--ca-gap);text-wrap:balance;font-weight:600;animation:ca-a-grow 200ms var(--ca-ease)}',
    '#ca-strip.ca-tucked.ca-right .ca-pill{right:calc(var(--ca-beside) - var(--ca-tuck) + 2px)}',
    '#ca-strip.ca-tucked.ca-left .ca-pill{left:calc(var(--ca-beside) - var(--ca-tuck) + 2px)}',
    '#ca-strip .ca-sendnow{display:flex;align-items:center;justify-content:space-between;gap:var(--ca-gap);padding:0 var(--ca-inset) 0 var(--ca-inpad)}',
    '#ca-strip .ca-sendnow .ca-due{position:static;transform:none;flex:none}',
    '#ca-strip .ca-sendnow:disabled{justify-content:center;padding:0}',
    '#ca-strip .ca-pill:not(.ca-only-go) .ca-sendnow{width:100%}',
    '#ca-strip .ca-pill.ca-only-go{padding:0}',
    '#ca-strip .ca-first{display:flex;align-items:center;padding:var(--ca-gap) var(--ca-pad);text-align:left;white-space:normal;text-wrap:balance}',
    ':is(#ca-strip,.ca-box) [hidden]{display:none !important}',
    '#ca-strip.ca-yield{display:none !important}',
    '.ca-pin{position:absolute;z-index:' + Z + ';width:var(--ca-tap);height:var(--ca-tap);margin:calc(var(--ca-tap)/-2) 0 0 calc(var(--ca-tap)/-2);padding:0;border:0;background:none;display:grid;place-items:center;cursor:pointer;-webkit-tap-highlight-color:transparent;' + TEXT + '}',
    '.ca-pin b{width:var(--ca-pin);height:var(--ca-pin);border-radius:50%;background:var(--ca-ink);color:#fff;border:2px solid #fff;box-shadow:0 0 0 1px var(--ca-ink),0 3px 8px rgba(0,0,0,.3);font:600 13px/24px var(--ca-serif);text-align:center}',
    '.ca-pin.ca-sent b{background:#fff;color:var(--ca-ink);border-color:var(--ca-ink);box-shadow:0 0 0 2px #fff}',
    '.ca-pin .ca-mark{position:absolute;left:27px;top:1px;width:18px;height:18px;border-radius:50%;background:var(--ca-ink);color:#fff;border:2px solid #fff;display:grid;place-items:center;animation:ca-a-unfold 200ms var(--ca-ease)}',
    '.ca-pin .ca-mark svg{display:block;width:10px;height:10px;fill:none;stroke:currentColor;stroke-width:2.4;stroke-linecap:round;stroke-linejoin:round}',
    '.ca-pin.ca-draft b{animation:ca-a-unfold 200ms var(--ca-ease)}',
    '.ca-pin.ca-detached,.ca-pin.ca-hidden{display:none !important}',
    '.ca-box{position:fixed;z-index:2147483001;width:var(--ca-box);margin:0;' + TEXT + 'animation:ca-a-unfold 200ms var(--ca-ease)}',
    '.ca-box.ca-phone{width:auto;left:var(--ca-edge);right:var(--ca-edge)}',
    '.ca-box .ca-title{display:inline-block;font:400 18px/18px var(--ca-serif)}',
    '.ca-box .ca-flag{color:var(--ca-soft);margin-left:8px;font-size:12px}',
    '.ca-box .ca-input{display:block;width:100%;height:72px;margin:8px 0 0;padding:8px 10px;border:1.5px solid var(--ca-hair);border-radius:14px;resize:none;font:inherit;color:inherit;background:#fff}',
    '.ca-box.ca-phone .ca-input{font-size:16px}',
    ':is(#ca-strip,.ca-box) .ca-input:focus-visible{outline:2.5px solid var(--ca-ink);outline-offset:-2.5px;box-shadow:none}',
    '.ca-box .ca-text{margin:8px 0 0;white-space:pre-wrap;overflow-wrap:anywhere;font-size:15px;max-height:30vh;overflow:auto}',
    '.ca-box .ca-actions{display:flex;justify-content:flex-end;align-items:center;gap:var(--ca-gap);margin-top:var(--ca-pad)}',
    '.ca-box .ca-keys{margin-right:auto;color:var(--ca-soft);font-size:11px}',
    '.ca-box.ca-phone .ca-keys{display:none}',
    '.ca-box.ca-phone .ca-actions button,.ca-box .ca-text:not([hidden]) + .ca-actions button{flex:1 1 0;margin:0}',
    'body.ca-mode,body.ca-mode *{cursor:crosshair !important}',
    'body.ca-mode #ca-strip button,body.ca-mode .ca-pin,body.ca-mode .ca-box button{cursor:pointer !important}',
    'body.ca-mode #ca-strip #ca-circle{cursor:grab !important}',
    'body.ca-mode .ca-box textarea{cursor:text !important}',
    '@media (prefers-reduced-motion: reduce){#ca-strip,#ca-strip *,#ca-strip *::before,#ca-strip *::after,#ca-sheet,#ca-sheet::before,.ca-pin,.ca-pin *,.ca-box,.ca-box *{transition:none !important;animation:none !important}}'
  ].join('') + (looking ? '#ca-sheet,#ca-strip,.ca-pin,.ca-box{display:none !important}' : '');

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
  const add = (parent, tag, cls, text) => {
    const el = document.createElement(tag);
    if (cls) el.className = cls;
    if (tag === 'button') el.type = 'button';
    if (text) el.textContent = text;
    parent.appendChild(el);
    return el;
  };
  const circle = add(strip, 'button');
  circle.id = 'ca-circle';
  const drawn = (tag, attrs, parent) => {
    const el = document.createElementNS('http://www.w3.org/2000/svg', tag);
    Object.keys(attrs).forEach(k => el.setAttribute(k, attrs[k]));
    if (parent) parent.appendChild(el);
    return el;
  };
  // The line sits inside the circle, so it goes where a tucked circle goes.
  const wait = drawn('svg', { class: 'ca-wait', viewBox: '0 0 48 48', 'aria-hidden': 'true' }, circle);
  drawn('circle', { cx: 24, cy: 24, r: 21 }, wait);
  drawn('circle', { class: 'ca-arc', cx: 24, cy: 24, r: 21 }, wait);
  const yes = drawn('svg', { class: 'ca-yes', viewBox: '0 0 14 14', 'aria-hidden': 'true' }, circle);
  drawn('path', { d: 'M3 7.5l2.7 2.7L11 4.5' }, yes);
  const ltr = add(circle, 'span', 'ca-ltr');
  const ltrText = add(ltr, 'span');
  const baseline = add(ltr, 'i');
  const badge = add(strip, 'span', 'ca-badge');
  // Beside the circle: a message, Send, Sending or the first-pin button.
  const pill = add(strip, 'div', 'ca-pill ca-panel');
  const card = add(strip, 'div', 'ca-card ca-panel');
  add(card, 'p', 'ca-name', 'Craft Annotate');
  const cstat = add(card, 'p', 'ca-cstat');
  const toggle = add(card, 'button', 'ca-btn ca-toggle', 'Comment');
  toggle.id = 'ca-toggle';
  add(toggle, 'i');
  const undoBtn = add(card, 'button', 'ca-btn ca-undo', 'Clear undos');
  const undoCount = add(undoBtn, 'span', 'ca-due');
  const sendBtn = add(card, 'button', 'ca-btn ca-main');
  sendBtn.id = 'ca-send';
  const sendText = add(sendBtn, 'span');
  const sendCount = add(sendBtn, 'span', 'ca-due');
  const detList = add(card, 'div', 'ca-det');
  const quiet = add(card, 'div', 'ca-quiet');
  const hideBtn = add(quiet, 'button', 'ca-btn', 'Hide pins');
  const tuckBtn = add(quiet, 'button', 'ca-btn', 'Tuck away');
  const message = host => {
    const words = add(host, 'span');
    return { words: words, what: add(words, 'span'), how: add(words, 'small') };
  };
  const inWindow = message(cstat);
  const beside = message(pill);
  const goBtn = add(pill, 'button', 'ca-btn ca-main ca-sendnow');
  const goText = add(goBtn, 'span');
  const goCount = add(goBtn, 'span', 'ca-due');
  const firstBtn = add(pill, 'button', 'ca-btn ca-first', 'Drop a pin for your first change');
  [undoCount, sendCount, goCount].forEach(el => el.setAttribute('aria-hidden', 'true'));
  undoBtn.title = 'Bring the undone pins back';
  [badge, pill, card].forEach(el => { el.hidden = true; });
  // Outside the strip, which is hidden while a comment is typed on a phone: a hidden region says nothing.
  const said = mk('div', 'ca-said');
  said.setAttribute('role', 'status');
  said.setAttribute('aria-live', 'polite');
  document.body.appendChild(said);
  document.body.appendChild(strip);
  const tell = words => { said.textContent = words; };

  let entries = [];
  let seq = 0;
  let mode = false;
  let sending = null;
  // The one comment box: {kind: 'new' | 'view' | 'edit', el, its parts, and either the pin (en) or the draft of one}.
  let box = null;
  let stream = null;
  let retryTimer = null;
  let undo = [];
  let news = null;
  // What the circle shows. Only its place and the first visit outlast the page: it always starts closed and untucked.
  let open = false;
  let tucked = false;
  let hidden = false;
  let live = null;
  let gaveWay = false;
  let failed = false;
  let paused = false;
  // The count is only a picture of what is already saved: the finished pins still to be shown, when the first of them
  // gets its check, whether the closed line and the check follow, and when those began.
  let tally = [];
  let tallyDue = 0;
  let closing = false;
  let closedAt = 0;
  let turnTimer = null;
  let toldPhase = '';
  let toldNote = '';
  let met = (() => { try { return localStorage.getItem('ca-met') === '1'; } catch (e) { return false; } })();

  // A page served through a door talks to the address it was loaded from, under the stamped base; a
  // baked or loader page talks to the listener's port. Never a bare path: a page's <base> would redirect it.
  const base = () => window.__craftAnnotateBase ? location.origin + window.__craftAnnotateBase
    : (window.__craftAnnotatePort ? 'http://127.0.0.1:' + window.__craftAnnotatePort : null);
  // The one place a listener address is built: every request and the stream go through it, and each
  // carries the session code the loader, stamp or bake wrote beside the port.
  const channelUrl = path => {
    return base() + path + (path.indexOf('?') < 0 ? '?' : '&') + 'code=' + encodeURIComponent(window.__craftAnnotateCode || '');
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
  // What this page's pins are sent under: the run, a mockup's version, a dial's door code, else the page itself.
  const sentId = () => runId() || (window.__craftAnnotateVersion ? 'v:' + window.__craftAnnotateVersion : (window.__craftAnnotateBase ? 'd:' + (window.__craftAnnotateCode || '') : 'page'));
  // Whether a pin sent under this id is still Claude's to hear about here: this run or dial, or any version of the mockup.
  const ours = id => typeof id === 'string' && (id === sentId() || (id.indexOf('v:') === 0 && sentId().indexOf('v:') === 0));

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

  // A pin as storage and the undo list hold it.
  const stored = en => Object.assign({}, en.d, { sent: en.sent, sentRun: en.sentRun, done: en.done, since: en.since, sentSeq: en.sentSeq, sentSession: en.sentSession });
  // Send numbers start again in a new session, so a number is held with the session it counts in.
  const sentSession = () => (window.__craftAnnotateCode || '').slice(0, 8);
  // A mockup version answers the sends up to the number it was baked with. A pin sent after that one is still
  // Claude's to deal with, so it moves to this version.
  const carry = p => {
    if (!baked || p.sent !== true || p.sentSession !== sentSession() || !(p.sentSeq > window.__craftAnnotateThrough)) return false;
    if (p.sentRun === sentId()) return false;
    p.sentRun = sentId();
    return true;
  };
  const isPin = a => !!a && typeof a.n === 'number' && typeof a.x === 'number' && typeof a.y === 'number';
  // An undo list entry is {pin, index}; the older stored form is the bare ts of a sent pin.
  const tsOf = u => u.pin ? u.pin.ts : u;
  const went = u => !u.pin || ours(u.pin.sentRun);

  const persist = () => {
    try {
      localStorage.setItem(storeKey(), JSON.stringify(entries.map(stored)));
    } catch (e) { /* storage unavailable: pins stay memory-only */ }
  };

  const readUndo = () => {
    try {
      const saved = JSON.parse(localStorage.getItem(undoKey()) || '[]');
      if (!Array.isArray(saved)) return [];
      return saved.filter(u => {
        if (typeof u === 'number' || typeof u === 'string') return true;
        if (!u || !isPin(u.pin)) return false;
        // Undone while its first send was out, then reloaded: it may have arrived, so it is withdrawn.
        if (!u.pin.sentRun) u.pin.sentRun = sentId();
        carry(u.pin);
        return ours(u.pin.sentRun);
      });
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
    // A mockup's option bar moves some of the design's values; it steps back while they are read.
    document.dispatchEvent(new Event('craft-measure'));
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
    document.dispatchEvent(new Event('craft-measured'));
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

  // Places every pin and reports whether an attached one moved. A pin whose anchor is gone leaves the page and is
  // listed in the window until the element comes back; the window is redrawn only when that list changes.
  let detSig = '';
  const place = () => {
    let moved = false;
    let gone = '';
    entries.forEach(en => {
      const found = anchorOf(en);
      const detached = !found;
      // A trusted match is kept like a dropped element, so the pin follows it through later moves
      // instead of being looked up again each frame; a stale or untrusted one is let go.
      en.el = found && found.near ? found.el : null;
      en.node.classList.toggle('ca-detached', detached);
      if (detached) {
        en.at = null;
        gone += JSON.stringify([en.d.ts, en.d.n, en.d.text]);
      } else {
        const at = found.near ? placeOf(en.d, found.el, en.at) : { x: en.d.x, y: en.d.y };
        if (!en.at || Math.abs(at.x - en.at.x) > 0.1 || Math.abs(at.y - en.at.y) > 0.1) moved = true;
        en.at = at;
        pinAt(en.node, at);
      }
    });
    if (gone !== detSig) { detSig = gone; draw(); }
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

  const renumber = () => {
    entries.forEach((en, i) => {
      en.d.n = i + 1;
      en.node.firstChild.textContent = String(i + 1);
    });
    seq = entries.length;
  };

  const waiting = () => entries.filter(en => en.sent && !en.done);
  const shownDone = en => en.done && tally.indexOf(en) < 0;
  // The last unfinished pin taken back or edited is not Claude finishing: the circle goes back with no check.
  const letGo = owing => { if (owing && !waiting().length) { closing = false; closedAt = 0; } };

  // Pins finished just now join the end of the count, lowest number first.
  const countIn = (finished, now) => {
    if (!finished.length) return;
    if (!tally.length) tallyDue = now + PACE.pin;
    tally = tally.concat(finished.sort((a, b) => a.d.n - b.d.n));
    closing = true;
  };
  // Brings the count up to now. The line closes only when every sent pin on the page is done.
  const paceTo = now => {
    tally = tally.filter(en => en.done && entries.indexOf(en) >= 0);
    while (tally.length && now >= tallyDue) {
      tell('Pin ' + tally.shift().d.n + ' done');
      if (tally.length) tallyDue += PACE.pin;
    }
    if (tally.length || !closing) return;
    closing = false;
    if (!waiting().length && entries.some(en => en.sent)) closedAt = Math.min(now, tallyDue);
  };
  // What the circle is doing at a moment. A mockup's wait has no end: its answer is the next version of the page.
  const phaseAt = now => {
    if (sending) return 'sending';
    if (tally.length) return 'work';
    const left = waiting();
    if (left.length) return !baked && now - Math.max.apply(null, left.map(en => en.since)) >= PACE.quiet ? 'stuck' : 'work';
    const past = now - closedAt;
    return !closedAt ? '' : (past < PACE.full ? 'full' : (past < PACE.full + PACE.check ? 'check' : ''));
  };

  const removeEntry = en => {
    const owing = waiting().length;
    // Claude hears of an undo only for a pin it was sent, or one going to it now.
    if (ours(en.sentRun) || (sending && sending.has(en.d.ts))) { undo.push({ pin: stored(en), index: entries.indexOf(en) }); persistUndo(); }
    closeBox();
    en.node.remove();
    entries = entries.filter(other => other !== en);
    renumber();
    persist();
    letGo(owing);
    draw();
  };

  const editEntry = (en, text) => {
    // The same words are no edit: the listener would hear no change and never finish the pin again.
    if (text === en.d.text) return;
    const owing = waiting().length;
    en.d.text = text;
    en.sent = false;
    en.done = false;
    if (news) delete news[en.d.ts];
    letGo(owing);
    persist();
    settle();
    draw();
  };

  // A pin's place, on its node. One dropped against the right edge keeps its whole tap area inside the window: past it,
  // a phone would widen the page to fit.
  const pinAt = (node, at) => {
    const last = viewW() - SIZE.tap / 2;
    node.style.left = (at.x > last && at.x <= viewW() ? last : at.x) + 'px';
    node.style.top = at.y + 'px';
  };

  const buildPin = (n, x, y) => {
    const node = mk('button', 'ca-pin');
    node.type = 'button';
    const face = document.createElement('b');
    face.textContent = String(n);
    node.appendChild(face);
    pinAt(node, { x: x, y: y });
    document.body.insertBefore(node, strip);
    return node;
  };

  // What a pin shows of its state: sent, done with its check, and the words that name it.
  const dress = en => {
    en.node.classList.toggle('ca-hidden', hidden);
    en.node.classList.toggle('ca-sent', en.sent);
    const done = shownDone(en);
    en.node.classList.toggle('ca-done', done);
    en.node.title = en.d.text || '';
    en.node.setAttribute('data-ts', String(en.d.ts));
    en.node.setAttribute('aria-label', 'Pin ' + en.d.n + (done ? ', done' : (en.sent ? ', sent' : '')) + ': ' + (en.d.text || ''));
    if (done && !en.mark) {
      en.mark = document.createElement('span');
      en.mark.className = 'ca-mark';
      en.mark.setAttribute('aria-hidden', 'true');
      drawn('path', { d: 'M3 7.5l2.7 2.7L11 4.5' }, drawn('svg', { viewBox: '0 0 14 14' }, en.mark));
      en.node.appendChild(en.mark);
    } else if (!done && en.mark) {
      en.mark.remove();
      en.mark = null;
    }
  };

  // ---- the comment box: one box for a new pin, a pin being read and a pin being edited ----

  // How much of the window a keyboard covers. Under 80px is a toolbar coming or going, not a keyboard.
  const keyboard = () => {
    const vv = window.visualViewport;
    const up = vv ? Math.round(viewH() - (vv.offsetTop + vv.height)) : 0;
    return up >= 80 ? up : 0;
  };

  // Where the box's pin is now, and the element it is on; null for a saved pin with nothing left to point at. The app
  // may render the element again while the box is open, so it is looked up as a pin's is.
  const aim = () => {
    const writing = box.kind === 'new';
    const d = writing ? box.draft : box.en.d;
    const found = anchorOf(writing ? { el: box.target, d: d } : box.en);
    if (!found) return writing ? { el: box.target, at: { x: d.x, y: d.y } } : null;
    return { el: found.el, at: found.near ? placeOf(d, found.el, box.en && box.en.at) : { x: d.x, y: d.y } };
  };

  // Scrolls so target sits dy higher: the lists that hold it first, then the page. A target that does not move with the
  // page, as in a fixed bar, leaves the page where it was.
  const bring = (target, dy) => {
    let rest = dy;
    for (let n = target.parentElement; n && n !== document.documentElement; n = n.parentElement) {
      if (n.scrollHeight <= n.clientHeight || !/auto|scroll/.test(getComputedStyle(n).overflowY)) continue;
      const was = n.scrollTop;
      n.scrollTo({ top: was + rest, behavior: 'instant' });
      rest -= n.scrollTop - was;
    }
    if (!rest) return;
    const x = window.scrollX;
    const y = window.scrollY;
    const top = target.getBoundingClientRect().top;
    window.scrollTo({ left: x, top: y + rest, behavior: 'instant' });
    if (Math.abs(target.getBoundingClientRect().top - top) < 1) window.scrollTo({ left: x, top: y, behavior: 'instant' });
  };

  const placeBox = () => {
    const el = box.el;
    const W = viewW();
    const H = viewH();
    const kb = keyboard();
    let aimed = aim();
    if (box.kind === 'new') pinAt(box.node, aimed.at);
    const point = () => ({ x: aimed.at.x - window.scrollX, y: aimed.at.y - window.scrollY });
    const h = el.offsetHeight;
    if (isPhone()) {
      el.style.left = '';
      // Reading a pin needs no keyboard: the box opens beside its pin, and the two scroll together.
      if (box.kind === 'view' && aimed) {
        const p = point();
        const fit = [h, W, H].join();
        if (box.fit !== fit) {
          const k = resting().y;
          const clear = y => y > k + SIZE.circle + SIZE.gap || y + h < k - SIZE.pad;
          const spots = [p.y + 24, p.y - 24 - h].filter(y => y >= SIZE.edge && y + h <= H - SIZE.edge);
          const y = spots.find(clear);
          box.fit = fit;
          box.off = (y !== undefined ? y : (spots.length ? spots[0] : clamp(p.y + 24, SIZE.edge, Math.max(SIZE.edge, H - h - SIZE.edge)))) - p.y;
        }
        el.style.top = (p.y + box.off) + 'px';
        return;
      }
      // Writing stays in the top half: a page inside another page is never told the keyboard is up, so a box lower
      // down can end up behind it. The page scrolls only when the box first opens or the keyboard changes.
      const above = kb ? H - kb : Math.max(H * .5, 300);
      const fit = [kb, W, H].join();
      if (box.fit !== fit) {
        box.fit = fit;
        box.top = SIZE.edge;
        if (aimed) {
          let p = point();
          const to = y => { bring(aimed.el, p.y - y); aimed = aim(); p = point(); };
          if (p.y > above - 24) to(Math.max(above - 24, h + 48));
          else if (p.y < h + 48 && p.y + 24 + h > above) to(Math.max(28, above - h - 32));
          else if (p.y < 28) to(28);
          if (p.y < h + 48) box.top = Math.max(SIZE.edge, p.y + 24);
        }
      }
      el.style.top = box.top + 'px';
      return;
    }
    // Beside the pin, off the circle, and off its own pin when there is room.
    const w = el.offsetWidth;
    const c = resting();
    const keep = { l: c.x - 8, t: c.y - 8, r: c.x + SIZE.circle + 8, b: c.y + SIZE.circle + 8 };
    const p = aimed ? point() : { x: c.x, y: c.y };
    const spots = [[p.x + 22, p.y - 20], [p.x - 22 - w, p.y - 20], [p.x + 22, p.y + 20 - h], [p.x - 22 - w, p.y + 20 - h],
      [keep.r - w, keep.t - h - 4], [keep.l - w - 4, keep.b - h], [keep.r - w, keep.b + 4], [keep.r + 4, keep.b - h]]
      .map(a => [clamp(a[0], SIZE.edge, W - w - SIZE.edge), clamp(a[1], SIZE.edge, H - kb - h - SIZE.edge)]);
    const clear = a => !(a[0] < keep.r && a[0] + w > keep.l && a[1] < keep.b && a[1] + h > keep.t);
    const covers = a => p.x > a[0] - 14 && p.x < a[0] + w + 14 && p.y > a[1] - 14 && p.y < a[1] + h + 14;
    const best = spots.find(a => clear(a) && !covers(a)) || spots.find(clear) || spots[0];
    el.style.left = best[0] + 'px';
    el.style.top = best[1] + 'px';
  };

  // Sets the box's words and buttons for what it is doing now.
  const fillBox = () => {
    const en = box.en;
    const view = box.kind === 'view';
    box.el.setAttribute('data-kind', box.kind);
    box.el.classList.toggle('ca-phone', isPhone());
    put(box.title, 'Pin ' + (en ? en.d.n : box.draft.n));
    put(box.flag, en ? [shownDone(en) ? 'Done' : (en.sent ? 'Sent' : ''), en.node.classList.contains('ca-detached') ? 'Detached' : ''].filter(Boolean).join(', ') : '');
    put(box.words, view ? en.d.text || '(no text)' : '');
    box.input.hidden = view;
    box.words.hidden = !view;
    box.keys.hidden = view;
    [box.undo, box.edit, box.close].forEach(b => { b.hidden = !view; });
    [box.cancel, box.save].forEach(b => { b.hidden = view; });
  };

  // An edit or a draft that was not saved goes with the box.
  const closeBox = () => {
    if (!box) return;
    box.el.remove();
    if (box.kind === 'new' && box.node) { box.node.remove(); seq--; }
    box = null;
    draw();
  };

  // Saves whatever is being written and closes the box. No words: a new pin is dropped, an edited one stays as it was.
  const commitBox = () => {
    if (!box) return;
    const text = box.kind === 'view' ? '' : box.input.value.trim();
    if (text && box.kind === 'edit') editEntry(box.en, text);
    if (text && box.kind === 'new') {
      box.draft.text = text;
      box.node.classList.remove('ca-draft');
      adopt(box.draft, false, box.node, box.target);
      persist();
      // The pin stays: the box lets go of it and closes before anything is redrawn.
      box.node = null;
      closeBox();
      settle();
      return;
    }
    closeBox();
  };

  const toCircle = () => circle.focus({ preventScroll: true });

  const openBox = (kind, more) => {
    const el = mk('div', 'ca-box ca-panel');
    el.setAttribute('role', 'dialog');
    el.setAttribute('aria-label', 'Comment');
    const head = add(el, 'div');
    const title = add(head, 'b', 'ca-title');
    const flag = add(head, 'span', 'ca-flag');
    const input = add(el, 'textarea', 'ca-input');
    input.placeholder = 'what is wrong here?';
    input.setAttribute('aria-label', 'Comment text');
    const words = add(el, 'p', 'ca-text');
    const actions = add(el, 'div', 'ca-actions');
    const keys = add(actions, 'span', 'ca-keys', 'Enter saves, Esc cancels');
    const undoPin = add(actions, 'button', 'ca-btn', 'Undo');
    const edit = add(actions, 'button', 'ca-btn', 'Edit');
    const close = add(actions, 'button', 'ca-btn ca-main', 'Close');
    const cancel = add(actions, 'button', 'ca-btn', 'Cancel');
    const save = add(actions, 'button', 'ca-btn ca-main', 'Save');
    box = Object.assign({ kind: kind, el: el, title: title, flag: flag, input: input, words: words, keys: keys,
      undo: undoPin, edit: edit, close: close, cancel: cancel, save: save }, more);
    // A tap in the box is not the app's to hear, and one on its buttons leaves the keyboard up.
    el.addEventListener('click', e => e.stopPropagation());
    actions.addEventListener('pointerdown', e => e.preventDefault());
    undoPin.addEventListener('click', () => { removeEntry(box.en); toCircle(); });
    edit.addEventListener('click', () => {
      box.kind = 'edit';
      box.fit = null;
      input.value = box.en.d.text;
      draw();
      input.focus({ preventScroll: true });
    });
    [close, cancel].forEach(b => b.addEventListener('click', () => { closeBox(); toCircle(); }));
    save.addEventListener('click', () => { commitBox(); toCircle(); });
    // A key that ends a word being composed belongs to the input method.
    const composing = ev => ev.isComposing || ev.keyCode === 229;
    el.addEventListener('keydown', ev => {
      if (ev.key !== 'Escape' || composing(ev)) return;
      ev.stopPropagation();
      closeBox();
      toCircle();
    });
    input.addEventListener('keydown', ev => {
      if (ev.key !== 'Enter' || ev.shiftKey || composing(ev)) return;
      // With a finger there is no Shift+Enter, so Enter is the new line and Save is a button.
      if (window.matchMedia && !window.matchMedia('(hover: hover) and (pointer: fine)').matches) return;
      ev.preventDefault();
      commitBox();
      toCircle();
    });
    document.body.insertBefore(el, strip);
    draw();
  };

  const openPin = en => {
    if (box && box.en === en) { closeBox(); return; }
    commitBox();
    settle();
    openBox('view', { en: en });
    box.edit.focus({ preventScroll: true });
  };

  // el is the element the pin was dropped on; a pin restored from storage has none and is found by its path.
  const adopt = (d, sent, node, el) => {
    const en = { d: d, sent: sent, done: false, since: 0, node: node, el: el || null };
    node.addEventListener('click', e => {
      e.stopPropagation();
      openPin(en);
    });
    entries.push(en);
    return en;
  };

  // A stored pin back on the page, with what was known of it.
  const revive = a => {
    const d = Object.assign({}, a);
    delete d.sent;
    delete d.sentRun;
    delete d.done;
    delete d.since;
    delete d.sentSeq;
    delete d.sentSession;
    const en = adopt(d, a.sent === true, buildPin(d.n, d.x, d.y));
    if (typeof a.sentRun === 'string') en.sentRun = a.sentRun;
    if (typeof a.sentSeq === 'number') { en.sentSeq = a.sentSeq; en.sentSession = a.sentSession; }
    en.done = en.sent && a.done === true;
    en.since = typeof a.since === 'number' ? a.since : 0;
    return en;
  };

  // Takes the newest object of dealt-with pins to the sent pins it names; false takes a check away.
  // A pin's wait starts again only on news this page has not had, so a reload does not restart it.
  const applyNews = before => {
    if (!news) return;
    let fresh = false;
    const finished = [];
    entries.forEach(en => {
      const ts = en.d.ts;
      // What is held for a pin that is not sent is about older words.
      if (!en.sent) { delete news[ts]; return; }
      const dealt = news[ts];
      if (dealt !== true && dealt !== false) return;
      if (en.done !== dealt || (before && before[ts] !== dealt)) fresh = true;
      if (dealt && !en.done) finished.push(en);
      en.done = dealt;
    });
    if (!fresh) return;
    const now = Date.now();
    countIn(finished, now);
    entries.forEach(en => { if (en.sent) en.since = now; });
    persist();
    draw();
  };
  const hearNews = text => {
    let data = null;
    try { data = JSON.parse(text); } catch (e) { return; }
    if (!data || typeof data !== 'object' || Array.isArray(data)) return;
    const before = news;
    news = data;
    applyNews(before);
  };

  // The undos Claude has to hear about, what Send would carry, and what Claude still has to deal with.
  const undoneSent = () => undo.filter(went).length;
  const due = () => entries.filter(en => !en.sent).length + undoneSent();
  const owed = () => entries.filter(en => !en.done).length + undoneSent();
  // The number on the circle: a finished pin stays counted until the count has played it.
  const counted = () => owed() + tally.length;

  // The undos that can come back. A bare ts cannot, nor can a pin sent in an earlier mockup version, which
  // the new one answered.
  const restorable = () => undo.filter(u => u.pin && !(u.pin.sent === true && u.pin.sentRun !== sentId()));
  // Undone pins back at their old places, latest undo first. The rest stay on the list, so the next send still
  // withdraws them.
  const restore = () => {
    const back = restorable();
    undo = undo.filter(u => back.indexOf(u) < 0);
    back.reverse().forEach(u => {
      const en = revive(u.pin);
      entries.splice(entries.indexOf(en), 1);
      entries.splice(u.index, 0, en);
    });
    renumber();
    applyNews(news);
    persist();
    persistUndo();
    draw();
    settle();
  };

  const startComment = e => {
    commitBox();
    const x = e.pageX;
    const y = e.pageY;
    const target = e.target;
    // Read from the element at the click: by the time the words are saved the app may have rendered it again.
    const draft = makeData(++seq, '', x, y, target);
    const node = buildPin(draft.n, x, y);
    node.classList.add('ca-draft');
    node.setAttribute('aria-label', 'New pin ' + draft.n);
    openBox('new', { draft: draft, target: target, node: node });
    box.input.focus({ preventScroll: true });
  };

  const setMode = next => {
    mode = next;
    if (next) hidden = false;
    document.body.classList.toggle('ca-mode', next);
    draw();
  };

  const currentSet = () => entries.map(en => Object.assign({}, en.d));

  // Records what the request carried, on the pins and on those undone while it was out. A pin edited
  // meanwhile was delivered in its old words, so Claude has it but it stays unsent.
  const markSent = delivered => {
    const sentText = new Map(delivered.map(d => [d.ts, d.text]));
    const now = Date.now();
    // The pins this request sent for the first time: the ones its send number belongs to.
    const fresh = [];
    const stamp = (pin, ts, text) => {
      if (!sentText.has(ts)) return;
      pin.sentRun = sentId();
      if (pin.sent || sentText.get(ts) !== text) return;
      pin.sent = true;
      pin.since = now;
      fresh.push(pin);
    };
    entries.forEach(en => stamp(en, en.d.ts, en.d.text));
    undo.forEach(u => { if (u.pin) stamp(u.pin, u.pin.ts, u.pin.text); });
    persist();
    settle();
    return fresh;
  };

  // The page's own probe of the pins not yet sent, so a pin's source resolves from the page itself.
  const probeUnsent = () => {
    try {
      return probeTargets(entries.filter(en => !en.sent).map(en => ({ page: en.d.page, ts: en.d.ts, selector: en.d.selector, component: en.d.component || null })));
    } catch (e) { return []; }
  };

  // A failed send delivered nothing, so a pin undone while it was first going out is simply gone.
  const forgetUndelivered = () => {
    undo = undo.filter(went);
    persistUndo();
    draw();
  };

  const send = () => {
    if (sending || looking) return;
    commitBox();
    settle();
    const pinSet = currentSet();
    if (!pinSet.length && !undo.length) return;
    failed = false;
    const root = base();
    if (!root) { failed = true; draw(); return; }
    const onlyUndos = !entries.some(en => !en.sent);
    sending = new Set(pinSet.map(p => p.ts));
    const sentUndo = undo.map(tsOf);
    const body = Object.assign({ pins: pinSet, deleted: sentUndo }, tabFacts());
    if (runId()) body.probes = probeUnsent();
    draw();
    fetch(channelUrl('/pins'), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body)
    }).then(res => {
      sending = null;
      if (!res.ok) { failed = true; forgetUndelivered(); return; }
      const fresh = markSent(pinSet);
      undo = undo.filter(u => sentUndo.indexOf(tsOf(u)) < 0);
      persistUndo();
      // Undos alone leave nothing for the count to play: the line closes at once.
      if (onlyUndos && !tally.length && !waiting().length) closedAt = Date.now();
      draw();
      // Words the listener already finished bring no news when sent again, so its reply says what is done.
      // News already held wins over it: the stream also sends every change. An unread reply leaves the send delivered.
      if (res.json) res.json().then(reply => {
        if (baked && reply && typeof reply.seq === 'number') {
          fresh.forEach(pin => { pin.sentSeq = reply.seq; pin.sentSession = sentSession(); });
          persist();
          persistUndo();
        }
        if (reply && reply.done) hearNews(JSON.stringify(Object.assign({}, reply.done, news)));
      }).catch(() => {});
    }).catch(() => {
      sending = null;
      failed = true;
      forgetUndelivered();
    });
  };

  // Loads the pins stored under the current path; runs at install and after a path change. A sent pin
  // whose id is not this page's is dropped; unsent pins always stay. Reports whether a mockup's new
  // version answered a pin that was not done yet.
  const rehydrate = () => {
    undo = readUndo();
    tally = [];
    closing = false;
    closedAt = 0;
    let answered = false;
    try {
      const saved = JSON.parse(localStorage.getItem(storeKey()) || '[]');
      if (Array.isArray(saved)) {
        let dropped = 0;
        let carried = 0;
        saved.forEach(a => {
          if (!isPin(a)) return;
          if (carry(a)) carried++;
          if (a.sent === true && a.sentRun !== sentId()) {
            dropped++;
            if (baked && a.done !== true) answered = true;
            return;
          }
          revive(a);
        });
        renumber();
        applyNews(news);
        if (dropped || carried) persist();
      }
    } catch (e) { /* unreadable storage: start empty */ }
    // A new version answered what was waited on: it opens on the check, with nothing to count.
    if (answered && !waiting().length) closedAt = Date.now() - PACE.full;
    return { answered: answered };
  };

  const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
  // The box fixed positions are measured in: without the scrollbar, except on a page in quirks mode.
  const viewW = () => (document.compatMode !== 'BackCompat' && document.documentElement.clientWidth) || window.innerWidth;
  const viewH = () => (document.compatMode !== 'BackCompat' && document.documentElement.clientHeight) || window.innerHeight;
  const isPhone = () => viewW() < 600;

  // Where the circle rests, saved for the whole site: a side and a fraction of the window's height, per window kind.
  const spots = (() => {
    try {
      const v = JSON.parse(localStorage.getItem('ca-spot'));
      return v && typeof v === 'object' && !Array.isArray(v) ? v : {};
    } catch (e) { return {}; }
  })();
  const spot = () => {
    const s = spots[isPhone() ? 'phone' : 'desk'];
    return s && (s.side === 'left' || s.side === 'right') && Number.isFinite(s.y) ? s : { side: 'right', y: isPhone() ? .78 : .66 };
  };
  const lowest = () => viewH() - SIZE.circle - SIZE.edge;
  const resting = () => {
    const s = spot();
    // Whole pixels: from a fraction of one, the window placed against the circle lands just past its margin.
    return { side: s.side, x: s.side === 'right' ? viewW() - SIZE.circle - SIZE.edge : SIZE.edge, y: Math.round(clamp(s.y * viewH(), SIZE.edge, lowest())) };
  };
  const keepSpot = (side, y) => {
    spots[isPhone() ? 'phone' : 'desk'] = { side: side, y: clamp(y, SIZE.edge, lowest()) / viewH() };
    try { localStorage.setItem('ca-spot', JSON.stringify(spots)); } catch (e) { /* storage unavailable: the place lasts as long as the page */ }
  };

  // The middle of the drawn ink of a letter, from its own origin, or null where a canvas cannot be read back.
  const inked = {};
  const ink = (text, size) => {
    if (text in inked) return inked[text];
    let found = null;
    try {
      const canvas = document.createElement('canvas');
      canvas.width = 700;
      canvas.height = 400;
      const pen = canvas.getContext('2d', { willReadFrequently: true });
      // Drawn at the real size and scaled up, because some serifs change shape with size.
      pen.setTransform(10, 0, 0, 10, 100, 280);
      pen.font = '400 ' + size + 'px ' + SERIF;
      pen.fillText(text, 0, 0);
      const d = pen.getImageData(0, 0, 700, 400).data;
      let l = 700, r = 0, u = 400, b = 0;
      for (let y = 0; y < 400; y++) for (let x = 0; x < 700; x++) {
        if (d[(y * 700 + x) * 4 + 3] > 127) { l = Math.min(l, x); r = Math.max(r, x + 1); u = Math.min(u, y); b = Math.max(b, y + 1); }
      }
      // A browser that hides canvas reads hands back a filled or noisy picture, which spans the whole canvas.
      if (r > l && r - l < 700 && b - u < 400) found = { x: ((l + r) / 2 - 100) / 10, y: ((u + b) / 2 - 280) / 10 };
    } catch (e) { found = null; }
    inked[text] = found;
    return found;
  };
  let lettered = '';
  const letter = (text, cx) => {
    if (lettered === text + cx) return;
    const size = text === 'C' ? 24 : 16;
    ltrText.textContent = text;
    ltr.style.fontSize = size + 'px';
    const h = ltr.offsetHeight;
    // Hidden for now: it is placed on a later draw.
    if (!h) return;
    const m = ink(text, size);
    const r = ltr.getBoundingClientRect();
    // The empty i sits on the baseline, so its bottom says where the letters stand in their line.
    const base = (baseline.getBoundingClientRect().bottom - r.top) / (r.height / h || 1);
    ltr.style.left = (cx - (m ? m.x : ltr.offsetWidth / 2)).toFixed(2) + 'px';
    ltr.style.top = (m ? SIZE.circle / 2 - m.y - base : (SIZE.circle - h) / 2).toFixed(2) + 'px';
    lettered = text + cx;
  };

  const put = (el, text) => { if (el.textContent !== text) el.textContent = text; };
  const say = (m, text) => {
    m.words.hidden = !text;
    put(m.what, text ? text[0] : '');
    put(m.how, text ? text[1] : '');
  };
  // One row per detached pin, rebuilt only when the list changes so a focused row keeps its focus.
  let listed = '';
  const listDetached = () => {
    const gone = entries.filter(en => en.node.classList.contains('ca-detached'));
    const sig = JSON.stringify(gone.map(en => [en.d.ts, en.d.n, en.d.text]));
    detList.hidden = !gone.length;
    if (sig === listed) return gone.length;
    listed = sig;
    detList.textContent = '';
    gone.forEach(en => {
      const row = add(detList, 'button', 'ca-btn');
      add(row, 'span', '', 'Detached ' + en.d.n + ': ' + en.d.text);
      const arrow = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
      arrow.setAttribute('viewBox', '0 0 12 12');
      arrow.setAttribute('aria-hidden', 'true');
      const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      path.setAttribute('d', 'M4 1.5L8.5 6 4 10.5');
      arrow.appendChild(path);
      row.appendChild(arrow);
      row.addEventListener('click', () => openPin(en));
    });
    return gone.length;
  };

  // Send beside the circle keeps its width while it reads Sending.
  let goWidth = 0;
  // Sets everything the circle shows from what is true now. Called on each change, never once a frame.
  const draw = () => {
    if (!strip.isConnected) return;
    if (!met && (entries.length || mode)) {
      met = true;
      try { localStorage.setItem('ca-met', '1'); } catch (e) { /* storage unavailable: remembered for this page */ }
    }
    if (box) open = false; else gaveWay = false;
    if (box && box.kind === 'new') hidden = false;
    const now = Date.now();
    paceTo(now);
    entries.forEach(dress);
    const phone = isPhone();
    const rest = resting();
    const p = live || rest;
    const side = live ? (live.x + SIZE.circle / 2 > viewW() / 2 ? 'right' : 'left') : rest.side;
    const unsent = due();
    const left = counted();
    const undos = restorable().length;
    if (!unsent) failed = false;
    const phase = phaseAt(now);
    const note = failed ? 'failed' : (paused ? 'paused' : (phase === 'stuck' ? 'stuck' : ''));
    // Sent stays up the whole time Claude works, over a send made meanwhile too.
    const sent = phase === 'work' || phase === 'full' || phase === 'stuck' || (phase === 'sending' && entries.some(en => en.sent && !shownDone(en)));
    strip.setAttribute('data-phase', phase);
    strip.setAttribute('data-note', note);
    [['ca-right', side === 'right'], ['ca-left', side === 'left'], ['ca-tucked', tucked], ['ca-dragging', !!live], ['ca-phone', phone]]
      .forEach(c => strip.classList.toggle(c[0], c[1]));
    strip.style.transform = 'translate(' + p.x + 'px,' + p.y + 'px)';

    // A box that touches the circle wins until it closes; on a phone, so does any box being typed in.
    if (box) {
      fillBox();
      placeBox();
      // Read from its layout, not its box on screen, which is smaller while it unfolds.
      const b = box.el;
      const reach = SIZE.thick;
      gaveWay = gaveWay || (phone && box.kind !== 'view')
        || (b.offsetLeft < p.x + SIZE.circle + reach && b.offsetLeft + b.offsetWidth > p.x - reach
          && b.offsetTop < p.y + SIZE.circle + reach && b.offsetTop + b.offsetHeight > p.y - reach);
    }
    strip.classList.toggle('ca-yield', gaveWay);

    circle.classList.toggle('ca-says-sent', sent);
    circle.classList.toggle('ca-checked', phase === 'check');
    // Tucked, the letter centers on the part of the circle still on screen.
    const shift = tucked ? (SIZE.edge + SIZE.circle - SIZE.tuck) / 2 - SIZE.circle / 2 : 0;
    letter(sent && !tucked ? 'Sent' : 'C', SIZE.circle / 2 + (side === 'right' ? shift : -shift));
    const gone = listDetached();
    circle.setAttribute('aria-label', (tucked ? 'Bring back Craft Annotate, ' : 'Craft Annotate, ') + left + ' open' + (gone ? ', ' + gone + ' detached' : '')
      + (mode ? ', comment mode on' : '') + (sent ? ', sent' : '') + (phase === 'work' ? ', Claude is working' : (phase === 'stuck' ? ', nothing back yet' : '')));
    circle.setAttribute('aria-expanded', String(open));
    badge.hidden = !left;
    put(badge, String(left));

    card.hidden = !open || !!box || !!live;
    toggle.setAttribute('aria-pressed', String(mode));
    put(sendText, sending ? 'Sending' : 'Send to Claude');
    sendCount.hidden = !unsent || !!sending;
    put(sendCount, String(unsent));
    sendBtn.disabled = !!sending || !unsent;
    sendBtn.classList.toggle('ca-tens', unsent > 9 && !sending);
    sendBtn.setAttribute('aria-label', sending ? 'Sending' : 'Send to Claude' + (unsent ? ', ' + unsent + ' not sent yet' : ''));
    undoBtn.hidden = !undos;
    undoBtn.disabled = !!sending;
    put(undoCount, String(undos));
    undoBtn.setAttribute('aria-label', 'Clear undos, ' + undos + '. Brings the ' + (undos === 1 ? 'pin' : 'pins') + ' back');
    put(hideBtn, hidden ? 'Show pins' : 'Hide pins');

    const words = sending ? null : ({ failed: FAILED, paused: PAUSED, stuck: STUCK }[note] || null);
    cstat.hidden = !words;
    say(inWindow, words);
    say(beside, words);
    const offer = !!unsent && !sending && !tucked && !live && note !== 'paused' && note !== 'stuck';
    goBtn.hidden = !offer && !sending;
    goBtn.disabled = !!sending;
    put(goText, sending ? 'Sending' : 'Send to Claude');
    goCount.hidden = !!sending;
    put(goCount, String(unsent));
    goBtn.setAttribute('aria-label', sending ? 'Sending' : 'Send to Claude, ' + unsent + ' not sent yet');
    goBtn.style.width = sending && goWidth ? goWidth + 'px' : '';
    // The first visit only: once there has been a pin, or comment mode has been on, it never comes back.
    firstBtn.hidden = !goBtn.hidden || !!words || met || !!phase || tucked || !!live;
    pill.hidden = !card.hidden || !!box || (!words && goBtn.hidden && firstBtn.hidden);
    pill.classList.toggle('ca-only-go', !words);

    // The window stays on screen whatever height the circle sits at; a long detached list scrolls inside it.
    const room = viewH() - 2 * SIZE.edge;
    const scrolled = detList.scrollTop;
    detList.classList.remove('ca-long');
    detList.style.maxHeight = '';
    const over = card.hidden || detList.hidden ? 0 : card.offsetHeight - room;
    if (over > 0) {
      detList.classList.add('ca-long');
      detList.style.maxHeight = Math.max(60, detList.offsetHeight - over) + 'px';
      detList.scrollTop = scrolled;
    }
    if (!card.hidden) card.style.top = (clamp(p.y, SIZE.edge, Math.max(SIZE.edge, viewH() - card.offsetHeight - SIZE.edge)) - p.y) + 'px';
    if (!pill.hidden && pill.offsetWidth) {
      // Hugs the wrapped words so both sides keep the same padding, then centers on the circle.
      pill.style.width = '';
      const range = document.createRange();
      const scale = pill.getBoundingClientRect().width / pill.offsetWidth || 1;
      const widest = el => { range.selectNodeContents(el); return range.getBoundingClientRect().width / scale; };
      const edges = el => {
        const cs = getComputedStyle(el);
        return parseFloat(cs.paddingLeft) + parseFloat(cs.paddingRight) + 2 * parseFloat(cs.borderLeftWidth);
      };
      if (!firstBtn.hidden) pill.style.width = Math.ceil(widest(firstBtn) + edges(firstBtn) + .5) + 'px';
      else if (words) {
        goBtn.style.width = 'max-content';
        const go = goBtn.hidden ? 0 : goBtn.offsetWidth;
        goBtn.style.width = '';
        pill.style.width = Math.ceil(Math.max(widest(beside.what), widest(beside.how), go)) + 1 + 2 * SIZE.pad + 'px';
      } else if (!sending) goWidth = Math.ceil(pill.getBoundingClientRect().width / scale * 2) / 2;
      pill.style.top = (clamp(p.y + SIZE.circle / 2 - pill.offsetHeight / 2, SIZE.edge, viewH() - pill.offsetHeight - SIZE.edge) - p.y) + 'px';
    }

    if (phase === 'check' && toldPhase !== 'check') tell('All done');
    if (note && note !== toldNote) tell((words || FAILED).filter(Boolean).join('. '));
    toldPhase = phase;
    toldNote = note;
    // The next moment the picture changes by itself. Read from the clock when it fires, so a late timer catches up.
    const turn = tally.length ? tallyDue
      : (phase === 'work' && !baked ? Math.max.apply(null, waiting().map(en => en.since)) + PACE.quiet
        : (phase === 'full' ? closedAt + PACE.full : (phase === 'check' ? closedAt + PACE.full + PACE.check : 0)));
    clearTimeout(turnTimer);
    if (turn) turnTimer = setTimeout(draw, Math.max(0, turn - now));
  };

  // A press that moves less than 6px is a tap; a longer one carries the circle to the nearest side, where it was let go.
  let press = null;
  let swallow = false;
  circle.addEventListener('pointerdown', e => {
    if (e.button > 0) return;
    swallow = false;
    press = { id: e.pointerId, x: e.clientX, y: e.clientY, from: null };
    try { circle.setPointerCapture(e.pointerId); } catch (err) { /* the pointer is already gone */ }
  });
  circle.addEventListener('pointermove', e => {
    if (!press || e.pointerId !== press.id) return;
    const dx = e.clientX - press.x;
    const dy = e.clientY - press.y;
    if (!press.from) {
      if (Math.hypot(dx, dy) < 6) return;
      press.from = resting();
      tucked = false;
    }
    live = { x: clamp(press.from.x + dx, 0, viewW() - SIZE.circle), y: clamp(press.from.y + dy, 0, viewH() - SIZE.circle) };
    draw();
  });
  const release = e => {
    if (!press || e.pointerId !== press.id) return;
    press = null;
    if (!live) return;
    // The click that follows a mouse drag is not a tap.
    swallow = true;
    setTimeout(() => { swallow = false; }, 0);
    keepSpot(live.x + SIZE.circle / 2 > viewW() / 2 ? 'right' : 'left', live.y);
    live = null;
    draw();
  };
  circle.addEventListener('pointerup', release);
  circle.addEventListener('pointercancel', release);
  circle.addEventListener('keydown', e => {
    const d = { ArrowLeft: ['left', 0], ArrowRight: ['right', 0], ArrowUp: [null, -24], ArrowDown: [null, 24] }[e.key];
    if (!d) return;
    e.preventDefault();
    const at = resting();
    tucked = false;
    keepSpot(d[0] || at.side, at.y + d[1]);
    draw();
  });
  circle.addEventListener('click', () => {
    if (swallow) { swallow = false; return; }
    const had = !!box;
    commitBox();
    if (tucked) tucked = false;
    else open = had || !open;
    draw();
  });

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
    closeBox();
    entries.forEach(en => en.node.remove());
    entries = [];
    seq = 0;
    rehydrate();
    settle();
    draw();
    if (restream) restream();
  };

  if (!looking) rehydrate();
  settle();
  draw();
  // Nothing moves on the first draw: the circle starts where it was left.
  requestAnimationFrame(() => requestAnimationFrame(() => strip.classList.add('ca-settled')));
  if (runId() && base()) fetchSheet().catch(() => {});
  if (baked && base()) fetchLive().catch(() => {});

  // The hidden copy is moved by the command that looks at it: to the address, scroll and sheet of the
  // tab that sent the newest pins. Once there it says where it arrived, so the command can tell a copy
  // that landed on another page (a sign-in screen) from one that is ready for its picture. A copy that
  // could not load the sheet says so too: a picture of it would lack the change.
  const arrive = move => {
    const done = error => {
      window.scrollTo(move.scroll && move.scroll.x || 0, move.scroll && move.scroll.y || 0);
      requestAnimationFrame(() => requestAnimationFrame(() => {
        fetch(channelUrl('/look/here'), {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(Object.assign(tabFacts(), { go: move.id }, error ? { error: error } : {}))
        }).catch(() => {});
      }));
    };
    fetchSheet().then(() => null, () => 'sheet fetch failed').then(error => fadesDone().then(() => done(error)));
  };
  const onGo = ev => {
    let move = null;
    try { move = JSON.parse(ev.data); } catch (e) { return; }
    if (!move || typeof move.id !== 'string') return;
    // One door, one port, whichever of its names this tab is at.
    if (move.door.split(':').pop() === location.port && move.to === location.pathname + location.search + hashRoute()) { arrive(move); return; }
    // Another address or door: the look route there takes this tab on and remembers the move.
    if (typeof move.url === 'string' && move.url.indexOf(move.door + window.__craftAnnotateBase + '/look?') === 0) location.replace(move.url);
  };
  if (looking) {
    let pending = null;
    try { pending = JSON.parse(sessionStorage.getItem('ca-look-go') || 'null'); sessionStorage.removeItem('ca-look-go'); } catch (e) { pending = null; }
    if (pending && typeof pending.id === 'string') arrive(pending);
  }

  // A tap on the overlay is not the app's to hear.
  strip.addEventListener('click', e => e.stopPropagation());
  toggle.addEventListener('click', () => setMode(!mode));
  sendBtn.addEventListener('click', send);
  goBtn.addEventListener('click', send);
  firstBtn.addEventListener('click', () => { setMode(true); circle.focus({ preventScroll: true }); });
  undoBtn.addEventListener('click', () => { restore(); circle.focus({ preventScroll: true }); });
  hideBtn.addEventListener('click', () => { hidden = !hidden; draw(); });
  tuckBtn.addEventListener('click', () => { open = false; tucked = true; draw(); circle.focus(); });

  on(document, 'click', e => {
    if (!mode || e.target.closest('#ca-strip,[' + MARK + ']')) return;
    e.preventDefault();
    e.stopPropagation();
    startComment(e);
  }, true);
  // A tap on the page or a pin puts the window away; only the circle opens it again.
  on(document, 'click', e => {
    if (!open || e.target.closest('#ca-strip')) return;
    open = false;
    draw();
  }, true);
  // A tap elsewhere puts a pin's words away; what is being written stays.
  on(document, 'click', e => {
    if (!box || box.kind !== 'view' || e.target.closest('.ca-box,.ca-pin,#ca-strip')) return;
    closeBox();
  }, true);
  on(document, 'keydown', e => {
    // Ending a composed word belongs to the input method, and from outside a box only one being read closes.
    if (e.key !== 'Escape' || e.isComposing || e.keyCode === 229) return;
    if (box) { if (box.kind === 'view') closeBox(); }
    else if (open) { open = false; draw(); circle.focus(); }
  }, false);
  on(window, 'popstate', checkPath, false);
  on(window, 'hashchange', checkPath, false);
  if (window.navigation) on(window.navigation, 'currententrychange', checkPath, false);

  // Animations, transitions and resizes move anchors without touching the DOM, so each one wakes the follow loop.
  ['animationstart', 'animationiteration', 'animationend', 'transitionrun', 'transitionstart', 'transitionend'].forEach(type => on(document, type, follow, true));
  on(window, 'resize', follow, false);
  on(window, 'resize', draw, false);
  // An open box follows its pin, and its pin an element the page does not carry along.
  on(window, 'scroll', () => { if (box) { follow(); draw(); } }, true);
  // A keyboard coming or going moves the space a box may use.
  if (window.visualViewport) ['resize', 'scroll'].forEach(type => on(window.visualViewport, type, () => { if (box) draw(); }, false));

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
      stream.addEventListener('done', ev => hearNews(ev.data));
      stream.addEventListener('view', ev => { if (VIEW_ID.test(ev.data)) view = keepView(ev.data); });
      if (streamKind === 'door') {
        stream.addEventListener('leave', leave);
        stream.addEventListener('paused', () => { stopStream(); paused = true; draw(); });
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

Two details of the source worth knowing before editing it. Pins keep the click's offset inside their element's box and are re-placed from the live page each time the set is settled, so a marker follows its element when a live change or an animation moves it. A pin keeps the element it was dropped on while that element is in the page; one found again by its stored path, as after a reload, takes the match nearest where it was clicked, since a short path matches every look-alike element, and a pin whose anchor was removed is listed as detached without being lost. Pins that were part of an acknowledged SEND stay stamped until they are edited, so sent-versus-new always reads at a glance.

## The canonical annotate clear

This is the literal that strips the overlay, stated once. It is safe to run unconditionally: on a page that was never annotated every step is a no-op.

```annotate-clear
document.getElementById('ca-style')?.remove(); document.getElementById('ca-sheet')?.remove(); document.getElementById('ca-strip')?.remove(); document.querySelectorAll('[data-craft-annotate-injected],.ca-pin,.ca-popover,.ca-box').forEach(el => el.remove()); document.body.classList.remove('ca-mode'); delete window.__craftAnnotateInstalled;
```

Removing `ca-strip` is what retires the overlay's handlers and any open stream: each one notices it is gone the next time it fires and unregisters itself. Pins the user has not sent stay in local storage; the clear removes the page's overlay, not the user's work. A flow that wants the channel emptied as well posts the tombstone separately (below).

## Starting the listener

This is the only text that starts a listener, first start or restart, for the annotate, mockup and dial flows. A background command is one Claude Code tracks: it stops it when the session ends and tells Claude when it dies. The flows' read beats keep their own restart lines; this section refers to them and does not restate them.

**A free id.** Annotate, a dial and a mockup can be open side by side, each on its own session id, so that one ending never closes another's page. A held id is free for a flow when that same flow was the last to use it, or when the flow that was last has closed it with `clear` and nothing has been opened on it since. An id you cannot place with a flow is not free. With no free id held, arm a new one with no `--session`. Keep each flow's commands, its watch included, on its own id; a pin line belongs to the flow whose watch printed it, so name the flow in each watch's description. Open every flow at the app's own address, never at another flow's `OPEN` address, which would put both on one page.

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
window.__craftAnnotateVersion = '<16 hex>';
window.__craftAnnotateThrough = <send number>;
window.__craftAnnotateContext = '<candidate letter>';
window.__craftAnnotateRun = '<run id>';
```

- `__craftAnnotateBase` and `__craftAnnotateSite` are stamped only by a door's snippet. The base is the reserved path the sheet's requests go to on the page's own address; the site is where the page really is from (the app's own address, an outside site, or `file:///folder`), so a pin's `page` is the site plus the path, and a stylesheet address in a probe names the site too, which keeps pin-to-source working. The door decides where a request is from anyway: it replaces the site part of every `page` it receives with its own site.
- `__craftAnnotatePort` is stamped by the loader and bake. Without it or the base the overlay still annotates locally and a send shows `Couldn't send`. So does a request that fails outright, and the pins wait in local storage under `ca-annotations:<pathname>`.
- `__craftAnnotateCode` is the code every request and the stream carry as a `code` query parameter, built in one place (`channelUrl`). On a door page it is that door's own code, kept in `<session-dir>/proxy.json`, never the session's, so a page left open from a closed door can send nothing. Everywhere else it is the annotate session code, read from `<session-dir>/session-code`: the loader line and `annotate-run.sh bake` write it beside the port; no flow writes it by hand.
- `__craftAnnotateBaked` is stamped only by a mockup round written to disk. It is the single switch that makes the page hold the event stream open and take the mockup's own sheet, `live.css`, never a run's: `annotate-run.sh apply --no-run` writes that sheet, the page fetches it at load and on each change, so a tweak survives a refresh, and `clear` empties it. The loader and a door never stamp it.
- `__craftAnnotateVersion` is stamped only by `bake`: 16 hex, new on every bake unless `--same-version` is given, which keeps the one the page's element holds. It is how a mockup page tells a new round from a plain reload.
- `__craftAnnotateThrough` is stamped only by `bake`: the last send the version answers. It is `--through <n>` when given; else, with `--same-version`, the number the page's element holds; else the newest send saved. A sent pin with a higher number stays on the page when the version loads.
- `__craftAnnotateRun` is the run id, `<start_seq>@<started_at>`, stamped by the loader line on a project page for an open run, and by a door's snippet on every page it serves during a run. Without it there is no sheet fetch, and no change stream unless a door or the baked flag gives one, and SEND posts no probe. With it, install fetches `GET /session.css`, the page holds `GET /changes`, SEND posts the page's probe, and it is the id pins are sent under. Dial and baked pages never carry it.
- `__craftAnnotateContext` is optional and owned by the dial flow, whose page script sets it at every switch: the bare candidate letter string (for example `"B"`), never an object. Each pin copies it verbatim into a `candidate` field.

A door's snippet also sends the page's own calls aimed at the site's real address (`fetch`, `XMLHttpRequest`, `EventSource`, `WebSocket`, `sendBeacon`, links and forms) to the door, and the same calls to other local ports through the door's `via` route, so an API that allows only the app's own address still answers. Calls made inside a web worker are not covered. It removes itself and loads the overlay once the document is parsed. Inside a frame whose parent already carries the sheet it only sends the calls: no stamps, no overlay. On a project page the loader line stamps the port and the session code itself and never stamps the baked flag or a context. A baked page's stamps are the first lines of the one `ca-overlay` script element (the port and the baked flag are its first two lines, the session code, the version and the last send it answers the three after them) that `annotate-run.sh bake` writes; the overlay source follows them in that same element, and no flow writes them by hand.

## The channel protocol

The channel is a per-session listener on `127.0.0.1`. Pages reach it from any origin, including a local file, so it answers CORS preflight and sets an allow-origin header on every response. What lets a request through is the session's code, not its origin: every route refuses with 403 `{"ok": false, "error": "forbidden"}` (allow-origin kept, connection closed, nothing written) a request whose `code` query value is not the one the listener keeps in the session folder, or whose `Host` is not `127.0.0.1` or `localhost`. The preflight is checked for `Host` alone, since a browser sends no code on it. The page shows a refused request with the same words as no listener. A request with `Transfer-Encoding` is answered 411.

| Request | Meaning | Body | Answer |
|---|---|---|---|
| `POST /pins` | replace the working set with exactly this array | `{pins, deleted, probes, view, page, run, at, size}`, as the overlay posts it, or a bare JSON array of pin objects: the pin array, the timestamps of pins withdrawn since the last SEND, the page's own probe of the pins not yet sent (from a run-stamped page only), the tab id, the page, the run, the path with its `?` part and the window size `{w, h}`; only the pins and the withdrawn timestamps are written | 200 with `{ok, seq, count, done}`, `done` being the object `event: done` carries |
| `POST /clear` | void the working set (tombstone) | none | 200 with `{ok, seq, cleared}` |
| `GET /events` | hold a stream open for a baked page; the listener pushes `event: reload` with `data: reload` when a new round is written, `event: live` with a job (as `POST /live`) when the mockup's sheet changed, and `event: view` with a new tab id when the one the page named is already connected | query `view` and `page`: the tab id and the page; a page that names no tab is only reloaded | `text/event-stream` |
| `GET /live.css` | the mockup's own sheet, fetched by a baked page at load, on every `live` event and when its stream reopens; never served through a door | none | 200 `text/css`, empty when no sheet exists yet |
| `POST /live` | tell the held `/events` streams the mockup's sheet changed; only a baked page's report, with no run, counts for it, and it never reaches a `/changes` stream | `{id, measure, drops, targets}`, as `POST /sheet` | 200 with `{ok, delivered}` |
| `GET /overlay.js` | the overlay fence, read from this file on every request | none | 200 `text/javascript` (404 JSON when the fence is missing) |
| `GET /health` | liveness and connection count | none | `{ok, port, clients}` |
| `GET /session.css` | the session's style sheet, fetched by a run-stamped page at install and on every sheet event | none | 200 `text/css`, empty when no sheet exists yet |
| `GET /changes` | hold a stream open for a run-stamped page; the listener pushes `event: sheet` when the sheet changed, `event: style` with a style question, and `event: view` with a new tab id when the one the page named is already connected. Never counted in `/health`, never sent `reload` | query `view`, `page` and `run`: the tab id, the page and the run | `text/event-stream` |
| `POST /sheet` with `done` | name pins as dealt with (`annotate-run.sh apply --done`); no `sheet` event goes out | `{done: [ts, ...]}`, each `ts` alone or `ts@send`, the send number of the words answered | 200 with `{ok, results}`: per pin its `ts` and `reason`, null when marked, else `not a pin here`, `taken back` or `changed since` |
| `POST /sheet` | tell the held `/changes` streams the sheet changed | `{id, measure, drops, targets}`: the report id, the block keys to measure, the keys dropped, the pins to probe; also `words` (`{ts: send}`, whose words the blocks answer) and, for a tried change, `tried` and `seq` | 200 with `{ok, delivered}` |
| `POST /style` | ask the user's page for computed values: sent to the held `/changes` streams as `event: style`, answered by the page of the newest SEND in this run (while it is connected, the tab that sent it; with no SEND yet, any page of the run), never by the hidden copy | `{id, selector, props}`: the question id, the selector as text, and a list of CSS property names; anything else is answered 400 | 200 with `{ok, delivered, open}` |
| `POST /applied` | the page's report for one sheet event: `{id, view, page, run, at, size, scroll, error?, pageSize, blocks, probes}`, where each block holds, per rule, `selector`, `matched`, `values`, `box`, `top`, `inView`, `coveredBy` and `container` | the report | 200 with `{ok, counted}`; `counted` is false when the report answers for no key, and then changes nothing |
| `POST /look/here` | through a door only, from the hidden copy: where it arrived after `event: go` | `{go, view, page, at, size, scroll, error?}`: the move's id, the tab id, the page it shows and whether the sheet failed to load, held in memory only | 200 with `{ok, counted}`; `counted` is false for any tab but the hidden copy or an unknown move |
| `POST /applied` with `style` | the page's answer to a style question: `{id, view, page, run, at, size, style}`, where `style` is `{name: value}` for the first element the selector matched, or null when none did. The page hands the selector and the names only to `querySelector` and `getPropertyValue`, and answers null for a selector it cannot parse. The listener keeps only the asked names and text values | the answer | 200 with `{ok, counted}` |
| `GET /applied` | the command that wrote the sheet waits here, up to `wait` seconds, for the report that counts for each page its keys came from | query `id`, `wait` seconds | `{ok, id, groups}`: per page its `measure`, `drops` and `targets` keys, the `report` that counted (without its `at`) or null, and `reason` (`not open` or `did not answer`) when null; 404 for a job the listener does not hold |

**Dealt-with pins.** Both streams, `/events` and `/changes`, carry `event: done`, whose data is one JSON object from a pin's `ts` (string) to `true` (dealt with) or `false` (its newest change did not land). A `ts` that is not there is no news, and the page keeps what it has. It goes out whole at each change and once to every stream as it connects. A pin is `true` when the newest counted report holding a block under its `ts` matched every rule, or when `/sheet` names it; a block with a rule that matched nothing, or with no measured rule, makes it `false`. A report says nothing for a pin that got new words after those its change answers: the send number in `words`, else the newest send when the change went out, or when it was tried. A `ts@send` name older than the pin's words is `changed since`. An edited pin that is sent again, or an undone one, leaves the object before that send is answered. The listener keeps it in `<session-dir>/done.json`.

**Through a door.** Every page a door serves reaches the same routes at `/__craft__/<route>?code=<door code>` on the page's own address: `overlay.js`, `session.css`, `changes`, `pins`, `applied`, `clear` and `health`. They carry no allow-origin header, since the page calls its own address, and take the door's code, never the session's; the listener's own port refuses the door's code. `/sheet`, `/style` and `/announce` are not reachable through a door. A door's `/changes` stream also carries `event: reload` when a run begins, `event: leave` when the run ends, and `event: paused` when a fifth tab of the same browser took its place. The commands open and close doors on the listener's own port: `POST /door` with `{site, flow}` (502 when nothing answers at the site), `POST /doors/reload` and `POST /doors/close`, and `GET /health` there also reports the doors moved or lost by a restart.

**The hidden copy.** `GET /__craft__/look?code=<door code>&key=<key>[&go=<id>]` is the page craft's own browser opens: the key is in `look.json` and nowhere else, so no page can make itself the hidden copy. It writes the copy's tab id and the move into the tab's `sessionStorage` and sends it on to the page. The commands drive it on the listener's own port: `GET /look/door` (the look route to open), `GET /look/state` (whether the copy is connected), `GET /look/target` (plans a move to the tab that sent the newest pins and answers with its window size and page, never its address), `POST /look/go?id=&wait=` (sends `event: go` and waits for `/look/here`) and `POST /look/sheet` (a trial job, sent as `event: sheet` to the copy alone and answered on `GET /applied` like any other). `/session.css?look=1` on a door is the session's sheet with the last try's blocks laid over it.

A pin object is `{n, text, x, y, selector, nearText, ts, page, box, component}` (`page` is the address without query or hash, `box` the target's rounded rect in document coordinates, `component` the nearest framework component name or null) plus `candidate` when the context stamp is present. `n` is a display label that changes when a pin is undone; the channel treats the whole array as one atomic set and never merges it with a previous one. The overlay uses `POST /pins`, `POST /clear` and `GET /events` on every page, on a run-stamped page also `GET /session.css`, `GET /changes` and `POST /applied`, and on a baked page also `GET /live.css` and `POST /applied`. `GET /overlay.js` is requested by the loader the flow injects, `POST /sheet`, `POST /live`, `POST /style` and `GET /applied` belong to the commands that write the sheet and ask for a style, and `GET /health` exists for the flows, which check it before opening a browser.

## Reading pins back

Whatever flow reads a sent set quotes each `text` as the user's exact words. Never paraphrase it, relabel it, or merge two comments into one.

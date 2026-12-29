#!/bin/bash
# annotate-check.sh - runs the annotate loop in real headless Chrome.
#
# Serves a small fixture project over http on 127.0.0.1 (never straight from disk: Chrome
# refuses to expose a disk-loaded sheet's rules, and the resolver needs them),
# arms a real annotate session against it, and drives the real verbs (begin,
# loader --run, watch, apply, announce) together with the real overlay, which
# the probe operates through genuine mouse and keyboard input. Every claim is
# read back from the page itself or from the session's files, never from the
# output being judged:
#
#   1.  the page holds /changes; announce's /events registry stays empty
#   2.  a SEND carries the page's probe and the pin resolves on receipt
#   3.  two quick SENDs give two changes; with nothing left to send Send is muted and sends none
#   4.  a change sent while no watch ran arrives on restart (watch --once)
#   5.  apply's numbers equal the page's own, and survive re-renders
#   6.  a covered element reports covered
#   7.  a container background reports its true height
#   8.  a change below the fold is flagged out of view and the page never scrolls
#   9.  Undo then SEND undoes a change and no other
#   10. a reload is restored by the loader line alone
#   11. a stale sent pin drops, an unsent pin stays
#   12. announce never reaches the annotate page
#   13. the canonical clear leaves nothing behind
#   14. a pin on an element under a utility-class section (md:flex w-1/2) with no id above it
#       stays attached after comment mode is turned off and after a reload
#   15. a pin saved while a SEND is in flight is not marked sent
#   16. the listener refuses a request without the session code (403, readable by the page), and a SEND
#       holding a stale code or none shows the failure words and keeps the pins
#   17. a page file baked by `bake`, opened straight from disk, holds its stream and its SEND is confirmed
#   18. an outside site (external.test, which Chrome's host-resolver map and a sitecustomize for this
#       run's Python both send to this machine) opened at a door takes the sheet, its SEND reaches the
#       listener and the watch prints EXTERNAL ADDED, and the door refuses a request that names it by
#       that outside name (403)
#   19. a page opened at a door (begin --page) rests as the circle alone, comment mode off, no pins, and
#       makes no request to 127.0.0.1
#   20. SEND from a door page whose app sends a policy of default-src 'none' is confirmed
#   21. SEND from a door page with a <base href> elsewhere is confirmed
#   22. an API on another local port that allows only the app's own address answers the door page
#   23. a stopped listener shows the failure words and keeps every pin; restarted it serves the same door
#       address, and unsent pins are still there
#   24. a cut-short run picked up with the page already open shows the saved changes, and the page's
#       report answers apply
#   25. clear returns the tab to the app's own address and the door stops answering
#   26. a page opened from a file at a door keeps its address when the run ends, and the sheet and its
#       changes are removed in place
#   27. a tab keeps its id over a reload, and a tab opened as a copy of it (its sessionStorage copied)
#       is handed one of its own
#   28. with two tabs of one page at different widths, apply prints the numbers of the tab that sent
#       the pin, even when the other tab answers first
#   29. style prints the page's own computed value, null for no match, and a hostile selector runs nothing
#   30. at a dial door, a show, a letter clicked in the page and a reload leave that letter on stage,
#       and READ agrees
#   31. dial --measure skips a hidden mobile copy and reports the visible element
#   32. a candidate that lost a specificity fight is read back as what the page showed
#   33. a real button a candidate adds shows only on its letter, comes back after a re-render, and is
#       gone after the dial clear
#   34. a detail and a readout holding markup are drawn as text
#   35. with the comment sheet on, a pin made on B carries candidate B
#   36. READ returns every field the dial-to-story reference acts on
#   37. a mockup's tweak lands on the open baked page, survives a refresh and is gone once dropped,
#       and the annotate run's sheet never shows there
#   38. strip then announce leaves the open baked tab with no sheet
#   39. a door page whose service worker opens it from a saved copy and saves everything else keeps the
#       sheet over six loads, shows each change, still frames a page the worker builds and gets the
#       worker's answer for an API on another port, and a page it framed has the sheet when opened by itself
#   40. craft's line in a worker script runs ahead of a page-load handler added before it, where the
#       browser puts capture listeners first (Firefox's module workers)
#   41. a sent pin undone on a baked page is printed UNDONE by the watch
#   42. a sent pin undone on a dial page is printed UNDONE by the watch
#   43. a pin named with apply --done is stored done, and still is after a reload
#   44. at 390 wide the circle is 56px and 20px from the right, and the window fits
#   45. a page shows the circle and no window, also after a reload
#   46. a mouse or touch drag settles at the nearest side and stays over a reload and a route
#   47. dropped in a corner, the circle rests 20px from both edges
#   48. a saved place stays on screen at a shorter window; a broken one gives the default
#   49. a 5px move is a tap, a 6px move a drag
#   50. a drag over a link in comment mode drops no pin and scrolls nothing
#   51. the window's order and counts with an undo and a detached pin
#   52. with nothing to send, Send is muted and there is no message
#   53. what sits beside the circle is 9px from its ring, with Comment off and on
#   54. the first-pin button shows once
#   55. Tuck away slides the circle 42px over the edge and one tap brings it back
#   56. Hide pins reads Show pins, and Comment brings the pins back
#   57. Clear undos brings the pin back
#   58. while a send is out the button reads Sending and the undos are muted
#   59. the circle says Sent only once the listener confirms
#   60. a comment being typed goes with the send
#   61. a pin whose element goes becomes a Detached row, and returns with it
#   62. 30 detached pins leave Send to Claude and Tuck away on screen
#   63. a fifth tab cuts the oldest off, which says so
#   64. a comment box at the bottom right is 20px clear and not covered
#   65. an app's own element styles leave the circle and window alone
#   66. reduced motion leaves nothing moving
#   67. the hidden copy shows no overlay, and dial leaves it out of the page
#   68. a clear and a second install leave one circle and one set of handlers
#   69. no font is requested
#   70. a pin near any edge of a phone-sized window opens its box on screen, and the page does not move
#   71. with a keyboard up, the new-comment box and the tapped element are both above it
#   72. a tap in a fixed bar opens the box in the top half and scrolls nothing
#   73. Enter saves with a mouse and makes a new line by touch
#   74. Enter while a word is being composed does not save
#   75. saving keeps Comment on, and empty text adds no pin
#   76. a sent pin's box says Undo, Edit, Close
#   77. a comment holding markup shows as typed
#   78. a very long comment scrolls inside its box
#   79. a done pin shows its number and check after a reload
#   80. a pin answered with apply --done gets the same check as one that changed the page, and the count plays down
#   81. a pin whose change matched nothing stays unchecked, the circle stays on Sent, and later says Nothing back yet
#   82. a reload in the middle of a count shows every finished pin checked, circle closed
#   83. a new mockup version shows the check then C, sent pins gone, a pin dropped after Send still there
#   84. a refresh, an announce and a re-bake with --same-version leave a mockup page's circle on Sent
#   85. on a mockup page, apply --done without a new version checks the pin
#   86. with reduced motion the line does not turn and the phases still pass
#   87. every button has one height, words in its middle, and what ends a button on one line
#
# scripts/ci/annotate-probe.mjs drives Chrome over its DevTools protocol with
# node's built-in WebSocket (no packages), in real time.
#
# With no Chrome binary (or no usable node) found the run prints a SKIP line and
# exits 0, so a machine without a browser reads as a legible log line. When
# CRAFT_CI_REQUIRE_BROWSER=1 (the blocking CI job sets it) the same conditions
# print a FAIL line and exit 1, so a required check can never pass by skipping.
# CRAFT_CI_CHROME and CRAFT_CI_NODE override discovery entirely (a nonexistent
# value forces the missing-browser path).
#
# Everything the run starts - the page server, Chrome, the listener and the
# watch - is stopped on every exit path, and the fixture root is removed.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
RUN_SH="$ROOT/plugins/craft/hooks/scripts/annotate-run.sh"
CHANNEL_PY="$ROOT/plugins/craft/hooks/scripts/annotate-channel.py"

find_chrome() {
  if [ -n "${CRAFT_CI_CHROME:-}" ]; then
    if [ -x "$CRAFT_CI_CHROME" ]; then
      echo "$CRAFT_CI_CHROME"
      return 0
    fi
    return 1
  fi
  local c
  for c in google-chrome google-chrome-stable chromium chromium-browser; do
    if command -v "$c" > /dev/null 2>&1; then
      command -v "$c"
      return 0
    fi
  done
  local mac_chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  if [ -x "$mac_chrome" ]; then
    echo "$mac_chrome"
    return 0
  fi
  return 1
}

# unavailable <what was missing> - the one exit for a missing tool: SKIP, or FAIL when required
unavailable() {
  if [ "${CRAFT_CI_REQUIRE_BROWSER:-}" = "1" ]; then
    echo "FAIL: $1"
    exit 1
  fi
  echo "SKIP: $1"
  exit 0
}

if ! CHROME="$(find_chrome)"; then
  if [ -n "${CRAFT_CI_CHROME:-}" ]; then
    unavailable "no Chrome binary found (looked for: \$CRAFT_CI_CHROME=$CRAFT_CI_CHROME)"
  else
    unavailable "no Chrome binary found (looked for: google-chrome, google-chrome-stable, chromium, chromium-browser on PATH; /Applications/Google Chrome.app/Contents/MacOS/Google Chrome)"
  fi
fi
echo "using Chrome: $CHROME"

if [ -n "${CRAFT_CI_NODE:-}" ]; then
  NODE="$CRAFT_CI_NODE"
  [ -x "$NODE" ] || unavailable "no node binary found (looked for: \$CRAFT_CI_NODE=$CRAFT_CI_NODE)"
else
  NODE="$(command -v node || true)"
  [ -n "$NODE" ] || unavailable "no node binary found (looked for: node on PATH)"
fi
# The probe uses node's built-in WebSocket: on by default from node 22, behind
# --experimental-websocket on 20.10 to 21.
NODE_VERSION="$("$NODE" -p 'process.versions.node' 2>/dev/null || echo 0.0.0)"
NODE_MAJOR="${NODE_VERSION%%.*}"
NODE_MINOR="${NODE_VERSION#*.}"; NODE_MINOR="${NODE_MINOR%%.*}"
NODE_FLAGS=()
if [ "$NODE_MAJOR" -ge 22 ] 2>/dev/null; then
  :
elif [ "$NODE_MAJOR" -eq 21 ] 2>/dev/null || { [ "$NODE_MAJOR" -eq 20 ] && [ "$NODE_MINOR" -ge 10 ]; } 2>/dev/null; then
  NODE_FLAGS=(--experimental-websocket)
else
  unavailable "node $NODE_VERSION is too old for the probe (needs 20.10 or later)"
fi
echo "using node: $NODE ($NODE_VERSION)"

# --- The fixture project, in a root that is removed on every exit ------------
TMP="$(mktemp -d)"
SESSION_ID="annotate-check"
# How many asserts the probe makes; the verdict below must report each of 1..ASSERT_COUNT.
ASSERT_COUNT=87
SESSION_DIR="$TMP/.craft/annotations/$SESSION_ID"
# The external-page boundary pointer lives under the user's cache by default; keep this run's inside its root.
export CRAFT_ANNOTATE_BOUNDARY_DIR="$TMP/boundary"
export CRAFT_BROWSER_HOME="$TMP/browser"
SERVER_PID=""
API_PID=""

stop_pid() {
  local pid="${1:-}"
  case "$pid" in ''|*[!0-9]*) return 0 ;; esac
  kill -9 "$pid" 2>/dev/null || true
}

cleanup() {
  # Chrome leads its own process group, so one kill takes its helpers too.
  if [ -f "$TMP/chrome.pid" ]; then
    local chrome_pid
    chrome_pid="$(cat "$TMP/chrome.pid" 2>/dev/null || true)"
    case "$chrome_pid" in
      ''|*[!0-9]*) ;;
      *) kill -9 -- "-$chrome_pid" 2>/dev/null || true; stop_pid "$chrome_pid" ;;
    esac
  fi
  stop_pid "$(cat "$SESSION_DIR/watch.pid" 2>/dev/null || true)"
  bash "$RUN_SH" disarm --root "$TMP" --session "$SESSION_ID" > /dev/null 2>&1 || true
  stop_pid "$(cat "$SESSION_DIR/listener.pid" 2>/dev/null || true)"
  stop_pid "$SERVER_PID"
  stop_pid "$API_PID"
  rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

echo "annotate fixture root: $TMP"
mkdir -p "$TMP/site"

cat > "$TMP/site/app.css" <<'CSSEOF'
body { margin: 0; font: 16px/1.4 sans-serif; background: #ffffff; }
#app { padding: 20px; }
.panel { width: 360px; padding: 12px; }
.card { display: flex; gap: 8px; align-items: center; }
.icon { width: 28px; height: 28px; border-radius: 50%; background-color: rgb(120, 120, 200); }
.name { color: rgb(20, 20, 20); font-weight: 600; }
.wrap { position: relative; width: 120px; height: 40px; margin: 30px 0 0 20px; }
.badge { width: 120px; height: 40px; background-color: rgb(240, 200, 50); color: rgb(0, 0, 0); }
.cover { position: absolute; left: 36px; top: 8px; width: 48px; height: 24px; background-color: rgba(0, 0, 0, 0.3); }
.spacer { height: 200vh; }
.below { padding: 20px; color: rgb(10, 10, 10); }
.md\:flex { display: flex; }
.w-1\/2 { width: 50%; }
.lede { margin: 0; padding: 6px; }
@media (max-width: 599px) { .panel { width: auto; } }
CSSEOF

# The app rebuilds #app's children on a timer, as a framework re-render does,
# so a change that only holds until the next render is caught.
cat > "$TMP/site/index.html" <<'HTMLEOF'
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>annotate fixture</title>
<link rel="stylesheet" href="app.css">
</head>
<body>
<div id="app"></div>
<section class="md:flex w-1/2"><p class="lede">utility lede</p></section>
<div class="spacer"></div>
<div class="below">below the fold</div>
<script>
window.__renders = 0;
function render() {
  document.getElementById('app').innerHTML =
    '<div class="panel"><div class="card"><span class="icon"></span><span class="name">Ada Lovelace</span></div></div>' +
    '<div class="wrap"><div class="badge">NEW</div><div class="cover"></div></div>';
  window.__renders++;
}
render();
setInterval(render, 200);
</script>
</body>
</html>
HTMLEOF

# A page whose app forbids everything the page did not bring itself, and one
# whose <base> points somewhere else: the sheet must still send from both.
cat > "$TMP/site/policy.html" <<'HTMLEOF'
<!doctype html>
<html><head><meta charset="utf-8"><title>policy</title></head>
<body><p class="name" style="margin:40px">policy page</p></body></html>
HTMLEOF
# The dial page: a call-to-action whose hidden mobile copy comes first, a row whose gap an id rule
# holds against any candidate, and a slot the app re-renders on a timer.
cat > "$TMP/site/dial.html" <<'HTMLEOF'
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<title>dial fixture</title>
<style>
body { margin: 0; font: 16px/1.4 sans-serif; }
.cta { display: inline-block; padding: 12px; }
.cta.mobile { display: none; padding: 30px; }
#root .row { display: flex; gap: 10px; margin: 20px; }
.row span { width: 40px; height: 20px; background: rgb(200, 200, 200); }
.name { margin: 40px; }
.slot { min-height: 30px; margin: 20px; }
</style>
</head>
<body>
<div id="root">
<a class="cta mobile" href="#">Go</a><a class="cta desktop" href="#">Go</a>
<div class="row"><span></span><span></span><span></span></div>
<p class="name">dial page</p>
<div class="slot"></div>
</div>
<script>
window.__slotRenders = 0;
setInterval(function () { document.querySelector('.slot').innerHTML = '<em>slot</em>'; window.__slotRenders++; }, 300);
</script>
</body>
</html>
HTMLEOF
cat > "$TMP/site/based.html" <<'HTMLEOF'
<!doctype html>
<html><head><meta charset="utf-8"><base href="http://example.invalid/elsewhere/"><title>based</title></head>
<body><p class="name" style="margin:40px">based page</p></body></html>
HTMLEOF

# An app whose service worker opens it from a saved copy, saves everything else it is asked for, and
# builds one page itself. Its folder is its scope, so no other page here is under it.
mkdir -p "$TMP/site/worker"
cat > "$TMP/site/worker/index.html" <<'HTMLEOF'
<!doctype html>
<html><head><meta charset="utf-8"><title>worker</title></head>
<body><p class="name" style="margin:40px">worker page</p>
<script>navigator.serviceWorker.register('sw.js');</script></body></html>
HTMLEOF
cat > "$TMP/site/worker/framed.html" <<'HTMLEOF'
<!doctype html>
<html><head><meta charset="utf-8"><title>framed</title></head><body><p>framed page</p></body></html>
HTMLEOF
cat > "$TMP/site/worker/sw.js" <<'JSEOF'
self.addEventListener('install', e => { self.skipWaiting(); e.waitUntil(caches.open('saved').then(c => c.add('./'))); });
self.addEventListener('activate', e => e.waitUntil(clients.claim()));
self.addEventListener('fetch', e => {
  if (e.request.destination === 'document') e.respondWith(caches.match('./'));
  else if (e.request.url.endsWith('/built.html')) {
    e.respondWith(new Response('<!doctype html><p>built by the worker</p>', { headers: { 'Content-Type': 'text/html' } }));
  } else if (e.request.url.endsWith('/from-worker')) e.respondWith(new Response('answered by the worker'));
  else if (e.request.method === 'GET') e.respondWith(caches.open('saved').then(async c => {
    const held = await c.match(e.request);
    if (held) return held;
    const answer = await fetch(e.request);
    c.put(e.request, answer.clone());
    return answer;
  }));
});
JSEOF

# The fixture app serves the site folder; policy.html comes with a policy that
# allows nothing. With "api <origin>" it is instead an API on a port of its own
# that answers only that origin's calls.
read -r -d '' SERVER_PY <<'PYEOF' || true
import base64
import hashlib
import http.server
import json
import sys


class Site(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=sys.argv[1], **kwargs)

    def log_message(self, *args):
        pass

    def end_headers(self):
        if self.path.split("?")[0] == "/policy.html":
            self.send_header("Content-Security-Policy", "default-src 'none'")
        super().end_headers()


class Api(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    beacons = []

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode()
        if self.headers.get("Origin") == sys.argv[3]:
            self.beacons.append(body)
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        if self.path in ("/live", "/socket") and self.headers.get("Origin") != sys.argv[3]:
            self.send_error(403)
            return
        if self.path == "/live":
            self.send_response(200)
            self.send_header("Access-Control-Allow-Origin", sys.argv[3])
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            self.wfile.write(b"data: live\n\n")
            return
        if self.path == "/socket":
            key = self.headers["Sec-WebSocket-Key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
            self.send_response(101)
            self.send_header("Upgrade", "websocket")
            self.send_header("Connection", "Upgrade")
            self.send_header("Sec-WebSocket-Accept", base64.b64encode(hashlib.sha1(key.encode()).digest()).decode())
            self.end_headers()
            self.wfile.write(b"\x81\x06socket")
            self.rfile.read(1)
            return
        body = json.dumps({"api": "hello", "origin": self.headers.get("Origin"), "beacons": self.beacons}).encode()
        self.send_response(200)
        if self.headers.get("Origin") == sys.argv[3]:
            self.send_header("Access-Control-Allow-Origin", sys.argv[3])
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


handler = Api if len(sys.argv) > 2 and sys.argv[2] == "api" else Site
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
print("PORT %d" % server.server_address[1], flush=True)
server.serve_forever()
PYEOF

python3 -u -c "$SERVER_PY" "$TMP/site" > "$TMP/server.out" 2>&1 < /dev/null &
SERVER_PID=$!
disown "$SERVER_PID" 2>/dev/null || true
SITE_PORT=""
for _ in $(seq 1 50); do
  SITE_PORT="$(grep -m1 '^PORT ' "$TMP/server.out" 2>/dev/null | sed 's/^PORT //' || true)"
  [ -n "$SITE_PORT" ] && break
  sleep 0.1
done
if [ -z "$SITE_PORT" ]; then
  echo "FAIL: the fixture server did not start"
  exit 1
fi

python3 -u -c "$SERVER_PY" "$TMP/site" api "http://localhost:$SITE_PORT" > "$TMP/api.out" 2>&1 < /dev/null &
API_PID=$!
disown "$API_PID" 2>/dev/null || true
API_PORT=""
for _ in $(seq 1 50); do
  API_PORT="$(grep -m1 '^PORT ' "$TMP/api.out" 2>/dev/null | sed 's/^PORT //' || true)"
  [ -n "$API_PORT" ] && break
  sleep 0.1
done
if [ -z "$API_PORT" ]; then
  echo "FAIL: the fixture API did not start"
  exit 1
fi

# The outside-site check opens a door to external.test. Chrome's host-resolver map reaches only Chrome,
# and the door runs inside the listener's Python, so every Python of this run resolves that name to this
# machine too, the restarted listener included.
mkdir -p "$TMP/pyhook"
cat > "$TMP/pyhook/sitecustomize.py" <<'PYEOF'
import socket

_real_getaddrinfo = socket.getaddrinfo


def _getaddrinfo(host, *args, **kwargs):
    if isinstance(host, str) and host.lower() == "external.test":
        host = "127.0.0.1"
    return _real_getaddrinfo(host, *args, **kwargs)


socket.getaddrinfo = _getaddrinfo
PYEOF
export PYTHONPATH="$TMP/pyhook${PYTHONPATH:+:$PYTHONPATH}"

ARM_OUT="$(bash "$RUN_SH" arm --root "$TMP" --session "$SESSION_ID" --owner-pid $$ 2>&1)"
case "$ARM_OUT" in
  "SESSION $SESSION_ID PORT "*) ;;
  *) echo "FAIL: arm did not start a listener: $ARM_OUT"; exit 1 ;;
esac
echo "armed: $ARM_OUT; page at http://127.0.0.1:$SITE_PORT/index.html"

# --- Run the loop in real time and read the verdict back ----------------------
VERDICT="$("$NODE" ${NODE_FLAGS[@]+"${NODE_FLAGS[@]}"} "$SCRIPT_DIR/annotate-probe.mjs" \
  "$CHROME" "$TMP/chrome-profile" "$TMP/chrome.pid" "$RUN_SH" "$CHANNEL_PY" "$TMP" "$SESSION_ID" \
  "http://127.0.0.1:$SITE_PORT/index.html" "$API_PORT" 2>/dev/null | tail -1)"

if [ -z "$VERDICT" ]; then
  echo "FAIL: the probe printed no verdict"
  exit 1
fi

python3 -I - "$VERDICT" "$ASSERT_COUNT" <<'PYEOF'
import json
import sys

raw = sys.argv[1].strip()
try:
    data = json.loads(raw)
except ValueError as error:
    sys.exit("FAIL: probe verdict is not parseable JSON: %s (%s)" % (raw[:300], error))
failed = False
seen = {}
for item in data.get("asserts", []):
    seen[item["n"]] = item
for n in range(1, int(sys.argv[2]) + 1):
    item = seen.get(n)
    if item is None:
        print("assert %d FAIL: not reached (%s)" % (n, data.get("error") or "no verdict for it"))
        failed = True
    elif item["ok"]:
        print("assert %d OK: %s" % (n, item["text"]))
    else:
        print("assert %d FAIL: %s (%s)" % (n, item["text"], item.get("detail", "")))
        failed = True
if data.get("error"):
    print("probe error: %s" % data["error"])
    failed = True
if failed:
    sys.exit(1)
print("annotate check passed: the loop holds in a real browser")
PYEOF
exit $?

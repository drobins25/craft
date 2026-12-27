#!/bin/bash
# test-browser-signin.sh - signing in once in a visible window, and the hidden
# runs that follow being signed in: browser-run.sh's signin, hide and the
# sign-ins it keeps between runs.
#
# The first cases use the real playwright-cli when it is installed and say they
# skipped when it is not. The one that opens a visible window also skips where
# there is no screen, and runs only with CRAFT_TEST_SHOW_WINDOWS=1. The rest use tests/fixtures/fake-playwright-cli, where
# writing a browser's jar file stands for a person signing in. Every case has a
# browser home of its own, so the real ~/.cache/craft is never read.
# Usage: bash tests/test-browser-signin.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"
# A case that fails must leave the later ones to report.
set +e

SCRIPT="$SCRIPTS_DIR/browser-run.sh"
WORK="$(make_tmp)" || { echo "could not make a temp folder"; exit 1; }
SERVER_PIDS=""
REAL_NAMES=""
cleanup() {
  local n p
  for n in $REAL_NAMES; do (cd "$REAL_P" && playwright-cli -s="$n" close >/dev/null 2>&1) || true; done
  for p in $SERVER_PIDS; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done
  chmod -R u+rwx "$WORK" 2>/dev/null || true
  rm_tmp "$WORK"
  return 0
}
trap cleanup EXIT

export CLAUDE_PID=$$
export CLAUDE_CODE_SESSION_ID=craft-test-session
REAL_SCREEN=1
if [ "$(uname -s)" = Linux ] && [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then REAL_SCREEN=0; fi
[ "${CLAUDE_CODE_REMOTE:-}" != true ] || REAL_SCREEN=0

FAKE_BIN="$WORK/bin"
mkdir -p "$FAKE_BIN"
cp "$TEST_HELPER_DIR/fixtures/fake-playwright-cli" "$FAKE_BIN/playwright-cli"
chmod +x "$FAKE_BIN/playwright-cli"

new_case() {
  CASE="$WORK/$1"
  P="$CASE/project"; B="$CASE/browser-home"; S="$CASE/state"
  mkdir -p "$P/.craft" "$S"
  SIGNED="$B/signed-in.json"
  export CRAFT_BROWSER_HOME="$B" FAKE_PW_STATE="$S" FAKE_PW_VERSION=1.59
}

br() {
  OUT="$(cd "$P" && PATH="$FAKE_BIN:$PATH" bash "$SCRIPT" "$@" 2>"$CASE/stderr")"
  RC=$?
  ERR="$(cat "$CASE/stderr")"
}

field() { printf '%s\n' "$OUT" | sed -n "s/^$1 //p" | head -1; }
file_mode() { python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777)[2:])' "$1"; }
records() { ls "$B/live" 2>/dev/null | grep -E '^cb[0-9a-f]{8}$' || true; }

# jar <cookie value> [more cookies] [end date] - a jar holding one cookie, with no
# end date unless one is given, and one stored item
jar() {
  printf '{"cookies":[{"name":"sess","value":"%s","domain":"localhost","path":"/","expires":%s,"httpOnly":true,"secure":false,"sameSite":"Lax"}%s],"origins":[{"origin":"http://localhost:3000","localStorage":[{"name":"tok","value":"%s-stored"}]}]}' "$1" "${3:--1}" "${2:-}" "$1"
}
MARK=loaded.craft.invalid
# sign_in_as <name> <value> [end date] - as in a real browser, craft's own cookie
# stays where it was
sign_in_as() {
  local mark
  mark="$(grep -o '{"name": "craft"[^}]*}' "$S/jar-$1")"
  jar "$2" "${mark:+,$mark}" "${3:--1}" > "$S/jar-$1"
}
# killed <name> [early] - that browser died: with what it held on disk, or in its
# first seconds, before any of it was
killed() {
  [ "${2:-}" = early ] || cp "$S/jar-$1" "$S/profile-jar"
  rm "$S/open-$1"
}
# calls <python expression over rows> - a fact about the recorded calls
calls() {
  python3 - "$S/calls.jsonl" "$1" <<'PY'
import json, sys
try:
    rows = [json.loads(x) for x in open(sys.argv[1]).read().splitlines()]
except OSError:
    rows = []
def of(command, name=None):
    return [r for r in rows if r["args"][:1] == [command] and (name is None or r["name"] == name)]
def loads(name):
    return [json.loads(r["loaded"]) for r in of("state-load", name)]
def values(name):
    return [c["value"] for data in loads(name) for c in data["cookies"] if c["name"] != "craft"]
def order(name):
    return [r["args"][0] for r in rows if r["name"] == name]
print(eval(sys.argv[2]))
PY
}
# signed_run <value> - one whole run that signs in and closes, leaving the file
signed_run() {
  br open --url http://localhost:3000
  local n; n="$(field BROWSER)"
  sign_in_as "$n" "$1"
  br close --name "$n"
}
saved_values() {
  python3 -c 'import json,sys; print(" ".join(c["value"] for c in json.load(open(sys.argv[1]))["cookies"]))' "$SIGNED" 2>/dev/null
}

# --- the real playwright-cli ----------------------------------------------------

start_server() { # -> PORT
  PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')"
  cat > "$WORK/srv.py" <<'PY'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass
    def do_GET(self):
        body = ("<title>t</title><p>got [%s]</p>" % (self.headers.get("Cookie") or "")).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        if self.path.startswith("/login"):
            self.send_header("Set-Cookie", "s%s=in; Path=/" % sys.argv[1])
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PY
  python3 "$WORK/srv.py" "$PORT" >/dev/null 2>&1 &
  SERVER_PIDS="$SERVER_PIDS $!"
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    python3 -c 'import socket,sys; socket.create_connection(("127.0.0.1",int(sys.argv[1])),1)' "$PORT" 2>/dev/null && break
    sleep 0.3
  done
}

PUT="() => new Promise(done => { localStorage.setItem(\"tok\", \"LS-\" + location.port); const o = indexedDB.open(\"auth\", 1); o.onupgradeneeded = () => o.result.createObjectStore(\"s\"); o.onsuccess = () => { const t = o.result.transaction(\"s\", \"readwrite\"); t.objectStore(\"s\").put(\"IDB-\" + location.port, \"k\"); t.oncomplete = () => done(\"put\"); }; })"
GET="() => new Promise(done => { const o = indexedDB.open(\"auth\", 1); o.onupgradeneeded = () => o.result.createObjectStore(\"s\"); o.onsuccess = () => { const g = o.result.transaction(\"s\").objectStore(\"s\").get(\"k\"); g.onsuccess = () => done(document.querySelector(\"p\").textContent + \" \" + localStorage.getItem(\"tok\") + \" \" + g.result); }; })"

real() { OUT="$(cd "$REAL_P" && bash "$SCRIPT" "$@" 2>"$CASE/stderr")"; RC=$?; }
cli() { (cd "$REAL_P" && playwright-cli "$@" 2>&1); }
# seen <name> <address> - what the page and its storage hold there
seen() { cli goto "$2" -s="$1" >/dev/null; cli eval "$GET" -s="$1" | grep -A1 '^### Result' | tail -1; }

begin_test "signed in to two sites, a later run that visits only one keeps both, cookies and page storage"
if ! command -v playwright-cli >/dev/null 2>&1; then
  echo "  SKIP: playwright-cli is not installed"
else
  echo "  playwright-cli $(playwright-cli --version 2>/dev/null)"
  new_case real-two
  REAL_P="$P"
  export PLAYWRIGHT_DAEMON_SESSION_DIR="$WORK/daemon"
  start_server; PA="$PORT"; SITE_A="http://localhost:$PA"
  start_server; PB="$PORT"; SITE_B="http://127.0.0.1:$PB"

  real open --url "$SITE_A/login"; N="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $N"
  cli eval "$PUT" -s="$N" >/dev/null
  cli goto "$SITE_B/login" -s="$N" >/dev/null
  cli eval "$PUT" -s="$N" >/dev/null
  real close --name "$N"
  assert_eq "first run closed" "CLOSED" "$OUT"
  assert_eq "the sign-ins file is 0600" "600" "$(file_mode "$SIGNED" 2>/dev/null)"

  real open --url "$SITE_A/"; N="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $N"
  real close --name "$N"

  real open --url "$SITE_A/"; N="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $N"
  A="$(seen "$N" "$SITE_A/")"
  B_SEEN="$(seen "$N" "$SITE_B/")"
  assert_contains "site A cookie" "s$PA=in" "$A"
  assert_contains "site A localStorage" "LS-$PA" "$A"
  assert_contains "site A IndexedDB" "IDB-$PA" "$A"
  assert_contains "site B cookie" "s$PB=in" "$B_SEEN"
  assert_contains "site B localStorage" "LS-$PB" "$B_SEEN"
  assert_contains "site B IndexedDB" "IDB-$PB" "$B_SEEN"

  begin_test "the real playwright-cli: a second open in the same conversation carries the sign-ins and prints no NOTICE"
  real open --url "$SITE_A/"; N2="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $N2"
  assert_contains "a second browser" '^cb[0-9a-f]\{8\}$' "$N2"
  assert_not_contains "no NOTICE" "^NOTICE" "$OUT"
  assert_contains "signed in there too" "s$PA=in" "$(seen "$N2" "$SITE_A/")"
  assert_contains "with page storage" "LS-$PB" "$(seen "$N2" "$SITE_B/")"
  real close --name "$N2"
  real close --name "$N"

  begin_test "the real playwright-cli: after a browser that was killed, nothing is saved over the sign-ins"
  BEFORE="$(cat "$SIGNED" 2>/dev/null)"
  real open --url "$SITE_A/"; N="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $N"
  pkill -9 -f "user-data-dir=$B/profile" 2>/dev/null
  sleep 1
  real close --name "$N"
  assert_eq "close still works" "CLOSED" "$OUT"
  assert_eq "the file is as it was" "$BEFORE" "$(cat "$SIGNED" 2>/dev/null)"
  assert_eq "no browser was started by closing" "0" "$(cli list | grep -A1 -- "- $N:" | grep -c 'status: open' || true)"
fi

begin_test "a cookie with no end date is there after signin then hide"
if ! command -v playwright-cli >/dev/null 2>&1; then
  echo "  SKIP: playwright-cli is not installed"
elif [ "$REAL_SCREEN" = 0 ]; then
  echo "  SKIP: there is no screen to show a window on"
elif [ "${CRAFT_TEST_SHOW_WINDOWS:-0}" != 1 ]; then
  # It opens a real window on the screen, so a local run asks for it by name.
  echo "  SKIP: opens a visible window; set CRAFT_TEST_SHOW_WINDOWS=1 to run it"
else
  new_case real-signin
  REAL_P="$P"
  real signin --url "$SITE_A/" --url "$SITE_B/"
  N="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $N"
  assert_eq "BROWSER then SIGN-IN OPEN" "BROWSER $N
SIGN-IN OPEN" "$OUT"
  assert_contains "the window is visible" "headed: true" "$(cli list | grep -A5 -- "- $N:")"
  TABS="$(cli tab-list -s="$N")"
  assert_contains "tab one is the first address, in front" "0: (current).*($SITE_A/)" "$TABS"
  assert_contains "tab two is the second address" "1: .*($SITE_B/)" "$TABS"
  # The person signs in, in the window.
  cli goto "$SITE_A/login" -s="$N" >/dev/null
  real hide --name "$N"
  assert_eq "PAGE is the first address" "PAGE $SITE_A/" "$OUT"
  assert_contains "hidden now" "headed: false" "$(cli list | grep -A5 -- "- $N:")"
  assert_contains "signed in while hidden" "s$PA=in" "$(cli eval "$GET" -s="$N")"
  assert_eq "the file is 0600" "600" "$(file_mode "$SIGNED" 2>/dev/null)"
  real close --name "$N"
  unset PLAYWRIGHT_DAEMON_SESSION_DIR
fi

# --- the fake --------------------------------------------------------------------

export DISPLAY=:0
unset CLAUDE_CODE_REMOTE WAYLAND_DISPLAY PLAYWRIGHT_DAEMON_SESSION_DIR

begin_test "signin shows a window, hide puts the same run back hidden on its first address"
new_case signin
br signin --url http://localhost:3000/app --url http://localhost:4000
N="$(field BROWSER)"
assert_eq "BROWSER then SIGN-IN OPEN" "BROWSER $N
SIGN-IN OPEN" "$OUT"
assert_contains "cb and 8 hex" '^cb[0-9a-f]\{8\}$' "$N"
assert_eq "headed, with the saved profile" "True" "$(calls '"--headed" in of("open")[0]["args"] and "--profile" in of("open")[0]["args"]')"
sign_in_as "$N" FIRST
br hide --name "$N"
assert_eq "PAGE" "PAGE http://localhost:3000/app" "$OUT"
assert_eq "hidden again" "False" "$(calls '"--headed" in of("open")[-1]["args"]')"
assert_eq "same run" "$N" "$(records)"
assert_eq "saved before the switch" "FIRST" "$(saved_values)"
assert_eq "loaded into the hidden browser" "['FIRST']" "$(calls "values('$N')")"
assert_eq "the saved profile is not given stored items" "[[]]" "$(calls "[d['origins'] for d in loads('$N')]")"
assert_eq "loaded before the page is opened" "['open', 'state-load', 'goto']" "$(calls "[c for c in order('$N') if c in ('open','state-load','goto')][-3:]")"

begin_test "signin --name reopens that run in a window"
br signin --name "$N" --url http://localhost:3000/login
assert_eq "same name" "BROWSER $N
SIGN-IN OPEN" "$OUT"
assert_eq "headed" "True" "$(calls '"--headed" in of("open")[-1]["args"]')"
assert_eq "one record" "$N" "$(records)"
br hide --name "$N"
assert_eq "hide goes to the new first address" "PAGE http://localhost:3000/login" "$OUT"
br close --name "$N"

begin_test "two addresses open two tabs in one window"
new_case tabs
br signin --url http://localhost:3000 --url "localhost:4000/x"
N="$(field BROWSER)"
assert_eq "one browser" "1" "$(calls 'len(of("open"))')"
assert_eq "a new tab, its address, then the first tab in front" \
  "['open', 'tab-new', 'goto', 'tab-select']" "$(calls "[c for c in order('$N') if c != 'list']")"
assert_eq "the second address" "http://localhost:4000/x" "$(calls 'of("goto")[0]["args"][1]')"
assert_eq "tab 0" "0" "$(calls 'of("tab-select")[0]["args"][1]')"
br close --name "$N"

begin_test "it is still there in a new open after close"
new_case chain
signed_run CHAIN
br open --url http://localhost:3000
N="$(field BROWSER)"
assert_eq "three lines, no message" "3" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
assert_eq "loaded" "['CHAIN']" "$(calls "values('$N')")"
assert_eq "PAGE" "http://localhost:3000" "$(field PAGE)"

begin_test "the sign-ins file is 0600 and is never inside the project"
new_case private
signed_run TOPSECRET
assert_eq "saved" "TOPSECRET" "$(saved_values)"
assert_eq "0600" "600" "$(file_mode "$SIGNED")"
br open --url http://localhost:3000
N="$(field BROWSER)"
assert_eq "nothing in the project or SHOTS holds it" "" "$(grep -rl TOPSECRET "$P" 2>/dev/null)"
br close --name "$N" --keep
assert_eq "no copies left in the browser home" "$SIGNED
$S/unused" "$( { grep -rl TOPSECRET "$B" 2>/dev/null; echo "$S/unused"; } )"

begin_test "a half-written sign-ins file is removed and open still prints BROWSER"
for bad in half empty garbage refused; do
  new_case "bad-$bad"
  mkdir -p "$B"
  case "$bad" in
    half) printf '{"cookies":[{"name"' > "$SIGNED" ;;
    empty) : > "$SIGNED" ;;
    garbage) printf '[1, 2]' > "$SIGNED" ;;
    refused) jar OLD > "$SIGNED"; : > "$S/refuse-load" ;;
  esac
  br open --url http://localhost:3000
  assert_contains "$bad: a browser" '^BROWSER cb[0-9a-f]\{8\}$' "$OUT"
  assert_eq "$bad: three lines, no message" "3" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
  assert_eq "$bad: nothing on stderr" "" "$ERR"
  assert_file_not_exists "$bad: the file is gone" "$SIGNED"
  assert_eq "$bad: on the page" "http://localhost:3000" "$(field PAGE)"
done

begin_test "a passing failure to copy or load the sign-ins leaves the file, through the close after it"
mkdir -p "$WORK/nocopy"
printf '#!/bin/bash\ncase "$*" in *" cookies") exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v python3)" > "$WORK/nocopy/python3"
chmod +x "$WORK/nocopy/python3"
for how in copy load-1.59 load-0.1.27; do
  new_case "passing-$how"
  [ "$how" = copy ] || export FAKE_PW_VERSION="${how#load-}"
  signed_run KEPT
  if [ "$how" = copy ]; then
    OUT="$(cd "$P" && PATH="$WORK/nocopy:$FAKE_BIN:$PATH" bash "$SCRIPT" open --url http://localhost:3000)"
  else
    : > "$S/die-on-load"
    br open --url http://localhost:3000
    rm "$S/die-on-load"
  fi
  assert_contains "$how: a browser" '^BROWSER cb[0-9a-f]\{8\}$' "$OUT"
  assert_eq "$how: the user is told" "NOTICE Craft's saved browser would not open, so this one starts fresh - you may need to sign in there." "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
  assert_eq "$how: the file is as it was" "KEPT" "$(saved_values)"
  br close --name "$(field BROWSER)"
  assert_eq "$how: and after the close" "KEPT" "$(saved_values)"
  br open --url http://localhost:3000
  assert_eq "$how: the next run is signed in" "['KEPT']" "$(calls "values('$(field BROWSER)')")"
done

begin_test "sign-ins that never finish loading leave the file, and a fresh browser opens with the notice"
cp -R "$SCRIPTS_DIR" "$WORK/quick"
sed -i.bak 's/^OPEN_SECONDS=30$/OPEN_SECONDS=3/' "$WORK/quick/browser-run.sh"
assert_eq "this copy waits 3 seconds" "1" "$(grep -c '^OPEN_SECONDS=3$' "$WORK/quick/browser-run.sh")"
new_case hung-load
signed_run KEPT
: > "$S/hang-on-load"
OUT="$(cd "$P" && PATH="$FAKE_BIN:$PATH" bash "$WORK/quick/browser-run.sh" open --url http://localhost:3000)"
assert_eq "the user is told" "NOTICE Craft's saved browser would not open, so this one starts fresh - you may need to sign in there." "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
br close --name "$(field BROWSER)"
assert_eq "the file is as it was" "KEPT" "$(saved_values)"

begin_test "a save cut off partway never replaces the sign-ins file"
new_case half-save
signed_run KEPT
br open --url http://localhost:3000
: > "$S/half-save"
br close --name "$(field BROWSER)"
assert_eq "closed" "CLOSED" "$OUT"
assert_eq "the file is as it was" "KEPT" "$(saved_values)"

begin_test "a missing sign-ins file opens with no message"
new_case nofile
br open --url http://localhost:3000
assert_eq "three lines" "3" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
assert_eq "nothing loaded" "0" "$(calls 'len(of("state-load"))')"
assert_eq "one call to open the page" "http://localhost:3000" "$(calls 'of("open")[0]["args"][-1]')"

begin_test "an unreadable sign-ins file opens with no message"
if [ "$(id -u)" = 0 ]; then
  echo "  SKIP: running as root"
else
  new_case noread
  mkdir -p "$B"; jar HIDDEN > "$SIGNED"; chmod 000 "$SIGNED"
  br open --url http://localhost:3000
  assert_contains "a browser" '^BROWSER cb' "$OUT"
  assert_eq "three lines" "3" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
  assert_eq "nothing on stderr" "" "$ERR"
  assert_eq "nothing loaded" "0" "$(calls 'len(of("state-load"))')"
  assert_file_exists "the file is left" "$SIGNED"
fi

begin_test "after a browser that was killed, the older sign-ins file is not loaded"
for v in 1.59 0.1.27; do
  new_case "killed-$v"; export FAKE_PW_VERSION="$v"
  signed_run OLDER
  br open --url http://localhost:3000
  N="$(field BROWSER)"
  killed "$N"
  br close --name "$N"
  assert_eq "$v: close works" "CLOSED" "$OUT"
  assert_eq "$v: nothing saved from a browser that is gone" "OLDER" "$(saved_values)"
  br open --url http://localhost:3000
  N2="$(field BROWSER)"
  assert_eq "$v: not loaded" "[]" "$(calls "values('$N2')")"
  assert_eq "$v: and no message" "3" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
  sign_in_as "$N2" NEWER
  br close --name "$N2"
  br open --url http://localhost:3000
  assert_eq "$v: after a proper close it loads again" "['NEWER']" "$(calls "values('$(field BROWSER)')")"
done

begin_test "a run that failed to open after a killed browser still does not load the older file"
new_case killed-failed
signed_run OLDER
br open --url http://localhost:3000
killed "$(field BROWSER)"
printf 'unreachable0\n' > "$S/mode"
br open --url http://localhost:3000
assert_contains "failed" '^NONE - nothing answers' "$OUT"
rm "$S/mode"
br open --url http://localhost:3000
assert_eq "still not loaded" "[]" "$(calls "values('$(field BROWSER)')")"

begin_test "a browser that dies in its first seconds costs no sign-ins, and the run after it saves again"
for how in died restarted reopened; do
  new_case "early-$how"
  signed_run KEPT
  if [ "$how" = reopened ]; then br signin --url http://localhost:3000; else br open --url http://localhost:3000; fi
  N="$(field BROWSER)"
  [ "$how" != reopened ] || br hide --name "$N"
  # 0.1.27 leaves it closed. 1.59 starts another on the same profile at the next
  # call, and the app gives that one a cookie of its own.
  if [ "$how" = died ]; then export FAKE_PW_VERSION=0.1.27; killed "$N" early; else jar ANONYMOUS > "$S/jar-$N"; fi
  br close --name "$N"
  assert_eq "$how: the file is as it was" "KEPT" "$(saved_values)"
  printf 'unreachable0\n' > "$S/mode"
  br open --url http://localhost:3000
  assert_contains "$how: the app is down in the next run" '^NONE - nothing answers' "$OUT"
  rm "$S/mode"
  br open --url http://localhost:3000
  N="$(field BROWSER)"
  assert_eq "$how: and the one after it is signed in" "['KEPT']" "$(calls "values('$N')")"
  assert_eq "$how: with no message" "3" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
  sign_in_as "$N" NEXT
  br close --name "$N"
  assert_eq "$how: which saves again" "NEXT" "$(saved_values)"
done

begin_test "a profile that cannot be asked after a crash is left alone, and the older file is not loaded over it"
new_case unasked
signed_run OLDER
br open --url http://localhost:3000
killed "$(field BROWSER)"
: > "$S/half-save"
br open --url http://localhost:3000
assert_eq "the user is told" "NOTICE Craft's saved browser would not open, so this one starts fresh - you may need to sign in there." "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
br close --name "$(field BROWSER)"
rm "$S/half-save"
assert_eq "nothing was loaded over the profile" "1" "$(calls 'len(of("state-load"))')"
assert_file_exists "and the next run still asks it first" "$B/unsaved"

begin_test "a sign-in window closed by hand keeps the sign-in that has an end date"
new_case by-hand
signed_run OLDER
br signin --url http://localhost:3000
N="$(field BROWSER)"
sign_in_as "$N" NEWER 4000000000
(cd "$P" && PATH="$FAKE_BIN:$PATH" playwright-cli -s="$N" close >/dev/null)
br hide --name "$N"
assert_eq "hidden on the page" "PAGE http://localhost:3000" "$OUT"
assert_eq "the older file went in once, before the sign-in" "['OLDER']" "$(calls "values('$N')")"
br close --name "$N"
assert_eq "and the newer one is saved" "NEWER" "$(saved_values)"

begin_test "a sign-in made after the cookies were cleared is saved"
new_case cleared
signed_run OLDER
echo $$ > "$S/pid"
br signin --url http://localhost:3000
N="$(field BROWSER)"
jar WINDOW > "$S/jar-$N"
br hide --name "$N"
assert_eq "in the window, through the switch" "WINDOW" "$(saved_values)"
jar CHECK > "$S/jar-$N"
br close --name "$N"
assert_eq "and during the check" "CHECK" "$(saved_values)"
br open --url http://localhost:3000
assert_eq "the next run has it" "['CHECK']" "$(calls "values('$(field BROWSER)')")"

begin_test "where other processes cannot be seen, a sign-in made after the cookies were cleared is saved too"
mkdir -p "$WORK/winbin"
printf '#!/bin/sh\necho MINGW64_NT-10.0\n' > "$WORK/winbin/uname"; chmod +x "$WORK/winbin/uname"
for how in windows sandbox; do
  new_case "unseen-$how"
  # The stand-in's browsers report a process that is gone, as an unseen one looks.
  if [ "$how" = windows ]; then SEEN_PATH="$WORK/winbin:$FAKE_BIN:$PATH" SEEN_PID=$$; else SEEN_PATH="$FAKE_BIN:$PATH" SEEN_PID=99999999; fi
  unseen() { OUT="$(cd "$P" && CLAUDE_PID="$SEEN_PID" PATH="$SEEN_PATH" bash "$SCRIPT" "$@")"; }
  signed_run OLDER
  unseen open --url http://localhost:3000
  N="$(field BROWSER)"
  jar NEWER > "$S/jar-$N"
  unseen close --name "$N"
  assert_eq "$how: saved" "NEWER" "$(saved_values)"
  unseen open --url http://localhost:3000
  assert_eq "$how: the next run has it" "['NEWER']" "$(calls "values('$(field BROWSER)')")"
done

begin_test "craft's own cookie goes into the saved browser and nowhere else"
new_case mark; : > "$S/exclusive"
signed_run MINE
br open --url http://localhost:3000
N="$(field BROWSER)"
assert_eq "loaded last, after the sign-ins" "['localhost', '$MARK']" "$(calls "[c['domain'] for c in loads('$N')[0]['cookies']]")"
CLAUDE_PID=$PPID br open --url http://localhost:3000
N2="$(field BROWSER)"
assert_eq "not in another session's copy" "['localhost']" "$(calls "[c['domain'] for c in loads('$N2')[0]['cookies']]")"
CLAUDE_PID=$PPID br close --name "$N2"
# Signed out on the site: only craft's cookie is left.
printf '{"cookies":[{"name":"craft","value":"1","domain":"%s","path":"/","expires":4000000000}],"origins":[]}' "$MARK" > "$S/jar-$N"
CLAUDE_PID=$PPID br open --url http://localhost:3000
assert_contains "signed out there: another session is told" '^NOTICE Another session' "$OUT"
br close --name "$N"
assert_eq "not in the file" "0" "$(grep -c "$MARK" "$SIGNED")"
br open --url http://localhost:3000
N="$(field BROWSER)"
assert_eq "nothing to load after signing out" "[]" "$(calls "loads('$N')")"
jar AGAIN > "$S/jar-$N"
br close --name "$N"
assert_eq "and the next sign-in is saved" "AGAIN" "$(saved_values)"

begin_test "stop saves, and the close after it does not save again"
new_case stopsave
br open --url http://localhost:3000
N="$(field BROWSER)"
sign_in_as "$N" STOPPED
br stop --name "$N"
assert_eq "saved at stop" "STOPPED" "$(saved_values)"
br close --name "$N"
assert_eq "one save only" "1" "$(calls 'len(of("state-save"))')"
assert_eq "still there" "STOPPED" "$(saved_values)"

begin_test "a browser swept away at the next open leaves its sign-ins"
new_case swept
br open --url http://localhost:3000
N="$(field BROWSER)"
sign_in_as "$N" SWEPT
sed -i.bak 's/^started=.*/started=1000/' "$B/live/$N" && rm -f "$B/live/$N.bak"
br open --url http://localhost:3000
assert_eq "saved before it was closed" "SWEPT" "$(saved_values)"
assert_eq "and the new run has them" "['SWEPT']" "$(calls "values('$(field BROWSER)')")"

begin_test "a second open in the same conversation carries the sign-ins and prints no NOTICE"
for v in 1.59 0.1.27; do
  new_case "second-$v"; export FAKE_PW_VERSION="$v"; : > "$S/exclusive"
  br open --url http://localhost:3000
  N="$(field BROWSER)"
  sign_in_as "$N" MINE
  br open --url http://localhost:3000
  N2="$(field BROWSER)"
  assert_not_eq "$v: a separate browser" "$N" "$N2"
  assert_not_contains "$v: no NOTICE" "NOTICE" "$OUT"
  assert_eq "$v: carried" "['MINE']" "$(calls "values('$N2')")"
  assert_eq "$v: stored items too" "MINE-stored" "$(calls "loads('$N2')[0]['origins'][0]['localStorage'][0]['value']")"
  sign_in_as "$N2" OTHER
  br close --name "$N2"
  assert_file_not_exists "$v: the separate browser saves nothing" "$SIGNED"
  br close --name "$N"
  assert_eq "$v: the holder does" "MINE" "$(saved_values)"
done

begin_test "sign-ins that cannot be carried print the NOTICE"
NOTICE_HELD="NOTICE Another session has craft's saved browser open, so this one starts fresh - you may need to sign in there."
new_case cannot; : > "$S/exclusive"
br open --url http://localhost:3000
sign_in_as "$(field BROWSER)" MINE
: > "$S/refuse-load"
br open --url http://localhost:3000
assert_contains "a browser" '^BROWSER cb' "$OUT"
assert_eq "the notice" "$NOTICE_HELD" "$(printf '%s\n' "$OUT" | grep '^NOTICE')"

begin_test "a browser open in another conversation lends its sign-ins, and stays the only one that saves"
NOT_KEPT_HELD="NOTICE Another session is using Craft's saved browser, so this sign-in only lasts for this check."
NOT_KEPT_BROKEN="NOTICE Craft's saved browser wouldn't open, so this sign-in only lasts for this check."
for v in 1.59 0.1.27; do
  new_case "theirs-$v"; export FAKE_PW_VERSION="$v"; : > "$S/exclusive"
  br open --url http://localhost:3000
  N="$(field BROWSER)"; HOLDER_P="$P"
  sign_in_as "$N" THEIRS
  P="$CASE/other"; mkdir -p "$P/.craft"
  CLAUDE_PID=$PPID br open --url http://localhost:3000
  N2="$(field BROWSER)"
  assert_eq "$v: three lines, no message" "3" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
  assert_eq "$v: carried" "['THEIRS']" "$(calls "values('$N2')")"
  assert_eq "$v: asked for from the holder's own folder" "['$HOLDER_P']" \
    "$(calls "sorted({r['cwd'] for r in rows if r['name'] == '$N' or r['args'] == ['list']})")"
  CLAUDE_PID=$PPID br signin --name "$N2" --url http://localhost:3000
  assert_eq "$v: the window says who has the saved browser, though its sign-ins were lent" "BROWSER $N2
SIGN-IN OPEN
$NOT_KEPT_HELD" "$OUT"
  sign_in_as "$N2" OTHER
  CLAUDE_PID=$PPID br hide --name "$N2"
  assert_eq "$v: hidden again, no message" "PAGE http://localhost:3000" "$OUT"
  assert_eq "$v: with the sign-in made in the window" "['OTHER']" "$(calls "values('$N2')[-1:]")"
  CLAUDE_PID=$PPID br stop --name "$N2"
  CLAUDE_PID=$PPID br close --name "$N2"
  CLAUDE_PID=$PPID br open --fresh --url http://localhost:3000
  N3="$(field BROWSER)"
  CLAUDE_PID=$PPID br signin --name "$N3" --url http://localhost:3000
  assert_not_contains "$v: a --fresh window has no message" "NOTICE" "$OUT"
  CLAUDE_PID=$PPID br hide --name "$N3"
  assert_eq "$v: --fresh gets none of them" "[]" "$(calls "values('$N3')")"
  CLAUDE_PID=$PPID br close --name "$N3"
  assert_file_not_exists "$v: neither saved anything" "$SIGNED"
  assert_eq "$v: the holder is still the one named" "$N" "$(cat "$B/unsaved")"
  P="$HOLDER_P"
  br close --name "$N"
  assert_eq "$v: the holder saves its own" "THEIRS" "$(saved_values)"
done

begin_test "a sign-in window that will not be kept says why: another session, or the saved browser did not open"
# window <what> <line> - the one notice the signin just made printed
window() { assert_eq "$1" "$2" "$(printf '%s\n' "$OUT" | grep -v '^BROWSER cb[0-9a-f]\{8\}$' | grep -v '^SIGN-IN OPEN$')"; }
new_case why-other; : > "$S/exclusive"
CLAUDE_PID=$PPID br open --url http://localhost:3000
N="$(field BROWSER)"
br signin --url http://localhost:3000
window "a new window, another session has it with nothing to lend" "$NOT_KEPT_HELD"
sign_in_as "$N" THEIRS
br signin --url http://localhost:3000
window "a new window with its sign-ins lent" "$NOT_KEPT_HELD"
: > "$S/refuse-load"
br signin --url http://localhost:3000
window "lent and refused" "$NOT_KEPT_HELD"
N2="$(field BROWSER)"
rm "$S/refuse-load" "$S/open-$N"; printf 'held\n' > "$S/mode"
br signin --name "$N2" --url http://localhost:3000
window "that session's browser died and something still holds the profile" "$NOT_KEPT_BROKEN"
br signin --url http://localhost:3000
window "the same, a new window" "$NOT_KEPT_BROKEN"
new_case why-ended; : > "$S/exclusive"
sleep 300 & OTHER=$!
CLAUDE_PID=$OTHER br open --url http://localhost:3000
br open --url http://localhost:3000
kill "$OTHER"; wait "$OTHER" 2>/dev/null
br signin --name "$(field BROWSER)" --url http://localhost:3000
window "that session ended and left its browser open" "$NOT_KEPT_BROKEN"
new_case why-own; : > "$S/exclusive"
br open --url http://localhost:3000
br signin --url http://localhost:3000
window "this conversation's own earlier run has it" "$NOT_KEPT_BROKEN"
br signin --name "$(field BROWSER)" --url http://localhost:3000
window "the same, reopened" "$NOT_KEPT_BROKEN"
new_case why-unnamed
printf 'held\n' > "$S/mode"
br signin --url http://localhost:3000
window "held, and nothing says by whom" "$NOT_KEPT_BROKEN"
new_case why-failed
printf 'badprofile\n' > "$S/mode"
br signin --url http://localhost:3000
window "it failed to open" "$NOT_KEPT_BROKEN"
sign_in_as "$(field BROWSER)" OWN; : > "$S/refuse-load"
br signin --name "$(field BROWSER)" --url http://localhost:3000
window "the same, reopened, its own sign-ins refused" "$NOT_KEPT_BROKEN"
new_case why-folder
mkdir -p "$B"; : > "$B/profile"
br signin --url http://localhost:3000
window "its folder cannot be made" "$NOT_KEPT_BROKEN"
new_case why-slow
mkdir -p "$CASE/slow"
printf '#!/bin/bash\ncase "$*" in *--profile*) sleep 20; exit 1 ;; esac\nexec "%s" "$@"\n' "$FAKE_BIN/playwright-cli" > "$CASE/slow/playwright-cli"
chmod +x "$CASE/slow/playwright-cli"
OUT="$(cd "$P" && PATH="$CASE/slow:$PATH" bash "$WORK/quick/browser-run.sh" signin --url http://localhost:3000)"
window "it never finished opening" "$NOT_KEPT_BROKEN"
new_case why-copy
signed_run KEPT
OUT="$(cd "$P" && PATH="$WORK/nocopy:$FAKE_BIN:$PATH" bash "$SCRIPT" signin --url http://localhost:3000)"
window "the sign-ins file could not be copied" "$NOT_KEPT_BROKEN"
new_case why-load
signed_run KEPT
: > "$S/die-on-load"
br signin --url http://localhost:3000
window "it died while loading them" "$NOT_KEPT_BROKEN"

begin_test "nothing to copy prints the NOTICE in another conversation, and stays silent in the same one"
new_case nothing; : > "$S/exclusive"
br open --url http://localhost:3000
N="$(field BROWSER)"
CLAUDE_PID=$PPID br open --url http://localhost:3000
assert_eq "another conversation is told" "$NOTICE_HELD" "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
br open --url http://localhost:3000
assert_not_contains "the same one is not" "NOTICE" "$OUT"
# The browser died and something still holds the profile.
SAVES="$(calls 'len(of("state-save"))')"
rm "$S/open-$N"; printf 'held\n' > "$S/mode"
CLAUDE_PID=$PPID br open --url http://localhost:3000
assert_eq "a holder that died: told" "$NOTICE_HELD" "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
assert_eq "and never asked, which could start it again" "$SAVES" "$(calls 'len(of("state-save"))')"

begin_test "a browser still loading its sign-ins lends none, and the other conversation is told"
for how in open died; do
  new_case "reopening-$how"; : > "$S/exclusive"
  signed_run KEPT
  br open --url http://localhost:3000
  N="$(field BROWSER)"
  # After an early death the reopened browser has the same name, and loads again.
  [ "$how" = open ] || killed "$N" early
  : > "$S/hang-on-load"
  (cd "$P" && PATH="$FAKE_BIN:$PATH" exec bash "$SCRIPT" signin --name "$N" --url http://localhost:3000) >/dev/null 2>&1 &
  REOPEN=$!
  for _ in $(seq 100); do
    [ "$(calls "len(of('state-load', '$N'))")" = 2 ] && break
    sleep 0.1
  done
  assert_eq "$how: the first is loading in its window" "2" "$(calls "len(of('state-load', '$N'))")"
  # What the profile has on disk: the cookies with an end date, and no others.
  sign_in_as "$N" PART
  CLAUDE_PID=$PPID br open --url http://localhost:3000
  assert_eq "$how: the notice" "$NOTICE_HELD" "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
  assert_eq "$how: nothing carried" "[]" "$(calls "values('$(field BROWSER)')")"
  kill "$REOPEN"; wait "$REOPEN" 2>/dev/null
  assert_eq "$how: the file is as it was" "KEPT" "$(saved_values)"
done

begin_test "--fresh neither loads nor saves sign-ins"
new_case fresh
signed_run KEEPME
br open --fresh --url http://localhost:3000
N="$(field BROWSER)"
assert_eq "not loaded" "[]" "$(calls "values('$N')")"
sign_in_as "$N" THROWAWAY
br close --name "$N"
assert_eq "not saved" "KEEPME" "$(saved_values)"
br open --fresh --url http://localhost:3000
N="$(field BROWSER)"
br signin --name "$N" --url http://localhost:3000
sign_in_as "$N" WINDOW
br hide --name "$N"
assert_eq "the run keeps its own sign-in once hidden" "['WINDOW']" "$(calls "values('$N')[-1:]")"
assert_eq "still not saved" "KEEPME" "$(saved_values)"

begin_test "a failed signin keeps a named run, and leaves nothing without a name"
new_case signfail
printf 'unreachable0\n' > "$S/mode"
br signin --url "http://localhost:1/x?token=abc"
assert_eq "the reason" "NONE - nothing answers at http://localhost:1" "$OUT"
assert_eq "no record" "" "$(records)"
rm "$S/mode"
br open --url http://localhost:3000
N="$(field BROWSER)"
printf 'unreachable0\n' > "$S/mode"
br signin --name "$N" --url http://localhost:1
assert_eq "the reason" "NONE - nothing answers at http://localhost:1" "$OUT"
assert_eq "the run is still recorded" "$N" "$(records)"

begin_test "signin in a cloud session prints the no-screen reason and the hidden run still answers"
NO_SCREEN="NONE - this session has no screen to sign in on"
new_case cloud
br open --url http://localhost:3000
N="$(field BROWSER)"
BEFORE_CALLS="$(calls 'len(rows)')"
export CLAUDE_CODE_REMOTE=true
br signin --name "$N" --url http://localhost:3000
assert_eq "the reason" "$NO_SCREEN" "$OUT"
assert_exit_code "exit 0" 0 "$RC"
assert_eq "no playwright-cli call at all" "$BEFORE_CALLS" "$(calls 'len(rows)')"
assert_file_exists "the hidden run is still open" "$S/open-$N"
(cd "$P" && PATH="$FAKE_BIN:$PATH" playwright-cli -s="$N" screenshot --filename="$CASE/a.png" >/dev/null)
assert_file_exists "and answers" "$CASE/a.png"
br signin --url http://localhost:3000
assert_eq "a new one: the reason" "$NO_SCREEN" "$OUT"
assert_eq "no second record" "$N" "$(records)"
unset CLAUDE_CODE_REMOTE

begin_test "Linux with no display has no screen; with a display it does"
new_case linux
mkdir -p "$CASE/linbin"
printf '#!/bin/sh\necho Linux\n' > "$CASE/linbin/uname"; chmod +x "$CASE/linbin/uname"
OUT="$(cd "$P" && DISPLAY= PATH="$CASE/linbin:$FAKE_BIN:$PATH" bash "$SCRIPT" signin --url http://localhost:3000)"
assert_eq "no display" "NONE - this session has no screen to sign in on" "$OUT"
OUT="$(cd "$P" && DISPLAY= WAYLAND_DISPLAY=wayland-0 PATH="$CASE/linbin:$FAKE_BIN:$PATH" bash "$SCRIPT" signin --url http://localhost:3000)"
assert_contains "wayland" 'SIGN-IN OPEN' "$OUT"
OUT="$(cd "$P" && DISPLAY=:1 PATH="$CASE/linbin:$FAKE_BIN:$PATH" bash "$SCRIPT" signin --url http://localhost:3000)"
assert_contains "x11" 'SIGN-IN OPEN' "$OUT"

begin_test "signin and hide: wrong usage, unknown runs and a missing tool"
new_case usage
for args in "signin" "signin --url" "signin --name other --url http://x" "signin --url --headed" "hide" "hide --name ../x" "hide --name cbabcdef01 --url http://x"; do
  br $args
  assert_exit_code "[$args] exit 1" 1 "$RC"
  assert_contains "[$args] message" '^browser-run: ' "$ERR"
done
br hide --name cbabcdef01
assert_eq "hide an unknown run" "NONE - the hidden browser did not open" "$OUT"
br signin --name cbabcdef01 --url http://localhost:3000
assert_eq "signin on an unknown run" "NONE - the hidden browser did not open" "$OUT"
assert_eq "no calls" "0" "$(calls 'len(rows)')"
BARE_PATH=""
IFS=':' read -r -a parts <<< "$PATH"
for d in "${parts[@]}"; do
  [ -x "$d/playwright-cli" ] || BARE_PATH="$BARE_PATH${BARE_PATH:+:}$d"
done
OUT="$(cd "$P" && PATH="$BARE_PATH" bash "$SCRIPT" signin --url http://localhost:3000 2>&1)"
assert_eq "not installed" "NONE - playwright-cli is not installed" "$OUT"

finish_tests

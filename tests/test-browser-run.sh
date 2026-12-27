#!/bin/bash
# test-browser-run.sh - browser-run.sh: the one script that opens, tracks and
# closes a browser of craft's own for the flows where Claude drives it.
#
# A fake playwright-cli (tests/fixtures/fake-playwright-cli) records every call
# and answers as either version does. The first cases use the real
# playwright-cli when it is installed and say they skipped when it is not. Every
# case has a browser home of its own, so the real ~/.cache/craft is never read.
# Usage: bash tests/test-browser-run.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"
# A case that fails must leave the later ones to report.
set +e

SCRIPT="$SCRIPTS_DIR/browser-run.sh"
WORK="$(make_tmp)" || { echo "could not make a temp folder"; exit 1; }
SERVER_PID=""
REAL_NAMES=""
cleanup() {
  local n f p
  for n in $REAL_NAMES; do playwright-cli -s="$n" close >/dev/null 2>&1 || true; done
  [ -z "$SERVER_PID" ] || kill "$SERVER_PID" 2>/dev/null || true
  for f in "$WORK"/*/state/client-pids; do
    [ -f "$f" ] || continue
    for p in $(cat "$f"); do kill -9 "$p" 2>/dev/null || true; done
  done
  chmod -R u+rwx "$WORK" 2>/dev/null || true
  rm_tmp "$WORK"
  return 0
}
trap cleanup EXIT

# signin needs a screen, which a CI machine or a remote session does not say it has.
export DISPLAY=:0
unset CLAUDE_CODE_REMOTE

# The conversation these calls come from: this test run, which is alive.
export CLAUDE_PID=$$
export CLAUDE_CODE_SESSION_ID=craft-test-session

FAKE_BIN="$WORK/bin"
mkdir -p "$FAKE_BIN"
cp "$TEST_HELPER_DIR/fixtures/fake-playwright-cli" "$FAKE_BIN/playwright-cli" 2>/dev/null || true
chmod +x "$FAKE_BIN/playwright-cli" 2>/dev/null || true

# new_case <name> - a project with .craft/, a browser home and a fake state folder
new_case() {
  CASE="$WORK/$1"
  P="$CASE/project"; B="$CASE/browser-home"; S="$CASE/state"
  mkdir -p "$P/.craft" "$S"
  export CRAFT_BROWSER_HOME="$B" FAKE_PW_STATE="$S" FAKE_PW_VERSION=1.59
}

mode() { printf '%s\n' "$1" > "$S/mode"; }

# br <args...> - the script, run from the project with the fake on PATH; sets OUT, ERR, RC
br() {
  OUT="$(cd "$P" && PATH="$FAKE_BIN:$PATH" bash "$SCRIPT" "$@" 2>"$CASE/stderr")"
  RC=$?
  ERR="$(cat "$CASE/stderr")"
}

field() { printf '%s\n' "$OUT" | sed -n "s/^$1 //p" | head -1; }
records() { ls "$B/live" 2>/dev/null | grep -E '^cb[0-9a-f]{8}$' || true; }
run_folders() { find "$CASE" -type d -name 'cb????????' 2>/dev/null; }
calls() { cat "$S/calls.jsonl" 2>/dev/null || true; }
# calls_of <command> [name] - how many recorded calls ran that command
calls_of() {
  python3 - "$S/calls.jsonl" "$1" "${2:-}" <<'PY'
import json, sys
try:
    lines = open(sys.argv[1]).read().splitlines()
except OSError:
    lines = []
rows = [json.loads(x) for x in lines]
print(sum(1 for r in rows if r["args"][:1] == [sys.argv[2]] and (not sys.argv[3] or r["name"] == sys.argv[3])))
PY
}
# call_value <index> <python expression over r> - one fact about the nth recorded open
open_value() {
  python3 - "$S/calls.jsonl" "$1" "$2" <<'PY'
import json, sys
rows = [json.loads(x) for x in open(sys.argv[1]).read().splitlines()]
r = [x for x in rows if x["args"][:1] == ["open"]][int(sys.argv[2])]
print(eval(sys.argv[3]))
PY
}
file_mode() { python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777)[2:])' "$1"; }
alive() { kill -0 "$1" 2>/dev/null && echo alive || echo gone; }
# record <name> <owner pid> <started> - a live record as open writes one, with its pictures
record() {
  local dir="$P/.craft/.session/other/browser/$1"
  mkdir -p "$B/live" "$dir"
  echo png > "$dir/a.png"
  printf 'folder=%s\nfrom=%s\nowner_pid=%s\ncli_dir=1\nkeep=%s\nstarted=%s\n' \
    "$dir" "$P" "$2" "$P/.craft/analysis/screenshots/$1" "$3" > "$B/live/$1"
}
dead_pid() { local p; sleep 0 & p=$!; wait "$p"; echo "$p"; }

NOTICE_HELD="NOTICE Another session has craft's saved browser open, so this one starts fresh - you may need to sign in there."
NOTICE_BROKEN="NOTICE Craft's saved browser would not open, so this one starts fresh - you may need to sign in there."

# --- the real playwright-cli ----------------------------------------------------

begin_test "the real playwright-cli opens a local page, takes a picture into SHOTS and closes"
if ! command -v playwright-cli >/dev/null 2>&1; then
  echo "  SKIP: playwright-cli is not installed"
else
  echo "  playwright-cli $(playwright-cli --version 2>/dev/null)"
  new_case real
  P="$CASE/my \"proj\" é"; mkdir -p "$P/.craft" "$CASE/www"
  export PLAYWRIGHT_DAEMON_SESSION_DIR="$CASE/daemon"
  printf '<title>Local page</title><h1>hello</h1>\n' > "$CASE/www/index.html"
  PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')"
  python3 -m http.server "$PORT" --bind 127.0.0.1 -d "$CASE/www" >/dev/null 2>&1 &
  SERVER_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    python3 -c 'import socket,sys; socket.create_connection(("127.0.0.1",int(sys.argv[1])),1)' "$PORT" 2>/dev/null && break
    sleep 0.3
  done
  real() { OUT="$(cd "$P" && bash "$SCRIPT" "$@" 2>"$CASE/stderr")"; RC=$?; ERR="$(cat "$CASE/stderr" 2>/dev/null)"; }

  real open --url "http://127.0.0.1:$PORT/index.html?token=abc"
  NAME="$(field BROWSER)"; SHOTS="$(field SHOTS)"; REAL_NAMES="$NAME"
  assert_contains "BROWSER is cb and 8 hex" '^cb[0-9a-f]\{8\}$' "$NAME"
  assert_eq "SHOTS is the run's folder in this session" "$P/.craft/.session/craft-test-session/browser/$NAME" "$SHOTS"
  assert_eq "PAGE is where it landed, nothing after the ?" "http://127.0.0.1:$PORT/index.html" "$(field PAGE)"
  assert_not_contains "no NOTICE on a free saved browser" "^NOTICE" "$OUT"
  (cd "$P" && playwright-cli screenshot --filename="$SHOTS/one.png" -s="$NAME" >/dev/null 2>&1)
  assert_file_exists "the picture landed in SHOTS" "$SHOTS/one.png"
  assert_eq "list shows it open before close" "1" "$(cd "$P" && playwright-cli list 2>&1 | grep -A1 -- "- $NAME:" | grep -c 'status: open' || true)"

  begin_test "the real playwright-cli: a held saved profile gets a separate browser and the NOTICE"
  # Another conversation, and nothing is signed in to in the first browser: this
  # one's own second browser gets no notice.
  CLAUDE_PID=$PPID real open --url "http://127.0.0.1:$PORT/"
  NAME2="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $NAME2"
  assert_contains "a second browser" '^cb[0-9a-f]\{8\}$' "$NAME2"
  assert_eq "the held notice" "$NOTICE_HELD" "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
  real close --name "$NAME2"
  assert_eq "second browser closed" "CLOSED" "$OUT"

  begin_test "the real playwright-cli closes: CLOSED, nothing left"
  real close --name "$NAME"
  assert_eq "close prints CLOSED" "CLOSED" "$OUT"
  assert_dir_not_exists "the pictures are gone" "$SHOTS"
  assert_eq "no live record left" "" "$(records)"
  # list still names a closed saved-profile browser on one version, marked closed.
  STATE_NOW="$(cd "$P" && playwright-cli list 2>&1 | grep -A1 -- "- $NAME:" | grep -c 'status: open' || true)"
  assert_eq "the browser is not running" "0" "$STATE_NOW"
  assert_dir_not_exists "no .playwright-cli folder in the project" "$P/.playwright-cli"

  begin_test "the real playwright-cli: a page nothing answers at is NONE and closes"
  real open --fresh --url "http://127.0.0.1:1/x?k=v"
  assert_eq "the site, without path or query" "NONE - nothing answers at http://127.0.0.1:1" "$OUT"
  assert_eq "no live record left" "" "$(records)"

  begin_test "the real playwright-cli opens a file page and an address with no scheme"
  real open --fresh --url "file://$CASE/www/index.html"
  NAME="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $NAME"
  assert_eq "file page lands" "file://$CASE/www/index.html" "$(field PAGE)"
  real close --name "$NAME"
  real open --fresh --url "127.0.0.1:$PORT/"
  NAME="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $NAME"
  assert_eq "bare address lands" "http://127.0.0.1:$PORT/" "$(field PAGE)"
  real close --name "$NAME"

  begin_test "the real playwright-cli reaches the browser from a subfolder with a .playwright of its own"
  mkdir -p "$P/frontend/.playwright"
  OUT="$(cd "$P/frontend" && bash "$SCRIPT" open --fresh --root "$P" --url "http://127.0.0.1:$PORT/" 2>/dev/null)"
  NAME="$(field BROWSER)"; REAL_NAMES="$REAL_NAMES $NAME"
  assert_contains "a call from that folder answers" "Local page" "$(cd "$P/frontend" && playwright-cli eval '() => document.title' -s="$NAME" 2>&1)"
  real close --name "$NAME"
  assert_eq "close from the project ends it" "0" "$(cd "$P/frontend" && playwright-cli list 2>&1 | grep -A1 -- "- $NAME:" | grep -c 'status: open' || true)"
  unset PLAYWRIGHT_DAEMON_SESSION_DIR
  kill "$SERVER_PID" 2>/dev/null; wait "$SERVER_PID" 2>/dev/null; SERVER_PID=""
fi

# --- first run ------------------------------------------------------------------

begin_test "nothing on PATH prints NONE - playwright-cli is not installed and creates no folder"
new_case missing
BARE_PATH=""
IFS=':' read -r -a parts <<< "$PATH"
for d in "${parts[@]}"; do
  [ -x "$d/playwright-cli" ] || BARE_PATH="$BARE_PATH${BARE_PATH:+:}$d"
done
OUT="$(cd "$P" && PATH="$BARE_PATH" bash "$SCRIPT" open --url http://localhost:3000 2>&1)"; RC=$?
assert_eq "the reason" "NONE - playwright-cli is not installed" "$OUT"
assert_exit_code "exit 0" 0 "$RC"
assert_dir_not_exists "no browser home" "$B"
assert_dir_not_exists "no session folder in the project" "$P/.craft/.session"
OUT="$(cd "$P" && PATH="$BARE_PATH" bash "$SCRIPT" ready 2>&1)"
assert_eq "ready says the same" "NONE - playwright-cli is not installed" "$OUT"
br ready
assert_eq "ready with the tool" "READY" "$OUT"
assert_dir_not_exists "ready creates nothing" "$B"

# --- open -----------------------------------------------------------------------

begin_test "open prints BROWSER, SHOTS and PAGE, and records the browser"
new_case open
br open --url http://localhost:3000/app
NAME="$(field BROWSER)"; SHOTS="$(field SHOTS)"
assert_eq "three lines in order" "BROWSER $NAME
SHOTS $SHOTS
PAGE http://localhost:3000/app" "$OUT"
assert_contains "cb and 8 hex" '^cb[0-9a-f]\{8\}$' "$NAME"
assert_eq "the run's own folder" "$P/.craft/.session/craft-test-session/browser/$NAME" "$SHOTS"
assert_dir_exists "SHOTS exists" "$SHOTS"
assert_eq "one record" "$NAME" "$(records)"
assert_eq "record is 0600" "600" "$(file_mode "$B/live/$NAME")"
assert_file_contains "record: folder" "^folder=$SHOTS\$" "$B/live/$NAME"
assert_file_contains "record: from" "^from=$P\$" "$B/live/$NAME"
assert_file_contains "record: owner_pid" "^owner_pid=$CLAUDE_PID\$" "$B/live/$NAME"
assert_file_contains "record: started" '^started=[0-9]\{9,\}$' "$B/live/$NAME"
assert_eq "saved profile passed" "$B/profile" "$(open_value 0 'r["args"][r["args"].index("--profile")+1]')"
assert_eq "profile folder is 0700" "700" "$(file_mode "$B/profile")"
assert_eq "outputDir is the folder's absolute path" "{'outputDir': '$SHOTS'}" "$(open_value 0 'r["config"]')"
assert_eq "open runs from the folder it was called from" "$P" "$(open_value 0 'r["cwd"]')"

begin_test "a file: page allows file access, and --fresh uses no saved profile"
new_case filepage
br open --fresh --url "file://$P/m.html"
assert_eq "allowUnrestrictedFileAccess only for file:" "True" "$(open_value 0 'r["config"].get("allowUnrestrictedFileAccess")')"
assert_eq "no --profile with --fresh" "False" "$(open_value 0 '"--profile" in r["args"]')"
assert_not_contains "no NOTICE with --fresh" "NOTICE" "$OUT"
mode held
br open --fresh --url http://localhost:3000
assert_not_contains "--fresh never prints a notice" "NOTICE" "$OUT"

begin_test "without a .craft/ folder or a session id the pictures go to the browser home"
new_case nocraft
rmdir "$P/.craft"
br open --url http://localhost:3000
assert_eq "runs folder" "$B/runs/$(field BROWSER)" "$(field SHOTS)"
assert_dir_not_exists "no .craft made" "$P/.craft"
new_case nosid
OUT="$(cd "$P" && CLAUDE_CODE_SESSION_ID= PATH="$FAKE_BIN:$PATH" bash "$SCRIPT" open --url http://localhost:3000)"
assert_eq "runs folder with no session id" "$B/runs/$(field BROWSER)" "$(field SHOTS)"

begin_test "--root names the project"
new_case rootflag
mkdir -p "$CASE/other/.craft"
br open --root "$CASE/other" --url http://localhost:3000
assert_eq "SHOTS under --root" "$CASE/other/.craft/.session/craft-test-session/browser/$(field BROWSER)" "$(field SHOTS)"
assert_eq "open still runs from the folder it was called from" "$P" "$(open_value 0 'r["cwd"]')"

begin_test "every call for a run is made from the folder open was called from, and the pictures stay with the project"
new_case subfolder
mkdir -p "$P/frontend"
OUT="$(cd "$P/frontend" && PATH="$FAKE_BIN:$PATH" bash "$SCRIPT" open --root "$P" --url http://localhost:3000)"
NAME="$(field BROWSER)"
assert_eq "SHOTS in the project" "$P/.craft/.session/craft-test-session/browser/$NAME" "$(field SHOTS)"
br signin --name "$NAME" --url http://localhost:3000
assert_eq "signin opened its window" "BROWSER $NAME
SIGN-IN OPEN" "$OUT"
br hide --name "$NAME"
assert_eq "hide put it back" "PAGE http://localhost:3000" "$OUT"
br stop --name "$NAME"
br close --name "$NAME"
assert_eq "one folder for every call" "$P/frontend" "$(calls | python3 -c 'import json,sys; print("\n".join(sorted({json.loads(x)["cwd"] for x in sys.stdin})))')"

begin_test "an address with no scheme is opened as http"
new_case bare
br open --url localhost:3000/x
assert_eq "http added" "http://localhost:3000/x" "$(open_value 0 'r["args"][-1]')"

begin_test "an unreachable page prints NONE - nothing answers at http://localhost:1 and closes the browser"
for pair in "1.59 unreachable0" "0.1.27 unreachable1"; do
  set -- $pair
  new_case "unreach-$2"; mode "$2"; export FAKE_PW_VERSION="$1"
  br open --url "http://localhost:1/path?token=abc"
  assert_eq "$2: the one line" "NONE - nothing answers at http://localhost:1" "$OUT"
  assert_exit_code "$2: exit 0" 0 "$RC"
  assert_eq "$2: closed by name" "1" "$(calls_of close "$(open_value 0 'r["name"]')")"
  assert_eq "$2: not tried again" "1" "$(calls_of open)"
  assert_eq "$2: no record" "" "$(records)"
  assert_eq "$2: no run folder" "" "$(run_folders)"
done

begin_test "a held profile opens a separate browser and prints the NOTICE once"
for v in 1.59 0.1.27; do
  new_case "held-$v"; mode held; export FAKE_PW_VERSION="$v"
  br open --url http://localhost:3000
  assert_contains "$v: a browser" '^BROWSER cb[0-9a-f]\{8\}$' "$OUT"
  assert_eq "$v: the notice, once" "$NOTICE_HELD" "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
  assert_eq "$v: the notice is last" "$NOTICE_HELD" "$(printf '%s\n' "$OUT" | tail -1)"
  assert_eq "$v: two tries" "2" "$(calls_of open)"
  assert_eq "$v: the second has no saved profile" "False" "$(open_value 1 '"--profile" in r["args"]')"
  assert_eq "$v: one record" "$(field BROWSER)" "$(records)"
done

begin_test "a saved profile that fails for another reason still gets a browser and the second NOTICE"
for v in 1.59 0.1.27; do
  new_case "broken-$v"; mode badprofile; export FAKE_PW_VERSION="$v"
  br open --url http://localhost:3000
  assert_contains "$v: a browser" '^BROWSER cb[0-9a-f]\{8\}$' "$OUT"
  assert_eq "$v: the other notice" "$NOTICE_BROKEN" "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
done
new_case broken-file
mkdir -p "$B"; : > "$B/profile"
br open --url http://localhost:3000
assert_eq "a profile path that is a file: the other notice" "$NOTICE_BROKEN" "$(printf '%s\n' "$OUT" | grep '^NOTICE')"
assert_contains "and a browser" '^BROWSER cb' "$OUT"

begin_test "no browser installed prints NONE - playwright-cli has no browser to use"
for v in 1.59 0.1.27; do
  new_case "nobrowser-$v"; mode nobrowser; export FAKE_PW_VERSION="$v"
  br open --url http://localhost:3000
  assert_eq "$v: the reason" "NONE - playwright-cli has no browser to use" "$OUT"
  assert_eq "$v: one try" "1" "$(calls_of open)"
  assert_eq "$v: no record" "" "$(records)"
  assert_eq "$v: no run folder" "" "$(run_folders)"
done

begin_test "a page title that quotes the tool's failure text is still an open page"
new_case title; mode title
br open --url http://localhost:3000
assert_contains "opened" '^BROWSER cb' "$OUT"
assert_eq "PAGE from the page line" "http://localhost:3000" "$(field PAGE)"
assert_eq "one try" "1" "$(calls_of open)"

begin_test "a dialog on load still opens, with the asked address as PAGE"
for v in 1.59 0.1.27; do
  new_case "alert-$v"; mode alert; export FAKE_PW_VERSION="$v"
  br open --url "http://localhost:3000/a?t=1"
  assert_contains "$v: opened" '^BROWSER cb' "$OUT"
  assert_eq "$v: PAGE" "http://localhost:3000/a" "$(field PAGE)"
done

begin_test "an open that hangs gives up at 30 seconds and leaves no process"
# Both run at once: with --fresh there is one try, with the saved profile a
# second one follows, so the waits are about 30 and 60 seconds.
new_case hang-saved; mode hang
SAVED_CASE="$CASE"; SAVED_P="$P"; SAVED_B="$B"; SAVED_S="$S"
START=$(date +%s)
(cd "$SAVED_P" && PATH="$FAKE_BIN:$PATH" bash "$SCRIPT" open --url http://localhost:3000 > "$SAVED_CASE/out" 2>&1
  date +%s > "$SAVED_CASE/ended") &
SAVED_OPEN=$!
new_case hang; mode hang
br open --fresh --url http://localhost:3000
TOOK=$(( $(date +%s) - START ))
wait "$SAVED_OPEN"
TOOK_SAVED=$(( $(cat "$SAVED_CASE/ended") - START ))
sleep 0.5
# pids_of <state folder> - every process each hung try started
pids_of() { local p; for p in $(cat "$1/client-pids"); do printf '%s ' "$(alive "$p")"; done; }
assert_eq "the reason" "NONE - the hidden browser did not open" "$OUT"
assert_eq "gave up at about 30 seconds (took ${TOOK}s)" "yes" "$([ "$TOOK" -ge 29 ] && [ "$TOOK" -le 45 ] && echo yes || echo no)"
assert_eq "client, child and browser are gone" "gone gone gone " "$(pids_of "$S")"
assert_eq "no record" "" "$(records)"
assert_eq "no run folder" "" "$(run_folders)"
assert_eq "saved profile: the reason" "NONE - the hidden browser did not open" "$(cat "$SAVED_CASE/out")"
assert_eq "saved profile: two tries of 30 seconds (took ${TOOK_SAVED}s)" "yes" "$([ "$TOOK_SAVED" -ge 58 ] && [ "$TOOK_SAVED" -le 90 ] && echo yes || echo no)"
S="$SAVED_S"; B="$SAVED_B"; CASE="$SAVED_CASE"
assert_eq "saved profile: the second try has none" "True False" "$(open_value 0 '"--profile" in r["args"]') $(open_value 1 '"--profile" in r["args"]')"
assert_eq "saved profile: nothing from either try is left" "gone gone gone gone gone gone " "$(pids_of "$S")"
assert_eq "saved profile: no record" "" "$(records)"
assert_eq "saved profile: no run folder" "" "$(run_folders)"

begin_test "an open that is stopped partway leaves no browser and no folder"
new_case stopped; mode hang
(cd "$P" && PATH="$FAKE_BIN:$PATH" exec bash "$SCRIPT" open --fresh --url http://localhost:3000 >"$CASE/out" 2>&1) &
OPENER=$!
for _ in $(seq 1 100); do [ -s "$S/client-pids" ] && break; sleep 0.1; done
kill -TERM "$OPENER"; wait "$OPENER" 2>/dev/null
read -r CLIENT CHILD DAEMON < "$S/client-pids"
sleep 0.5
assert_eq "the client is gone" "gone" "$(alive "$CLIENT")"
assert_eq "the browser process is gone" "gone" "$(alive "$DAEMON")"
assert_eq "no record" "" "$(records)"
assert_eq "no run folder" "" "$(run_folders)"

begin_test "PAGE shows nothing after a ?"
new_case query
br open --url "http://user:secretpw@localhost:3000/cb?code=abc123#access=zzz"
assert_eq "no query, no sign-in part" "http://localhost:3000/cb" "$(field PAGE)"
assert_not_contains "the token is nowhere in the output" "abc123\|secretpw\|zzz" "$OUT$ERR"
assert_eq "the browser still gets the whole address" "http://user:secretpw@localhost:3000/cb?code=abc123#access=zzz" "$(open_value 0 'r["args"][-1]')"
assert_eq "no copy of the tool's output is left behind" "" "$(grep -rl abc123 "$B" 2>/dev/null)"

begin_test "PAGE keeps a # route and never what a sign-in put after the #, from open and from hide"
new_case fragment
while read -r address shown; do
  br open --fresh --url "$address"
  assert_eq "$address" "$shown" "$(field PAGE)"
  br close --name "$(field BROWSER)"
done <<'ROWS'
http://localhost:3000/cb#access_token=SECRET&state=1 http://localhost:3000/cb
http://localhost:3000/cb#access_token=SECRET#/home http://localhost:3000/cb
http://localhost:3000/#/settings/team http://localhost:3000/#/settings/team
http://localhost:3000/#!/settings http://localhost:3000/#!/settings
http://localhost:3000/#/cb#access_token=SECRET http://localhost:3000/#/cb
http://localhost:3000/#/cb&access_token=SECRET http://localhost:3000/#/cb
http://localhost:3000/#/access_token=SECRET http://localhost:3000/#/access_token
ROWS
DISPLAY=:0 CLAUDE_CODE_REMOTE="" br signin --url "http://localhost:3000/cb#access_token=SECRET"
br hide --name "$(field BROWSER)"
assert_eq "hide prints it the same way" "http://localhost:3000/cb" "$(field PAGE)"

begin_test "a project path with a space, a quote and an accent still gets its pictures in SHOTS"
new_case weird
P="$CASE/my \"proj\" é \$x"; mkdir -p "$P/.craft"
br open --url http://localhost:3000
NAME="$(field BROWSER)"; SHOTS="$(field SHOTS)"
assert_eq "SHOTS in that project" "$P/.craft/.session/craft-test-session/browser/$NAME" "$SHOTS"
assert_eq "outputDir reads back as the same path" "$SHOTS" "$(open_value 0 'r["config"]["outputDir"]')"
(cd "$P" && PATH="$FAKE_BIN:$PATH" playwright-cli screenshot --filename="$SHOTS/a.png" -s="$NAME" >/dev/null)
assert_eq "the picture was asked of that browser" "1" "$(calls_of screenshot "$NAME")"
br close --keep --name "$NAME"
assert_eq "kept in that project" "KEPT $P/.craft/analysis/screenshots/$NAME" "$OUT"
assert_file_exists "the picture moved with it" "$P/.craft/analysis/screenshots/$NAME/a.png"

begin_test "two opens at once both get a browser with different names"
new_case twice
(cd "$P" && PATH="$FAKE_BIN:$PATH" bash "$SCRIPT" open --url http://localhost:3000 > "$CASE/one") &
A=$!
(cd "$P" && PATH="$FAKE_BIN:$PATH" bash "$SCRIPT" open --url http://localhost:3000 > "$CASE/two") &
C=$!
wait "$A" "$C"
N1="$(sed -n 's/^BROWSER //p' "$CASE/one")"; N2="$(sed -n 's/^BROWSER //p' "$CASE/two")"
assert_contains "first got one" '^cb[0-9a-f]\{8\}$' "$N1"
assert_contains "second got one" '^cb[0-9a-f]\{8\}$' "$N2"
assert_not_eq "different names" "$N1" "$N2"
assert_eq "both recorded" "2" "$(records | wc -l | tr -d ' ')"

# --- the sweep at open ------------------------------------------------------------

begin_test "the next open closes a browser whose conversation died, and leaves a live one alone"
new_case sweep
NOW=$(date +%s)
record cbdead0001 "$(dead_pid)" "$NOW"
record cbbeef0002 "$CLAUDE_PID" "$NOW"
record cbfeed0003 "$CLAUDE_PID" "$((NOW - 43300))"
record cbcafe0004 "" "$NOW"
br open --url http://localhost:3000
assert_eq "dead one closed by name" "1" "$(calls_of close cbdead0001)"
assert_file_not_exists "its record is gone" "$B/live/cbdead0001"
assert_dir_not_exists "its pictures are gone" "$P/.craft/.session/other/browser/cbdead0001"
assert_eq "live one not closed" "0" "$(calls_of close cbbeef0002)"
assert_file_exists "live one's picture stays" "$P/.craft/.session/other/browser/cbbeef0002/a.png"
assert_eq "over 12 hours old is closed" "1" "$(calls_of close cbfeed0003)"
assert_eq "no owner recorded: only age counts" "0" "$(calls_of close cbcafe0004)"

begin_test "a command that cannot see its own conversation closes by age only"
new_case blind
NOW=$(date +%s)
record cbdead0001 "$(dead_pid)" "$NOW"
record cbfeed0003 "$(dead_pid)" "$((NOW - 43300))"
OUT="$(cd "$P" && CLAUDE_PID="$(dead_pid)" PATH="$FAKE_BIN:$PATH" bash "$SCRIPT" open --url http://localhost:3000)"
assert_eq "another conversation is left alone" "0" "$(calls_of close cbdead0001)"
assert_eq "age still counts" "1" "$(calls_of close cbfeed0003)"

begin_test "on native Windows only the age counts"
new_case windows
mkdir -p "$CASE/winbin"
printf '#!/bin/sh\necho MINGW64_NT-10.0\n' > "$CASE/winbin/uname"; chmod +x "$CASE/winbin/uname"
record cbdead0001 "$(dead_pid)" "$(date +%s)"
OUT="$(cd "$P" && PATH="$CASE/winbin:$FAKE_BIN:$PATH" bash "$SCRIPT" open --url http://localhost:3000)"
assert_contains "opened" '^BROWSER cb' "$OUT"
assert_eq "not closed" "0" "$(calls_of close cbdead0001)"

begin_test "the sweep deletes nothing a record points at outside craft's run folders"
new_case outside
mkdir -p "$B/live" "$CASE/precious"
echo keep > "$CASE/precious/file"
printf 'folder=%s\nfrom=%s\nowner_pid=%s\ncli_dir=1\nkeep=\nstarted=%s\n' \
  "$CASE/precious" "$P" "$(dead_pid)" "$(date +%s)" > "$B/live/cbdead0009"
br open --url http://localhost:3000
assert_file_exists "untouched" "$CASE/precious/file"

begin_test "a half-written live record is skipped and open still works"
new_case half
mkdir -p "$B/live" "$P/.craft/.session/other/browser/cbdead0001"
printf 'folder=%s\nfrom=%s\nowner_pid=1\nstarted=17' "$P/.craft/.session/other/browser/cbdead0001" "$P" > "$B/live/cbdead0001"
: > "$B/live/cbdead0002"
printf 'junk\n\000\001\n' > "$B/live/cbdead0003"
echo x > "$B/live/notours"
br open --url http://localhost:3000
assert_contains "opened" '^BROWSER cb' "$OUT"
assert_eq "nothing on stderr" "" "$ERR"
assert_eq "none of them was closed" "0" "$(calls_of close)"
assert_file_exists "left in place" "$B/live/cbdead0001"

begin_test "an unreadable live folder does not stop open"
if [ "$(id -u)" = 0 ]; then
  echo "  SKIP: running as root"
else
  new_case unreadable
  record cbdead0001 "$(dead_pid)" "$(date +%s)"
  chmod 000 "$B/live/cbdead0001"
  br open --url http://localhost:3000
  assert_contains "an unreadable record is skipped" '^BROWSER cb' "$OUT"
  assert_eq "and not closed" "0" "$(calls_of close)"
  chmod 000 "$B/live"
  br open --url http://localhost:3000
  assert_contains "an unreadable folder does not stop open" '^BROWSER cb' "$OUT"
  assert_eq "nothing on stderr" "" "$ERR"
  chmod -R u+rwx "$B/live"
fi

begin_test "a browser that cannot be recorded is never opened"
new_case unrecorded
mkdir -p "$B"; : > "$B/live"
br open --url http://localhost:3000
assert_eq "the reason" "NONE - the hidden browser did not open" "$OUT"
assert_eq "no open call" "0" "$(calls_of open)"

# --- stop and close ---------------------------------------------------------------

begin_test "stop ends the browser and leaves the pictures; a second stop and close are fine"
new_case stop
br open --url http://localhost:3000
NAME="$(field BROWSER)"; SHOTS="$(field SHOTS)"
echo png > "$SHOTS/a.png"
br stop --name "$NAME"
assert_exit_code "stop exit 0" 0 "$RC"
assert_eq "closed by name" "1" "$(calls_of close "$NAME")"
assert_file_exists "pictures stay" "$SHOTS/a.png"
br stop --name "$NAME"
assert_exit_code "second stop exit 0" 0 "$RC"
br close --name "$NAME"
assert_eq "close after stop" "CLOSED" "$OUT"
assert_dir_not_exists "pictures deleted" "$SHOTS"
br close --name "$NAME"
assert_exit_code "second close exit 0" 0 "$RC"
assert_eq "second close" "CLOSED" "$OUT"
br stop --name "$NAME"
assert_exit_code "stop after close exit 0" 0 "$RC"

begin_test "close and stop act only on names craft recorded"
new_case foreign
br close --name cbabcdef01
br stop --name cbabcdef01
assert_eq "no playwright-cli call" "" "$(calls)"

begin_test "close deletes the pictures; close --keep moves them, and git status stays clean"
new_case keep
git -C "$P" init -q
echo readme > "$P/README.md"
git -C "$P" add README.md
git -C "$P" -c user.email=t@t -c user.name=t commit -qm init
br open --url http://localhost:3000
NAME="$(field BROWSER)"; SHOTS="$(field SHOTS)"
echo png > "$SHOTS/a.png"
br close --name "$NAME"
assert_eq "CLOSED" "CLOSED" "$OUT"
assert_dir_not_exists "deleted" "$SHOTS"
br open --url http://localhost:3000
NAME="$(field BROWSER)"; SHOTS="$(field SHOTS)"
echo png > "$SHOTS/a b.png"; echo y > "$SHOTS/page.yml"; echo "http://x/?token=1" > "$SHOTS/console-1.log"
br close --name "$NAME" --keep
KEPT="$P/.craft/analysis/screenshots/$NAME"
assert_eq "KEPT line" "KEPT $KEPT" "$OUT"
assert_file_exists "picture moved" "$KEPT/a b.png"
assert_eq "it has its own ignore file" "*" "$(cat "$KEPT/.gitignore")"
assert_eq "only the pictures are kept" ".gitignore
a b.png" "$(LC_ALL=C ls -A "$KEPT")"
assert_dir_not_exists "run folder gone" "$SHOTS"
assert_eq "no record" "" "$(records)"
assert_eq "git status clean" "" "$(git -C "$P" status --porcelain)"
br close --name "$NAME" --keep
assert_eq "a second keep names the same folder" "KEPT $KEPT" "$OUT"

begin_test "close --keep without a .craft/ folder keeps them in the browser home"
new_case keephome
rmdir "$P/.craft"
br open --url http://localhost:3000
NAME="$(field BROWSER)"
echo png > "$(field SHOTS)/a.png"
br close --name "$NAME" --keep
assert_eq "KEPT in the browser home" "KEPT $B/kept/$NAME" "$OUT"
assert_file_exists "picture there" "$B/kept/$NAME/a.png"

begin_test "a .playwright-cli folder that was there before open is untouched, down to its files"
new_case litter
mkdir -p "$P/.playwright-cli/my-profile"
echo cookie > "$P/.playwright-cli/my-profile/Cookies"
echo old > "$P/.playwright-cli/page-old.yml"
BEFORE="$(cd "$P/.playwright-cli" && find . | sort)"
: > "$S/litter"
br open --url http://localhost:3000
br close --name "$(field BROWSER)"
assert_contains "nothing that was there is gone" "my-profile/Cookies" "$(cd "$P/.playwright-cli" && find . | sort)"
assert_contains "the old outline stays" "page-old.yml" "$(cd "$P/.playwright-cli" && find . | sort)"
rm "$S/litter"
rm -rf "$P/.playwright-cli/console-1.log" "$P/.playwright-cli/network-1.log" "$P/.playwright-cli/page-1.yml"
br open --url http://localhost:3000
br close --name "$(field BROWSER)"
assert_eq "exactly as before" "$BEFORE" "$(cd "$P/.playwright-cli" && find . | sort)"

begin_test "a .playwright-cli folder the run made is removed only when it holds the tool's own files"
new_case made
: > "$S/litter"
br open --url http://localhost:3000
br close --name "$(field BROWSER)"
assert_dir_not_exists "removed" "$P/.playwright-cli"
br open --url http://localhost:3000
NAME="$(field BROWSER)"
mkdir -p "$P/.playwright-cli/someones-profile"
br close --name "$NAME"
assert_dir_exists "kept when it holds anything else" "$P/.playwright-cli/someones-profile"

# --- wrong usage -----------------------------------------------------------------

begin_test "wrong usage exits 1 with browser-run: on stderr"
new_case usage
for args in "" "bogus" "open" "open --url" "open --url http://x --bogus" "stop" "close --name ../x" "close --name other" "open --url http://x --root $CASE/nope" "open --url --headed"; do
  br $args
  assert_exit_code "[$args] exit 1" 1 "$RC"
  assert_contains "[$args] message" '^browser-run: ' "$ERR"
done
assert_eq "no playwright-cli call for any of them" "" "$(calls)"

begin_test "no call ever contains close-all or kill-all"
assert_eq "no recorded call" "" "$(cat "$WORK"/*/state/calls.jsonl | grep -E 'close-all|kill-all' || true)"
assert_contains "the calls were recorded" '"close"' "$(cat "$WORK"/*/state/calls.jsonl)"
assert_file_exists "the script is there" "$SCRIPT"
assert_eq "the script never names them outside comments" "" "$(grep -vE '^[[:space:]]*#' "$SCRIPT" | grep -E 'close-all|kill-all' || true)"

finish_tests

#!/bin/bash
# test-session-dir.sh - session-dir.sh: one folder per terminal under
# .craft/.session/, its ignore file, its owner, how an owner's process is judged
# (craft_pid_state), and the sweep that removes only the folders whose owner has
# ended and that hold no gate file.

# A holder's terminal is judged gone only by a caller that can see its own
# Claude process, so this file runs under a process named like one, the same
# under Claude Code and in CI.
if [ -z "${CRAFT_TEST_UNDER_CLAUDE:-}" ]; then
  export CRAFT_TEST_UNDER_CLAUDE=1
  exec -a claude-test bash "$0" "$@"
fi

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
# shellcheck source=../plugins/craft/hooks/scripts/session-dir.sh
source "$SCRIPTS_DIR/session-dir.sh"

new_project() {
  local d
  d=$(make_tmp) || exit 1
  mkdir -p "$d/.craft"
  printf '%s' "$d"
}

# A pid that has certainly ended: a child this shell started and waited for.
dead_pid() {
  sleep 0 &
  local p=$!
  wait "$p" 2>/dev/null || true
  printf '%s' "$p"
}

# A live process whose command reads as claude, the way a terminal's Claude does:
# CLAUDE_STAND_IN holds its pid. stop_claude_stand_in ends it.
start_claude_stand_in() {
  ( exec -a claude-max sleep 60 ) &
  CLAUDE_STAND_IN=$!
  local i=0
  while [ "$i" -lt 50 ]; do
    case "$(ps -o command= -p "$CLAUDE_STAND_IN" 2>/dev/null)" in claude-max*) return 0 ;; esac
    sleep 0.1; i=$((i + 1))
  done
}
stop_claude_stand_in() { kill "$CLAUDE_STAND_IN" 2>/dev/null || true; wait "$CLAUDE_STAND_IN" 2>/dev/null || true; }

# A folder of tools with no ps, and ps stand-ins that refuse -o or -p.
NO_PS=$(make_tmp)
for tool in bash dirname basename tr head rm mkdir printf; do
  ln -s "$(command -v "$tool")" "$NO_PS/$tool" 2>/dev/null || true
done
PS_NO_O=$(make_tmp)
printf '#!/bin/sh\ncase "$*" in *-o*) echo "ps: unknown option -- o" >&2; exit 1 ;; esac\nexec /bin/ps "$@"\n' > "$PS_NO_O/ps"
chmod +x "$PS_NO_O/ps"
PS_NO_P=$(make_tmp)
printf '#!/bin/sh\ncase "$*" in *-p*) echo "ps: invalid option -- p" >&2; exit 1 ;; esac\nexec /bin/ps "$@"\n' > "$PS_NO_P/ps"
chmod +x "$PS_NO_P/ps"

echo "=== test-session-dir.sh ==="
echo ""

begin_test "The first folder seeds .craft/.session/.gitignore; a later call never puts back one the user deleted"
P=$(new_project)
OUT=$(session_dir_make "$P" sess-1)
assert_eq "prints the folder" "$P/.craft/.session/sess-1" "$OUT"
assert_dir_exists "the folder exists" "$P/.craft/.session/sess-1"
assert_eq "the ignore file holds *" "*" "$(cat "$P/.craft/.session/.gitignore")"
rm -f "$P/.craft/.session/.gitignore"
session_dir_make "$P" sess-2 >/dev/null
assert_file_not_exists "a deleted ignore file stays deleted" "$P/.craft/.session/.gitignore"
OUT=$(session_dir_make "$P" sess-1)
assert_eq "making an existing folder again prints it" "$P/.craft/.session/sess-1" "$OUT"
rm_tmp "$P"
echo ""

begin_test "Ids that could name another path are refused and nothing is created"
P=$(new_project)
LONG=$(printf 'a%.0s' $(seq 1 129))
for ID in '../x' 'a/b' "$LONG" '' 'a.b' 'a b'; do
  set +e
  OUT=$(session_dir_make "$P" "$ID"); RC=$?
  PATH_OUT=$(session_dir_path "$P" "$ID"); PRC=$?
  set -e
  assert_eq "make refuses [${ID:0:12}]" "1" "$RC"
  assert_eq "path refuses [${ID:0:12}]" "1" "$PRC"
  assert_eq "nothing printed for [${ID:0:12}]" "" "$OUT$PATH_OUT"
done
assert_dir_not_exists "no .session folder was made" "$P/.craft/.session"
EXACT=$(printf 'a%.0s' $(seq 1 128))
assert_eq "a 128-character id is allowed" "$P/.craft/.session/$EXACT" "$(session_dir_path "$P" "$EXACT")"
rm_tmp "$P"
echo ""

begin_test "With no .craft/ folder, make refuses and creates nothing"
P=$(make_tmp)
set +e
OUT=$(session_dir_make "$P" sess-1); RC=$?
set -e
assert_eq "refused" "1" "$RC"
assert_dir_not_exists "no .craft was made" "$P/.craft"
rm_tmp "$P"
echo ""

begin_test "The owner is the nearest claude ancestor, written when the folder is made"
P=$(new_project)
FAKE_OUT="$( ( exec -a claude-max bash -c 'echo "FAKEPID $$"; source "$1"; session_dir_make "$2" sess-own >/dev/null' claude-max "$SCRIPTS_DIR/session-dir.sh" "$P" ) )"
FAKE_PID="${FAKE_OUT#FAKEPID }"
assert_eq "owner.pid is the claude-max ancestor" "$FAKE_PID" "$(cat "$P/.craft/.session/sess-own/owner.pid" 2>/dev/null || echo MISSING)"
# With no claude ancestor found, a refresh removes an old owner.pid, so a folder
# never keeps a pid that is not its owner's.
printf '%s\n' "$(dead_pid)" > "$P/.craft/.session/sess-own/owner.pid"
( craft_owner_pid() { :; }; session_dir_own "$P" sess-own )
assert_file_not_exists "no ancestor: the old owner.pid is removed" "$P/.craft/.session/sess-own/owner.pid"
rm_tmp "$P"
echo ""

begin_test "The sweep removes a folder whose owner has ended and keeps every other kind"
P=$(new_project)
S="$P/.craft/.session"
mkdir -p "$S/dead" "$S/live" "$S/no-owner" "$S/bad.name" "$S/mine" "$S/garbage"
DEAD=$(dead_pid)
printf '%s\n' "$DEAD" > "$S/dead/owner.pid"
printf 'x\n' > "$S/dead/record"
start_claude_stand_in
printf '%s\n' "$CLAUDE_STAND_IN" > "$S/live/owner.pid"
# pid 1 is alive but not a claude process: a number some other program now uses,
# so its terminal has ended. (The rule reads ps, not kill -0, so a live Claude
# another account runs in the same folder stays; a test cannot make one.)
mkdir -p "$S/reused"
printf '1\n' > "$S/reused/owner.pid"
printf '%s\n' "$DEAD" > "$S/bad.name/owner.pid"
printf '%s\n' "$DEAD" > "$S/mine/owner.pid"
printf 'not-a-pid\n' > "$S/garbage/owner.pid"
printf 'web\n' > "$S/last-picked-project"
printf '*\n' > "$S/.gitignore"
session_dir_sweep "$P" mine
assert_dir_not_exists "a dead owner's folder is removed" "$S/dead"
assert_dir_exists "a live owner's folder stays" "$S/live"
assert_dir_not_exists "a folder whose number another program now uses is removed" "$S/reused"
assert_dir_exists "a folder with no owner.pid stays" "$S/no-owner"
assert_dir_exists "a folder named with an invalid id stays" "$S/bad.name"
assert_dir_exists "the caller's own folder stays" "$S/mine"
assert_dir_exists "a folder whose owner.pid is not a number stays" "$S/garbage"
assert_eq "a plain file under .session stays" "web" "$(cat "$S/last-picked-project")"
assert_eq "the ignore file stays" "*" "$(cat "$S/.gitignore")"
stop_claude_stand_in
rm_tmp "$P"
echo ""

begin_test "craft_pid_state: alive for a claude process, gone for an ended or reused number, unknown when it cannot judge"
start_claude_stand_in
DEAD=$(dead_pid)
assert_eq "a running claude process is alive" "alive" "$(craft_pid_state "$CLAUDE_STAND_IN")"
assert_eq "an ended process is gone" "gone" "$(craft_pid_state "$DEAD")"
assert_eq "a number another program uses is gone" "gone" "$(craft_pid_state 1)"
assert_eq "no number is unknown" "unknown" "$(craft_pid_state "")"
assert_eq "a number that is not one is unknown" "unknown" "$(craft_pid_state 12ab)"
judge() { PATH="$1" "$NO_PS/bash" -c 'source "$1"; craft_pid_state "$2"' _ "$SCRIPTS_DIR/session-dir.sh" "$2" 2>&1; }
assert_eq "with no ps on PATH, an ended process is unknown, never gone" "unknown" "$(judge "$NO_PS" "$DEAD")"
assert_eq "with a ps that refuses -o, an ended process is unknown" "unknown" "$(judge "$PS_NO_O:$PATH" "$DEAD")"
assert_eq "with a ps that refuses -o, a running claude is unknown" "unknown" "$(judge "$PS_NO_O:$PATH" "$CLAUDE_STAND_IN")"
assert_eq "with a ps that refuses -p, an ended process is unknown" "unknown" "$(judge "$PS_NO_P:$PATH" "$DEAD")"
stop_claude_stand_in
echo ""

begin_test "session_dir_record: a found owner is written; a lookup that finds nothing leaves the record as it is; session_dir_own still drops it"
P=$(new_project)
OWN="$P/.craft/.session/sess-rec/owner.pid"
start_claude_stand_in
( craft_owner_pid() { echo 4242; }; session_dir_record "$P" sess-rec )
assert_eq "a found owner is written" "4242" "$(cat "$OWN" 2>/dev/null || echo MISSING)"
printf '%s\n' "$CLAUDE_STAND_IN" > "$OWN"
( craft_owner_pid() { :; }; session_dir_record "$P" sess-rec )
assert_eq "an empty lookup leaves a running owner's record" "$CLAUDE_STAND_IN" "$(cat "$OWN" 2>/dev/null || echo MISSING)"
DEAD=$(dead_pid)
printf '%s\n' "$DEAD" > "$OWN"
( craft_owner_pid() { :; }; session_dir_record "$P" sess-rec )
assert_eq "an empty lookup cannot judge, so even an ended number stays" "$DEAD" "$(cat "$OWN" 2>/dev/null || echo MISSING)"
# A session start's refresh (session_dir_own) never keeps one: after a resume the
# session has a new process, so an empty lookup drops even a running number.
printf '%s\n' "$CLAUDE_STAND_IN" > "$OWN"
( craft_owner_pid() { :; }; session_dir_own "$P" sess-rec )
assert_file_not_exists "session_dir_own still drops the record on an empty lookup" "$OWN"
stop_claude_stand_in
rm_tmp "$P"
echo ""

begin_test "A judge that cannot see its own Claude (a sandbox's own process namespace) answers unknown, never gone, and keeps the record"
# This ps answers only for the shell that runs it and that shell's subshell, as
# ps does inside a process namespace: it sees $$, but no Claude above it.
NS_PS=$(make_tmp)
cat > "$NS_PS/ps" <<'NSPS'
#!/bin/bash
for a; do last=$a; done
gp=$(/bin/ps -o ppid= -p "$PPID" 2>/dev/null | tr -d ' ')
[ "$last" = "$PPID" ] || [ "$last" = "$gp" ] || exit 1
exec /bin/ps "$@"
NSPS
chmod +x "$NS_PS/ps"
start_claude_stand_in
DEAD=$(dead_pid)
ns() { PATH="$NS_PS:$PATH" bash -c 'source "$1"; shift; "$@"' _ "$SCRIPTS_DIR/session-dir.sh" "$@" 2>&1; }
assert_eq "the judge finds no Claude of its own" "" "$(ns craft_owner_pid)"
assert_eq "an ended process is unknown, never gone" "unknown" "$(ns craft_pid_state "$DEAD")"
assert_eq "a running Claude it cannot see is unknown, never gone" "unknown" "$(ns craft_pid_state "$CLAUDE_STAND_IN")"
P=$(new_project)
mkdir -p "$P/.craft/.session/sess-ns" "$P/.craft/.session/other"
printf '%s\n' "$CLAUDE_STAND_IN" > "$P/.craft/.session/sess-ns/owner.pid"
ns session_dir_record "$P" sess-ns >/dev/null
assert_eq "its record is kept" "$CLAUDE_STAND_IN" "$(cat "$P/.craft/.session/sess-ns/owner.pid" 2>/dev/null || echo MISSING)"
printf '%s\n' "$DEAD" > "$P/.craft/.session/other/owner.pid"
ns session_dir_sweep "$P" mine >/dev/null
assert_dir_exists "its sweep removes nothing" "$P/.craft/.session/other"
stop_claude_stand_in
rm_tmp "$P" "$NS_PS"
echo ""

begin_test "The sweep keeps an ended owner's folder while its session still has a gate file, and never touches the gate"
P=$(new_project)
S="$P/.craft/.session"
mkdir -p "$S/gated" "$S/ungated" "$P/.craft/.gate"
DEAD=$(dead_pid)
printf '%s\n' "$DEAD" > "$S/gated/owner.pid"
printf '%s\n' "$DEAD" > "$S/ungated/owner.pid"
printf '/x/.craft/cycles/c/stories/s.md\nworkflow /x/wf\n' > "$P/.craft/.gate/gated"
BEFORE=$(cat "$P/.craft/.gate/gated")
session_dir_sweep "$P" mine
assert_dir_exists "a folder whose session still has a gate file stays" "$S/gated"
assert_eq "the gate file is byte-identical" "$BEFORE" "$(cat "$P/.craft/.gate/gated")"
assert_dir_not_exists "a folder whose session has no gate file is removed" "$S/ungated"
rm -f "$P/.craft/.gate/gated"
session_dir_sweep "$P" mine
assert_dir_not_exists "once the gate file is gone, the next sweep removes the folder" "$S/gated"
rm_tmp "$P"
echo ""

begin_test "The sweep removes nothing when ps cannot judge"
P=$(new_project)
S="$P/.craft/.session"
mkdir -p "$S/ended"
printf '%s\n' "$(dead_pid)" > "$S/ended/owner.pid"
sweep_with() { PATH="$1" "$NO_PS/bash" -c 'source "$1"; session_dir_sweep "$2" mine' _ "$SCRIPTS_DIR/session-dir.sh" "$P" >/dev/null 2>&1; }
sweep_with "$NO_PS"
assert_dir_exists "with no ps on PATH the folder stays" "$S/ended"
sweep_with "$PS_NO_P:$PATH"
assert_dir_exists "with a ps that refuses -p the folder stays" "$S/ended"
rm_tmp "$P"
echo ""

begin_test "The sweep follows no link out of .craft/.session"
P=$(new_project)
OUTSIDE=$(make_tmp)
mkdir -p "$OUTSIDE/keep" "$P/.craft/.session"
printf '%s\n' "$(dead_pid)" > "$OUTSIDE/keep/owner.pid"
ln -s "$OUTSIDE/keep" "$P/.craft/.session/linked"
session_dir_sweep "$P" mine
assert_dir_exists "the linked folder's contents are untouched" "$OUTSIDE/keep"
assert_file_exists "its owner.pid is untouched" "$OUTSIDE/keep/owner.pid"
rm_tmp "$P" "$OUTSIDE"
echo ""

begin_test "Every function is safe under set -euo pipefail: an empty project and an empty id return quietly"
P=$(new_project)
OUT=$(bash -c 'set -euo pipefail; source "$1"; session_dir_sweep "$2" ""; session_dir_sweep "" x; session_dir_own "$2" ""; session_dir_own "$2" nosuch; echo reached' _ "$SCRIPTS_DIR/session-dir.sh" "$P")
assert_eq "reaches the end" "reached" "$OUT"
rm_tmp "$P"
echo ""

rm_tmp "$NO_PS" "$PS_NO_O" "$PS_NO_P"
finish_tests

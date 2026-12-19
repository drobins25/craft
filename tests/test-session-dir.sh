#!/bin/bash
# test-session-dir.sh - session-dir.sh: one folder per terminal under
# .craft/.session/, its ignore file, its owner, and the sweep that removes only
# the folders whose owner has ended.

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
printf '%s\n' "$$" > "$S/live/owner.pid"
# pid 1 is alive and owned by root: kill -0 fails on it for any other user, so
# it stands in for a terminal another account runs in the same folder.
mkdir -p "$S/other-user"
printf '1\n' > "$S/other-user/owner.pid"
printf '%s\n' "$DEAD" > "$S/bad.name/owner.pid"
printf '%s\n' "$DEAD" > "$S/mine/owner.pid"
printf 'not-a-pid\n' > "$S/garbage/owner.pid"
printf 'web\n' > "$S/last-picked-project"
printf '*\n' > "$S/.gitignore"
session_dir_sweep "$P" mine
assert_dir_not_exists "a dead owner's folder is removed" "$S/dead"
assert_dir_exists "a live owner's folder stays" "$S/live"
assert_dir_exists "a live owner's folder stays when another user owns the process" "$S/other-user"
assert_dir_exists "a folder with no owner.pid stays" "$S/no-owner"
assert_dir_exists "a folder named with an invalid id stays" "$S/bad.name"
assert_dir_exists "the caller's own folder stays" "$S/mine"
assert_dir_exists "a folder whose owner.pid is not a number stays" "$S/garbage"
assert_eq "a plain file under .session stays" "web" "$(cat "$S/last-picked-project")"
assert_eq "the ignore file stays" "*" "$(cat "$S/.gitignore")"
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

finish_tests

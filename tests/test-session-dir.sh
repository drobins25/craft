#!/bin/bash
# test-session-dir.sh - session-dir.sh: one folder per terminal under
# .craft/.session/ and its ignore file. Nothing in it looks at a process.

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

begin_test "Making a folder writes no process number, needs no ps, and leaves every other session's folder as it is"
P=$(new_project)
mkdir -p "$P/.craft/.session/other"
printf '1\n' > "$P/.craft/.session/other/owner.pid"
printf 'x\n' > "$P/.craft/.session/other/pinned-project"
# Under a process named like Claude Code, as a hook runs: a folder maker that
# looked for its Claude would find this one and write its number.
( exec -a claude-max bash -c 'source "$1"; session_dir_make "$2" sess-c >/dev/null' claude-max "$SCRIPTS_DIR/session-dir.sh" "$P" )
assert_dir_exists "under a Claude process, the folder is made" "$P/.craft/.session/sess-c"
assert_eq "and holds nothing" "" "$(ls -A "$P/.craft/.session/sess-c")"
NO_PS=$(make_tmp)
for tool in bash mkdir printf; do ln -s "$(command -v "$tool")" "$NO_PS/$tool"; done
OUT=$(PATH="$NO_PS" "$NO_PS/bash" -c 'source "$1"; session_dir_make "$2" sess-1' _ "$SCRIPTS_DIR/session-dir.sh" "$P" 2>&1)
assert_eq "with no ps on PATH, the folder is made" "$P/.craft/.session/sess-1" "$OUT"
assert_eq "it holds nothing" "" "$(ls -A "$P/.craft/.session/sess-1")"
assert_eq "the other session's folder is untouched" "owner.pid pinned-project" "$(ls "$P/.craft/.session/other" | tr '\n' ' ' | sed 's/ $//')"
assert_eq "session-dir.sh defines no process function" "" "$(grep -E '^(craft_owner_pid|craft_pid_state|session_dir_own|session_dir_sweep|session_dir_record)\(' "$SCRIPTS_DIR/session-dir.sh" || true)"
rm_tmp "$P" "$NO_PS"
echo ""

begin_test "Every function is safe under set -euo pipefail: an empty project and an empty id return quietly"
P=$(new_project)
OUT=$(bash -c 'set -euo pipefail; source "$1"; session_dir_path "$2" "" || true; session_dir_make "" x || true; session_dir_base "" || true; echo reached' _ "$SCRIPTS_DIR/session-dir.sh" "$P")
assert_eq "reaches the end" "reached" "$OUT"
rm_tmp "$P"
echo ""

finish_tests

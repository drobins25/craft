#!/bin/bash
# test-also-waiting.sh - the "Also waiting" line /craft preloads before it hands a
# build off: each item with its command, "nothing" when nothing waits, and exit 0
# in every case, since a non-zero exit aborts /craft as it loads.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

WAITING="$SCRIPTS_DIR/also-waiting.sh"

unset CRAFT_PROJECT_ROOT PROJECT_ROOT

TMPS=()
cleanup_all() { for d in "${TMPS[@]}"; do rm -rf "$d"; done; }
trap cleanup_all EXIT

mkproj() { # <PLANNING_CYCLE value as written>
  local d
  d=$(mktemp -d)
  TMPS+=("$d")
  mkdir -p "$d/.craft/cycles"
  printf 'ACTIVE_CYCLE=""\nPLANNING_CYCLE=%s\n' "$1" > "$d/.craft/.global-state"
  echo "$d"
}

# run <dir>: the script's output from that folder, and its exit code in RC.
run() {
  RC=0
  OUT=$(cd "$1" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT bash "$WAITING" 2>&1) || RC=$?
}

echo "=== test-also-waiting.sh ==="
echo ""

begin_test "an empty project: nothing, exit 0, no file written"
P=$(mkproj '""')
BEFORE=$(cd "$P" && find . | sort)
run "$P"
assert_eq "exit 0" "0" "$RC"
assert_eq "one line" "Also waiting: nothing" "$OUT"
assert_eq "no file written" "$BEFORE" "$(cd "$P" && find . | sort)"
echo ""

begin_test "an empty requests folder counts none"
P=$(mkproj '""')
mkdir -p "$P/.craft/requests"
run "$P"
assert_eq "nothing" "Also waiting: nothing" "$OUT"
echo ""

begin_test "every item, in order, each with its command"
P=$(mkproj '"18-x"')
mkdir -p "$P/.craft/cycles/18-x" "$P/.craft/requests/processed" "$P/.craft/design"
printf 'title: "Cycle 18: Search"\n' > "$P/.craft/cycles/18-x/cycle.yaml"
touch "$P/.craft/requests/a.md" "$P/.craft/requests/b.md" "$P/.craft/requests/processed/c.md" "$P/.craft/requests/notes.txt"
touch "$P/.craft/design/.inspiration-session"
run "$P"
assert_eq "exit 0" "0" "$RC"
assert_eq "the line" "Also waiting: Cycle 18: Search is still being planned (/craft:cycle-design), 2 requests (/craft, once nothing is waiting to build), an unfinished inspiration session (/craft:init RESUME_INSPIRATION=true)" "$OUT"
echo ""

begin_test "one request reads singular"
P=$(mkproj '""')
mkdir -p "$P/.craft/requests"
touch "$P/.craft/requests/a.md"
run "$P"
assert_eq "singular" "Also waiting: 1 request (/craft, once nothing is waiting to build)" "$OUT"
echo ""

begin_test "a planning cycle: unquoted, with no title, missing, or not a plain folder name"
P=$(mkproj '18-x')
mkdir -p "$P/.craft/cycles/18-x"
printf 'name: x\n' > "$P/.craft/cycles/18-x/cycle.yaml"
run "$P"
assert_eq "unquoted, no title: the folder name" "Also waiting: 18-x is still being planned (/craft:cycle-design)" "$OUT"
P=$(mkproj '"9-gone"')
run "$P"
assert_eq "no cycle.yaml: not listed" "Also waiting: nothing" "$OUT"
P=$(mkproj '"../x"')
mkdir -p "$P/.craft/x" && printf 'title: "X"\n' > "$P/.craft/x/cycle.yaml"
run "$P"
assert_eq "a path: not listed" "Also waiting: nothing" "$OUT"
echo ""

begin_test "outside any Craft project: nothing, exit 0"
D=$(mktemp -d); TMPS+=("$D")
run "$D"
assert_eq "exit 0" "0" "$RC"
assert_eq "nothing" "Also waiting: nothing" "$OUT"
echo ""

begin_test "an inherited PROJECT_ROOT is not used"
P=$(mkproj '""')
O=$(mkproj '""'); mkdir -p "$O/.craft/requests"; touch "$O/.craft/requests/a.md"
RC=0
OUT=$(cd "$P" && env -u CRAFT_PROJECT_ROOT PROJECT_ROOT="$O/" bash "$WAITING" 2>&1) || RC=$?
assert_eq "this folder's project" "Also waiting: nothing" "$OUT"
echo ""

finish_tests

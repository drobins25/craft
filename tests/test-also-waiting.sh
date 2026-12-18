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
cleanup_all() { rm_tmp "${TMPS[@]}"; }
trap cleanup_all EXIT

mkproj() {
  local d
  d=$(make_tmp) || exit 1
  TMPS+=("$d")
  mkdir -p "$d/.craft/cycles"
  printf '# Craft Global State\n' > "$d/.craft/.global-state"
  echo "$d"
}

# cycle <proj> <folder> <cycle.yaml text> [<story status>...]: a cycle, with one
# story per status given.
cycle() {
  local p="$1" f="$2" y="$3" i=0 st; shift 3
  mkdir -p "$p/.craft/cycles/$f/stories"
  printf '%b' "$y" > "$p/.craft/cycles/$f/cycle.yaml"
  for st in "$@"; do
    i=$((i + 1))
    printf -- '---\nstatus: %s\n---\n' "$st" > "$p/.craft/cycles/$f/stories/$i-s.md"
  done
}

# run <dir>: the script's output from that folder, and its exit code in RC.
run() {
  RC=0
  OUT=$(cd "$1" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT bash "$WAITING" 2>&1) || RC=$?
}

echo "=== test-also-waiting.sh ==="
echo ""

begin_test "an empty project: nothing, exit 0, no file written"
P=$(mkproj)
BEFORE=$(cd "$P" && find . | sort)
run "$P"
assert_eq "exit 0" "0" "$RC"
assert_eq "one line" "Also waiting: nothing" "$OUT"
assert_eq "no file written" "$BEFORE" "$(cd "$P" && find . | sort)"
echo ""

begin_test "an empty requests folder counts none"
P=$(mkproj)
mkdir -p "$P/.craft/requests"
run "$P"
assert_eq "nothing" "Also waiting: nothing" "$OUT"
echo ""

begin_test "every item, in order, each with its command"
P=$(mkproj)
mkdir -p "$P/.craft/requests/processed" "$P/.craft/design"
cycle "$P" 18-x 'title: "Cycle 18: Search"\nstatus: planning\n'
touch "$P/.craft/requests/a.md" "$P/.craft/requests/b.md" "$P/.craft/requests/processed/c.md" "$P/.craft/requests/notes.txt"
touch "$P/.craft/design/.inspiration-session"
run "$P"
assert_eq "exit 0" "0" "$RC"
assert_eq "the line" "Also waiting: Cycle 18: Search is still being planned (/craft:cycle-design), 2 requests (/craft, once nothing is waiting to build), an unfinished inspiration session (/craft:init RESUME_INSPIRATION=true)" "$OUT"
echo ""

begin_test "one request reads singular"
P=$(mkproj)
mkdir -p "$P/.craft/requests"
touch "$P/.craft/requests/a.md"
run "$P"
assert_eq "singular" "Also waiting: 1 request (/craft, once nothing is waiting to build)" "$OUT"
echo ""

begin_test "the planned cycle: named by its folder with no title, by the newest, only when cycle-design takes it"
P=$(mkproj)
cycle "$P" 18-x 'name: x\nstatus: planning\n'
run "$P"
assert_eq "no title: the folder name" "Also waiting: 18-x is still being planned (/craft:cycle-design)" "$OUT"
P=$(mkproj)
cycle "$P" 17-old 'title: "Old"\nstatus: planning\nupdated: 2026-01-01\n'
cycle "$P" 18-new 'title: "New"\nstatus: ready\nupdated: 2026-02-01\n' ready planning
run "$P"
assert_eq "the newest planning or ready cycle, with a story still planning" "Also waiting: New is still being planned (/craft:cycle-design)" "$OUT"
P=$(mkproj)
cycle "$P" 17-old 'title: "Old"\nstatus: planning\nupdated: 2026-01-01\n'
cycle "$P" 18-new 'title: "New"\nstatus: ready\nupdated: 2026-02-01\n' ready ready
run "$P"
assert_eq "the newest is fully planned: no item" "Also waiting: nothing" "$OUT"
P=$(mkproj)
cycle "$P" 18-x 'title: "X"\nstatus: proposal\n'
cycle "$P" 19-y 'title: "Y"\nstatus: active\n' planning
run "$P"
assert_eq "a proposal or active cycle: no item" "Also waiting: nothing" "$OUT"
P=$(mkproj)
printf 'PLANNING_CYCLE="18-x"\n' > "$P/.craft/.global-state"
cycle "$P" 18-x 'title: "X"\nstatus: active\n'
run "$P"
assert_eq "an old shared PLANNING_CYCLE line is not read" "Also waiting: nothing" "$OUT"
echo ""

begin_test "outside any Craft project: nothing, exit 0"
D=$(make_tmp); TMPS+=("$D")
run "$D"
assert_eq "exit 0" "0" "$RC"
assert_eq "nothing" "Also waiting: nothing" "$OUT"
echo ""

begin_test "an inherited PROJECT_ROOT is not used"
P=$(mkproj)
O=$(mkproj); mkdir -p "$O/.craft/requests"; touch "$O/.craft/requests/a.md"
RC=0
OUT=$(cd "$P" && env -u CRAFT_PROJECT_ROOT PROJECT_ROOT="$O/" bash "$WAITING" 2>&1) || RC=$?
assert_eq "this folder's project" "Also waiting: nothing" "$OUT"
echo ""

finish_tests

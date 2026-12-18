#!/bin/bash
# test-planning-cycle.sh - the cycle a terminal is designing is kept in that
# terminal's own folder: set records it in the project that holds the cycle,
# clear removes it (with a cycle named, only when the record names that cycle),
# and a bad id or a folder that is not a cycle is refused with nothing written.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

PC="$SCRIPTS_DIR/planning-cycle.sh"

echo "=== test-planning-cycle.sh ==="
echo ""

# proj - a set-up project with cycles 1-a and 2-b; sets P
proj() {
  P=$(make_tmp)
  mkdir -p "$P/.craft/cycles/1-a/stories" "$P/.craft/cycles/2-b" "$P/.craft/backlog"
  printf '# Craft Global State\n' > "$P/.craft/.global-state"
  printf "title: 'Cycle 1: A'\nstatus: planning\n" > "$P/.craft/cycles/1-a/cycle.yaml"
  printf "title: 'Cycle 2: B'\nstatus: planning\n" > "$P/.craft/cycles/2-b/cycle.yaml"
}

# pc <dir> <session id|-> <args...>: run the script from <dir>; sets OUT and RC
pc() {
  local dir="$1" sid="$2"; shift 2
  local -a vars=(-u CLAUDE_CODE_SESSION_ID -u CRAFT_SESSION_ID CRAFT_PROJECT_ROOT="$P")
  [ "$sid" = "-" ] || vars+=(CLAUDE_CODE_SESSION_ID="$sid")
  RC=0
  OUT=$(cd "$dir" && env "${vars[@]}" bash "$PC" "$@" 2>&1) || RC=$?
}

record() { cat "$P/.craft/.session/$1/planning-cycle" 2>/dev/null; }

begin_test "set records the cycle's folder name in this terminal's own folder"
proj
pc "$P" sess-1 set ./.craft/cycles/1-a
assert_eq "exit 0" "0" "$RC"
assert_eq "prints nothing" "" "$OUT"
assert_eq "the record" "1-a" "$(record sess-1)"
assert_eq "the folder's ignore file" "*" "$(cat "$P/.craft/.session/.gitignore")"
assert_eq ".global-state is untouched" "# Craft Global State" "$(cat "$P/.craft/.global-state")"
pc "$P" sess-1 set "$P/.craft/cycles/2-b/"
assert_eq "an absolute path with a trailing slash, set again" "2-b" "$(record sess-1)"
rm_tmp "$P"
echo ""

begin_test "the record goes in the project that holds the cycle, from any folder"
proj
mkdir -p "$P/src/deep"
pc "$P/src/deep" sess-1 set ../../.craft/cycles/1-a
assert_eq "exit 0" "0" "$RC"
assert_eq "the record, at the project" "1-a" "$(record sess-1)"
assert_dir_not_exists "nothing under the folder it ran from" "$P/src/deep/.craft"
rm_tmp "$P"
echo ""

begin_test "two terminals each keep their own cycle"
proj
pc "$P" sess-1 set .craft/cycles/1-a
pc "$P" sess-2 set .craft/cycles/2-b
assert_eq "the first" "1-a" "$(record sess-1)"
assert_eq "the second" "2-b" "$(record sess-2)"
pc "$P" sess-2 clear
assert_eq "clearing the second leaves the first" "1-a" "$(record sess-1)"
assert_file_not_exists "the second is gone" "$P/.craft/.session/sess-2/planning-cycle"
rm_tmp "$P"
echo ""

begin_test "clear with a cycle named removes the record only when it names that cycle"
proj
pc "$P" sess-1 set .craft/cycles/1-a
pc "$P" sess-1 clear .craft/cycles/2-b
assert_eq "exit 0" "0" "$RC"
assert_eq "prints nothing" "" "$OUT"
assert_eq "a record naming another cycle is kept" "1-a" "$(record sess-1)"
pc "$P" sess-2 clear .craft/cycles/1-a
assert_eq "another terminal clearing that cycle keeps it too" "1-a" "$(record sess-1)"
pc "$P" sess-1 clear .craft/cycles/1-a
assert_eq "exit 0" "0" "$RC"
assert_file_not_exists "the record naming it goes" "$P/.craft/.session/sess-1/planning-cycle"
assert_dir_exists "the terminal's folder stays" "$P/.craft/.session/sess-1"
rm_tmp "$P"
echo ""

begin_test "clear with nothing recorded exits 0 and prints nothing"
proj
pc "$P" sess-1 clear
assert_eq "no record, no cycle named" "0:" "$RC:$OUT"
pc "$P" sess-1 clear .craft/cycles/1-a
assert_eq "no record, a cycle named" "0:" "$RC:$OUT"
assert_dir_not_exists "no folder is made" "$P/.craft/.session/sess-1"
rm_tmp "$P"
echo ""

begin_test "refusals: one planning-cycle: line, exit 1, nothing written"
proj
for sid in - '' '../x' 'a/b' "$(printf 'x%.0s' $(seq 1 129))"; do
  pc "$P" "$sid" set .craft/cycles/1-a
  assert_eq "set, id '${sid:0:12}': exit 1" "1" "$RC"
  assert_contains "set, id '${sid:0:12}': says why" "^planning-cycle: " "$OUT"
done
pc "$P" sess-1 set .craft/cycles/9-gone
assert_eq "a missing folder: exit 1" "1" "$RC"
assert_contains "says why" "^planning-cycle: " "$OUT"
pc "$P" sess-1 set .craft/backlog
assert_eq "a folder that is not a cycle: exit 1" "1" "$RC"
mkdir -p "$P/.craft/cycles/3-c"
pc "$P" sess-1 set .craft/cycles/3-c
assert_eq "a cycle folder with no cycle.yaml: exit 1" "1" "$RC"
pc "$P" sess-1 set
assert_eq "set with no folder: exit 1" "1" "$RC"
pc "$P" sess-1 bogus
assert_eq "an unknown action: exit 1" "1" "$RC"
pc "$P" - clear
assert_eq "clear with no id: exit 1" "1" "$RC"
assert_dir_not_exists "nothing was written" "$P/.craft/.session"
rm_tmp "$P"
echo ""

finish_tests

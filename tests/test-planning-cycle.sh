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

# A monorepo top registering projects a and b, each with a cycle in planning,
# and one in the top's own .craft; sets M
mono_top() {
  M=$(make_tmp)
  git -C "$M" init -q
  mkdir -p "$M/.craft/projects" "$M/.craft/cycles/1-top" "$M/a/.craft/cycles/1-x" "$M/b/.craft"
  printf '# Craft Global State\n' > "$M/.craft/.global-state"
  printf '# Craft Global State\n' > "$M/a/.craft/.global-state"
  printf '# Craft Global State\n' > "$M/b/.craft/.global-state"
  printf -- '---\nname: a\npath: a\n---\n' > "$M/.craft/projects/a.md"
  printf -- '---\nname: b\npath: b\n---\n' > "$M/.craft/projects/b.md"
  printf "title: 'Cycle 1: X'\nstatus: planning\n" > "$M/a/.craft/cycles/1-x/cycle.yaml"
  printf "title: 'Cycle 1: Top'\nstatus: planning\n" > "$M/.craft/cycles/1-top/cycle.yaml"
}
# pc_at <dir> <session id> <args...>: the script as a Bash call from a terminal
# at <dir>, with no CRAFT_PROJECT_ROOT; sets OUT and RC
pc_at() {
  local dir="$1" sid="$2"; shift 2
  RC=0
  OUT=$(cd "$dir" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID \
    CLAUDE_CODE_SESSION_ID="$sid" bash "$PC" "$@" 2>&1) || RC=$?
}
records() { find "$M" -name planning-cycle -path '*/.session/*' | sed "s|^$M/||" | sort | tr '\n' ' ' | sed 's/ $//'; }

begin_test "at a monorepo top with no pick, set records no cycle in a sub-project"
mono_top
pc_at "$M" sessNone set a/.craft/cycles/1-x
assert_eq "a sub-project's cycle: exit 1" "1" "$RC"
assert_contains "the shared refusal, naming it" "^nothing written: .*this terminal has no project picked, so it changes nothing in a\." "$OUT"
pc_at "$M" sessNone set .craft/cycles/9-none
assert_eq "a folder the top does not have: exit 1" "1" "$RC"
assert_contains "the shared refusal, not a note" "^nothing written: " "$OUT"
assert_not_contains "no planning-cycle: note" "planning-cycle:" "$OUT"
assert_eq "no record anywhere" "" "$(records)"
pc_at "$M" sessNone set .craft/cycles/1-top
assert_eq "the top's own cycle: exit 0" "0" "$RC"
assert_eq "recorded at the top" ".craft/.session/sessNone/planning-cycle" "$(records)"
rm_tmp "$M"
echo ""

begin_test "at a monorepo top with a pick, or from inside a sub-project, set records as before"
mono_top
mkdir -p "$M/.craft/.session/sessP"
printf '%s\n%s\n' "$M/a" "a" > "$M/.craft/.session/sessP/pinned-project"
pc_at "$M" sessP set a/.craft/cycles/1-x
assert_eq "with a pick: exit 0" "0" "$RC"
assert_eq "with a pick: the record is in a" "1-x" "$(cat "$M/a/.craft/.session/sessP/planning-cycle" 2>/dev/null)"
pc_at "$M/a" sessIn set .craft/cycles/1-x
assert_eq "from inside a: exit 0" "0" "$RC"
assert_eq "from inside a: the record is in a" "1-x" "$(cat "$M/a/.craft/.session/sessIn/planning-cycle" 2>/dev/null)"
rm_tmp "$M"
echo ""

begin_test "in a linked worktree of a monorepo whose top .craft links to the main checkout, set records the top's own cycle and still refuses a sub-project's"
# The top's .craft is ignored and linked into the worktree; the sub-project's is
# tracked, so the worktree has its own. No project is picked.
mono_top
printf '/.craft/\n' > "$M/.gitignore"
git -C "$M" add .gitignore a b >/dev/null 2>&1
git -C "$M" -c user.email=t@t -c user.name=t commit -qm init >/dev/null 2>&1
WT="$(make_tmp)/wk"
git -C "$M" worktree add -q "$WT" -b wk >/dev/null 2>&1
ln -s "$M/.craft" "$WT/.craft"
assert_dir_exists "the worktree has the sub-project's own .craft" "$WT/a/.craft/cycles/1-x"
pc_at "$WT" sessWt set .craft/cycles/1-top
assert_eq "the top's own cycle, as the flows name it: exit 0" "0" "$RC"
assert_eq "nothing refused" "" "$OUT"
pc_at "$WT" sessWtAbs set "$WT/.craft/cycles/1-top"
assert_eq "the same cycle by its full path in the worktree: exit 0" "0" "$RC"
assert_eq "recorded where the worktree's PLANNING line reads it" "1-top" "$(cat "$WT/.craft/.session/sessWt/planning-cycle" 2>/dev/null)"
pc_at "$WT" sessWtSub set a/.craft/cycles/1-x
assert_eq "a sub-project's cycle with no pick: exit 1" "1" "$RC"
assert_contains "the shared refusal, naming it" "^nothing written: .*changes nothing in a\." "$OUT"
pc_at "$M" sessMain set .craft/cycles/1-top
assert_eq "the main checkout's own cycle: exit 0" "0" "$RC"
pc_at "$M" sessMainSub set a/.craft/cycles/1-x
assert_eq "a sub-project's cycle from the main top: exit 1" "1" "$RC"
echo ""

finish_tests

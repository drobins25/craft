#!/bin/bash
# test-failure-patterns.sh - failure-patterns.sh lists every aggregated failure
# patterns file /craft:reflect reads (each cycle's and the backlog's, since a
# story's patterns land in the folder it was built in), and clears only those.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

FP="$SCRIPTS_DIR/failure-patterns.sh"

echo "=== test-failure-patterns.sh ==="
echo ""

P=$(make_tmp)
trap 'rm_tmp "$P"' EXIT

# patterns <file> <n>: a patterns file holding n patterns, as aggregate-failures.py writes it
patterns() {
  mkdir -p "$(dirname "$1")"
  { echo "# Knowledge gaps meeting cross-story threshold (2+ stories)"; echo "patterns:"
    for i in $(seq 1 "$2"); do printf '  - pattern: "p%s"\n    label: "l%s"\n' "$i" "$i"; done; } > "$1"
}

mkdir -p "$P/.craft/cycles/1-a" "$P/.craft/cycles/2-b" "$P/.craft/backlog"
printf 'ACTIVE_CYCLE="1-a"\n' > "$P/.craft/.global-state"
patterns "$P/.craft/cycles/1-a/.failure-patterns.yaml" 2
patterns "$P/.craft/cycles/2-b/.failure-patterns.yaml" 1
patterns "$P/.craft/backlog/.failure-patterns.yaml" 3
patterns "$P/.craft/cycles/2-b/stories/.failure-patterns.yaml" 5
mkdir -p "$P/.craft/cycles/3-empty"; printf 'patterns:\n' > "$P/.craft/cycles/3-empty/.failure-patterns.yaml"

begin_test "list: every cycle's and the backlog's file with patterns, then the total; the active cycle is not special"
OUT=$(cd "$P" && CRAFT_PROJECT_ROOT="$P" bash "$FP" list)
assert_eq "the lines" "2 $P/.craft/cycles/1-a/.failure-patterns.yaml
1 $P/.craft/cycles/2-b/.failure-patterns.yaml
3 $P/.craft/backlog/.failure-patterns.yaml
total 6" "$OUT"
echo ""

begin_test "list finds the project from the folder it runs in, with no CRAFT_PROJECT_ROOT"
OUT=$(cd "$P/.craft/cycles" && env -u CRAFT_PROJECT_ROOT bash "$FP" list | tail -1)
assert_eq "the total" "total 6" "$OUT"
echo ""

begin_test "clear: removes the named files, and only patterns files of this project's cycles or backlog"
OUTSIDE=$(make_tmp); patterns "$OUTSIDE/.failure-patterns.yaml" 1
set +e
OUT=$(cd "$P" && CRAFT_PROJECT_ROOT="$P" bash "$FP" clear "$P/.craft/backlog/.failure-patterns.yaml" "$P/.craft/cycles/1-a/.failure-patterns.yaml" \
  "$P/.craft/cycles/2-b/stories/.failure-patterns.yaml" "$OUTSIDE/.failure-patterns.yaml" "$P/.craft/.global-state" 2>&1)
RC=$?
set -e
assert_eq "exit 1 when any was kept" "1" "$RC"
assert_file_not_exists "the backlog's is gone" "$P/.craft/backlog/.failure-patterns.yaml"
assert_file_not_exists "cycle 1-a's is gone" "$P/.craft/cycles/1-a/.failure-patterns.yaml"
assert_file_exists "cycle 2-b's, not named, stays" "$P/.craft/cycles/2-b/.failure-patterns.yaml"
assert_file_exists "one in a stories folder stays" "$P/.craft/cycles/2-b/stories/.failure-patterns.yaml"
assert_file_exists "one outside the project stays" "$OUTSIDE/.failure-patterns.yaml"
assert_file_exists "the global state stays" "$P/.craft/.global-state"
assert_contains "says what it kept" "kept $OUTSIDE/.failure-patterns.yaml" "$OUT"
assert_eq "and the list now holds what is left" "1 $P/.craft/cycles/2-b/.failure-patterns.yaml
total 1" "$(cd "$P" && CRAFT_PROJECT_ROOT="$P" bash "$FP" list)"
rm_tmp "$OUTSIDE"
echo ""

begin_test "clear takes a relative path from the project folder"
patterns "$P/.craft/backlog/.failure-patterns.yaml" 1
(cd "$P" && CRAFT_PROJECT_ROOT="$P" bash "$FP" clear .craft/backlog/.failure-patterns.yaml >/dev/null)
assert_file_not_exists "gone" "$P/.craft/backlog/.failure-patterns.yaml"
echo ""

begin_test "a worktree whose .craft links to another folder: clear removes the file list printed, and still keeps one outside"
L=$(make_tmp); WT="$L/wt"; MAIN="$L/main"
mkdir -p "$WT" "$MAIN/.craft/cycles/1-a" "$MAIN/.craft/backlog"
printf '# Craft Global State\n' > "$MAIN/.craft/.global-state"
ln -s "$MAIN/.craft" "$WT/.craft"
patterns "$MAIN/.craft/cycles/1-a/.failure-patterns.yaml" 2
LISTED=$(cd "$WT" && CRAFT_PROJECT_ROOT="$WT" bash "$FP" list | sed -n '1s/^[0-9]* //p')
assert_eq "list names it through the link" "$WT/.craft/cycles/1-a/.failure-patterns.yaml" "$LISTED"
OUTSIDE=$(make_tmp); patterns "$OUTSIDE/.failure-patterns.yaml" 1
set +e
OUT=$(cd "$WT" && CRAFT_PROJECT_ROOT="$WT" bash "$FP" clear "$LISTED" "$OUTSIDE/.failure-patterns.yaml" 2>&1)
RC=$?
set -e
assert_contains "clear removes the file list printed" "cleared $LISTED" "$OUT"
assert_file_not_exists "it is gone" "$MAIN/.craft/cycles/1-a/.failure-patterns.yaml"
assert_contains "one outside the project is still kept" "kept $OUTSIDE/.failure-patterns.yaml" "$OUT"
assert_eq "exit 1 for the one kept" "1" "$RC"
assert_eq "the list is now empty" "total 0" "$(cd "$WT" && CRAFT_PROJECT_ROOT="$WT" bash "$FP" list)"
rm_tmp "$L" "$OUTSIDE"
echo ""

begin_test "no project, or no files: total 0 and exit 0"
NP=$(make_tmp)
assert_eq "outside a project" "total 0" "$(cd "$NP" && env -u CRAFT_PROJECT_ROOT HOME="$NP" bash "$FP" list)"
mkdir -p "$NP/.craft/cycles"; printf '' > "$NP/.craft/.global-state"
assert_eq "a project with none" "total 0" "$(cd "$NP" && CRAFT_PROJECT_ROOT="$NP" bash "$FP" list)"
rm_tmp "$NP"
echo ""

begin_test "reflect counts, reads and clears through the script"
REFLECT="$PLUGIN_ROOT/commands/craft-reflect.md"
assert_contains_literal "reflect runs the list" 'hooks/scripts/failure-patterns.sh" list' "$(cat "$REFLECT")"
assert_contains_literal "reflect runs the clear" 'hooks/scripts/failure-patterns.sh" clear' "$(cat "$REFLECT")"
echo ""

finish_tests

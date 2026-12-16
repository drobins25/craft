#!/bin/bash
# test-place-story.sh - place-story.sh puts a planned backlog story into a cycle:
# it says which case applies (one open cycle, a choice, or none), moves the story
# into an open cycle it is given, or makes a cycle named after the story, and the
# story is then one the readiness script calls buildable. Closed cycles are never
# listed or accepted.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

PLACE="$SCRIPTS_DIR/place-story.sh"
READY="$PLUGIN_ROOT/skills/story-implement/scripts/story-readiness.sh"
TITLE='Title "case" $(rm -rf x) `y` helper'

TMPS=()
cleanup_all() { rm_tmp "${TMPS[@]}"; }
trap cleanup_all EXIT

# mkproj: a project with a planned backlog story, title-case.md, and no cycle.
mkproj() {
  local d
  d=$(make_tmp) || exit 1
  mkdir -p "$d/.craft/backlog" "$d/.craft/cycles"
  {
    printf -- '---\n'
    printf 'title: "%s"\n' "$TITLE"
    printf 'status: ready\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\n---\n'
    printf '### Chunk 1: a\n### Chunk 2: b\n'
  } > "$d/.craft/backlog/title-case.md"
  echo "$d"
}

# mkcycle <proj> <folder> <title> <status>
mkcycle() {
  mkdir -p "$1/.craft/cycles/$2/stories"
  printf "title: '%s'\nstatus: %s\n" "$3" "$4" > "$1/.craft/cycles/$2/cycle.yaml"
}

# run <proj> <args...>: place-story.sh from the project's folder; output in OUT, exit in RC
run() {
  local p="$1"; shift
  RC=0
  OUT=$(cd "$p" && env -u CRAFT_PROJECT_ROOT bash "$PLACE" "$@" 2>&1) || RC=$?
}

STORY_REL=".craft/backlog/title-case.md"

echo "=== test-place-story.sh ==="
echo ""

begin_test "no open cycle: none; --new makes a cycle named after the story and moves it there, still ready"
P=$(mkproj); TMPS+=("$P")
mkcycle "$P" 1-old "Old" complete
run "$P" "$STORY_REL"
assert_eq "none" "none" "$OUT"
run "$P" "$STORY_REL" --new
assert_eq "exit 0" "0" "$RC"
assert_eq "it names the new cycle" "new 2-title-case | Cycle 02: $TITLE" "$(printf '%s\n' "$OUT" | head -1)"
NEW="$(printf '%s\n' "$OUT" | tail -1)"
assert_eq "the new path is in the new cycle" "$P/.craft/cycles/2-title-case/stories/1-title-case.md" "$NEW"
assert_file_exists "the story is there" "$NEW"
assert_file_not_exists "and gone from the backlog" "$P/$STORY_REL"
assert_eq "still ready" "status: ready" "$(grep -m1 '^status:' "$NEW")"
assert_contains_literal "the cycle carries the story's title, byte for byte" "Cycle 02: $TITLE" "$(cat "$P/.craft/cycles/2-title-case/cycle.yaml")"
assert_file_not_exists "no global state written" "$P/.craft/.global-state"
assert_contains_literal "the readiness script can build it" "build .craft/cycles/2-title-case/stories/1-title-case.md" "$(cd "$P" && env -u CRAFT_PROJECT_ROOT bash "$READY")"
echo ""

begin_test "exactly one open cycle: one, with its folder and title; a closed cycle is not counted"
P=$(mkproj); TMPS+=("$P")
mkcycle "$P" 1-a "Cycle 01: Alpha" complete
mkcycle "$P" 2-b "Cycle 02: Beta" planning
run "$P" "$STORY_REL"
assert_eq "one" "one 2-b | Cycle 02: Beta" "$OUT"
echo ""

begin_test "several open cycles: choose, the active cycle first, then the newest; closed ones left out"
P=$(mkproj); TMPS+=("$P")
mkcycle "$P" 1-a "Cycle 01: Alpha" active
mkcycle "$P" 2-b "Cycle 02: Beta" planning
mkcycle "$P" 3-c "Cycle 03: Gamma" ready
mkcycle "$P" 4-d "Cycle 04: Delta" complete
printf 'ACTIVE_CYCLE="1-a"\n' > "$P/.craft/.global-state"
printf -- '---\nstatus: ready\n---\n' > "$P/.craft/cycles/3-c/stories/1-x.md"
run "$P" "$STORY_REL"
assert_eq "the choice" "choose
1-a | Cycle 01: Alpha | active | 0 stories
3-c | Cycle 03: Gamma | ready | 1 stories
2-b | Cycle 02: Beta | planning | 0 stories" "$OUT"
echo ""

begin_test "into a named open cycle: exactly that folder, even beside one whose name ends the same"
P=$(mkproj); TMPS+=("$P")
mkcycle "$P" 2-b "Cycle 02: Beta" planning
mkcycle "$P" 12-b "Cycle 12: Other" planning
run "$P" "$STORY_REL" 2-b
assert_eq "exit 0" "0" "$RC"
assert_eq "the new path" "$P/.craft/cycles/2-b/stories/1-title-case.md" "$(printf '%s\n' "$OUT" | tail -1)"
assert_eq "nothing went into 12-b" "0" "$(ls "$P/.craft/cycles/12-b/stories" | wc -l | tr -d ' ')"
assert_eq "still ready" "status: ready" "$(grep -m1 '^status:' "$P/.craft/cycles/2-b/stories/1-title-case.md")"
echo ""

begin_test "refusals change nothing: a closed cycle, a path, a missing cycle, a story not in the backlog"
P=$(mkproj); TMPS+=("$P")
mkcycle "$P" 1-a "Cycle 01: Alpha" complete
cp "$P/$STORY_REL" "$P/before.md"
for T in 1-a ../x 9-none; do
  run "$P" "$STORY_REL" "$T"
  assert_eq "[$T] exit 1" "1" "$RC"
  assert_contains_literal "[$T] says why" "place-story:" "$OUT"
done
assert_eq "the story is unchanged" "same" "$(cmp -s "$P/$STORY_REL" "$P/before.md" && echo same || echo differs)"
mkcycle "$P" 2-b "Cycle 02: Beta" planning
printf -- '---\nstatus: ready\nchunks_total: 1\n---\n' > "$P/.craft/cycles/2-b/stories/1-z.md"
run "$P" ".craft/cycles/2-b/stories/1-z.md"
assert_eq "a story already in a cycle: exit 1" "1" "$RC"
assert_contains_literal "not in the backlog" "is not in the backlog" "$OUT"
echo ""

begin_test "a story not yet planned is placed too, as planning, and the readiness script does not offer it to build"
P=$(mkproj); TMPS+=("$P")
sed -i.bak 's/^status: ready/status: planning/; s/^chunks_total: 2/chunks_total: 0/' "$P/$STORY_REL"; rm -f "$P/$STORY_REL.bak"
run "$P" "$STORY_REL" --new
assert_eq "exit 0" "0" "$RC"
NEW="$(printf '%s\n' "$OUT" | tail -1)"
assert_eq "planning in its new cycle" "status: planning" "$(grep -m1 '^status:' "$NEW")"
assert_contains_literal "not ready to build" "not ready .craft/cycles/1-title-case/stories/1-title-case.md" "$(cd "$P" && env -u CRAFT_PROJECT_ROOT bash "$READY")"
echo ""

finish_tests

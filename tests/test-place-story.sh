#!/bin/bash
# test-place-story.sh - place-story.sh --new makes a cycle named after a backlog
# story and moves the story there, when the user picks "Create new cycle". It
# places nothing on its own: with no --new it refuses, and a backlog story is
# otherwise built where it is.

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

begin_test "--new makes a cycle named after the story and moves it there, still ready"
P=$(mkproj); TMPS+=("$P")
mkcycle "$P" 1-old "Old" complete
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

begin_test "without --new it places nothing: no target, a cycle name or a path are refused and change nothing"
P=$(mkproj); TMPS+=("$P")
mkcycle "$P" 1-a "Cycle 01: Alpha" active
cp "$P/$STORY_REL" "$P/before.md"
for T in "" 1-a ../x; do
  if [ -z "$T" ]; then run "$P" "$STORY_REL"; else run "$P" "$STORY_REL" "$T"; fi
  assert_eq "[$T] exit 1" "1" "$RC"
  assert_contains_literal "[$T] says why" "place-story:" "$OUT"
done
assert_eq "the story is unchanged" "same" "$(cmp -s "$P/$STORY_REL" "$P/before.md" && echo same || echo differs)"
assert_eq "nothing went into 1-a" "0" "$(ls "$P/.craft/cycles/1-a/stories" | wc -l | tr -d ' ')"
echo ""

begin_test "a story not in the backlog is refused"
P=$(mkproj); TMPS+=("$P")
mkcycle "$P" 2-b "Cycle 02: Beta" planning
printf -- '---\nstatus: ready\nchunks_total: 1\n---\n' > "$P/.craft/cycles/2-b/stories/1-z.md"
run "$P" ".craft/cycles/2-b/stories/1-z.md" --new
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

begin_test "a backlog story being built is refused before anything is made"
P=$(mkproj); TMPS+=("$P")
sed -i.bak 's/^status: ready/status: active/' "$P/$STORY_REL" && rm -f "$P/$STORY_REL.bak"
run "$P" "$STORY_REL" --new
assert_eq "exit 1" "1" "$RC"
assert_eq "the refusal" "place-story: title-case is being built in the backlog: finish or stop building it first" "$OUT"
assert_eq "no cycle is made" "" "$(ls -A "$P/.craft/cycles")"
assert_file_exists "the story stays in the backlog" "$P/$STORY_REL"
echo ""

begin_test "a move that fails before the story moves removes the cycle it made"
if [ "$(id -u)" = 0 ]; then
  echo "  PASS: skipped as root, where a folder cannot be made unwritable"; PASS=$((PASS + 1))
else
  P=$(mkproj); TMPS+=("$P")
  chmod 555 "$P/.craft/backlog"
  run "$P" "$STORY_REL" --new
  chmod 755 "$P/.craft/backlog"
  assert_eq "exit 1" "1" "$RC"
  assert_contains "the refusal names the move" "^place-story: could not move title-case into 1-title-case: " "$OUT"
  assert_eq "the cycle it made is gone" "" "$(ls -A "$P/.craft/cycles")"
  assert_file_exists "the story stays in the backlog" "$P/$STORY_REL"
fi
echo ""

begin_test "a story move-story.sh refuses (no front matter at all): the cycle it made is removed, and its words are shown"
P=$(mkproj); TMPS+=("$P")
printf 'no front matter at all\n' > "$P/.craft/backlog/bare.md"
run "$P" ".craft/backlog/bare.md" --new
assert_eq "exit 1" "1" "$RC"
assert_contains "the refusal carries the move's own line" "^place-story: could not move bare into 1-bare: Error: Failed to insert cycle field" "$OUT"
assert_dir_not_exists "the cycle it made is gone" "$P/.craft/cycles/1-bare"
assert_file_exists "the story stays in the backlog" "$P/.craft/backlog/bare.md"
echo ""

begin_test "from a monorepo top with no pick, Create new cycle for a sub-project's story is refused and the story stays in the backlog"
M=$(make_tmp); TMPS+=("$M")
git -C "$M" init -q
mkdir -p "$M/.craft/projects" "$M/b/.craft"
printf '# Craft Global State\n' > "$M/.craft/.global-state"
printf '# Craft Global State\n' > "$M/b/.craft/.global-state"
printf -- '---\nname: a\npath: a\n---\n' > "$M/.craft/projects/a.md"
printf -- '---\nname: b\npath: b\n---\n' > "$M/.craft/projects/b.md"
A=$(mkproj); TMPS+=("$A"); mkdir -p "$M/a"; mv "$A/.craft" "$M/a/.craft"
printf '# Craft Global State\n' > "$M/a/.craft/.global-state"
RC=0
OUT=$(cd "$M" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID \
  CLAUDE_CODE_SESSION_ID=sessNone bash "$PLACE" "$M/a/$STORY_REL" --new 2>&1) || RC=$?
assert_eq "exit 1" "1" "$RC"
assert_contains "the shared refusal, naming the project" "^place-story: could not make a cycle: nothing written: .*so it changes nothing in a\." "$OUT"
assert_eq "no cycle made" "" "$(ls -A "$M/a/.craft/cycles")"
assert_file_exists "the story stays in the backlog" "$M/a/$STORY_REL"
mkdir -p "$M/.craft/.session/sessP"
printf '%s\n%s\n' "$M/a" "a" > "$M/.craft/.session/sessP/pinned-project"
RC=0
OUT=$(cd "$M" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID \
  CLAUDE_CODE_SESSION_ID=sessP bash "$PLACE" "$M/a/$STORY_REL" --new 2>&1) || RC=$?
assert_eq "with a pick: exit 0" "0" "$RC"
assert_file_exists "with a pick: the story is in its new cycle" "$M/a/.craft/cycles/1-title-case/stories/1-title-case.md"
echo ""

finish_tests

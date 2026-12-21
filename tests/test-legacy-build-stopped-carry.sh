#!/bin/bash
# test-legacy-build-stopped-carry.sh - TEMPORARY, REMOVE ON 2027-03-14.
# Delete this file together with the "TEMPORARY legacy build stopped carry" block
# in hooks/scripts/session-start.sh and the "TEMPORARY legacy build stopped line"
# block in hooks/scripts/build-stopped.sh. Nothing else depends on any of them.
#
# Craft 3.0.0 and earlier kept a stopped build's record as a BUILD_STOPPED line in
# the cycle's .state. A session start carries that record onto the story it names
# as build_stopped: true, then drops the line, and changes nothing else. A clear
# on the story it names drops the line too, so a later session start never
# carries it back onto a build already resumed.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/minimal.sh"

SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-legacy-build-stopped-carry.sh ==="
echo ""

# A project with one cycle, c, and its stories a (active) and b (complete).
new_project() {
  TEST_DIR=$(create_minimal_craft)
  printf 'ACTIVE_CYCLE="c"\nCURRENT_STORY=""\n' > "$TEST_DIR/.craft/.global-state"
  CYCLE="$TEST_DIR/.craft/cycles/c"
  mkdir -p "$CYCLE/stories"
  printf -- '---\ntitle: "A"\nstatus: active\n---\nbody a\n' > "$CYCLE/stories/a.md"
  printf -- '---\ntitle: "B"\nstatus: complete\n---\nbody b\n' > "$CYCLE/stories/b.md"
}

start_session() {
  local env_file
  env_file=$(mktemp)
  set +e
  (cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$env_file" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
  SESSION_EXIT=$?
  set -e
  rm -f "$env_file"
}

begin_test "an old stop record naming a story in the cycle moves onto that story, and the line goes"
new_project
printf 'CURRENT_STORY="a"\nBUILD_STOPPED="a"\nCURRENT_CHUNK="2"\n' > "$CYCLE/.state"
start_session
assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_eq "the story carries the stop" "build_stopped: true" "$(grep '^build_stopped:' "$CYCLE/stories/a.md" || true)"
assert_eq "the story's other lines are unchanged" '---
title: "A"
status: active
---
body a' "$(grep -v '^build_stopped:' "$CYCLE/stories/a.md")"
assert_eq "the line is gone and every other line stays" 'CURRENT_STORY="a"
CURRENT_CHUNK="2"' "$(cat "$CYCLE/.state")"
cleanup_test_dir
echo ""

begin_test "an empty record, a complete story or a story not in the cycle: the line goes, no story changes"
for RECORD in '""' '"b"' '"gone"' 'a'; do
  new_project
  printf 'CURRENT_STORY=""\nBUILD_STOPPED=%s\n' "$RECORD" > "$CYCLE/.state"
  cp "$CYCLE/stories/b.md" "$TEST_DIR/b.before"
  start_session
  assert_eq "[$RECORD] the line is gone" 'CURRENT_STORY=""' "$(cat "$CYCLE/.state")"
  assert_eq "[$RECORD] the complete story is unchanged" "same" "$(cmp -s "$CYCLE/stories/b.md" "$TEST_DIR/b.before" && echo same || echo differs)"
  if [ "$RECORD" = 'a' ]; then
    assert_eq "[unquoted a] the active story still carries the stop" "build_stopped: true" "$(grep '^build_stopped:' "$CYCLE/stories/a.md" || true)"
  else
    assert_eq "[$RECORD] the active story is unchanged" "" "$(grep '^build_stopped:' "$CYCLE/stories/a.md" || true)"
  fi
  cleanup_test_dir
done
echo ""

begin_test "a .state with no record is left byte for byte"
new_project
printf 'CURRENT_STORY="a"\nCURRENT_CHUNK="2"\n' > "$CYCLE/.state"
cp "$CYCLE/.state" "$TEST_DIR/state.before"
start_session
assert_eq "the state is unchanged" "same" "$(cmp -s "$CYCLE/.state" "$TEST_DIR/state.before" && echo same || echo differs)"
assert_eq "no story is touched" "" "$(grep -l '^build_stopped:' "$CYCLE"/stories/*.md || true)"
assert_eq "no carry file is left" "" "$(ls -A "$CYCLE" | grep -F '.carry' || true)"
cleanup_test_dir
echo ""

begin_test "a clear drops an old stop line naming its story, and only that one"
new_project
printf 'CURRENT_STORY="a"\nBUILD_STOPPED="a"\nCURRENT_CHUNK="2"\n' > "$CYCLE/.state"
bash "$SCRIPTS_DIR/build-stopped.sh" "$CYCLE/stories/a.md" clear >/dev/null
assert_eq "the line is gone and every other line stays" 'CURRENT_STORY="a"
CURRENT_CHUNK="2"' "$(cat "$CYCLE/.state")"
start_session
assert_eq "a later session start carries nothing back" "" "$(grep '^build_stopped:' "$CYCLE/stories/a.md" || true)"
printf 'BUILD_STOPPED="a"\n' > "$CYCLE/.state"
bash "$SCRIPTS_DIR/build-stopped.sh" "$CYCLE/stories/a.md" clear >/dev/null
assert_eq "a .state holding only that line is left empty" "" "$(cat "$CYCLE/.state")"
printf 'BUILD_STOPPED="b"\n' > "$CYCLE/.state"
bash "$SCRIPTS_DIR/build-stopped.sh" "$CYCLE/stories/a.md" clear >/dev/null
assert_eq "a line naming another story stays" 'BUILD_STOPPED="b"' "$(cat "$CYCLE/.state")"
assert_eq "no carry file is left" "" "$(ls -a "$CYCLE" | grep carry || true)"
cleanup_test_dir
echo ""

begin_test "a clear leaves a .state git tracks as it is, and git stays clean"
new_project
printf 'CURRENT_STORY="a"\nBUILD_STOPPED="a"\nCURRENT_CHUNK="2"\n' > "$CYCLE/.state"
printf -- '---\ntitle: "A"\nstatus: active\nbuild_stopped: true\n---\nbody a\n' > "$CYCLE/stories/a.md"
(cd "$TEST_DIR" && git init -q && git config user.name t && git config user.email t@example.com \
  && git add -A .craft/cycles && git commit -qm base)
cp "$CYCLE/.state" "$TEST_DIR/state.before"
bash "$SCRIPTS_DIR/build-stopped.sh" "$CYCLE/stories/a.md" clear >/dev/null
assert_eq "the story is cleared" "" "$(grep '^build_stopped:' "$CYCLE/stories/a.md" || true)"
assert_eq "the .state is byte-identical" "same" "$(cmp -s "$CYCLE/.state" "$TEST_DIR/state.before" && echo same || echo differs)"
assert_eq "git shows no change to the .state" "" "$(cd "$TEST_DIR" && git status --porcelain -- .craft/cycles/c/.state)"
assert_eq "no carry file is left" "" "$(ls -a "$CYCLE" | grep carry || true)"
cleanup_test_dir
echo ""

finish_tests

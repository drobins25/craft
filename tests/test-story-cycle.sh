#!/bin/bash
# test-story-cycle.sh - story-cycle.sh's story_cycle_dir, the one answer to
# "which cycle is this story in, or none", and what each script that asks it
# does with a story in no cycle.
#
# For a story in a cycle the answer is the folder two above the story file, in
# the form the path was given: the same string the scripts computed themselves
# before they shared this helper. A backlog story, and any path outside
# cycles/<cycle>/stories/<file>, is in no cycle.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

# shellcheck source=../plugins/craft/hooks/scripts/story-cycle.sh
source "$SCRIPTS_DIR/story-cycle.sh"

echo "=== test-story-cycle.sh ==="
echo ""

BASE=$(make_tmp)
trap 'rm_tmp "$BASE"' EXIT

# in_cycle <label> <path>: the answer is the folder two above the path, as given.
in_cycle() {
  assert_eq "$1" "$(dirname "$(dirname "$2")")" "$(story_cycle_dir "$2")"
}
# no_cycle <label> <path>: the answer is empty.
no_cycle() {
  assert_eq "$1" "" "$(story_cycle_dir "$2")"
}

begin_test "a story in a cycle: the folder two above it, as given"
P="$BASE/p"
mkdir -p "$P/.craft/cycles/1-a/stories" "$P/.craft/backlog"
in_cycle "absolute path" "$P/.craft/cycles/1-a/stories/1-x.md"
in_cycle "spaces in the project, cycle and story names" "$BASE/my proj/.craft/cycles/1 auth/stories/1 login form.md"
in_cycle "a .craft linked from a folder with another name, by its resolved path" "$BASE/store/cycles/c/stories/l.md"
in_cycle "a doubled slash before the file" "$P/.craft/cycles/1-a/stories//s.md"
assert_eq "the doubled slash answers the cycle folder" "$P/.craft/cycles/1-a" "$(story_cycle_dir "$P/.craft/cycles/1-a/stories//s.md")"
echo ""

begin_test "a relative path is checked from the current folder and answered relative"
assert_eq "from the project root" ".craft/cycles/1-a" "$(cd "$P" && story_cycle_dir .craft/cycles/1-a/stories/s.md)"
assert_eq "from the cycles folder" "1-a" "$(cd "$P/.craft/cycles" && story_cycle_dir 1-a/stories/s.md)"
assert_eq "from the cycle folder" "." "$(cd "$P/.craft/cycles/1-a" && story_cycle_dir stories/s.md)"
echo ""

begin_test "a story in no cycle: nothing"
no_cycle "a backlog story" "$P/.craft/backlog/x.md"
assert_eq "a backlog story, relative" "" "$(cd "$P" && story_cycle_dir .craft/backlog/x.md)"
no_cycle "a backlog sub-folder named stories" "$P/.craft/backlog/stories/x.md"
no_cycle "a nested cycle path" "$P/.craft/cycles/a/b/stories/s.md"
no_cycle "a stories folder with no cycles folder above" "$BASE/docs/stories/x.md"
no_cycle "a dot-dot where the cycle should be" "$P/.craft/cycles/../stories/s.md"
no_cycle "no path" ""
echo ""

begin_test "always exits 0, under set -e too, and sourcing prints nothing"
assert_eq "exit 0 for a story in no cycle, under set -e" "0" "$(bash -c 'set -euo pipefail; source "$1"; x=$(story_cycle_dir "$2"); echo $?' _ "$SCRIPTS_DIR/story-cycle.sh" "$P/.craft/backlog/x.md")"
assert_eq "exit 0 with no argument" "0" "$(bash -c 'set -eu; source "$1"; story_cycle_dir; echo $?' _ "$SCRIPTS_DIR/story-cycle.sh")"
assert_eq "sourcing prints nothing" "" "$(bash -c 'source "$1"' _ "$SCRIPTS_DIR/story-cycle.sh" 2>&1)"
echo ""

# --- What each script does with a story in no cycle ---

# A project with cycle 1-test-cycle, a backlog story and a git repository.
backlog_project() {
  TEST_DIR=$(create_craft_with_story "test-cycle" "in-cycle" "In Cycle" "2" "active")
  git -C "$TEST_DIR" init -q
  mkdir -p "$TEST_DIR/.craft/backlog"
  BL="$TEST_DIR/.craft/backlog/later.md"
  printf -- '---\nname: later\nstatus: active\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\nbuild_stopped: true\n---\nbody\n' > "$BL"
}

begin_test "track-usage.sh: a story in no cycle exits 1 and writes nothing"
backlog_project
set +e
OUT=$(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/track-usage.sh" "$BL" 1 implementer 5000 12 30000 2>&1)
RC=$?
set -e
assert_eq "exit 1" "1" "$RC"
assert_contains "says why" "story is in no cycle" "$OUT"
assert_file_not_exists "no usage folder under .craft" "$TEST_DIR/.craft/.usage"
assert_file_not_exists "no event folder under .craft" "$TEST_DIR/.craft/.events"
cleanup_test_dir
echo ""

begin_test "build-stopped.sh clear: a story in no cycle is cleared, and no .state is read or made"
backlog_project
set +e
(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/build-stopped.sh" "$BL" clear >/dev/null 2>&1)
RC=$?
set -e
assert_eq "exit 0" "0" "$RC"
assert_eq "the field is gone" "" "$(grep '^build_stopped:' "$BL" || true)"
assert_file_not_exists "no .state under .craft" "$TEST_DIR/.craft/.state"
cleanup_test_dir
echo ""

begin_test "story-snapshot.sh take: a story in no cycle is refused, and nothing is written"
backlog_project
set +e
OUT=$(bash "$SCRIPTS_DIR/story-snapshot.sh" take "$BL" "$TEST_DIR" chunk-1 2>&1)
RC=$?
set -e
assert_eq "exit 2" "2" "$RC"
assert_contains "says why" "not in a cycle's stories folder" "$OUT"
assert_file_not_exists "no event folder under .craft" "$TEST_DIR/.craft/.events"
cleanup_test_dir
echo ""

begin_test "complete-chunk.sh: a nested cycle path is refused with the usual message"
backlog_project
NESTED="$TEST_DIR/.craft/cycles/a/b/stories/s.md"
mkdir -p "$(dirname "$NESTED")"
printf -- '---\nstatus: active\nchunks_total: 1\nchunks_complete: 0\n---\n' > "$NESTED"
set +e
OUT=$(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/complete-chunk.sh" "$NESTED" 1 </dev/null 2>&1)
RC=$?
set -e
assert_eq "exit 1" "1" "$RC"
assert_contains "the usual refusal" "refused: the story file is not in a cycle's stories folder" "$OUT"
cleanup_test_dir
echo ""

begin_test "session-story.sh: a gate naming a story in no cycle gives the story with empty cycle values"
backlog_project
mkdir -p "$TEST_DIR/.craft/.gate"
printf '%s\n' "$BL" > "$TEST_DIR/.craft/.gate/sessB"
DESCRIBED=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/session-story.sh" --root "$TEST_DIR" --describe)
assert_eq "describe" "file=$BL
name=later
cycle=
cycle_dir=
cycle_title=
done=0
total=2" "$DESCRIBED"

printf 'ACTIVE_CYCLE="1-test-cycle"\nLAST_ACTIVITY="before"\n' > "$TEST_DIR/.craft/.global-state"
(cd "$TEST_DIR" && python3 "$SCRIPTS_DIR/handle-tool-failure.py" <<< '{"session_id":"sessB","tool_name":"Bash","error":"boom"}' >/dev/null 2>&1 || true)
(cd "$TEST_DIR" && python3 "$SCRIPTS_DIR/update-progress.py" <<< "{\"session_id\":\"sessB\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$TEST_DIR/src/a.ts\"}}" >/dev/null 2>&1 || true)
assert_file_not_exists "handle-tool-failure.py: no .failures under .craft" "$TEST_DIR/.craft/.failures"
assert_file_not_exists "handle-tool-failure.py: no event folder under .craft" "$TEST_DIR/.craft/.events"
assert_eq "update-progress.py: the global state is untouched" 'ACTIVE_CYCLE="1-test-cycle"
LAST_ACTIVITY="before"' "$(cat "$TEST_DIR/.craft/.global-state")"
cleanup_test_dir
echo ""

finish_tests

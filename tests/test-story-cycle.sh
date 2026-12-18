#!/bin/bash
# test-story-cycle.sh - story-cycle.sh's story_cycle_dir, the one answer to
# "which cycle is this story in, or none", its story_build_dir, the one answer to
# "where do this story's build records live", and what each script that asks
# them does with a backlog story.
#
# For a story in a cycle both answers are the folder two above the story file,
# in the form the path was given: the same string the scripts computed
# themselves before they shared this helper. A backlog story is in no cycle,
# and its build records live in its own backlog folder. Any other path has
# neither.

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

begin_test "story_build_dir: a cycle story's cycle folder, a backlog story's backlog folder, else nothing"
B="$P/.craft/backlog/x.md"
for path in "$P/.craft/cycles/1-a/stories/1-x.md" "$BASE/my proj/.craft/cycles/1 auth/stories/1 login form.md" "$BASE/store/cycles/c/stories/l.md" "$P/.craft/cycles/1-a/stories//s.md"; do
  assert_eq "same as story_cycle_dir: $path" "$(story_cycle_dir "$path")" "$(story_build_dir "$path")"
done
assert_eq "a cycle story, relative" ".craft/cycles/1-a" "$(cd "$P" && story_build_dir .craft/cycles/1-a/stories/s.md)"
assert_eq "a backlog story" "$P/.craft/backlog" "$(story_build_dir "$B")"
assert_eq "a backlog story, relative" ".craft/backlog" "$(cd "$P" && story_build_dir .craft/backlog/x.md)"
assert_eq "from the backlog folder" "." "$(cd "$P/.craft/backlog" && story_build_dir x.md)"
assert_eq "a .craft linked from a folder with another name" "$BASE/store/backlog" "$(story_build_dir "$BASE/store/backlog/l.md")"
assert_eq "a backlog sub-folder is not the backlog" "" "$(story_build_dir "$P/.craft/backlog/sub/x.md")"
assert_eq "a nested cycle path" "" "$(story_build_dir "$P/.craft/cycles/a/b/stories/s.md")"
assert_eq "a stories folder with no cycles folder above" "" "$(story_build_dir "$BASE/docs/stories/x.md")"
assert_eq "a file in no story folder" "" "$(story_build_dir "$BASE/docs/x.md")"
assert_eq "no path" "" "$(story_build_dir "")"
assert_eq "exit 0 for a path with neither, under set -e" "0" "$(bash -c 'set -euo pipefail; source "$1"; x=$(story_build_dir "$2"); echo $?' _ "$SCRIPTS_DIR/story-cycle.sh" "$BASE/docs/x.md")"
echo ""

begin_test "always exits 0, under set -e too, and sourcing prints nothing"
assert_eq "exit 0 for a story in no cycle, under set -e" "0" "$(bash -c 'set -euo pipefail; source "$1"; x=$(story_cycle_dir "$2"); echo $?' _ "$SCRIPTS_DIR/story-cycle.sh" "$P/.craft/backlog/x.md")"
assert_eq "exit 0 with no argument" "0" "$(bash -c 'set -eu; source "$1"; story_cycle_dir; echo $?' _ "$SCRIPTS_DIR/story-cycle.sh")"
assert_eq "sourcing prints nothing" "" "$(bash -c 'source "$1"' _ "$SCRIPTS_DIR/story-cycle.sh" 2>&1)"
echo ""

# --- What each script does with a backlog story ---

# A project with cycle 1-test-cycle, a backlog story and a git repository.
backlog_project() {
  TEST_DIR=$(create_craft_with_story "test-cycle" "in-cycle" "In Cycle" "2" "active")
  git -C "$TEST_DIR" init -q
  mkdir -p "$TEST_DIR/.craft/backlog"
  BL="$TEST_DIR/.craft/backlog/later.md"
  printf -- '---\nname: later\nstatus: active\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\nbuild_stopped: true\n---\nbody\n' > "$BL"
}

begin_test "track-usage.sh: a backlog story's usage and event go to the backlog"
backlog_project
set +e
OUT=$(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/track-usage.sh" "$BL" 1 implementer 5000 12 30000 2>&1)
RC=$?
set -e
assert_eq "exit 0" "0" "$RC"
assert_contains "the usage log" "chunk:1" "$(cat "$TEST_DIR/.craft/backlog/.usage/later.log" 2>/dev/null)"
assert_contains "the event" '"type":"usage_recorded"' "$(cat "$TEST_DIR/.craft/backlog/.events/later.jsonl" 2>/dev/null)"
assert_file_not_exists "no usage folder under .craft" "$TEST_DIR/.craft/.usage"
assert_file_not_exists "no event folder under .craft" "$TEST_DIR/.craft/.events"
cleanup_test_dir
echo ""

begin_test "track-usage.sh: a story in no story folder exits 1 and writes nothing"
backlog_project
mkdir -p "$TEST_DIR/docs"; cp "$BL" "$TEST_DIR/docs/later.md"
set +e
OUT=$(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/track-usage.sh" "$TEST_DIR/docs/later.md" 1 implementer 5000 12 30000 2>&1)
RC=$?
set -e
assert_eq "exit 1" "1" "$RC"
assert_contains "says why" "story is in no cycle or backlog" "$OUT"
assert_file_not_exists "no usage folder in docs" "$TEST_DIR/docs/.usage"
cleanup_test_dir
echo ""

begin_test "build-stopped.sh clear: a backlog story is cleared, and no .state is read or made"
backlog_project
set +e
(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/build-stopped.sh" "$BL" clear >/dev/null 2>&1)
RC=$?
set -e
assert_eq "exit 0" "0" "$RC"
assert_eq "the field is gone" "" "$(grep '^build_stopped:' "$BL" || true)"
assert_file_not_exists "no .state under .craft" "$TEST_DIR/.craft/.state"
assert_file_not_exists "no .state in the backlog" "$TEST_DIR/.craft/backlog/.state"
cleanup_test_dir
echo ""

begin_test "story-snapshot.sh take: a backlog story's snapshot goes to the backlog's log"
backlog_project
set +e
OUT=$(bash "$SCRIPTS_DIR/story-snapshot.sh" take "$BL" "$TEST_DIR" chunk-1 2>&1)
RC=$?
set -e
assert_eq "exit 0" "0" "$RC"
assert_contains "the snapshot line" '"name":"chunk-1"' "$(cat "$TEST_DIR/.craft/backlog/.events/later.jsonl" 2>/dev/null)"
assert_file_not_exists "no event folder under .craft" "$TEST_DIR/.craft/.events"
cleanup_test_dir
echo ""

begin_test "story-snapshot.sh take: a story in no story folder is refused, and nothing is written"
backlog_project
mkdir -p "$TEST_DIR/docs"; cp "$BL" "$TEST_DIR/docs/later.md"
set +e
OUT=$(bash "$SCRIPTS_DIR/story-snapshot.sh" take "$TEST_DIR/docs/later.md" "$TEST_DIR" chunk-1 2>&1)
RC=$?
set -e
assert_eq "exit 2" "2" "$RC"
assert_contains "says why" "not in a cycle's stories folder or the backlog" "$OUT"
assert_file_not_exists "no event folder in docs" "$TEST_DIR/docs/.events"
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
assert_contains "the usual refusal" "refused: the story file is not in a cycle's stories folder or the backlog" "$OUT"
cleanup_test_dir
echo ""

begin_test "session-story.sh: a gate naming a backlog story gives empty cycle values and the backlog as its build folder"
backlog_project
mkdir -p "$TEST_DIR/.craft/.gate"
printf '%s\n' "$BL" > "$TEST_DIR/.craft/.gate/sessB"
DESCRIBED=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/session-story.sh" --root "$TEST_DIR" --describe)
assert_eq "describe" "file=$BL
name=later
cycle=
cycle_dir=
cycle_title=
build_dir=$TEST_DIR/.craft/backlog
done=0
total=2" "$DESCRIBED"

printf 'ACTIVE_CYCLE="1-test-cycle"\nLAST_ACTIVITY="before"\n' > "$TEST_DIR/.craft/.global-state"
(cd "$TEST_DIR" && python3 "$SCRIPTS_DIR/handle-tool-failure.py" <<< '{"session_id":"sessB","tool_name":"Bash","error":"boom"}' >/dev/null 2>&1 || true)
(cd "$TEST_DIR" && python3 "$SCRIPTS_DIR/update-progress.py" <<< "{\"session_id\":\"sessB\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$TEST_DIR/src/a.ts\"}}" >/dev/null 2>&1 || true)
assert_contains "handle-tool-failure.py: the failure is in the backlog" 'story: "later"' "$(cat "$TEST_DIR/.craft/backlog/.failures" 2>/dev/null)"
assert_contains "handle-tool-failure.py: and its event" '"type":"tool_failure"' "$(cat "$TEST_DIR/.craft/backlog/.events/later.jsonl" 2>/dev/null)"
assert_file_not_exists "handle-tool-failure.py: no .failures under .craft" "$TEST_DIR/.craft/.failures"
assert_file_not_exists "handle-tool-failure.py: no event folder under .craft" "$TEST_DIR/.craft/.events"
assert_contains "update-progress.py: the active cycle is untouched" 'ACTIVE_CYCLE="1-test-cycle"' "$(cat "$TEST_DIR/.craft/.global-state")"
assert_not_contains "update-progress.py: the last activity is stamped" 'LAST_ACTIVITY="before"' "$(cat "$TEST_DIR/.craft/.global-state")"
cleanup_test_dir
echo ""

finish_tests

#!/bin/bash
# test-commit-leaves-build-logs.sh - a story's commit never takes a build log
# (an .events or .usage log in a cycle folder or the backlog), whatever the
# commit list says, and once the commit is made the story's own event log is
# deleted: nothing reads it after the commit. A refused commit keeps the log, so
# the retry still has the story's start snapshot.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

echo "=== test-commit-leaves-build-logs.sh ==="
echo ""

LIST_DIR=$(make_tmp)
trap 'cleanup_test_dir; rm_tmp "$LIST_DIR"' EXIT

# build <story file> <name>: a project whose .craft is tracked by git, the story
# started and both chunks closed, with a product file per chunk and its usage,
# plus a .usage log as older versions wrote one (old logs stay on disk).
build() {
  STORY="$1"; NAME="$2"
  (cd "$TEST_DIR" && bash "$SCRIPTS_DIR/start-story.sh" "$STORY" >/dev/null 2>&1)
  echo one > "$TEST_DIR/src/one.txt"
  (cd "$TEST_DIR" && bash "$SCRIPTS_DIR/complete-chunk.sh" "$STORY" 1 </dev/null >/dev/null 2>&1)
  echo two > "$TEST_DIR/src/two.txt"
  (cd "$TEST_DIR" && bash "$SCRIPTS_DIR/complete-chunk.sh" "$STORY" 2 </dev/null >/dev/null 2>&1)
  (cd "$TEST_DIR" && bash "$SCRIPTS_DIR/track-usage.sh" "$STORY" 2 implementer 5000 12 30000 >/dev/null 2>&1)
  local usage_dir="${STORY%/*}"   # the backlog, or for a cycle story its cycle folder
  case "$STORY" in */stories/*) usage_dir="${STORY%/stories/*}" ;; esac
  mkdir -p "$usage_dir/.usage"
  echo "2026-12-01 00:00:00 | chunk:2 | agent:implementer | tokens:5000 | tools:12 | duration:30000ms" > "$usage_dir/.usage/$NAME.log"
}

# commit <list lines...>: complete-story with that commit list; sets OUT and RC.
commit() {
  { echo "story: $NAME"; printf '%s\n' "$@"; } > "$LIST_DIR/list"
  local out; out=$(mktemp -d); bash "$SCRIPTS_DIR/check-packet.sh" build "$STORY" "$TEST_DIR" "$out" >/dev/null 2>&1 || true; rm_tmp "$out"
  set +e
  OUT=$(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/complete-story.sh" "$STORY" < "$LIST_DIR/list" 2>&1)
  RC=$?
  set -e
}

committed() { (cd "$TEST_DIR" && git show --name-only --format= HEAD); }

new_project() {
  TEST_DIR=$(create_craft_with_story "c" "s" "S" "2" "ready")
  mkdir -p "$TEST_DIR/.craft/backlog" "$TEST_DIR/src"
  printf -- '---\nname: later\ntitle: "Later"\nstatus: ready\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\n---\n# Later\n### Chunk 1: one\n### Chunk 2: two\n' > "$TEST_DIR/.craft/backlog/later.md"
  echo base > "$TEST_DIR/src/base.txt"
  git_init_repo "$TEST_DIR"
}

begin_test "a backlog story commits without its build logs, and its event log is gone after"
new_project
build "$TEST_DIR/.craft/backlog/later.md" later
LOG="$TEST_DIR/.craft/backlog/.events/later.jsonl"
USAGE="$TEST_DIR/.craft/backlog/.usage/later.log"
assert_file_exists "the log is there before the commit" "$LOG"
commit src/one.txt src/two.txt .craft/backlog/.events/later.jsonl .craft/backlog/.usage/later.log
assert_eq "complete exits 0" "0" "$RC"
assert_contains "the commit holds the story's files" "src/two.txt" "$(committed)"
assert_not_contains "the commit holds no event log" ".events/" "$(committed)"
assert_not_contains "the commit holds no usage log" ".usage/" "$(committed)"
assert_file_not_exists "the event log is deleted" "$LOG"
assert_file_exists "the usage log stays on disk" "$USAGE"
assert_eq "git sees no change to a log" "" "$(cd "$TEST_DIR" && git status --porcelain -- .craft/backlog/.events)"
cleanup_test_dir
echo ""

begin_test "a cycle story commits without its build logs, and its event log is gone after"
new_project
build "$TEST_DIR/.craft/cycles/1-c/stories/1-s.md" 1-s
LOG="$TEST_DIR/.craft/cycles/1-c/.events/1-s.jsonl"
commit src/one.txt src/two.txt .craft/cycles/1-c/.events/1-s.jsonl .craft/cycles/1-c/.usage/1-s.log
assert_eq "complete exits 0" "0" "$RC"
assert_contains "the commit holds the story's files" "src/one.txt" "$(committed)"
assert_not_contains "the commit holds no event log" ".events/" "$(committed)"
assert_not_contains "the commit holds no usage log" ".usage/" "$(committed)"
assert_file_not_exists "the event log is deleted" "$LOG"
assert_eq "no story_completed event is written afterwards" "" "$(cat "$LOG" 2>/dev/null)"
cleanup_test_dir
echo ""

begin_test "another story's log named in the list is left out of the commit and kept"
new_project
mkdir -p "$TEST_DIR/.craft/cycles/1-c/.events"
echo '{"timestamp":"x","type":"story_snapshot","story":"other"}' > "$TEST_DIR/.craft/cycles/1-c/.events/other.jsonl"
build "$TEST_DIR/.craft/backlog/later.md" later
commit src/one.txt src/two.txt .craft/cycles/1-c/.events/other.jsonl
assert_eq "complete exits 0" "0" "$RC"
assert_not_contains "the other log is not committed" "other.jsonl" "$(committed)"
assert_file_exists "the other log stays" "$TEST_DIR/.craft/cycles/1-c/.events/other.jsonl"
cleanup_test_dir
echo ""

begin_test "a refused commit keeps the story's event log, so the retry still has its start snapshot"
new_project
build "$TEST_DIR/.craft/backlog/later.md" later
LOG="$TEST_DIR/.craft/backlog/.events/later.jsonl"
BEFORE=$(cat "$LOG")
NAME=someone-else
commit src/one.txt
assert_eq "the commit is refused" "5" "$RC"
assert_eq "the log is unchanged" "$BEFORE" "$(cat "$LOG" 2>/dev/null)"
NAME=later
commit src/one.txt src/two.txt
assert_eq "the retry commits" "0" "$RC"
assert_file_not_exists "and then the log is deleted" "$LOG"
cleanup_test_dir
echo ""

begin_test "the build's Commit step leaves build logs to the script"
STEP="$(sed -n '/^4\. \*\*Commit\*\*/,/^   ```bash/p' "$PLUGIN_ROOT/skills/story-build/SKILL.md")"
assert_contains_literal "it says the script leaves the logs out" ".events" "$STEP"
echo ""

finish_tests

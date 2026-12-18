#!/bin/bash
# test-backlog-build.sh - a planned story in the backlog is built where it is:
# start, every chunk, the usage and failure records, and the commit, with every
# record under .craft/backlog/ and nothing under a cycle or .craft itself. The
# shared active cycle is never changed by the build, and the story never moves.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

echo "=== test-backlog-build.sh ==="
echo ""

LIST_DIR=$(make_tmp)
trap 'cleanup_test_dir; rm_tmp "$LIST_DIR"' EXIT

# A git project with an active cycle holding its own story, and a planned
# two-chunk story in the backlog.
new_project() {
  TEST_DIR=$(create_craft_with_story "c" "cycle-story" "Cycle Story" "2" "ready")
  mkdir -p "$TEST_DIR/.craft/backlog" "$TEST_DIR/src"
  STORY="$TEST_DIR/.craft/backlog/later.md"
  printf -- '---\nname: later\ntitle: "Later"\nstatus: ready\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\nupdated: 2026-01-01\n---\n# Later\n### Chunk 1: one\n**Done When:**\n- [ ] one works\n### Chunk 2: two\n**Done When:**\n- [ ] two works\n' > "$STORY"
  echo base > "$TEST_DIR/src/base.txt"
  git_init_repo "$TEST_DIR"
  GLOBAL_BEFORE=$(cat "$TEST_DIR/.craft/.global-state")
  CYCLE_BEFORE=$(cd "$TEST_DIR/.craft/cycles/1-c" && find . -type f | sort | xargs cksum)
  LOG="$TEST_DIR/.craft/backlog/.events/later.jsonl"
}

fm_value() { # <file> <key>
  grep -m1 "^$2:" "$1" | sed "s/$2: *//" || true
}

run() { # <script> <args...>: sets OUT and RC, from the project folder
  local s="$1"; shift
  set +e
  OUT=$(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/$s" "$@" 2>&1 </dev/null)
  RC=$?
  set -e
}

begin_test "a backlog story starts where it is, with its start snapshot in the backlog's event log"
new_project
run start-story.sh "$STORY"
assert_eq "start exits 0" "0" "$RC"
assert_contains "start says so" "Story started: later (chunks: 2)" "$OUT"
assert_eq "the story is active" "active" "$(fm_value "$STORY" status)"
assert_file_exists "the story never moved" "$STORY"
assert_contains "the start snapshot is in the backlog's log" '"type":"story_snapshot"' "$(cat "$LOG" 2>/dev/null)"
assert_contains "this session's gate names the story" "later.md" "$(cat "$TEST_DIR/.craft/.gate/craft-test-session" 2>/dev/null)"
echo ""

begin_test "each chunk closes, with its snapshot and event in the backlog's log and no .state in the backlog"
echo one > "$TEST_DIR/src/one.txt"
run complete-chunk.sh "$STORY" 1
assert_eq "chunk 1 closes" "0" "$RC"
assert_contains "chunk 1 line" "Chunk 1 complete. Now on chunk 2 of 2." "$OUT"
echo two > "$TEST_DIR/src/two.txt"
run complete-chunk.sh "$STORY" 2
assert_eq "chunk 2 closes" "0" "$RC"
assert_contains "the last close hands over" "ALL CHUNKS COMPLETE (2/2)" "$OUT"
assert_eq "two chunk_completed events" "2" "$(grep -c '"type":"chunk_completed"' "$LOG" || true)"
assert_file_not_exists "no .state in the backlog" "$TEST_DIR/.craft/backlog/.state"
echo ""

begin_test "the chunk's changes, its usage and a tool failure are recorded in the backlog"
run story-snapshot.sh changes "$STORY" "$TEST_DIR" chunk-1 chunk-2
assert_eq "changes exits 0" "0" "$RC"
assert_contains "chunk 2's look holds chunk 2's file" "src/two.txt" "$OUT"
run track-usage.sh "$STORY" 2 implementer 5000 12 30000
assert_eq "usage exits 0" "0" "$RC"
assert_contains "the usage log is in the backlog" "chunk:2" "$(cat "$TEST_DIR/.craft/backlog/.usage/later.log" 2>/dev/null)"
(cd "$TEST_DIR" && python3 "$SCRIPTS_DIR/handle-tool-failure.py" <<< '{"session_id":"craft-test-session","tool_name":"Bash","error":"boom"}' >/dev/null 2>&1 || true)
assert_contains "the failure is in the backlog" 'story: "later"' "$(cat "$TEST_DIR/.craft/backlog/.failures" 2>/dev/null)"
assert_contains "and its event" '"type":"tool_failure"' "$(cat "$LOG")"
(cd "$TEST_DIR" && python3 "$SCRIPTS_DIR/update-progress.py" <<< "{\"session_id\":\"craft-test-session\",\"tool_name\":\"Edit\",\"tool_input\":{\"file_path\":\"$TEST_DIR/src/two.txt\"}}" >/dev/null 2>&1 || true)
assert_not_contains "an edit during the build stamps the last activity" 'LAST_ACTIVITY=""' "$(cat "$TEST_DIR/.craft/.global-state")"
echo ""

begin_test "the story commits where it is, with its own files"
printf 'story: later\nsrc/one.txt\nsrc/two.txt\n' > "$LIST_DIR/list"
out=$(mktemp -d); bash "$SCRIPTS_DIR/check-packet.sh" build "$STORY" "$TEST_DIR" "$out" >/dev/null 2>&1 || true; rm_tmp "$out"
set +e
OUT=$(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/complete-story.sh" "$STORY" < "$LIST_DIR/list" 2>&1)
RC=$?
set -e
assert_eq "complete exits 0" "0" "$RC"
assert_eq "the story is complete" "complete" "$(fm_value "$STORY" status)"
assert_file_exists "the story is still in the backlog" "$STORY"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_contains "the commit holds chunk 1's file" "src/one.txt" "$COMMITTED"
assert_contains "the commit holds chunk 2's file" "src/two.txt" "$COMMITTED"
assert_file_not_exists "the story's event log is gone after the commit" "$LOG"
assert_file_not_exists "the gate is given up" "$TEST_DIR/.craft/.gate/craft-test-session"
echo ""

begin_test "nothing of the backlog build reached a cycle, .craft itself, or the shared active cycle"
assert_eq "the global state's cycle lines are unchanged" "$(grep -v '^LAST_ACTIVITY=' <<< "$GLOBAL_BEFORE")" "$(grep -v '^LAST_ACTIVITY=' "$TEST_DIR/.craft/.global-state")"
assert_eq "the active cycle's files are unchanged" "$CYCLE_BEFORE" "$(cd "$TEST_DIR/.craft/cycles/1-c" && find . -type f | sort | xargs cksum)"
for d in .events .usage .failures .observations; do
  assert_file_not_exists "no $d under .craft" "$TEST_DIR/.craft/$d"
done
cleanup_test_dir
echo ""

begin_test "a stopped backlog build is set and cleared on the story, and resumes from its own log"
new_project
run start-story.sh "$STORY"
run build-stopped.sh "$STORY" set
assert_eq "set exits 0" "0" "$RC"
assert_eq "the stop is on the story" "true" "$(fm_value "$STORY" build_stopped)"
run build-stopped.sh "$STORY" clear
assert_eq "clear exits 0" "0" "$RC"
SNAP=$(grep -o '"snapshot":"[0-9a-f]*"' "$LOG" | tail -1 | cut -d'"' -f4)
assert_not_eq "the resume finds the start snapshot" "" "$SNAP"
assert_eq "and it checks out" "0" "$(bash "$SCRIPTS_DIR/fix-checks.sh" changed "$TEST_DIR" "$SNAP" >/dev/null 2>&1; echo $?)"
cleanup_test_dir
echo ""

finish_tests

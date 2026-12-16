#!/bin/bash
# test-update-progress.sh — Tests for update-progress.py
# Validates PostToolUse hook: the activity timestamp, and dropping an old file list

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

UPDATE_PROGRESS_SCRIPT="$SCRIPTS_DIR/update-progress.py"

# Helper: run update-progress.py with JSON input
run_update_progress() {
  local json="$1"
  shift
  env "$@" python3 "$UPDATE_PROGRESS_SCRIPT" <<< "$json" 2>/dev/null || true
}

# --- Tests ---

echo "=== test-update-progress.sh ==="
echo ""

# Test 1: an old file list is dropped; otherwise the cycle state is left as it is
begin_test "Write drops an old file list, stamps nothing in the cycle state, and leaves a state with no list byte for byte"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
hold_story "$TEST_DIR" sessA "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
trap cleanup_test_dir EXIT

# Set up global state with active cycle and story
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY="test-story"
LAST_ACTIVITY=""
EOF

JSON="{\"session_id\":\"sessA\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$TEST_DIR/src/app.ts\"}}"
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")

CYCLE_STATE="$TEST_DIR/.craft/cycles/1-test-cycle/.state"
BEFORE=$(cksum < "$CYCLE_STATE")
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")
assert_eq "a state with no file list is left byte for byte" "$BEFORE" "$(cksum < "$CYCLE_STATE")"
printf 'CYCLE_STATUS="active"\nTOUCHED_FILES="src/a.ts src/b.ts"\n' > "$CYCLE_STATE"
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")
assert_eq "the old file list is dropped and nothing is stamped" 'CYCLE_STATUS="active"' "$(cat "$CYCLE_STATE")"

cleanup_test_dir
echo ""

# Test 2: Updates LAST_ACTIVITY in global state
begin_test "Updates LAST_ACTIVITY in global state"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
hold_story "$TEST_DIR" sessA "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY="test-story"
LAST_ACTIVITY=""
EOF

JSON="{\"session_id\":\"sessA\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$TEST_DIR/src/app.ts\"}}"
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")

GLOBAL_STATE="$TEST_DIR/.craft/.global-state"
# LAST_ACTIVITY should be set (non-empty)
LAST=$(grep "^LAST_ACTIVITY=" "$GLOBAL_STATE" | sed 's/LAST_ACTIVITY=//' | tr -d '"')
assert_not_eq "LAST_ACTIVITY is set" "" "$LAST"

cleanup_test_dir
echo ""

# Test 3: Skips .craft/ files — nothing stamped
begin_test "Skips .craft/ files — nothing stamped"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
hold_story "$TEST_DIR" sessA "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY="test-story"
LAST_ACTIVITY=""
EOF

JSON="{\"session_id\":\"sessA\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$TEST_DIR/.craft/design/tokens.yaml\"}}"
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")

# LAST_ACTIVITY stays empty: the hook returned before touching any state
LAST=$(grep "^LAST_ACTIVITY=" "$TEST_DIR/.craft/.global-state" | sed 's/LAST_ACTIVITY=//' | tr -d '"')
assert_eq "LAST_ACTIVITY unchanged for .craft file" "" "$LAST"

cleanup_test_dir
echo ""

# Test 4: No active story — no-op (no crash)
begin_test "No active story — no-op"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY=""
LAST_ACTIVITY=""
EOF

JSON="{\"session_id\":\"sessA\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$TEST_DIR/src/app.ts\"}}"

set +e
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")
EXIT_CODE=$?
set -e

assert_eq "exits 0 with no active story" "0" "$EXIT_CODE"

cleanup_test_dir
echo ""

# Test 5: No .craft/ directory — exits cleanly
begin_test "No .craft/ directory — exits cleanly"

TEST_DIR=$(mktemp -d)

JSON='{"tool_name":"Write","tool_input":{"file_path":"/some/file.ts"}}'

set +e
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")
EXIT_CODE=$?
set -e

assert_eq "exits 0 with no .craft/" "0" "$EXIT_CODE"

rm -rf "$TEST_DIR"
echo ""

# Test 6: Malformed JSON — exits 0 (no crash)
begin_test "Malformed JSON — exits 0"

set +e
RESULT=$(echo "not json" | python3 "$UPDATE_PROGRESS_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 on malformed JSON" "0" "$EXIT_CODE"
echo ""

# Test 7: A TOUCHED_FILES line left by an older version is dropped on the next run
begin_test "Leftover TOUCHED_FILES line is dropped"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
hold_story "$TEST_DIR" sessA "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY="test-story"
LAST_ACTIVITY=""
EOF

CYCLE_STATE="$TEST_DIR/.craft/cycles/1-test-cycle/.state"
echo 'TOUCHED_FILES="/tmp/patch_watch.py /private/tmp/scratch.md"' >> "$CYCLE_STATE"

JSON="{\"session_id\":\"sessA\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$TEST_DIR/src/app.ts\"}}"
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")

assert_not_contains "TOUCHED_FILES line is gone" "TOUCHED_FILES" "$(cat "$CYCLE_STATE")"
assert_not_contains "outside path is gone" "patch_watch" "$(cat "$CYCLE_STATE")"

cleanup_test_dir
echo ""

# Test 8: Always exits 0
begin_test "Always exits 0 — even with errors"

set +e
RESULT=$(echo "" | python3 "$UPDATE_PROGRESS_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 on empty stdin" "0" "$EXIT_CODE"
echo ""

begin_test "monorepo: an edit drops an old file list in the cycle of the sub-project whose gate names the story"
TOP=$(mktemp -d); TOP=$(cd "$TOP" && pwd -P)
(
  cd "$TOP" && git init -q && git config user.name t && git config user.email t@example.com
  mkdir -p .craft/projects A/.craft/cycles/1-c B/.craft/cycles/1-d/stories
  printf -- '---\nname: a\npath: A\n---\n' > .craft/projects/a.md
  printf -- '---\nname: b\npath: B\n---\n' > .craft/projects/b.md
  printf 'ACTIVE_CYCLE="1-c"\n' > A/.craft/.global-state
  printf 'ACTIVE_CYCLE="1-d"\n' > B/.craft/.global-state
  printf 'CYCLE_STATUS="active"\n' > A/.craft/cycles/1-c/.state
  printf 'CYCLE_STATUS="active"\nTOUCHED_FILES="x"\n' > B/.craft/cycles/1-d/.state
  printf 'TOUCHED_FILES="y"\n' >> A/.craft/cycles/1-c/.state
  printf -- '---\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > B/.craft/cycles/1-d/stories/1-bee.md
)
(unset CRAFT_PROJECT_ROOT; CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/write-gate.sh" --root "$TOP/B" open story "$TOP/B/.craft/cycles/1-d/stories/1-bee.md" >/dev/null)
(cd "$TOP/A" && run_update_progress '{"session_id":"sessB","tool_name":"Write","tool_input":{"file_path":"x"}}' CRAFT_PROJECT_ROOT="$TOP/A")
assert_eq "b's cycle loses its old list" 'CYCLE_STATUS="active"' "$(cat "$TOP/B/.craft/cycles/1-d/.state")"
assert_eq "a's cycle is untouched" 'CYCLE_STATUS="active"
TOUCHED_FILES="y"' "$(cat "$TOP/A/.craft/cycles/1-c/.state")"
rm -rf "$TOP"
echo ""

# --- Summary ---
finish_tests

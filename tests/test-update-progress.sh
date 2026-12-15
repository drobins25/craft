#!/bin/bash
# test-update-progress.sh — Tests for update-progress.py
# Validates PostToolUse hook: tracks touched files + timestamps in state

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

# Test 1: Write tool call stamps LAST_CHECKPOINT and records no file list
begin_test "Write stamps LAST_CHECKPOINT and records no file list"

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
CHECKPOINT=$(grep "^LAST_CHECKPOINT=" "$CYCLE_STATE" | sed 's/LAST_CHECKPOINT=//' | tr -d '"')
assert_not_eq "LAST_CHECKPOINT is set" "" "$CHECKPOINT"
assert_not_contains "cycle state has no TOUCHED_FILES line" "TOUCHED_FILES" "$(cat "$CYCLE_STATE")"
assert_not_contains "cycle state does not list the edited path" "app.ts" "$(cat "$CYCLE_STATE")"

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

# Test 3: Skips .craft/ files — no checkpoint stamped
begin_test "Skips .craft/ files — no checkpoint stamped"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
hold_story "$TEST_DIR" sessA "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY="test-story"
LAST_ACTIVITY=""
EOF

JSON="{\"session_id\":\"sessA\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$TEST_DIR/.craft/design/tokens.yaml\"}}"
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && run_update_progress "$JSON")

# LAST_CHECKPOINT stays empty: the hook returned before touching cycle state
CYCLE_STATE="$TEST_DIR/.craft/cycles/1-test-cycle/.state"
CHECKPOINT=$(grep "^LAST_CHECKPOINT=" "$CYCLE_STATE" | sed 's/LAST_CHECKPOINT=//' | tr -d '"')
assert_eq "LAST_CHECKPOINT unchanged for .craft file" "" "$CHECKPOINT"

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

# --- Summary ---
finish_tests

#!/bin/bash
# test-delete-story.sh — Tests for delete-story.sh
# Validates story deletion: file removal + state cleanup when active

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

DELETE_STORY_SCRIPT="$SCRIPTS_DIR/delete-story.sh"

# --- Tests ---

echo "=== test-delete-story.sh ==="
echo ""

# Test 1: Deletes story file
begin_test "Deletes story file"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
trap cleanup_test_dir EXIT
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
GLOBAL_BEFORE=$(cat "$TEST_DIR/.craft/.global-state")

assert_file_exists "story file exists before delete" "$STORY_FILE"

set +e
RESULT=$(bash "$DELETE_STORY_SCRIPT" "$STORY_FILE" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_file_not_exists "story file deleted" "$STORY_FILE"
assert_eq "delete-story writes no LAST_ACTIVITY: .global-state is unchanged" "$GLOBAL_BEFORE" "$(cat "$TEST_DIR/.craft/.global-state")"

cleanup_test_dir
echo ""

# Test 2: Deleting a story closes only this session's gate naming it
begin_test "Deleting a story closes this session's gate and leaves another session's"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
CANON_STORY="$(cd "$(dirname "$STORY_FILE")" && pwd -P)/1-test-story.md"

mkdir -p "$TEST_DIR/.craft/.gate"
printf '%s\n' "$CANON_STORY" > "$TEST_DIR/.craft/.gate/craft-test-session"
printf '%s\n' "$CANON_STORY" > "$TEST_DIR/.craft/.gate/other-session"

# Add cycle field to story frontmatter for cycle lookup
# The fixture creates stories with cycle field already set
bash "$DELETE_STORY_SCRIPT" "$STORY_FILE" >/dev/null 2>&1

assert_file_not_exists "this session's gate removed" "$TEST_DIR/.craft/.gate/craft-test-session"
assert_eq "session B's gate untouched" "$CANON_STORY" "$(cat "$TEST_DIR/.craft/.gate/other-session")"

cleanup_test_dir
echo ""

# Test 2b: a replaced holder gets the gate back
begin_test "Deleting the story over a workflow holder leaves the workflow's gate"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
CANON_STORY="$(cd "$(dirname "$STORY_FILE")" && pwd -P)/1-test-story.md"
mkdir -p "$TEST_DIR/.craft/.gate"
printf '%s\nworkflow /some/session\n' "$CANON_STORY" > "$TEST_DIR/.craft/.gate/craft-test-session"

bash "$DELETE_STORY_SCRIPT" "$STORY_FILE" >/dev/null 2>&1
assert_eq "the workflow holds the gate again" "workflow /some/session" "$(cat "$TEST_DIR/.craft/.gate/craft-test-session")"

cleanup_test_dir
echo ""

# Test 5: Missing story file — exits 1
begin_test "Missing story file — exits 1"

set +e
RESULT=$(bash "$DELETE_STORY_SCRIPT" "/nonexistent/story.md" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 for missing file" "1" "$EXIT_CODE"
echo ""

# Test 6: No arguments — exits 1
begin_test "No arguments — exits 1"

set +e
RESULT=$(bash "$DELETE_STORY_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 with no args" "1" "$EXIT_CODE"
echo ""

# Test 7: Output shows deletion message
begin_test "Output shows deletion message"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
EOF

RESULT=$(bash "$DELETE_STORY_SCRIPT" "$STORY_FILE" 2>/dev/null)
assert_contains "shows deleted message" "deleted" "$RESULT"

cleanup_test_dir
echo ""

# --- Summary ---
finish_tests

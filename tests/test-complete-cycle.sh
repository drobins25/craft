#!/bin/bash
# test-complete-cycle.sh — Tests for complete-cycle.sh
# Validates cycle completion: the named cycle's own state, and nothing shared

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-cycle.sh"

COMPLETE_CYCLE_SCRIPT="$SCRIPTS_DIR/complete-cycle.sh"

# --- Tests ---

echo "=== test-complete-cycle.sh ==="
echo ""

# Test 1: Completes the cycle in its cycle.yaml, and writes no .state
begin_test "Marks cycle.yaml complete and writes no .state"

TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
trap cleanup_test_dir EXIT
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"

# Activate cycle first
bash "$SCRIPTS_DIR/start-cycle.sh" "$CYCLE_DIR" >/dev/null 2>&1
rm -f "$CYCLE_DIR/.state"

set +e
RESULT=$(bash "$COMPLETE_CYCLE_SCRIPT" "$CYCLE_DIR" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"

assert_eq "cycle.yaml says complete" "status: complete" "$(grep '^status:' "$CYCLE_DIR/cycle.yaml")"
assert_file_not_exists "no .state is written" "$CYCLE_DIR/.state"

cleanup_test_dir
echo ""

# Test 4: Updates cycle.yaml status
begin_test "Updates cycle.yaml status to complete"

TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"

bash "$SCRIPTS_DIR/start-cycle.sh" "$CYCLE_DIR" >/dev/null 2>&1
bash "$COMPLETE_CYCLE_SCRIPT" "$CYCLE_DIR" >/dev/null 2>&1

assert_file_contains "cycle.yaml has complete" "status: complete" "$CYCLE_DIR/cycle.yaml"

cleanup_test_dir
echo ""

# Test 6: Output shows completion message
begin_test "Output shows completion message"

TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"

bash "$SCRIPTS_DIR/start-cycle.sh" "$CYCLE_DIR" >/dev/null 2>&1
RESULT=$(bash "$COMPLETE_CYCLE_SCRIPT" "$CYCLE_DIR" 2>/dev/null)

assert_contains "shows completed message" "completed" "$RESULT"

cleanup_test_dir
echo ""

# Test 7: The cycle must be named
begin_test "No cycle named, or one that does not exist: one error line, exit 1"

TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
BEFORE=$(cat "$TEST_DIR/.craft/.global-state")

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && unset PROJECT_ROOT && bash "$COMPLETE_CYCLE_SCRIPT" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "no argument: exits 1" "1" "$EXIT_CODE"
assert_eq "no argument: names what is missing" "Error: name the cycle to complete" "$RESULT"
assert_eq "the active cycle is not completed" "status: active" "$(grep '^status:' "$TEST_DIR/.craft/cycles/1-test-cycle/cycle.yaml")"

set +e
RESULT=$(cd "$TEST_DIR" && bash "$COMPLETE_CYCLE_SCRIPT" "$TEST_DIR/.craft/cycles/9-gone" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "a missing folder: exits 1" "1" "$EXIT_CODE"
assert_eq "a missing folder: the same line" "Error: name the cycle to complete" "$RESULT"
assert_eq ".global-state is unchanged" "$BEFORE" "$(cat "$TEST_DIR/.craft/.global-state")"

cleanup_test_dir
echo ""

begin_test "Completing one active cycle leaves another active cycle, and .global-state, as they are"
TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
mkdir -p "$TEST_DIR/.craft/cycles/2-other/stories"
printf "title: 'Other'\nstatus: active\n" > "$TEST_DIR/.craft/cycles/2-other/cycle.yaml"
BEFORE=$(cat "$TEST_DIR/.craft/.global-state")
(cd "$TEST_DIR" && env -u CRAFT_PROJECT_ROOT bash "$COMPLETE_CYCLE_SCRIPT" "$TEST_DIR/.craft/cycles/2-other" >/dev/null 2>&1)
assert_eq "the named cycle is complete" "status: complete" "$(grep '^status:' "$TEST_DIR/.craft/cycles/2-other/cycle.yaml")"
assert_eq "the other cycle is still active" "status: active" "$(grep '^status:' "$TEST_DIR/.craft/cycles/1-test-cycle/cycle.yaml")"
assert_eq ".global-state is unchanged" "$BEFORE" "$(cat "$TEST_DIR/.craft/.global-state")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "A cycle holding a story another session builds is not completed"
source "$SCRIPT_DIR/fixtures/with-story.sh"
as_session() { local s="$1"; shift; (cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID="$s" "$@"); }
TEST_DIR=$(create_craft_with_story "test-cycle" "one" "One" "2" "ready")
git -C "$TEST_DIR" init -q
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-one.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
as_session sessA bash "$SCRIPTS_DIR/start-story.sh" "$STORY_FILE" >/dev/null 2>&1
BEFORE=$(cat "$CYCLE_DIR/cycle.yaml")
set +e
OUT=$(as_session sessB bash "$COMPLETE_CYCLE_SCRIPT" "$CYCLE_DIR" 2>&1)
RC=$?
set -e
assert_eq "exit 1" "1" "$RC"
assert_eq "it says only the held line and the take-over line" 'Story 1, "One", is held by another session.
To take it over, run /craft:story-implement One.' "$OUT"
assert_eq "cycle.yaml is unchanged" "$BEFORE" "$(cat "$CYCLE_DIR/cycle.yaml")"
assert_file_exists "the story is where it was" "$STORY_FILE"
set +e
CHUNK=$(as_session sessA bash "$SCRIPTS_DIR/complete-chunk.sh" "$STORY_FILE" 1 2>&1)
set -e
assert_not_contains "the holder's next chunk step still finds its story" "refused: no story file" "$CHUNK"

as_session sessA bash "$SCRIPTS_DIR/write-gate.sh" close story "$STORY_FILE" >/dev/null
set +e
as_session sessB bash "$COMPLETE_CYCLE_SCRIPT" "$CYCLE_DIR" >/dev/null 2>&1
RC=$?
set -e
assert_eq "once the holder gives the story up, the cycle completes" "0" "$RC"
assert_eq "cycle.yaml says complete" "status: complete" "$(grep '^status:' "$CYCLE_DIR/cycle.yaml")"
cleanup_test_dir
echo ""

begin_test "A relative cycle dir and a relative story path are guarded like absolute ones"
TEST_DIR=$(create_craft_with_story "test-cycle" "one" "One" "2" "ready")
git -C "$TEST_DIR" init -q
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-one.md"
as_session sessA bash "$SCRIPTS_DIR/start-story.sh" "$STORY_FILE" >/dev/null 2>&1
set +e
OUT=$(as_session sessB bash "$SCRIPTS_DIR/story-held.sh" ".craft/cycles/1-test-cycle/stories/1-one.md" 2>&1)
RC=$?
set -e
assert_eq "story-held.sh with a relative story: exit 1" "1" "$RC"
assert_contains "and the held line" 'Story 1, "One", is held by another session.' "$OUT"
set +e
OUT=$(as_session sessB bash "$COMPLETE_CYCLE_SCRIPT" ".craft/cycles/1-test-cycle" 2>&1)
RC=$?
set -e
assert_eq "complete-cycle.sh with a relative cycle: exit 1" "1" "$RC"
assert_eq "cycle.yaml still active" "status: active" "$(grep '^status:' "$TEST_DIR/.craft/cycles/1-test-cycle/cycle.yaml")"
cleanup_test_dir
echo ""

# --- Summary ---
finish_tests

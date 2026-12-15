#!/bin/bash
# test-legacy-current-story-cleanup.sh - TEMPORARY, REMOVE ON 2027-03-14.
# Delete this file together with the two "TEMPORARY legacy current story
# cleanup" blocks in hooks/scripts/update-global-state.sh and
# hooks/scripts/update-cycle-state.sh. Nothing else depends on them.
#
# Craft 3.0.0 and earlier kept the story being built as CURRENT_STORY in
# .global-state, and CURRENT_STORY, CURRENT_CHUNK and TOTAL_CHUNKS in each
# cycle's .state. Setting any key drops those lines and changes nothing else,
# the setters refuse the keys, and no fresh state file carries them.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

GLOBAL="$SCRIPTS_DIR/update-global-state.sh"
CYCLE="$SCRIPTS_DIR/update-cycle-state.sh"

echo "=== test-legacy-current-story-cleanup.sh ==="
echo ""

begin_test "setting any global key drops a leftover CURRENT_STORY line and leaves every other line"
TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft"
printf 'ACTIVE_CYCLE="c"\nCURRENT_STORY="s"\nPLANNING_CYCLE=""\nLAST_ACTIVITY=""\n' > "$TEST_DIR/.craft/.global-state"
bash "$GLOBAL" PLANNING_CYCLE "p" "$TEST_DIR"
assert_eq "only the old line went and the key changed" 'ACTIVE_CYCLE="c"
PLANNING_CYCLE="p"
LAST_ACTIVITY=""' "$(cat "$TEST_DIR/.craft/.global-state")"
assert_file_not_exists "no backup file left" "$TEST_DIR/.craft/.global-state.bak"
rm -rf "$TEST_DIR"
echo ""

begin_test "setting any cycle key drops the three old lines and leaves every other line"
TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft/cycles/1-c"
printf 'CYCLE_NAME="c"\nCYCLE_STATUS="active"\nCURRENT_STORY="s"\nCURRENT_CHUNK="2"\nTOTAL_CHUNKS="3"\nLAST_VALIDATION=""\n' > "$TEST_DIR/.craft/cycles/1-c/.state"
bash "$CYCLE" "$TEST_DIR/.craft/cycles/1-c" LAST_VALIDATION "x"
assert_eq "only the old lines went and the key changed" 'CYCLE_NAME="c"
CYCLE_STATUS="active"
LAST_VALIDATION="x"' "$(cat "$TEST_DIR/.craft/cycles/1-c/.state")"
assert_file_not_exists "no backup file left" "$TEST_DIR/.craft/cycles/1-c/.state.bak"
rm -rf "$TEST_DIR"
echo ""

begin_test "the setters refuse the removed keys, and change nothing"
TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft/cycles/1-c"
printf 'ACTIVE_CYCLE="c"\n' > "$TEST_DIR/.craft/.global-state"
printf 'CYCLE_STATUS="active"\n' > "$TEST_DIR/.craft/cycles/1-c/.state"
set +e
OUT=$(bash "$GLOBAL" CURRENT_STORY "s" "$TEST_DIR" 2>&1); RC=$?
set -e
assert_eq "global CURRENT_STORY: exit 1" "1" "$RC"
assert_contains "and says it is no longer a key" "CURRENT_STORY is no longer a state key" "$OUT"
for KEY in CURRENT_STORY CURRENT_CHUNK TOTAL_CHUNKS BUILD_STOPPED; do
  set +e
  OUT=$(bash "$CYCLE" "$TEST_DIR/.craft/cycles/1-c" "$KEY" "1" 2>&1); RC=$?
  set -e
  assert_eq "cycle $KEY: exit 1" "1" "$RC"
  assert_contains "cycle $KEY: says it is not a cycle key" "$KEY is not a cycle state key" "$OUT"
done
assert_eq "global file unchanged" 'ACTIVE_CYCLE="c"' "$(cat "$TEST_DIR/.craft/.global-state")"
assert_eq "cycle file unchanged" 'CYCLE_STATUS="active"' "$(cat "$TEST_DIR/.craft/cycles/1-c/.state")"
rm -rf "$TEST_DIR"
echo ""

begin_test "no fresh state file carries the removed keys"
TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft/cycles/1-c"
bash "$GLOBAL" ACTIVE_CYCLE "1-c" "$TEST_DIR" >/dev/null
bash "$CYCLE" "$TEST_DIR/.craft/cycles/1-c" CYCLE_STATUS "active" >/dev/null
assert_eq "global file" "" "$(grep -E '^(CURRENT_STORY|CURRENT_CHUNK|TOTAL_CHUNKS)=' "$TEST_DIR/.craft/.global-state" || true)"
assert_eq "cycle file" "" "$(grep -E '^(CURRENT_STORY|CURRENT_CHUNK|TOTAL_CHUNKS)=' "$TEST_DIR/.craft/cycles/1-c/.state" || true)"
for T in "$SCRIPTS_DIR/../../templates/cycle-state" "$SCRIPTS_DIR/../../templates/craft/.global-state"; do
  assert_eq "template $(basename "$T")" "" "$(grep -E '^(CURRENT_STORY|CURRENT_CHUNK|TOTAL_CHUNKS)=' "$T" || true)"
done
rm -rf "$TEST_DIR"
echo ""

finish_tests

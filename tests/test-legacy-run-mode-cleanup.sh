#!/bin/bash
# test-legacy-run-mode-cleanup.sh - TEMPORARY, REMOVE ON 2027-03-11.
# Delete this file together with the "TEMPORARY legacy run mode cleanup" block
# in hooks/scripts/update-global-state.sh. Nothing else depends on either.
#
# Older craft kept a RUN_MODE line in .craft/.global-state. Nothing reads it now.
# Setting any state key must drop that line and change nothing else, and no
# fresh .global-state may carry the key.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/minimal.sh"

UPDATE_GLOBAL_STATE_SCRIPT="$SCRIPTS_DIR/update-global-state.sh"
SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-legacy-run-mode-cleanup.sh ==="
echo ""

begin_test "setting any key drops a leftover RUN_MODE line and leaves every other line byte for byte"

TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft"
printf 'ACTIVE_CYCLE="c"\nRUN_MODE="autonomous"\nPLANNING_CYCLE="p"\nLAST_ACTIVITY=""\n' > "$TEST_DIR/.craft/.global-state"

bash "$UPDATE_GLOBAL_STATE_SCRIPT" LAST_ACTIVITY NOW "$TEST_DIR"

assert_file_not_contains "the RUN_MODE line is gone" "RUN_MODE" "$TEST_DIR/.craft/.global-state"
assert_eq "the other lines are unchanged" 'ACTIVE_CYCLE="c"
PLANNING_CYCLE="p"' "$(grep -v '^LAST_ACTIVITY=' "$TEST_DIR/.craft/.global-state")"
assert_eq "the key set is the only other change" "1" "$(grep -c '^LAST_ACTIVITY="20' "$TEST_DIR/.craft/.global-state")"
assert_file_not_exists "no backup file left" "$TEST_DIR/.craft/.global-state.bak"

rm -rf "$TEST_DIR"
echo ""

begin_test "setting a key on a .global-state with no RUN_MODE line changes only that key"

TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft"
printf 'ACTIVE_CYCLE="c"\nPLANNING_CYCLE="s"\nLAST_ACTIVITY=""\n' > "$TEST_DIR/.craft/.global-state"

bash "$UPDATE_GLOBAL_STATE_SCRIPT" PLANNING_CYCLE "t" "$TEST_DIR"

assert_eq "only the key changed" 'ACTIVE_CYCLE="c"
PLANNING_CYCLE="t"
LAST_ACTIVITY=""' "$(cat "$TEST_DIR/.craft/.global-state")"

rm -rf "$TEST_DIR"
echo ""

begin_test "a fresh .global-state from update-global-state.sh has no RUN_MODE line"

TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft"

bash "$UPDATE_GLOBAL_STATE_SCRIPT" ACTIVE_CYCLE "c" "$TEST_DIR"

assert_file_exists "the file was created" "$TEST_DIR/.craft/.global-state"
assert_file_not_contains "no RUN_MODE line" "RUN_MODE" "$TEST_DIR/.craft/.global-state"

rm -rf "$TEST_DIR"
echo ""

begin_test "a fresh .global-state from session-start.sh has no RUN_MODE line"

TEST_DIR=$(create_minimal_craft)
rm -f "$TEST_DIR/.craft/.global-state"
printf "# Project\n" > "$TEST_DIR/.craft/project.md"
ENV_FILE=$(mktemp)
set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
set -e
rm -f "$ENV_FILE"

assert_file_exists "the file was created" "$TEST_DIR/.craft/.global-state"
assert_file_not_contains "no RUN_MODE line" "RUN_MODE" "$TEST_DIR/.craft/.global-state"

cleanup_test_dir
echo ""

finish_tests

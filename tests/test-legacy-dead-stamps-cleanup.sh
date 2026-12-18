#!/bin/bash
# test-legacy-dead-stamps-cleanup.sh - TEMPORARY, REMOVE ON 2027-03-17.
# Delete this file together with the two "TEMPORARY legacy dead stamps cleanup"
# blocks in hooks/scripts/update-global-state.sh and hooks/scripts/session-start.sh.
# Nothing else depends on any of them.
#
# Craft 3.1.0 and earlier stamped LAST_ACTIVITY and HARNESS_CHECKED into
# .global-state (and kept the workflow pointer CURRENT_WORKFLOW_SESSION there),
# and TOUCHED_FILES, LAST_CHECKPOINT and LAST_VALIDATION into each
# cycle's .state. Nothing reads any of them. Setting any global key drops the two
# global lines; a session start drops the three cycle lines. Every other line,
# comments included, stays byte for byte.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/minimal.sh"

GLOBAL="$SCRIPTS_DIR/update-global-state.sh"
SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-legacy-dead-stamps-cleanup.sh ==="
echo ""

start_session() {
  local env_file
  env_file=$(mktemp)
  set +e
  (cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$env_file" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
  SESSION_EXIT=$?
  set -e
  rm -f "$env_file"
}

begin_test "setting any global key drops LAST_ACTIVITY and HARNESS_CHECKED and keeps every other line"
TEST_DIR=$(make_tmp)
mkdir -p "$TEST_DIR/.craft"
printf '# Craft Global State\n# a comment\n\nACTIVE_CYCLE="c"\nHARNESS_CHECKED="true"\nPLANNING_CYCLE=""\nLAST_ACTIVITY="2026-01-01T00:00:00Z"\nDEFAULT_MODE="creative"\n' > "$TEST_DIR/.craft/.global-state"
bash "$GLOBAL" PLANNING_CYCLE "p" "$TEST_DIR"
assert_eq "only the two stamps went and the key changed" '# Craft Global State
# a comment

ACTIVE_CYCLE="c"
PLANNING_CYCLE="p"
DEFAULT_MODE="creative"' "$(cat "$TEST_DIR/.craft/.global-state")"
assert_file_not_exists "no backup file left" "$TEST_DIR/.craft/.global-state.bak"
rm_tmp "$TEST_DIR"
echo ""

begin_test "setting any global key drops the old shared workflow pointer, set or empty"
TEST_DIR=$(make_tmp)
mkdir -p "$TEST_DIR/.craft"
printf 'ACTIVE_CYCLE="c"\nCURRENT_WORKFLOW_SESSION="/x/.craft/workflows/w/sessions/s"\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
bash "$GLOBAL" PLANNING_CYCLE "p" "$TEST_DIR"
assert_eq "a set pointer goes" 'ACTIVE_CYCLE="c"
PLANNING_CYCLE="p"' "$(cat "$TEST_DIR/.craft/.global-state")"
printf 'ACTIVE_CYCLE="c"\nCURRENT_WORKFLOW_SESSION=""\n' > "$TEST_DIR/.craft/.global-state"
bash "$GLOBAL" ACTIVE_CYCLE "d" "$TEST_DIR"
assert_eq "an empty one goes too" 'ACTIVE_CYCLE="d"' "$(cat "$TEST_DIR/.craft/.global-state")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a comment-only .global-state keeps its comments"
TEST_DIR=$(make_tmp)
mkdir -p "$TEST_DIR/.craft"
printf '# Craft Global State\n# a comment\nLAST_ACTIVITY=""\n' > "$TEST_DIR/.craft/.global-state"
bash "$GLOBAL" PLANNING_CYCLE "p" "$TEST_DIR"
assert_eq "the comments stay and the key is added" '# Craft Global State
# a comment
PLANNING_CYCLE="p"' "$(cat "$TEST_DIR/.craft/.global-state")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "no fresh state file or template carries the stamps"
TEST_DIR=$(make_tmp)
mkdir -p "$TEST_DIR/.craft/cycles/1-c"
bash "$GLOBAL" ACTIVE_CYCLE "1-c" "$TEST_DIR" >/dev/null
bash "$SCRIPTS_DIR/update-cycle-state.sh" "$TEST_DIR/.craft/cycles/1-c" CYCLE_STATUS "active" >/dev/null
assert_eq "global file" "" "$(grep -E '^(LAST_ACTIVITY|HARNESS_CHECKED)=' "$TEST_DIR/.craft/.global-state" || true)"
assert_eq "cycle file" "" "$(grep -E '^(TOUCHED_FILES|LAST_CHECKPOINT|LAST_VALIDATION)=' "$TEST_DIR/.craft/cycles/1-c/.state" || true)"
for T in "$SCRIPTS_DIR/../../templates/cycle-state" "$SCRIPTS_DIR/../../templates/craft/.global-state"; do
  assert_eq "template $(basename "$T")" "" "$(grep -E '^(LAST_ACTIVITY|HARNESS_CHECKED|LAST_VALIDATION)=' "$T" || true)"
done
rm_tmp "$TEST_DIR"
echo ""

begin_test "a fresh .global-state from session-start.sh carries no stamp"
TEST_DIR=$(create_minimal_craft)
rm -f "$TEST_DIR/.craft/.global-state"
printf "# Project\n" > "$TEST_DIR/.craft/project.md"
start_session
assert_file_exists "the file was created" "$TEST_DIR/.craft/.global-state"
assert_eq "no stamp line" "" "$(grep -E '^(LAST_ACTIVITY|HARNESS_CHECKED)=' "$TEST_DIR/.craft/.global-state" || true)"
cleanup_test_dir
echo ""

begin_test "a session start drops the three cycle stamps from every cycle's .state and keeps every other line"
TEST_DIR=$(create_minimal_craft)
mkdir -p "$TEST_DIR/.craft/cycles/1-a" "$TEST_DIR/.craft/cycles/2-b" "$TEST_DIR/.craft/cycles/3-c"
printf '# Cycle State\nCYCLE_NAME="a"\nCYCLE_STATUS="active"\nTOUCHED_FILES="/x/one.ts,/x/two.ts"\nLAST_CHECKPOINT="t"\nLAST_VALIDATION=""\n' > "$TEST_DIR/.craft/cycles/1-a/.state"
printf 'LAST_VALIDATION="t"\n' > "$TEST_DIR/.craft/cycles/2-b/.state"
printf '# Cycle State\nCYCLE_NAME="c"\nCYCLE_STATUS="planning"\n' > "$TEST_DIR/.craft/cycles/3-c/.state"
touch -t 202601010000 "$TEST_DIR/.craft/cycles/3-c/.state"
C_BEFORE=$(ls -l "$TEST_DIR/.craft/cycles/3-c/.state")
start_session
assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_eq "cycle a keeps only its other lines" '# Cycle State
CYCLE_NAME="a"
CYCLE_STATUS="active"' "$(cat "$TEST_DIR/.craft/cycles/1-a/.state")"
assert_eq "a file that held only stamps is left empty" "" "$(cat "$TEST_DIR/.craft/cycles/2-b/.state")"
assert_eq "a file with no stamp is not rewritten" "$C_BEFORE" "$(ls -l "$TEST_DIR/.craft/cycles/3-c/.state")"
assert_eq "no working file left" "" "$(find "$TEST_DIR/.craft/cycles" -type f ! -name .state)"
cleanup_test_dir
echo ""

finish_tests

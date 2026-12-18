#!/bin/bash
# test-legacy-dead-stamps-cleanup.sh - TEMPORARY, REMOVE ON 2027-03-17.
# Delete this file together with the "TEMPORARY legacy dead stamps cleanup"
# block in hooks/scripts/session-start.sh. Nothing else depends on either.
#
# Craft 3.1.0 and earlier stamped LAST_ACTIVITY and HARNESS_CHECKED into
# .global-state (and kept the workflow pointer CURRENT_WORKFLOW_SESSION there),
# and TOUCHED_FILES, LAST_CHECKPOINT and LAST_VALIDATION into each
# cycle's .state. Nothing reads any of them. A session start drops the three
# cycle lines, every other line, comments included, staying byte for byte; the
# .global-state lines are test-legacy-global-state-keys.sh's.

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

begin_test "no fresh state file or template carries the stamps"
TEST_DIR=$(make_tmp)
mkdir -p "$TEST_DIR/.craft/cycles/1-c"
bash "$GLOBAL" PLANNING_CYCLE "1-c" "$TEST_DIR" >/dev/null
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
assert_eq "none in .craft/.session either" "" "$(find "$TEST_DIR/.craft/.session" -type f ! -name .gitignore 2>/dev/null)"
cleanup_test_dir
echo ""

finish_tests

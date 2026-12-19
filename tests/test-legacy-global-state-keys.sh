#!/bin/bash
# test-legacy-global-state-keys.sh - TEMPORARY, REMOVE ON 2027-03-18.
# Delete this file together with the "TEMPORARY legacy global state keys" block
# in hooks/scripts/session-start.sh. Nothing else depends on either.
#
# Craft 3.0.0 kept ACTIVE_CYCLE, PLANNING_CYCLE, CURRENT_STORY, LAST_ACTIVITY,
# HARNESS_CHECKED and CURRENT_WORKFLOW_SESSION in .global-state, shared by every
# session.
# Nothing reads them now, so a session start drops them. Every other line,
# comments included, stays byte for byte, and a file holding none of them is
# never rewritten.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-legacy-global-state-keys.sh ==="
echo ""

# project - a set-up project with one active cycle; sets TEST_DIR
project() {
  TEST_DIR=$(make_tmp)
  mkdir -p "$TEST_DIR/.craft/cycles/1-c/stories" "$TEST_DIR/.craft/cycles/2-d/stories"
  printf -- '---\nname: p\n---\n' > "$TEST_DIR/.craft/project.md"
  printf 'title: "Cycle C"\nstatus: active\nupdated: 2026-06-01\n' > "$TEST_DIR/.craft/cycles/1-c/cycle.yaml"
  printf 'title: "Cycle D"\nstatus: planning\nupdated: 2026-07-01\n' > "$TEST_DIR/.craft/cycles/2-d/cycle.yaml"
}

# start - a session start in TEST_DIR; sets RESULT and SESSION_EXIT
start() {
  local env_file
  env_file=$(mktemp)
  SESSION_EXIT=0
  RESULT=$(cd "$TEST_DIR" && env -u PROJECT_ROOT -u CRAFT_PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID \
    CLAUDE_ENV_FILE="$env_file" bash "$SESSION_SCRIPT" </dev/null 2>/dev/null) || SESSION_EXIT=$?
  rm -f "$env_file"
}

begin_test "each of the six keys is dropped, and every other line stays"
project
printf '# Craft Global State\n# a comment\n\nACTIVE_CYCLE="2-d"\nCURRENT_STORY="s"\nPLANNING_CYCLE=""\nLAST_ACTIVITY="2026-01-01T00:00:00Z"\nHARNESS_CHECKED="true"\nCURRENT_WORKFLOW_SESSION="/x"\nDEFAULT_MODE="creative"\nBACKLOG_COUNT=3\n' > "$TEST_DIR/.craft/.global-state"
start
assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_eq "only the six lines went" '# Craft Global State
# a comment

DEFAULT_MODE="creative"
BACKLOG_COUNT=3' "$(cat "$TEST_DIR/.craft/.global-state")"
assert_eq "no working file left beside it" "" "$(find "$TEST_DIR/.craft" -maxdepth 1 -name '.global-state.*')"
assert_eq "none in .craft/.session either" "" "$(find "$TEST_DIR/.craft/.session" -type f ! -name .gitignore 2>/dev/null)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a file with none of them is not rewritten"
project
printf '# Craft Global State\nDEFAULT_MODE="creative"\nBACKLOG_COUNT=3\n' > "$TEST_DIR/.craft/.global-state"
touch -t 202601010000 "$TEST_DIR/.craft/.global-state"
BEFORE=$(ls -l "$TEST_DIR/.craft/.global-state")
start
assert_eq "byte-identical, mtime included" "$BEFORE" "$(ls -l "$TEST_DIR/.craft/.global-state")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a comment-only file keeps its comments"
project
printf '# Craft Global State\n# a comment\nLAST_ACTIVITY=""\n' > "$TEST_DIR/.craft/.global-state"
start
assert_eq "the comments stay" '# Craft Global State
# a comment' "$(cat "$TEST_DIR/.craft/.global-state")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a stale ACTIVE_CYCLE never reaches the summary line"
project
printf 'ACTIVE_CYCLE="2-d"\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
start
SUMMARY=$(printf '%s\n' "$RESULT" | grep '^Craft: ' || true)
assert_contains_literal "the open cycle is the active one" "Open cycles: 1, newest Cycle C" "$SUMMARY"
assert_not_contains "the stale value is not named" "Cycle D" "$SUMMARY"
assert_eq "and it is gone from the file" "" "$(grep '^ACTIVE_CYCLE=' "$TEST_DIR/.craft/.global-state" || true)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a stale PLANNING_CYCLE never reaches the next prompt's line"
project
printf 'PLANNING_CYCLE="2-d"\n' > "$TEST_DIR/.craft/.global-state"
start
assert_eq "it is gone from the file" "" "$(grep '^PLANNING_CYCLE=' "$TEST_DIR/.craft/.global-state" || true)"
LINE=$(cd "$TEST_DIR" && env -u PROJECT_ROOT -u CRAFT_PROJECT_ROOT bash "$SCRIPTS_DIR/inject-craft-context.sh" <<< '{"session_id":"sessX"}' 2>/dev/null | head -1)
assert_eq "the prompt line names no cycle being planned" "[Craft:No story in progress]" "$LINE"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a fresh .global-state from a session start holds none of them"
project
start
assert_file_exists "the file was created" "$TEST_DIR/.craft/.global-state"
assert_eq "none of the six" "" "$(grep -E '^(ACTIVE_CYCLE|PLANNING_CYCLE|CURRENT_STORY|LAST_ACTIVITY|HARNESS_CHECKED|CURRENT_WORKFLOW_SESSION)=' "$TEST_DIR/.craft/.global-state" || true)"
rm_tmp "$TEST_DIR"
echo ""

finish_tests "test-legacy-global-state-keys"

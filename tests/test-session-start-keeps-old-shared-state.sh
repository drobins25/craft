#!/bin/bash
# test-session-start-keeps-old-shared-state.sh
#
# Craft 3.0 kept the current cycle and story, the cycle being planned and some
# timestamps as lines in .craft/.global-state, and a .state file in each cycle.
# Nothing in 3.1 reads them, but a terminal still running 3.0 in the same project
# does, so a session start leaves them exactly as they are. The one step it keeps
# is moving a stopped-build mark onto its story, which tests/test-legacy-build-stopped-carry.sh covers.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-session-start-keeps-old-shared-state.sh ==="
echo ""

# project - a set-up project with an active cycle holding an active story and a
# planning cycle holding none; sets TEST_DIR
project() {
  TEST_DIR=$(make_tmp)
  mkdir -p "$TEST_DIR/.craft/cycles/1-c/stories" "$TEST_DIR/.craft/cycles/2-d/stories"
  printf -- '---\nname: p\n---\n' > "$TEST_DIR/.craft/project.md"
  printf 'title: "Cycle C"\nstatus: active\nupdated: 2026-06-01\n' > "$TEST_DIR/.craft/cycles/1-c/cycle.yaml"
  printf 'title: "Cycle D"\nstatus: planning\nupdated: 2026-07-01\n' > "$TEST_DIR/.craft/cycles/2-d/cycle.yaml"
  printf -- '---\ntitle: "S"\nstatus: active\n---\nbody\n' > "$TEST_DIR/.craft/cycles/1-c/stories/s.md"
}

# start - a session start in TEST_DIR; sets SESSION_EXIT
start() {
  SESSION_EXIT=0
  (cd "$TEST_DIR" && env -u PROJECT_ROOT -u CRAFT_PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID -u CLAUDE_ENV_FILE \
    bash "$SESSION_SCRIPT" </dev/null >/dev/null 2>&1) || SESSION_EXIT=$?
}

begin_test "the old cycle keys in .global-state stay, byte for byte"
project
printf '# Craft Global State\n# a comment\n\nACTIVE_CYCLE="2-d"\nCURRENT_STORY="s"\nPLANNING_CYCLE="2-d"\nLAST_ACTIVITY="2026-01-01T00:00:00Z"\nHARNESS_CHECKED="true"\nCURRENT_WORKFLOW_SESSION="/x"\nDEFAULT_MODE="creative"\n' > "$TEST_DIR/.craft/.global-state"
cp "$TEST_DIR/.craft/.global-state" "$TEST_DIR/gs.before"
start
assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_eq "the file is unchanged" "same" "$(cmp -s "$TEST_DIR/.craft/.global-state" "$TEST_DIR/gs.before" && echo same || echo differs)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a cycle's .state stays, whether or not a story there is active"
project
printf '# Cycle State\nCYCLE_NAME="c"\nCYCLE_STATUS="active"\n' > "$TEST_DIR/.craft/cycles/1-c/.state"
printf '# Cycle State\nCYCLE_NAME="d"\n' > "$TEST_DIR/.craft/cycles/2-d/.state"
cp "$TEST_DIR/.craft/cycles/1-c/.state" "$TEST_DIR/c.before"
cp "$TEST_DIR/.craft/cycles/2-d/.state" "$TEST_DIR/d.before"
start
assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_eq "the one with an active story is unchanged" "same" "$(cmp -s "$TEST_DIR/.craft/cycles/1-c/.state" "$TEST_DIR/c.before" && echo same || echo differs)"
assert_eq "the one with none is unchanged" "same" "$(cmp -s "$TEST_DIR/.craft/cycles/2-d/.state" "$TEST_DIR/d.before" && echo same || echo differs)"
sed -i.bak 's/^status: active/status: complete/' "$TEST_DIR/.craft/cycles/1-c/stories/s.md" && rm -f "$TEST_DIR/.craft/cycles/1-c/stories/s.md.bak"
start
assert_file_exists "still there once its story is complete" "$TEST_DIR/.craft/cycles/1-c/.state"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a .state holding a stop for a complete story keeps the file; only the stop line goes"
project
sed -i.bak 's/^status: active/status: complete/' "$TEST_DIR/.craft/cycles/1-c/stories/s.md" && rm -f "$TEST_DIR/.craft/cycles/1-c/stories/s.md.bak"
printf '# Cycle State\nCYCLE_STATUS="active"\nBUILD_STOPPED="s"\n' > "$TEST_DIR/.craft/cycles/1-c/.state"
start
assert_eq "the file stays with its other lines" '# Cycle State
CYCLE_STATUS="active"' "$(cat "$TEST_DIR/.craft/cycles/1-c/.state" 2>/dev/null || echo MISSING)"
rm_tmp "$TEST_DIR"
echo ""

finish_tests "test-session-start-keeps-old-shared-state"

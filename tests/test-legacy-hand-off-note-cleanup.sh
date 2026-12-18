#!/bin/bash
# test-legacy-hand-off-note-cleanup.sh - TEMPORARY, REMOVE ON 2027-03-18.
# Delete this file together with the "TEMPORARY legacy hand-off note cleanup"
# block in hooks/scripts/session-start.sh. Nothing else depends on either.
#
# Craft 3.1.0 and earlier wrote a hand-off note, .craft/.continuation. A session
# interrupted mid-hand-off when Craft was updated leaves one behind. A session
# start removes it and nothing else.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/minimal.sh"

SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-legacy-hand-off-note-cleanup.sh ==="
echo ""

begin_test "a session start removes an old hand-off note and leaves the files beside it"

TEST_DIR=$(create_minimal_craft)
printf 'ACTION: Continue\nSKILL: craft:workflow-run\n' > "$TEST_DIR/.craft/.continuation"
printf 'kept\n' > "$TEST_DIR/.craft/.full-run.s"
ENV_FILE=$(mktemp)
set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
SESSION_EXIT=$?
set -e
rm -f "$ENV_FILE"

assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_file_not_exists "the old hand-off note is gone" "$TEST_DIR/.craft/.continuation"
assert_eq "the full-run record beside it stays" "kept" "$(cat "$TEST_DIR/.craft/.full-run.s")"

cleanup_test_dir
echo ""

finish_tests

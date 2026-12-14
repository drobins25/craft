#!/bin/bash
# test-legacy-list-files-cleanup.sh - TEMPORARY, REMOVE ON 2027-03-14.
# Delete this file together with the "TEMPORARY legacy list files cleanup" block
# in hooks/scripts/session-start.sh. Nothing else depends on either.
#
# Craft 3.0.0 and earlier wrote .craft/.commit-manifest and .craft/.chunk-not-done.txt.
# A build that was mid-chunk or mid-commit when Craft was updated leaves one
# behind. A session start removes both and nothing else.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/minimal.sh"

SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-legacy-list-files-cleanup.sh ==="
echo ""

begin_test "a session start removes both old list files and leaves the files beside them"

TEST_DIR=$(create_minimal_craft)
printf 'story: s\nsrc/a.txt\n' > "$TEST_DIR/.craft/.commit-manifest"
printf 'story: s\nchunk: 1\n' > "$TEST_DIR/.craft/.chunk-not-done.txt"
printf 'kept\n' > "$TEST_DIR/.craft/.full-run.s"
ENV_FILE=$(mktemp)
set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
SESSION_EXIT=$?
set -e
rm -f "$ENV_FILE"

assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_file_not_exists "the old commit list is gone" "$TEST_DIR/.craft/.commit-manifest"
assert_file_not_exists "the old open-box list is gone" "$TEST_DIR/.craft/.chunk-not-done.txt"
assert_eq "the full-run record beside them stays" "kept" "$(cat "$TEST_DIR/.craft/.full-run.s")"

cleanup_test_dir
echo ""

finish_tests

#!/bin/bash
# test-cards-read-open-cycles.sh - the cards that offer a cycle read it from the
# open-cycles script. A cross-file pin only: each prompt names the script by its
# plugin path, so a rename of open-cycles.sh breaks here, not in a user's session.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

CMD="$PLUGIN_ROOT/commands"
SCRIPT_REF='${CLAUDE_PLUGIN_ROOT}/hooks/scripts/open-cycles.sh'

echo "=== test-cards-read-open-cycles.sh ==="
echo ""

begin_test "the open-cycles script exists where the cards name it"
assert_file_exists "open-cycles.sh" "$PLUGIN_ROOT/hooks/scripts/open-cycles.sh"
echo ""

begin_test "story-new names the open-cycles script"
assert_file_contains "story-new" "$SCRIPT_REF" "$CMD/craft-story-new.md"
echo ""

begin_test "cycle-assign points at story-new's Step 12 for the list"
assert_file_contains "cycle-assign" "story-new's Step 12" "$CMD/craft-cycle-assign.md"
assert_file_contains "story-new has that step" '### Step 12: Place Story' "$CMD/craft-story-new.md"
echo ""

begin_test "cycle-complete points at story-new's Step 12 for the list"
assert_file_contains "cycle-complete" "story-new's Step 12" "$CMD/craft-cycle-complete.md"
echo ""

begin_test "story-archive names the open-cycles script"
assert_file_contains "story-archive" "$SCRIPT_REF" "$CMD/craft-story-archive.md"
echo ""

finish_tests "test-cards-read-open-cycles"

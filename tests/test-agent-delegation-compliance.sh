#!/bin/bash
# test-agent-delegation-compliance.sh — Verify the resume path delegates to the implementer agent
#
# craft-story-implement.md's Resume steps must route through the implementer
# agent - not implement directly.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

STORY_IMPLEMENT="$PLUGIN_ROOT/commands/craft-story-implement.md"

# --- Tests ---

echo "=== test-agent-delegation-compliance.sh ==="
echo ""

# story-implement's Resume steps must reach the implementer agent
begin_test "story-implement Resume routes through the implementer agent"

# Resume runs from "**Resume** an active story" to the "## Each chunk" heading and hands
# the chunk to Each chunk; Each chunk runs to the next "## " heading and launches the agent.
RESUME_SECTION=$(sed -n '/^\*\*Resume\*\* an active story/,/^## Each chunk/p' "$STORY_IMPLEMENT")
EACH_CHUNK_SECTION=$(sed -n '/^## Each chunk/,/^## [^E]/p' "$STORY_IMPLEMENT")

assert_contains_literal \
  "Resume hands the chunk to Each chunk, step 1 included" \
  'Go to Each chunk at N, step 1 included.' \
  "$RESUME_SECTION"

assert_contains_literal \
  "Each chunk launches craft:implementer" \
  'subagent_type: "craft:implementer"' \
  "$EACH_CHUNK_SECTION"

echo ""

# --- Summary ---
finish_tests

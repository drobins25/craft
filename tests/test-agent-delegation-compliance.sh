#!/bin/bash
# test-agent-delegation-compliance.sh — Verify resume paths delegate to implementer agent
#
# Both craft-story-continue.md and craft-story-implement.md's Resume steps
# must route through the implementer agent - not implement directly.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

STORY_CONTINUE="$PLUGIN_ROOT/commands/craft-story-continue.md"
STORY_IMPLEMENT="$PLUGIN_ROOT/commands/craft-story-implement.md"

# --- Tests ---

echo "=== test-agent-delegation-compliance.sh ==="
echo ""

# Test 1: story-continue must hand off to story-implement (not implement directly)
begin_test "story-continue hands off to craft:story-implement"

assert_file_contains \
  "story-continue references craft:story-implement" \
  "craft:story-implement" \
  "$STORY_CONTINUE"

echo ""

# Test 2: story-implement's Resume steps must reach the implementer agent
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

# Test 3: story-continue must NOT contain "Continue chunk" self-implementation language
begin_test "story-continue does not contain self-implementation language"

assert_file_not_contains \
  "story-continue should not say 'Continue chunk' (implies self-implementation)" \
  "Continue chunk" \
  "$STORY_CONTINUE"

echo ""

# --- Summary ---
finish_tests

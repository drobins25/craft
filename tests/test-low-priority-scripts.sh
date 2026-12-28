#!/bin/bash
# test-low-priority-scripts.sh — Happy-path tests for LOW priority scripts
# Batched: setup-craft, generate-project-md,
#          track-usage, self-critique, check-polish
#
# SAFETY: Script invocations use (cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && ...)
# to prevent find-workshop.sh from escaping the temp dir.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/minimal.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

# --- Tests ---

echo "=== test-low-priority-scripts.sh ==="
echo ""

# Test 3: setup-craft — creates directory structure
begin_test "setup-craft — creates .craft/ structure"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$SCRIPTS_DIR/setup-craft.sh" "ui" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_dir_exists ".craft/backlog created" "$TEST_DIR/.craft/backlog"
assert_dir_exists ".craft/cycles created" "$TEST_DIR/.craft/cycles"
assert_dir_exists ".craft/design created" "$TEST_DIR/.craft/design"
assert_file_exists ".global-state created" "$TEST_DIR/.craft/.global-state"
# Setup never creates tokens.yaml - the init flow's Phase 5 is the file's only creator
assert_file_not_exists "no tokens.yaml on UI setup" "$TEST_DIR/.craft/design/tokens.yaml"

rm -rf "$TEST_DIR"

# Same guarantee with SKIP_TOKENS=1 in the environment - the var is inert now
TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && SKIP_TOKENS=1 CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$SCRIPTS_DIR/setup-craft.sh" "ui" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 with SKIP_TOKENS=1" "0" "$EXIT_CODE"
assert_file_not_exists "no tokens.yaml with SKIP_TOKENS=1 (env var inert)" "$TEST_DIR/.craft/design/tokens.yaml"

rm -rf "$TEST_DIR"
echo ""

# Test 4: setup-craft CLI — creates CLI-specific structure
begin_test "setup-craft CLI — creates CLI structure"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$SCRIPTS_DIR/setup-craft.sh" "cli" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_dir_exists ".craft/ created" "$TEST_DIR/.craft"
# CLI projects don't get inspiration directory
assert_dir_not_exists "no inspiration for CLI" "$TEST_DIR/.craft/inspiration"
# Setup never creates tokens.yaml on the CLI branch either - Phase 5 owns the file
assert_file_not_exists "no tokens.yaml on CLI setup" "$TEST_DIR/.craft/design/tokens.yaml"

rm -rf "$TEST_DIR"
echo ""

# Test 4b: setup-craft CLI — preserves existing tokens.yaml
begin_test "setup-craft CLI — preserves existing tokens.yaml"

TEST_DIR=$(mktemp -d)

# Seed a pre-existing tokens.yaml (e.g. mockup-born) with a sentinel value
mkdir -p "$TEST_DIR/.craft/design"
SENTINEL="colors:
  primary: \"#C0FFEE\"  # Locked: 2026-07-10 - from mockup sentinel-test"
echo "$SENTINEL" > "$TEST_DIR/.craft/design/tokens.yaml"

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$SCRIPTS_DIR/setup-craft.sh" "cli" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains_literal "sentinel value preserved" "#C0FFEE" "$(cat "$TEST_DIR/.craft/design/tokens.yaml")"
assert_contains_literal "provenance comment preserved" "from mockup sentinel-test" "$(cat "$TEST_DIR/.craft/design/tokens.yaml")"

rm -rf "$TEST_DIR"
echo ""

# Test 4c: setup-craft run again — keeps saved files, creates only what is missing
begin_test "setup-craft run again — keeps saved files"

TEST_DIR=$(mktemp -d)
run_setup() {
  (cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$SCRIPTS_DIR/setup-craft.sh" "$1" >/dev/null 2>&1)
}

SAVED_FILES="quality.yaml .global-state design/components.md design/locked.md design/animations.md design/schemas.md inspiration/sites.md inspiration/patterns.md"

run_setup "ui"
# design/schemas.md is the CLI type's file, so it is seeded by hand here
for f in $SAVED_FILES; do
  echo "MY SAVED EDIT" >> "$TEST_DIR/.craft/$f"
done

for type in ui cli; do
  run_setup "$type"
  for f in $SAVED_FILES; do
    assert_file_contains "$f kept after a second $type run" "MY SAVED EDIT" "$TEST_DIR/.craft/$f"
  done
done

# An emptied file is still the user's; a missing one is created
: > "$TEST_DIR/.craft/design/locked.md"
rm "$TEST_DIR/.craft/design/components.md"
run_setup "ui"
assert_eq "emptied file stays empty" "" "$(cat "$TEST_DIR/.craft/design/locked.md")"
assert_file_exists "missing file is created again" "$TEST_DIR/.craft/design/components.md"

rm -rf "$TEST_DIR"
echo ""

# Test 6: generate-project-md — creates project.md
begin_test "generate-project-md — creates .craft/project.md"

TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft"

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" PROJECT_NAME="TestApp" bash "$SCRIPTS_DIR/generate-project-md.sh" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_file_exists "project.md created" "$TEST_DIR/.craft/project.md"
if [ -f "$TEST_DIR/.craft/project.md" ]; then
  assert_file_contains "has project name" "TestApp" "$TEST_DIR/.craft/project.md"
fi

rm -rf "$TEST_DIR"
echo ""

# Test 7: track-usage — the event holds the numbers; no .usage log
begin_test "track-usage — writes no .usage folder; the event holds tokens, tools and duration"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"

set +e
RESULT=$(bash "$SCRIPTS_DIR/track-usage.sh" "$STORY_FILE" "1" "implementer" "5000" "12" "30000" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"

assert_file_not_exists "no .usage folder" "$TEST_DIR/.craft/cycles/1-test-cycle/.usage"
EVENT=$(grep '"usage_recorded"' "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-test-story.jsonl" 2>/dev/null || true)
assert_contains "the event names the chunk" '"chunk":"1"' "$EVENT"
assert_contains "the event names the agent" '"agent":"implementer"' "$EVENT"
assert_contains "the event holds the tokens" '"tokens":"5000"' "$EVENT"
assert_contains "the event holds the tool uses" '"tools":"12"' "$EVENT"
assert_contains "the event holds the duration" '"duration":"30000"' "$EVENT"

cleanup_test_dir
echo ""

begin_test "track-usage — writes the usage_recorded event in a cycle with no .state"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
rm -f "$TEST_DIR/.craft/cycles/1-test-cycle/.state"

set +e
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$SCRIPTS_DIR/track-usage.sh" "$STORY_FILE" "1" "implementer" "5000" "12" "30000" >/dev/null 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
EVENT=$(grep '"usage_recorded"' "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-test-story.jsonl" 2>/dev/null || true)
assert_contains "the event names chunk 1" '"chunk":"1"' "$EVENT"
assert_file_not_exists "no .state is made" "$TEST_DIR/.craft/cycles/1-test-cycle/.state"

cleanup_test_dir
echo ""

# Test 8: track-usage — no args exits 1
begin_test "track-usage — no args exits 1"

set +e
RESULT=$(bash "$SCRIPTS_DIR/track-usage.sh" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 with no args" "1" "$EXIT_CODE"
echo ""

# Test 9: self-critique — outputs report
begin_test "self-critique — outputs report"

TEST_DIR=$(create_minimal_craft)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$SCRIPTS_DIR/self-critique.sh" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "has report header" "SELF-CRITIQUE" "$RESULT"
assert_contains "has review questions" "Review Questions" "$RESULT"

cleanup_test_dir
echo ""

# Test 10: check-polish — outputs report (exits 0 even with warnings)
begin_test "check-polish — outputs report"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$SCRIPTS_DIR/check-polish.sh" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "has polish header" "POLISH" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# --- Summary ---
finish_tests

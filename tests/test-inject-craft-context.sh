#!/bin/bash
# test-inject-craft-context.sh — Tests for inject-craft-context.sh
# Validates UserPromptSubmit hook: context string generation

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-cycle.sh"

INJECT_CONTEXT_SCRIPT="$SCRIPTS_DIR/inject-craft-context.sh"

# --- Tests ---

echo "=== test-inject-craft-context.sh ==="
echo ""

# Test 3: No .craft/ — exits 0, emits the cold-start index (not silence)
begin_test "No .craft/ — exits 0, emits the cold-start index"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && unset PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "cold index header" "v1|craft-cold-start-index" "$RESULT"
assert_not_contains "no full orchestration index" "v1|craft-orchestration-index" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 6: Always exits 0
begin_test "Always exits 0"

TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft"
# Broken state — no .global-state

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 even with broken state" "0" "$EXIT_CODE"

rm -rf "$TEST_DIR"
echo ""

# Test 7: Orchestration index — present when .craft/ exists
begin_test "Orchestration index — present when .craft/ exists"

TEST_DIR=$(create_craft_with_cycle "idx-cycle" "Index Cycle" "1")

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-idx-cycle"
CURRENT_STORY=""
PLANNING_CYCLE=""
EOF

echo 'title: "Index Cycle"' > "$TEST_DIR/.craft/cycles/1-idx-cycle/cycle.yaml"

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
set -e

assert_contains "has routing section" "=ROUTING" "$RESULT"
assert_contains "has rules section" "=RULES" "$RESULT"
assert_contains "has chains section" "=CHAINS" "$RESULT"
assert_contains "has version line" "v1|craft-orchestration-index" "$RESULT"
assert_contains "states the resolved plugin root" "Craft plugin root:" "$RESULT"
assert_contains "carries the failed-Read stop-rule" "File does not exist" "$RESULT"

cleanup_test_dir
echo ""

# Test 8: Full orchestration index — absent when no .craft/ (cold index instead)
begin_test "Full orchestration index — absent when no .craft/"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && unset PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
set -e

assert_not_contains "no full-index routing section" "=ROUTING" "$RESULT"
assert_not_contains "no full-index header" "v1|craft-orchestration-index" "$RESULT"
assert_not_contains "no plugin-root line" "Craft plugin root:" "$RESULT"
assert_contains "cold index emitted instead" "v1|craft-cold-start-index" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 9: Orchestration index file — size ceiling
# Ceiling history: 3584 was set at the initial commit when the index was 3373 bytes.
# Shipped routing (notebook, riff-as-skill, claims-audit) grew it to 4470 bytes of
# load-bearing content; the ceiling was re-evaluated and raised to 5120 (current +
# ~14% headroom). The dial-offer routing row grew it to 5257; raised to 5632 with
# deliberately tighter (~7%) headroom, sized so one more offer-row-length addition
# fits and anything larger forces this re-evaluation again. The budget still bounds
# per-prompt injection cost — the inject hook cats the whole file into
# UserPromptSubmit output on every prompt.
begin_test "Orchestration index file — size ceiling"

INDEX_FILE="$PLUGIN_ROOT/reference/orchestration-index.min"
assert_file_exists "index file exists" "$INDEX_FILE"

FILE_SIZE=$(wc -c < "$INDEX_FILE" | tr -d ' ')
if [ "$FILE_SIZE" -lt 5632 ]; then
  echo "  PASS: file is ${FILE_SIZE} bytes (< 5632)"
  PASS=$((PASS + 1))
else
  echo "  FAIL: file is ${FILE_SIZE} bytes (>= 5632 limit)"
  FAIL=$((FAIL + 1))
fi

echo ""

# Test 10: Orchestration index — all 5 sections present
begin_test "Orchestration index — all 5 sections present"

INDEX_FILE="$PLUGIN_ROOT/reference/orchestration-index.min"

assert_file_contains "has =ROUTING" "=ROUTING" "$INDEX_FILE"
assert_file_contains "has =CHAINS" "=CHAINS" "$INDEX_FILE"
assert_file_contains "has =RULES" "=RULES" "$INDEX_FILE"
assert_file_contains "has =SCRIPTS" "=SCRIPTS" "$INDEX_FILE"
assert_file_contains "has =STATE" "=STATE" "$INDEX_FILE"

echo ""

# Test 12: Orchestration index - Story Final reads story-final.md
begin_test "Orchestration index - Story Final reads story-final.md"

INDEX_FILE="$PLUGIN_ROOT/reference/orchestration-index.min"

assert_file_contains "names story-final.md" "story-final.md" "$INDEX_FILE"
assert_file_not_contains "names no chunk-validator" "chunk-validator" "$INDEX_FILE"
assert_file_not_contains "names no claims-audit" "claims-audit" "$INDEX_FILE"
assert_file_not_contains "names no validate-chunk" "validate-chunk" "$INDEX_FILE"

echo ""

# --- Summary ---
finish_tests

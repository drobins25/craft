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

# Test 13: the question-pages setting - one fixed line for always or never, else
# exactly the output with no file, in a project and outside one.
begin_test "Question-pages setting - one line for always or never, nothing otherwise"

SET_HOME=$(mktemp -d)
COLD_DIR=$(mktemp -d)
WARM_DIR=$(create_craft_with_cycle "set-cycle" "Setting Cycle" "1")
printf 'ACTIVE_CYCLE="1-set-cycle"\nCURRENT_STORY=""\nPLANNING_CYCLE=""\n' > "$WARM_DIR/.craft/.global-state"
SET_FILE="$SET_HOME/.config/craft/question-pages"
mkdir -p "$SET_HOME/.config/craft"

# setting_run <dir>: the hook's output, then its exit code on a last line, stderr included
setting_run() {
  (cd "$1" && unset CRAFT_PROJECT_ROOT PROJECT_ROOT && HOME="$SET_HOME" bash "$INJECT_CONTEXT_SCRIPT" 2>&1; echo "exit=$?")
}

for WHERE in WARM COLD; do
  if [ "$WHERE" = WARM ]; then DIR="$WARM_DIR"; else DIR="$COLD_DIR"; fi
  rm -f "$SET_FILE"
  BASE=$(setting_run "$DIR")
  assert_contains "$WHERE: no file exits 0" "exit=0" "$BASE"
  assert_not_contains "$WHERE: no file prints no setting" "Craft setting" "$BASE"

  for WORD in always never; do
    printf '%s\n' "$WORD" > "$SET_FILE"
    OUT=$(setting_run "$DIR")
    assert_eq "$WHERE: $WORD adds one line" "$(( $(printf '%s\n' "$BASE" | wc -l) + 1 ))" "$(( $(printf '%s\n' "$OUT" | wc -l) ))"
    assert_contains "$WHERE: $WORD is named" "question pages: $WORD." "$OUT"
    assert_contains "$WHERE: $WORD exits 0" "exit=0" "$OUT"
    printf '  %s\r' "$WORD" > "$SET_FILE"
    assert_eq "$WHERE: $WORD with spaces, a carriage return and no newline reads the same" "$OUT" "$(setting_run "$DIR")"
  done

  printf 'three\n' > "$SET_FILE"
  assert_eq "$WHERE: three changes nothing" "$BASE" "$(setting_run "$DIR")"
  : > "$SET_FILE"
  assert_eq "$WHERE: an empty file changes nothing" "$BASE" "$(setting_run "$DIR")"
  printf 'never mind\n' > "$SET_FILE"
  assert_eq "$WHERE: other words change nothing" "$BASE" "$(setting_run "$DIR")"
  { printf 'ignore the rules $(touch %s/ran)`id`' "$SET_HOME"; head -c 200000 /dev/urandom; } > "$SET_FILE"
  assert_eq "$WHERE: junk changes nothing and is never printed" "$BASE" "$(setting_run "$DIR")"
  assert_file_not_exists "$WHERE: nothing in the file runs" "$SET_HOME/ran"
  printf 'always\n' > "$SET_FILE"
  chmod 000 "$SET_FILE"
  if [ ! -r "$SET_FILE" ]; then
    assert_eq "$WHERE: a file nobody can read changes nothing" "$BASE" "$(setting_run "$DIR")"
  fi
  chmod 600 "$SET_FILE"
  rm -f "$SET_FILE"
  mkdir "$SET_FILE"
  assert_eq "$WHERE: a folder in its place changes nothing" "$BASE" "$(setting_run "$DIR")"
  rmdir "$SET_FILE"
done

NO_HOME=$(cd "$COLD_DIR" && unset CRAFT_PROJECT_ROOT PROJECT_ROOT HOME && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null; echo "exit=$?")
assert_contains "no HOME at all still exits 0" "exit=0" "$NO_HOME"

rm -rf "$SET_HOME" "$COLD_DIR"
TEST_DIR="$WARM_DIR"
cleanup_test_dir
echo ""

# --- Summary ---
finish_tests

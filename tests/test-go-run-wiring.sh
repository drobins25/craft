#!/bin/bash
# test-go-run-wiring.sh - Wiring checks for a Go run: the sections of go-run.md and the names
# tracker intake and go-run.md point at. Sections are sliced by heading so a stray match
# elsewhere in a file cannot satisfy an assertion.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

GORUN="$PLUGIN_ROOT/commands/references/go-run.md"
INTAKE="$PLUGIN_ROOT/commands/references/tracker-intake.md"

echo "=== test-go-run-wiring.sh ==="
echo ""

# has_literal <file> <literal> - exit 0 when the file holds the literal
has_literal() { [ -f "$1" ] && grep -qF -- "$2" "$1"; }

assert_literal() {
  local desc="$1" file="$2" needle="$3"
  if has_literal "$file" "$needle"; then
    echo "  PASS: $desc"; PASS=$((PASS + 1))
  else
    echo "  FAIL: $desc"; echo "    expected literal: '$needle' in $(basename "$file")"; FAIL=$((FAIL + 1))
  fi
}

begin_test "go-run sections in order"
assert_file_exists "go-run.md exists" "$GORUN"
EXPECTED=$'## When a run is a Go run\n## Answering a prompt\n## What still stops\n## Product forks\n## Known prompts\n## Planning\n## At the stage ceiling\n## After compaction'
assert_eq "eight headings, in order" "$EXPECTED" "$(grep '^## ' "$GORUN" || true)"
echo ""

begin_test "the brief and go-run.md load only on answer"
BRIEF="$(sed -n '/^## The brief/,/^## Copy/p' "$INTAKE")"
assert_contains_literal "section exists" '## The brief' "$BRIEF"
assert_contains_literal "names go-brief.py" 'go-brief.py' "$BRIEF"
assert_contains_literal "go-run.md read on answer" 'Read `${CLAUDE_PLUGIN_ROOT}/commands/references/go-run.md`' "$BRIEF"
STAGE_AT="$(grep -n '^## Stage' "$INTAKE" | head -1 | cut -d: -f1)"
BRIEF_AT="$(grep -n '^## The brief' "$INTAKE" | head -1 | cut -d: -f1)"
COPY_AT="$(grep -n '^## Copy' "$INTAKE" | head -1 | cut -d: -f1)"
assert_eq "brief sits between Stage and Copy" "yes" "$([ "$STAGE_AT" -lt "$BRIEF_AT" ] && [ "$BRIEF_AT" -lt "$COPY_AT" ] && echo yes || echo no)"
echo ""

begin_test "no em dash, and the only skill call is cycle-start"
if grep -q $'\xe2\x80\x94' "$GORUN" "$INTAKE"; then
  echo "  FAIL: em dash present"; FAIL=$((FAIL + 1))
else
  echo "  PASS: no em dash"; PASS=$((PASS + 1))
fi
assert_literal "ceiling invokes cycle-start" "$GORUN" 'craft:craft-cycle-start'
NAMED="$(grep -o 'craft:[a-z-]*' "$GORUN" | sort -u | grep -vx -e craft:craft-cycle-start -e craft:story-implement -e craft:craft-cycle-complete -e craft:cycle-design || true)"
assert_eq "only cycle-start, story-implement, cycle-complete (never invoked) and the cycle-design command are named" "" "$NAMED"
echo ""

finish_tests

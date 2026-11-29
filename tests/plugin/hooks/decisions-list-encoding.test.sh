#!/bin/bash
# decisions-list-encoding.test.sh - A record that isn't valid UTF-8 never hides the Shelf
#
# Usage: bash tests/plugin/hooks/decisions-list-encoding.test.sh
#
# Runs the real decisions-list.sh against three pending records where the
# middle one holds a Latin-1 byte, asserting every record is still listed
# (the bad one included, never skipped) and the script exits 0.

set -euo pipefail

PASS_COUNT=0
FAIL_COUNT=0
TOTAL=0

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_DIR="$(cd "$TESTS_DIR/../../../plugins/craft/hooks/scripts" && pwd)"
LIST="$SCRIPTS_DIR/decisions-list.sh"

# ── Helpers ──────────────────────────────────────────────────────

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  TOTAL=$((TOTAL + 1))
  echo "  ✓ $1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  TOTAL=$((TOTAL + 1))
  echo "  ✗ $1"
  if [ -n "${2:-}" ]; then
    echo "    Expected: $2"
    echo "    Got:      $3"
  fi
}

assert_contains() {
  local output="$1" expected="$2" label="$3"
  if echo "$output" | grep -qF -- "$expected"; then
    pass "$label"
  else
    fail "$label" "$expected" "(not found in output)"
  fi
}

write_record() {
  local file="$1" date="$2" title="$3"
  printf -- '---\ntype: decision\nstatus: pending\ncreated: %s\nsource: session\ntags: [t]\n---\n# %b\n' "$date" "$title" > "$file"
}

# ── Test 1: A Latin-1 record does not end the listing ────────────

echo ""
echo "Test 1: A record holding a Latin-1 byte is listed, and so is everything after it"

ROOT=$(mktemp -d)
DECISIONS="$ROOT/.craft/decisions"
mkdir -p "$DECISIONS"
write_record "$DECISIONS/2026-10-01-aaa.md" "2026-10-01" "aaa first"
write_record "$DECISIONS/2026-10-02-bbb.md" "2026-10-02" "bbb caf\xe9"
write_record "$DECISIONS/2026-10-03-ccc.md" "2026-10-03" "ccc third"

set +e
output=$(env -u PROJECT_ROOT CRAFT_PROJECT_ROOT="$ROOT" bash "$LIST" --no-scan 2>&1)
list_exit=$?
set -e

if [ "$list_exit" -eq 0 ]; then
  pass "List exits 0"
else
  fail "List exits 0" "0" "$list_exit"
fi
assert_contains "$output" "SLUG=2026-10-01-aaa" "Record before the Latin-1 one is listed"
assert_contains "$output" "SLUG=2026-10-02-bbb" "The Latin-1 record itself is listed, not skipped"
assert_contains "$output" "SLUG=2026-10-03-ccc" "Record after the Latin-1 one is listed"

rm -rf "$ROOT"

# ── Summary ──────────────────────────────────────────────────────

echo ""
echo "════════════════════════════════════════"
echo "Results: $PASS_COUNT passed, $FAIL_COUNT failed, $TOTAL total"
echo "════════════════════════════════════════"

if [ "$FAIL_COUNT" -gt 0 ]; then
  exit 1
fi

exit 0

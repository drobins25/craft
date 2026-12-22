#!/bin/bash
# test-observations-count.sh - Tests for observations-count.sh (pure bash/grep
# count), which story-build's end report, cycle-complete and the surfacing
# routine read. No prompt line carries the count (test-inject-craft-context.sh).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

COUNT="$SCRIPTS_DIR/observations-count.sh"

# Helper: write a sidecar with $1 unread entries and $2 surfaced entries into $3
make_sidecar() {
  local unread="$1" surfaced="$2" file="$3"
  mkdir -p "$(dirname "$file")"
  echo "observations:" > "$file"
  local i=0
  while [ "$i" -lt "$unread" ]; do
    printf '  - story: "s"\n    loc: "x.sh:%s"\n    surfaced: false\n' "$i" >> "$file"
    i=$((i + 1))
  done
  i=0
  while [ "$i" -lt "$surfaced" ]; do
    printf '  - story: "s"\n    loc: "y.sh:%s"\n    surfaced: true\n' "$i" >> "$file"
    i=$((i + 1))
  done
}

# --- Test 1: counts unread across multiple sidecars ---
begin_test "counts unread across multiple sidecars"
TEST_DIR=$(create_test_dir)
CYCLE="$TEST_DIR/cyc"
make_sidecar 3 0 "$CYCLE/.observations/a.yaml"
make_sidecar 2 1 "$CYCLE/.observations/b.yaml"
out=$(bash "$COUNT" "$CYCLE")
assert_eq "5 unread across 2 stories" "5 unread / 2 stories" "$out"
cleanup_test_dir

# --- Test 2: excludes fully-surfaced stories from M ---
begin_test "excludes fully-surfaced stories from M"
TEST_DIR=$(create_test_dir)
CYCLE="$TEST_DIR/cyc"
make_sidecar 2 0 "$CYCLE/.observations/a.yaml"
make_sidecar 0 3 "$CYCLE/.observations/b.yaml"   # all surfaced -> not counted
out=$(bash "$COUNT" "$CYCLE")
assert_eq "only the story with unread counts" "2 unread / 1 stories" "$out"
cleanup_test_dir

# --- Test 3: empty when no .observations dir ---
begin_test "empty when no .observations dir"
TEST_DIR=$(create_test_dir)
CYCLE="$TEST_DIR/cyc"
mkdir -p "$CYCLE"
set +e
out=$(bash "$COUNT" "$CYCLE")
code=$?
set -e
assert_eq "empty output" "" "$out"
assert_exit_code "exit 0" "0" "$code"
cleanup_test_dir

# --- Test 4: empty when zero unread (all surfaced) ---
begin_test "empty when zero unread"
TEST_DIR=$(create_test_dir)
CYCLE="$TEST_DIR/cyc"
make_sidecar 0 4 "$CYCLE/.observations/a.yaml"
out=$(bash "$COUNT" "$CYCLE")
assert_eq "no line when nothing unread" "" "$out"
cleanup_test_dir

finish_tests

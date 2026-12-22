#!/bin/bash
# test-json-escape-stdin.sh - json-escape-stdin.py, the escape the stop hook pipes
# a story or gate name through. It is fed raw bytes, never a file name, so it runs
# the same on macOS and Linux.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

ESC="$SCRIPTS_DIR/json-escape-stdin.py"

echo "=== test-json-escape-stdin.sh ==="
echo ""

begin_test "A name that is not UTF-8 reads as U+FFFD and exits 0"
set +e
OUT=$(printf 'a\xffb' | python3 "$ESC" 2>/dev/null)
RC=$?
set -e
assert_eq "exits 0" "0" "$RC"
assert_eq "the bad byte prints as U+FFFD" "$(printf 'a\xef\xbf\xbdb')" "$OUT"
echo ""

begin_test "A valid name prints as before: quote, backslash, tab and emoji"
OUT=$(printf 'say "hi"\\\n' | python3 "$ESC")
assert_eq "quote and backslash escaped, one trailing newline dropped" 'say \"hi\"\\' "$OUT"
OUT=$(printf 'a\tb\xf0\x9f\x8e\x89\n\n' | python3 "$ESC")
EMOJI=$(printf '\xf0\x9f\x8e\x89')
assert_eq "tab escaped, emoji kept, only one newline dropped" 'a\tb'"$EMOJI"'\n' "$OUT"
echo ""

begin_test "Under a C locale with UTF-8 coercion off, a UTF-8 name prints as UTF-8"
set +e
OUT=$(printf 'caf\xc3\xa9' | LC_ALL=C PYTHONUTF8=0 PYTHONCOERCECLOCALE=0 python3 "$ESC" 2>/dev/null)
RC=$?
set -e
assert_eq "exits 0" "0" "$RC"
assert_eq "prints café" "$(printf 'caf\xc3\xa9')" "$OUT"
echo ""

finish_tests

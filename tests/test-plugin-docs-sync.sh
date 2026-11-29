#!/bin/bash
# test-plugin-docs-sync.sh - the README.md and LICENSE inside plugins/craft/ are
# regular files identical to the repo-root copies people edit, and
# scripts/sync-plugin-docs.sh is what makes them so. A git-subdir install ships
# only plugins/craft/ and drops symbolic links, so a link there leaves the
# installed plugin with no README or LICENSE.
#
#   1. plugins/craft/README.md and plugins/craft/LICENSE are regular files that match the root copies byte for byte
#   2. the sync script copies both files into a plugin folder, replacing a link
#   3. the comparison can fail: a differing copy, a missing copy and a link are caught

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PLUGIN_DIR="$REPO_ROOT/plugins/craft"
SYNC="$REPO_ROOT/scripts/sync-plugin-docs.sh"
FIX="run: bash scripts/sync-plugin-docs.sh"

PASS_COUNT=0; FAIL_COUNT=0; TOTAL=0
pass() { PASS_COUNT=$((PASS_COUNT+1)); TOTAL=$((TOTAL+1)); echo "  PASS: $1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT+1)); TOTAL=$((TOTAL+1)); echo "  FAIL: $1"; [ -n "${2:-}" ] && echo "    Expected: $2"; [ -n "${3:-}" ] && echo "    Got:      $3"; return 0; }

# same <root file> <plugin copy>: the copy is a regular file (not a link),
# the root file exists, and they are byte-identical
same() { [ -f "$1" ] && [ -f "$2" ] && [ ! -L "$2" ] && cmp -s "$1" "$2"; }

echo "=== the plugin's copies are regular files that match the root files ==="
for f in README.md LICENSE; do
  if same "$REPO_ROOT/$f" "$PLUGIN_DIR/$f"; then
    pass "plugins/craft/$f is a regular file identical to the root $f"
  else
    fail "plugins/craft/$f is a regular file identical to the root $f" "a regular file with identical bytes ($FIX)" "missing, a link or different"
  fi
done

echo "=== the sync script copies both files ==="
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/scripts" "$TMP/plugins/craft"
cp "$SYNC" "$TMP/scripts/sync-plugin-docs.sh"
printf 'readme v2\n' > "$TMP/README.md"
printf 'license v2\n' > "$TMP/LICENSE"
printf 'readme v1\n' > "$TMP/plugins/craft/README.md"
ln -s ../../LICENSE "$TMP/plugins/craft/LICENSE"
if bash "$TMP/scripts/sync-plugin-docs.sh" >/dev/null 2>&1; then pass "sync script exits 0"; else fail "sync script exits 0"; fi
for f in README.md LICENSE; do
  if same "$TMP/$f" "$TMP/plugins/craft/$f"; then
    pass "sync script writes plugins/craft/$f from the root copy"
  else
    fail "sync script writes plugins/craft/$f from the root copy" "identical regular file" "$(cat "$TMP/plugins/craft/$f" 2>/dev/null || echo missing)"
  fi
done

echo "=== the comparison can fail ==="
printf 'readme v3\n' > "$TMP/README.md"
if same "$TMP/README.md" "$TMP/plugins/craft/README.md"; then
  fail "a copy that differs from the root is caught" "different" "reported identical"
else
  pass "a copy that differs from the root is caught"
fi
rm -f "$TMP/plugins/craft/LICENSE"
if same "$TMP/LICENSE" "$TMP/plugins/craft/LICENSE"; then
  fail "a missing copy is caught" "missing" "reported identical"
else
  pass "a missing copy is caught"
fi
ln -s ../../LICENSE "$TMP/plugins/craft/LICENSE"
if same "$TMP/LICENSE" "$TMP/plugins/craft/LICENSE"; then
  fail "a link to the root file is caught" "a link" "reported a regular identical file"
else
  pass "a link to the root file is caught"
fi

echo ""
echo "Results: $PASS_COUNT passed, $FAIL_COUNT failed, $TOTAL total"
[ "$FAIL_COUNT" -eq 0 ]

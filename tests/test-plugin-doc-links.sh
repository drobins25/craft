#!/bin/bash
# test-plugin-doc-links.sh - plugins/craft/README.md and plugins/craft/LICENSE
# are relative symlinks to the repo-root README.md and LICENSE, so the files
# that ship with the plugin are the ones people edit.
#
#   1. each is a symlink, its link text is ../../<file>, and it resolves to the root file
#   2. the check can fail: a regular copy, a link to another file and an absolute link are caught

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

PASS_COUNT=0; FAIL_COUNT=0; TOTAL=0
pass() { PASS_COUNT=$((PASS_COUNT+1)); TOTAL=$((TOTAL+1)); echo "  PASS: $1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT+1)); TOTAL=$((TOTAL+1)); echo "  FAIL: $1"; [ -n "${2:-}" ] && echo "    Expected: $2"; [ -n "${3:-}" ] && echo "    Got:      $3"; return 0; }

# links_to <root> <file>: <root>/plugins/craft/<file> is a symlink whose link
# text is ../../<file> and which resolves to <root>/<file>
links_to() {
  local link="$1/plugins/craft/$2"
  [ -L "$link" ] && [ "$(readlink "$link")" = "../../$2" ] && [ "$link" -ef "$1/$2" ]
}

# what <path>: a short description of what is at <path>
what() {
  if [ -L "$1" ]; then echo "a symlink to $(readlink "$1")"
  elif [ -e "$1" ]; then echo "a regular file"
  else echo "missing"; fi
}

echo "=== the plugin README and LICENSE are links to the root files ==="
for f in README.md LICENSE; do
  if links_to "$REPO_ROOT" "$f"; then
    pass "plugins/craft/$f is a symlink to the root $f"
  else
    fail "plugins/craft/$f is a symlink to the root $f" "symlink to ../../$f" "$(what "$REPO_ROOT/plugins/craft/$f")"
  fi
done

echo "=== the check can fail ==="
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/plugins/craft"
for f in README.md LICENSE; do
  printf '%s\n' "$f" > "$TMP/$f"
  printf 'other\n' > "$TMP/OTHER"
  cp "$TMP/$f" "$TMP/plugins/craft/$f"
  if links_to "$TMP" "$f"; then
    fail "a regular copy of the root $f is caught" "caught" "reported as a link"
  else
    pass "a regular copy of the root $f is caught"
  fi
  rm -f "$TMP/plugins/craft/$f"
  ln -s ../../OTHER "$TMP/plugins/craft/$f"
  if links_to "$TMP" "$f"; then
    fail "a link from $f to another file is caught" "caught" "reported as a link to the root $f"
  else
    pass "a link from $f to another file is caught"
  fi
  rm -f "$TMP/plugins/craft/$f"
  ln -s "$TMP/$f" "$TMP/plugins/craft/$f"
  if links_to "$TMP" "$f"; then
    fail "an absolute link for $f is caught" "caught" "reported as a relative link"
  else
    pass "an absolute link for $f is caught"
  fi
done

echo ""
echo "Results: $PASS_COUNT passed, $FAIL_COUNT failed, $TOTAL total"
[ "$FAIL_COUNT" -eq 0 ]

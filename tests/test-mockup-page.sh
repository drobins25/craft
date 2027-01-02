#!/bin/bash
# test-mockup-page.sh - the bar Craft puts on a page-scale mockup, and the answers
# a mockup page adds to it, run in real Chrome:
# tests/fixtures/mockup-page-probe.mjs writes small mockups, adds the pieces,
# drives them over the DevTools protocol and prints one "ok" or "bad" line per
# check.
# Usage: bash tests/test-mockup-page.sh
#
# With no Chrome or no node it prints a SKIP line and exits 0, so the suite runs
# on any machine. CRAFT_CI_CHROME and CRAFT_CI_NODE override discovery.

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

PROBE="$TEST_HELPER_DIR/fixtures/mockup-page-probe.mjs"
BAR="$PLUGIN_ROOT/skills/artifact/references/mockup-bar.html"
ANSWERS="$PLUGIN_ROOT/skills/artifact/references/mockup-answers.html"

find_chrome() {
  if [ -n "${CRAFT_CI_CHROME:-}" ]; then
    [ -x "$CRAFT_CI_CHROME" ] || return 1
    echo "$CRAFT_CI_CHROME"
    return 0
  fi
  local c
  for c in google-chrome google-chrome-stable chromium chromium-browser; do
    if command -v "$c" > /dev/null 2>&1; then
      command -v "$c"
      return 0
    fi
  done
  local mac_chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  [ -x "$mac_chrome" ] || return 1
  echo "$mac_chrome"
}

if ! CHROME="$(find_chrome)"; then
  echo "SKIP: no Chrome binary found"
  exit 0
fi
if [ -n "${CRAFT_CI_NODE:-}" ]; then
  NODE="$CRAFT_CI_NODE"
  [ -x "$NODE" ] || { echo "SKIP: no node binary found"; exit 0; }
else
  NODE="$(command -v node || true)"
  [ -n "$NODE" ] || { echo "SKIP: no node binary found"; exit 0; }
fi
# node's built-in WebSocket is on by default from 22, behind a flag on 20.10 to 21
NODE_VERSION="$("$NODE" -p 'process.versions.node' 2>/dev/null || echo 0.0.0)"
NODE_MAJOR="${NODE_VERSION%%.*}"
NODE_MINOR="${NODE_VERSION#*.}"; NODE_MINOR="${NODE_MINOR%%.*}"
NODE_FLAGS=()
if [ "$NODE_MAJOR" -ge 22 ] 2>/dev/null; then
  :
elif [ "$NODE_MAJOR" -eq 21 ] 2>/dev/null || { [ "$NODE_MAJOR" -eq 20 ] && [ "$NODE_MINOR" -ge 10 ]; } 2>/dev/null; then
  NODE_FLAGS=(--experimental-websocket)
else
  echo "SKIP: node $NODE_VERSION is too old for the probe (needs 20.10 or later)"
  exit 0
fi

WORK="$(make_tmp)" || { echo "could not make a temp folder"; exit 1; }
# A browser helper still writing into the profile can make one removal lose the
# race, so retry briefly.
cleanup() {
  local attempt=0
  while [ "$attempt" -lt 5 ]; do
    rm_tmp "$WORK" 2>/dev/null || true
    [ -e "$WORK" ] || return 0
    attempt=$((attempt + 1))
    sleep 0.5
  done
}
trap cleanup EXIT

# The real comment sheet, as the bake would splice it in.
python3 "$SCRIPTS_DIR/annotate-channel.py" --print-overlay > "$WORK/sheet.js"

# A mockup that has been through a live round: baked, then stripped. No session
# answers here, which leaves the bar in all the same.
mkdir -p "$WORK/root/.craft"
printf '%s\n' '<!doctype html><html><head><meta charset="utf-8"></head><body><div id="option-a">a</div><div id="option-b" hidden>b</div></body></html>' > "$WORK/stripped.html"
CRAFT_PROJECT_ROOT="$WORK/root" bash "$SCRIPTS_DIR/annotate-run.sh" bake --session none --file "$WORK/stripped.html" > /dev/null 2>&1 || true
BAKED_BARS="$(grep -c '<script id="craft-bar">' "$WORK/stripped.html" || true)"
CRAFT_PROJECT_ROOT="$WORK/root" bash "$SCRIPTS_DIR/annotate-run.sh" strip --file "$WORK/stripped.html" > /dev/null 2>&1 || true

set +e
"$NODE" ${NODE_FLAGS[@]+"${NODE_FLAGS[@]}"} "$PROBE" "$CHROME" "$WORK" "$BAR" "$WORK/sheet.js" "$ANSWERS" "$WORK/stripped.html" > "$WORK/verdict.txt"
RC=$?
set -e

LAST=""
while IFS="$(printf '\t')" read -r VERDICT NAME CHECK DETAIL; do
  if [ "$NAME" != "$LAST" ]; then
    begin_test "$NAME"
    LAST="$NAME"
  fi
  if [ "$VERDICT" = "ok" ]; then
    assert_eq "$CHECK" "ok" "ok"
  else
    assert_eq "$CHECK ($DETAIL)" "ok" "$VERDICT"
  fi
done < "$WORK/verdict.txt"

begin_test "the mockup the stripped page starts from had been baked"
assert_eq "the bake put one bar in" "1" "$BAKED_BARS"

begin_test "the probe ran to its end"
assert_exit_code "the probe exits 0" "0" "$RC"

finish_tests

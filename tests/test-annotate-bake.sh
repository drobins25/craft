#!/bin/bash
# test-annotate-bake.sh - The mockup delivery of the annotation overlay:
# annotate-run.sh bake splices the stamps and the overlay fence into a page
# file, strip removes them, and the served, printed and baked copies of the
# overlay are the same bytes as the fence in the reference.
# Usage: bash tests/test-annotate-bake.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

REPO="$PLUGIN_ROOT"
RUN="$SCRIPTS_DIR/annotate-run.sh"
CHANNEL="$SCRIPTS_DIR/annotate-channel.py"
REF="$REPO/commands/references/annotate-overlay.md"

TMP_ROOTS=()
cleanup() {
  local r f p
  for r in "${TMP_ROOTS[@]:-}"; do
    [ -n "$r" ] || continue
    for f in "$r"/.craft/annotations/*/listener.pid; do
      [ -f "$f" ] || continue
      p="$(cat "$f" 2>/dev/null || true)"
      case "$p" in ''|*[!0-9]*) ;; *) kill "$p" 2>/dev/null || true ;; esac
    done
    rm -rf "$r"
  done
  return 0
}
trap cleanup EXIT

new_root() {
  NEW_ROOT="$(mktemp -d)"
  TMP_ROOTS+=("$NEW_ROOT")
  mkdir -p "$NEW_ROOT/.craft"
}

arm_session() {
  local root="$1"; shift
  local out
  out="$(CRAFT_PROJECT_ROOT="$root" bash "$RUN" arm --owner-pid "$$" "$@" 2>/dev/null)" || true
  SID="$(echo "$out" | awk '/^SESSION /{print $2; exit}')"
  PORT="$(echo "$out" | awk '/^SESSION /{print $4; exit}')"
}

run_in() {
  local root="$1"; shift
  CRAFT_PROJECT_ROOT="$root" bash "$RUN" "$@" 2>/dev/null || true
}

is_running() { kill -0 "$1" 2>/dev/null; }
wait_dead() {
  local i=0
  while is_running "$1" && [ "$i" -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
  ! is_running "$1"
}

# fence_of_ref - the overlay-source fence body, by an independent awk
fence_of_ref() {
  awk '
    $0 == "```overlay-source" {inside=1; next}
    inside && $0 == "```" {exit}
    inside {print}
  ' "$REF"
}

begin_test "the overlay source carries no closing script tag"
FENCE="$(fence_of_ref)"
assert_not_eq "the fence is not empty" "" "$FENCE"
assert_eq "no </script sequence in the fence" "0" "$(printf '%s\n' "$FENCE" | grep -ci '</script' || true)"

begin_test "the option bar is one script element with no closing tag inside it"
# strip cuts from the bar's opening tag to the first closing one.
BAR_FILE_PATH="$REPO/skills/artifact/references/mockup-bar.html"
assert_eq "it opens on its first line" '<script id="craft-bar">' "$(sed -n 1p "$BAR_FILE_PATH")"
assert_eq "one opening tag" "1" "$(grep -o '<script' "$BAR_FILE_PATH" | wc -l | tr -d ' ')"
assert_eq "one closing tag" "1" "$(grep -o '</script' "$BAR_FILE_PATH" | wc -l | tr -d ' ')"
assert_eq "which ends the file" '</script>' "$(tail -1 "$BAR_FILE_PATH")"

PAGE_HTML='<html><body><p>x</p></body></html>'
new_root; ROOT="$NEW_ROOT"
arm_session "$ROOT" --session bk1
PAGE="$ROOT/page.html"

begin_test "bake inserts one element before </body> with stamps then fence"
printf '%s' "$PAGE_HTML" > "$PAGE"
OUT="$(run_in "$ROOT" bake --session bk1 --file "$PAGE")"
assert_eq "prints BAKED with the path and port" "BAKED $PAGE PORT $PORT" "$OUT"
assert_eq "one overlay element" "1" "$(grep -c '<script id="ca-overlay">' "$PAGE")"
assert_eq "one closing script tag" "1" "$(grep -c '</script>' "$PAGE")"
assert_eq "the element opens right after the body content" '<html><body><p>x</p><script id="ca-overlay">' "$(sed -n 1p "$PAGE")"
assert_eq "stamp 1 is the port" "window.__craftAnnotatePort = $PORT;" "$(sed -n 2p "$PAGE")"
assert_eq "stamp 2 is the baked flag" "window.__craftAnnotateBaked = true;" "$(sed -n 3p "$PAGE")"
BCODE="$(tr -d '\n' < "$ROOT/.craft/annotations/bk1/session-code")"
assert_eq "stamp 3 is the code" "window.__craftAnnotateCode = \"$BCODE\";" "$(sed -n 4p "$PAGE")"
assert_contains "stamp 4 is the version, 16 hex" '^window\.__craftAnnotateVersion = "[0-9a-f]\{16\}";$' "$(sed -n 5p "$PAGE")"
assert_eq "stamp 5 is the last send answered, none yet" "window.__craftAnnotateThrough = 0;" "$(sed -n 6p "$PAGE")"
assert_eq "the fence follows the stamps" "$(printf '%s\n' "$FENCE" | sed -n 1p)" "$(sed -n 7p "$PAGE")"
assert_eq "the page ends with the closing tags" "</script>" "$(tail -2 "$PAGE" | head -1)"
assert_eq "the body closes right after the element" "</body></html>" "$(tail -1 "$PAGE")"
assert_eq "no context stamp" "0" "$(grep -c '^window.__craftAnnotateContext = ' "$PAGE" || true)"
assert_eq "no src attribute on the element" "0" "$(grep -c '<script[^>]* src=' "$PAGE" || true)"

begin_test "served, printed and baked bytes equal the reference fence"
A="$(mktemp)"; B="$(mktemp)"; C="$(mktemp)"; D="$(mktemp)"
fence_of_ref > "$A"
curl -s --max-time 5 -o "$B" "http://127.0.0.1:$PORT/overlay.js?code=$BCODE" 2>/dev/null || true
python3 "$CHANNEL" --print-overlay > "$C" 2>/dev/null || true
LINES="$(wc -l < "$PAGE" | tr -d ' ')"
sed -n "7,$((LINES - 1))p" "$PAGE" > "$D"
for pair in "B:served" "C:printed" "D:baked"; do
  var="${pair%%:*}"; label="${pair##*:}"
  rc=0; cmp -s "$A" "${!var}" || rc=$?
  assert_eq "$label bytes equal the reference fence" "0" "$rc"
done
rm -f "$A" "$B" "$C" "$D"

begin_test "re-bake replaces, never stacks"
LP="$(cat "$ROOT/.craft/annotations/bk1/listener.pid")"
kill "$LP" 2>/dev/null || true
wait_dead "$LP" || true
arm_session "$ROOT" --session bk1
OUT="$(run_in "$ROOT" bake --session bk1 --file "$PAGE")"
assert_eq "bake reports the new port" "BAKED $PAGE PORT $PORT" "$OUT"
assert_eq "still one element" "1" "$(grep -c '<script id="ca-overlay">' "$PAGE")"
assert_eq "the stamp carries the new port" "window.__craftAnnotatePort = $PORT;" "$(sed -n 2p "$PAGE")"
assert_eq "one port stamp in the page" "1" "$(grep -c '^window.__craftAnnotatePort = ' "$PAGE")"

begin_test "bake writes the code on line 4; a re-bake leaves exactly one code line"
BCODE="$(tr -d '\n' < "$ROOT/.craft/annotations/bk1/session-code")"
assert_eq "line 4 is the code stamp" "window.__craftAnnotateCode = \"$BCODE\";" "$(sed -n 4p "$PAGE")"
assert_eq "exactly one code line after the re-bake" "1" "$(grep -c '^window.__craftAnnotateCode = ' "$PAGE")"
run_in "$ROOT" bake --session bk1 --file "$PAGE" >/dev/null
assert_eq "still one code line after another bake" "1" "$(grep -c '^window.__craftAnnotateCode = ' "$PAGE")"

begin_test "a second bake writes a different version; with --same-version it keeps the first"
version_of() { sed -n 5p "$1"; }
run_in "$ROOT" bake --session bk1 --file "$PAGE" >/dev/null
FIRST="$(version_of "$PAGE")"
assert_contains "line 5 is a version" '^window\.__craftAnnotateVersion = "[0-9a-f]\{16\}";$' "$FIRST"
run_in "$ROOT" bake --session bk1 --file "$PAGE" >/dev/null
SECOND="$(version_of "$PAGE")"
assert_not_eq "a second bake writes a different version" "$FIRST" "$SECOND"
assert_eq "one version line in the page" "1" "$(grep -c '^window.__craftAnnotateVersion = ' "$PAGE")"
OUT="$(run_in "$ROOT" bake --session bk1 --file "$PAGE" --same-version)"
assert_eq "it still prints BAKED" "BAKED $PAGE PORT $PORT" "$OUT"
assert_eq "--same-version keeps it" "$SECOND" "$(version_of "$PAGE")"
assert_eq "still one version line" "1" "$(grep -c '^window.__craftAnnotateVersion = ' "$PAGE")"

begin_test "bake --same-version on a page never baked writes a version"
printf '%s' "$PAGE_HTML" > "$PAGE"
OUT="$(run_in "$ROOT" bake --session bk1 --file "$PAGE" --same-version)"
assert_eq "it bakes" "BAKED $PAGE PORT $PORT" "$OUT"
assert_contains "line 5 is a version" '^window\.__craftAnnotateVersion = "[0-9a-f]\{16\}";$' "$(sed -n 5p "$PAGE")"

begin_test "a version answers the sends up to --through, else every send saved; --same-version keeps the number"
through_of() { sed -n 's/^window\.__craftAnnotateThrough = \([0-9]*\);$/\1/p' "$1"; }
CODE_NOW="$(tr -d '\n' < "$ROOT/.craft/annotations/bk1/session-code")"
send_pin() {
  curl -s -o /dev/null --max-time 5 -H 'Content-Type: application/json' \
    -d "{\"pins\":[{\"n\":1,\"text\":\"$1\",\"ts\":1,\"page\":\"file:///p\"}],\"deleted\":[]}" \
    "http://127.0.0.1:$PORT/pins?code=$CODE_NOW" 2>/dev/null || true
}
send_pin one; send_pin two
run_in "$ROOT" bake --session bk1 --file "$PAGE" >/dev/null
assert_eq "the newest send saved" "2" "$(through_of "$PAGE")"
send_pin three
run_in "$ROOT" bake --session bk1 --file "$PAGE" --same-version >/dev/null
assert_eq "--same-version keeps it" "2" "$(through_of "$PAGE")"
run_in "$ROOT" bake --session bk1 --file "$PAGE" --through 1 >/dev/null
assert_eq "--through names it" "1" "$(through_of "$PAGE")"
OUT="$(run_in "$ROOT" bake --session bk1 --file "$PAGE" --through x)"
assert_eq "a word is not a send number: nothing is baked" "" "$OUT"
assert_eq "and the page keeps its number" "1" "$(through_of "$PAGE")"

begin_test "the code a baked page holds is accepted by the live listener, and refused removed or changed"
# Read back out of the page, never from the code file, so a bake that stamps a stale code fails here.
BAKED_CODE="$(sed -n 's/^window\.__craftAnnotateCode = "\([^"]*\)";$/\1/p' "$PAGE" | head -1)"
health_status() { curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://127.0.0.1:$PORT/health$1" 2>/dev/null || true; }
assert_eq "the baked code is accepted" "200" "$(health_status "?code=$BAKED_CODE")"
assert_eq "the same request with the code removed is refused" "403" "$(health_status "")"
assert_eq "the same request with the code changed is refused" "403" "$(health_status "?code=$(echo "$BAKED_CODE" | tr '0-9a-f' '1-9a-f0')")"

begin_test "bake then strip restores the original bytes"
printf '%s\n' '<html>' '<body>' '<p>x</p>' '</body>' '</html>' > "$PAGE"
cp "$PAGE" "$ROOT/orig.html"
run_in "$ROOT" bake --session bk1 --file "$PAGE" >/dev/null
rc=0; cmp -s "$PAGE" "$ROOT/orig.html" || rc=$?
assert_not_eq "the bake changed the file" "0" "$rc"
OUT="$(run_in "$ROOT" strip --file "$PAGE")"
assert_eq "strip reports one element" "STRIPPED 1" "$OUT"
rc=0; cmp -s "$PAGE" "$ROOT/orig.html" || rc=$?
assert_eq "bytes restored exactly" "0" "$rc"
printf '%s' "$PAGE_HTML" > "$PAGE"
cp "$PAGE" "$ROOT/orig.html"
run_in "$ROOT" bake --session bk1 --file "$PAGE" >/dev/null
run_in "$ROOT" strip --file "$PAGE" >/dev/null
rc=0; cmp -s "$PAGE" "$ROOT/orig.html" || rc=$?
assert_eq "bytes restored exactly with no newline before </body>" "0" "$rc"

begin_test "strip with nothing to strip prints STRIPPED 0"
printf '%s' "$PAGE_HTML" > "$PAGE"
assert_eq "prints STRIPPED 0" "STRIPPED 0" "$(run_in "$ROOT" strip --file "$PAGE")"
assert_eq "the page is unchanged" "$PAGE_HTML" "$(cat "$PAGE")"
set +e
CRAFT_PROJECT_ROOT="$ROOT" bash "$RUN" strip --file "$ROOT/missing.html" >/dev/null 2>&1
RC=$?
set -e
assert_exit_code "a missing file exits 1" "1" "$RC"

begin_test "strip removes any ca-overlay element whatever its contents"
printf '%s\n' '<body><p>x</p><script id="ca-overlay">' 'old paste' '</script>' '<script id="ca-overlay">' 'again' '</script>' '</body>' > "$PAGE"
assert_eq "two elements stripped" "STRIPPED 2" "$(run_in "$ROOT" strip --file "$PAGE")"
assert_eq "none left" "0" "$(grep -c 'ca-overlay' "$PAGE" || true)"

begin_test "bake refuses a file with no </body> and leaves it untouched"
printf '%s' '<html><p>no body close</p></html>' > "$PAGE"
cp "$PAGE" "$ROOT/orig.html"
set +e
CRAFT_PROJECT_ROOT="$ROOT" bash "$RUN" bake --session bk1 --file "$PAGE" >/dev/null 2>&1
RC=$?
set -e
assert_exit_code "exits 1" "1" "$RC"
rc=0; cmp -s "$PAGE" "$ROOT/orig.html" || rc=$?
assert_eq "file untouched" "0" "$rc"
set +e
CRAFT_PROJECT_ROOT="$ROOT" bash "$RUN" bake --session bk1 --file "$ROOT/missing.html" >/dev/null 2>&1
RC=$?
set -e
assert_exit_code "a missing file exits 1" "1" "$RC"

begin_test "bake refuses a session whose port is not a number and leaves the file untouched"
printf '%s' "$PAGE_HTML" > "$PAGE"
echo "nope" > "$ROOT/.craft/annotations/bk1/port"
set +e
CRAFT_PROJECT_ROOT="$ROOT" bash "$RUN" bake --session bk1 --file "$PAGE" >/dev/null 2>&1
RC=$?
set -e
assert_exit_code "exits 1" "1" "$RC"
assert_eq "file untouched" "$PAGE_HTML" "$(cat "$PAGE")"

begin_test "bake works with the listener down"
new_root; ROOT2="$NEW_ROOT"
arm_session "$ROOT2" --session bk2
LP="$(cat "$ROOT2/.craft/annotations/bk2/listener.pid")"
kill "$LP" 2>/dev/null || true
wait_dead "$LP" || true
printf '%s' "$PAGE_HTML" > "$ROOT2/page.html"
OUT="$(run_in "$ROOT2" bake --session bk2 --file "$ROOT2/page.html")"
assert_eq "bake still succeeds" "BAKED $ROOT2/page.html PORT $PORT" "$OUT"
assert_eq "the element is in the page" "1" "$(grep -c '<script id="ca-overlay">' "$ROOT2/page.html")"

begin_test "bake exits 1 and leaves the file when the overlay source cannot be read"
ISO="$(mktemp -d)"; TMP_ROOTS+=("$ISO")
mkdir -p "$ISO/hooks/scripts" "$ISO/root/.craft/annotations/bk3"
cp "$RUN" "$ISO/hooks/scripts/annotate-run.sh"
cp "$CHANNEL" "$ISO/hooks/scripts/annotate-channel.py"
cp "$SCRIPTS_DIR/annotate_write.py" "$ISO/hooks/scripts/annotate_write.py"
echo 4242 > "$ISO/root/.craft/annotations/bk3/port"
printf '%s' "$PAGE_HTML" > "$ISO/page.html"
set +e
CRAFT_PROJECT_ROOT="$ISO/root" bash "$ISO/hooks/scripts/annotate-run.sh" bake --session bk3 --file "$ISO/page.html" >/dev/null 2>&1
RC=$?
set -e
assert_exit_code "exits 1" "1" "$RC"
assert_eq "file untouched" "$PAGE_HTML" "$(cat "$ISO/page.html")"

begin_test "bake and strip never touch a temp file another writer left beside the page"
# A temp name shared by every writer lets one bake rename or delete another's
# temp mid-flight. Each writer must use a name of its own, so a file already
# sitting at any fixed name beside the page is left exactly as it was.
new_root; ROOT4="$NEW_ROOT"
arm_session "$ROOT4" --session bk4
P4="$ROOT4/page.html"
printf '%s' "$PAGE_HTML" > "$P4"
for NAME in page.html.bake-tmp page.html.strip-tmp page.html.tmp; do printf 'another writer\n' > "$ROOT4/$NAME"; done
OUT="$(run_in "$ROOT4" bake --session bk4 --file "$P4")"
assert_eq "bake succeeds" "BAKED $P4 PORT $PORT" "$OUT"
OUT="$(run_in "$ROOT4" strip --file "$P4")"
assert_eq "strip succeeds" "STRIPPED 1" "$OUT"
assert_eq "the page is back to its original bytes" "$PAGE_HTML" "$(cat "$P4")"
for NAME in page.html.bake-tmp page.html.strip-tmp page.html.tmp; do
  assert_eq "$NAME is left as it was" "another writer" "$(cat "$ROOT4/$NAME" 2>/dev/null || echo MISSING)"
done
assert_eq "no other file was left beside the page" "page.html page.html.bake-tmp page.html.strip-tmp page.html.tmp" "$(cd "$ROOT4" && ls | tr '\n' ' ' | sed 's/ $//')"

begin_test "bake and strip leave a page with the mode a new file gets, as they always did"
# mode_of <file> - the permission bits in octal (GNU stat, then BSD stat: GNU
# accepts -f with another meaning and would succeed with filesystem text)
mode_of() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }
P6="$ROOT4/fresh.html"
printf '%s' "$PAGE_HTML" > "$P6"
NEW_MODE="$(mode_of "$P6")"
run_in "$ROOT4" bake --session bk4 --file "$P6" >/dev/null
assert_eq "bake leaves the mode a new file gets" "$NEW_MODE" "$(mode_of "$P6")"
run_in "$ROOT4" strip --file "$P6" >/dev/null
assert_eq "strip leaves the mode a new file gets" "$NEW_MODE" "$(mode_of "$P6")"
rm -f "$P6"

begin_test "two bakes, then two strips, of the same page at once all succeed, 20 rounds each"
new_root; ROOT5="$NEW_ROOT"
arm_session "$ROOT5" --session bk5
P5="$ROOT5/page.html"
printf '%s' "$PAGE_HTML" > "$P5"
BAKE_FAILED=0
for i in $(seq 20); do
  CRAFT_PROJECT_ROOT="$ROOT5" bash "$RUN" bake --session bk5 --file "$P5" >/dev/null 2>&1 & A=$!
  CRAFT_PROJECT_ROOT="$ROOT5" bash "$RUN" bake --session bk5 --file "$P5" >/dev/null 2>&1 & B=$!
  wait "$A" || BAKE_FAILED=$((BAKE_FAILED + 1))
  wait "$B" || BAKE_FAILED=$((BAKE_FAILED + 1))
done
assert_eq "no bake failed" "0 of 40" "$BAKE_FAILED of 40"
assert_eq "the page holds exactly one overlay" "1" "$(grep -c '<script id="ca-overlay">' "$P5" || true)"
assert_eq "no temp file is left beside the page" "page.html" "$(cd "$ROOT5" && ls | tr '\n' ' ' | sed 's/ $//')"
STRIP_FAILED=0
for i in $(seq 20); do
  run_in "$ROOT5" bake --session bk5 --file "$P5" >/dev/null
  CRAFT_PROJECT_ROOT="$ROOT5" bash "$RUN" strip --file "$P5" >/dev/null 2>&1 & A=$!
  CRAFT_PROJECT_ROOT="$ROOT5" bash "$RUN" strip --file "$P5" >/dev/null 2>&1 & B=$!
  wait "$A" || STRIP_FAILED=$((STRIP_FAILED + 1))
  wait "$B" || STRIP_FAILED=$((STRIP_FAILED + 1))
done
assert_eq "no strip failed" "0 of 40" "$STRIP_FAILED of 40"
assert_eq "the page holds no overlay" "$PAGE_HTML" "$(cat "$P5")"
assert_eq "no temp file is left beside the page after the strips" "page.html" "$(cd "$ROOT5" && ls | tr '\n' ' ' | sed 's/ $//')"

# ---------------------------------------------------------------- the option bar
# A page with two or more option containers gets Craft's bar with the sheet.
BAR_SRC="$REPO/skills/artifact/references/mockup-bar.html"
TWO_HTML='<html><body><div id="option-a">a</div><div id="option-b" hidden>b</div></body></html>'
ONE_HTML='<html><body><div id="option-a">a</div></body></html>'
bars_in() { grep -c '<script id="craft-bar">' "$1" || true; }
sheets_in() { grep -c '<script id="ca-overlay">' "$1" || true; }
new_root; ROOT6="$NEW_ROOT"
arm_session "$ROOT6" --session bk6
P7="$ROOT6/mockup.html"

begin_test "bake adds one bar to a page with two options, none to a page with one, and one after three bakes"
printf '%s' "$TWO_HTML" > "$P7"
OUT="$(run_in "$ROOT6" bake --session bk6 --file "$P7")"
assert_eq "it prints what it always has" "BAKED $P7 PORT $PORT" "$OUT"
assert_eq "one bar" "1" "$(bars_in "$P7")"
assert_eq "one sheet" "1" "$(sheets_in "$P7")"
BAR_AT="$(grep -n '<script id="craft-bar">' "$P7" | cut -d: -f1)"
SHEET_AT="$(grep -n '<script id="ca-overlay">' "$P7" | cut -d: -f1)"
BAR_LINES="$(wc -l < "$BAR_SRC" 2>/dev/null | tr -d ' ')"
assert_eq "the bar sits right before the sheet" "$SHEET_AT" "$((${BAR_AT:-0} + ${BAR_LINES:-0}))"
rc=0; sed -n "${BAR_AT:-1},$((${SHEET_AT:-2} - 1))p" "$P7" | sed '1s/^.*\(<script id="craft-bar">\)/\1/' | cmp -s - "$BAR_SRC" || rc=$?
assert_eq "it is the bar file, byte for byte" "0" "$rc"
run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
run_in "$ROOT6" bake --session bk6 --file "$P7" --same-version >/dev/null
assert_eq "one bar after three bakes" "1" "$(bars_in "$P7")"
assert_eq "one sheet after three bakes" "1" "$(sheets_in "$P7")"
printf '%s\n' '<html><body><div id="option-a">a</div><div id="option-b" hidden>b</div>' '<script id="craft-bar">' 'an older bar' '</script>' '</body></html>' > "$P7"
run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
assert_eq "an older bar is replaced" "0 1" "$(grep -c 'an older bar' "$P7" || true) $(bars_in "$P7")"
printf '%s' "$ONE_HTML" > "$P7"
run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
assert_eq "one option: no bar" "0 1" "$(bars_in "$P7") $(sheets_in "$P7")"
printf '%s' '<html><body><div id="option-a">a</div><!-- <div id="option-b"> --><style>/* id="option-c" */</style><script>const s = "<div id=\"option-b\">";</script></body></html>' > "$P7"
run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
assert_eq "a container only quoted in a comment, style or script is not one" "0" "$(bars_in "$P7")"
printf '%s' "<html><body><div id='option-a'>a</div><section class=x id=option-c>c</section></body></html>" > "$P7"
run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
assert_eq "any way of writing the ids counts" "1" "$(bars_in "$P7")"
printf '%s' '<html><body><div id="option-b" hidden>b</div></body></html>' > "$P7"
run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
assert_eq "one option still marked hidden gets the bar, which shows it" "1" "$(bars_in "$P7")"

begin_test "bake with a session that has no port still leaves the bar in"
printf '%s' "$TWO_HTML" > "$P7"
PORT_WAS="$(cat "$ROOT6/.craft/annotations/bk6/port")"
echo "nope" > "$ROOT6/.craft/annotations/bk6/port"
set +e
CRAFT_PROJECT_ROOT="$ROOT6" bash "$RUN" bake --session bk6 --file "$P7" >/dev/null 2>&1
RC=$?
set -e
assert_exit_code "it still exits 1" "1" "$RC"
assert_eq "the bar is in, without the sheet" "1 0" "$(bars_in "$P7") $(sheets_in "$P7")"
echo "$PORT_WAS" > "$ROOT6/.craft/annotations/bk6/port"
printf '%s' "$TWO_HTML" > "$P7"
set +e
CRAFT_PROJECT_ROOT="$ROOT6" bash "$RUN" bake --session never-armed --file "$P7" >/dev/null 2>&1
RC=$?
set -e
assert_exit_code "a session that never came up exits 1" "1" "$RC"
assert_eq "and the bar is in" "1" "$(bars_in "$P7")"
printf '%s' '<html><div id="option-a">a</div><div id="option-b" hidden>b</div></html>' > "$P7"
cp "$P7" "$ROOT6/orig.html"
set +e
CRAFT_PROJECT_ROOT="$ROOT6" bash "$RUN" bake --session bk6 --file "$P7" >/dev/null 2>&1
RC=$?
set -e
rc=0; cmp -s "$P7" "$ROOT6/orig.html" || rc=$?
assert_eq "a page with no </body> is refused and left untouched" "1 0" "$RC $rc"

begin_test "bake then strip gives back the original bytes with a bar"
for ORIGINAL in "$TWO_HTML" $'<html>\n<body>\n<div id="option-a">a</div>\n<div id="option-b" hidden>b</div>\n</body>\n</html>' $'<html>\r\n<body>\r\n<div id="option-a">a</div>\r\n<div id="option-b" hidden>b</div>\r\n</body>\r\n</html>'; do
  printf '%s' "$ORIGINAL" > "$P7"
  cp "$P7" "$ROOT6/orig.html"
  run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
  run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
  assert_eq "the bar went in" "1" "$(bars_in "$P7")"
  run_in "$ROOT6" strip --file "$P7" >/dev/null
  rc=0; cmp -s "$P7" "$ROOT6/orig.html" || rc=$?
  assert_eq "bytes restored exactly" "0" "$rc"
done

begin_test "strip counts the bar and the sheet"
printf '%s' "$TWO_HTML" > "$P7"
run_in "$ROOT6" bake --session bk6 --file "$P7" >/dev/null
assert_eq "two elements stripped" "STRIPPED 2" "$(run_in "$ROOT6" strip --file "$P7")"
assert_eq "none left" "0 0" "$(bars_in "$P7") $(sheets_in "$P7")"
printf '%s' '<body><p>x</p><script>const tag = "<script id=\"craft-bar\">";</script><p>kept</p></body>' > "$P7"
cp "$P7" "$ROOT6/orig.html"
assert_eq "a page that only quotes the bar's tag has nothing to strip" "STRIPPED 0" "$(run_in "$ROOT6" strip --file "$P7")"
printf '%s\n' '<body><script>const tag = `<script id="craft-bar">`;' 'const keep = 1;</script></body>' > "$P7"
cp "$P7" "$ROOT6/orig.html"
assert_eq "nor one that quotes it in a template string" "STRIPPED 0" "$(run_in "$ROOT6" strip --file "$P7")"
rc=0; cmp -s "$P7" "$ROOT6/orig.html" || rc=$?
assert_eq "and keeps every byte" "0" "$rc"

# ---------------------------------------------------------------- mockup live tweaks
# A mockup's polish tweaks go to <session>/live.css through apply --no-run, never
# session.css; a baked page fetches it and answers with its own numbers. The
# harness plays the pages itself: a baked page holds /events under its tab id
# and answers each live event by fetching /live.css and reporting; an annotate
# page holds /changes for a run. Browsers are never opened.
LIVE_WORK="$(make_tmp)" || { echo "could not make a temp folder"; exit 1; }
TMP_ROOTS+=("$LIVE_WORK")
LIVE_HARNESS="$LIVE_WORK/harness.py"
cat > "$LIVE_HARNESS" <<'PY'
import http.client
import json
import os
import re
import signal
import socket
import subprocess
import sys
import threading
import time
from urllib.parse import quote

SCRIPTS_DIR = os.environ["SCRIPTS_DIR"]
WORK = os.environ["LIVE_WORK"]
RUN = os.path.join(SCRIPTS_DIR, "annotate-run.sh")
NOT_OPEN = "the page it came from is not open"
RESULTS = []
CLEANUP = []


def check(desc, ok, detail=""):
    RESULTS.append(desc)
    detail = str(detail).replace("\t", " ").replace("\n", "\\n")[:600]
    print(("ok\t%s" % desc) if ok else ("bad\t%s\t%s" % (desc, detail or "false")), flush=True)


def fake_openers():
    """open, wslview and xdg-open stand-ins that record what they were asked to open."""
    folder = os.path.join(WORK, "bin")
    os.makedirs(folder, exist_ok=True)
    for cmd in ("open", "wslview", "xdg-open"):
        path = os.path.join(folder, cmd)
        with open(path, "w") as fh:
            fh.write('#!/bin/bash\nprintf "%%s %%s\\n" "%s" "$*" >> "%s"\nexit 0\n' % (cmd, os.path.join(WORK, "opened.log")))
        os.chmod(path, 0o755)
    return folder


def opened():
    try:
        with open(os.path.join(WORK, "opened.log")) as fh:
            return fh.read().splitlines()
    except OSError:
        return []


class Project:
    counter = 0

    def __init__(self, name):
        Project.counter += 1
        self.root = os.path.join(WORK, "r%d-%s" % (Project.counter, name))
        os.makedirs(os.path.join(self.root, ".craft"), exist_ok=True)
        self.session = "m1"
        self.dir = os.path.join(self.root, ".craft", "annotations", self.session)
        self.env = {k: v for k, v in os.environ.items()
                    if k.lower() not in ("https_proxy", "http_proxy", "all_proxy", "no_proxy")}
        self.env["CRAFT_ANNOTATE_BOUNDARY_DIR"] = os.path.join(WORK, "boundary")
        self.env["PATH"] = fake_openers() + os.pathsep + os.environ["PATH"]
        CLEANUP.append(self.stop)
        rc, out, _ = self.run("arm", "--owner-pid", str(os.getpid()))
        self.port = int(out.split()[3]) if rc == 0 and out.startswith("SESSION ") else None

    def run(self, verb, *args, stdin=None, session=True):
        cmd = ["bash", RUN, verb, "--root", self.root] + (["--session", self.session] if session else []) + list(args)
        proc = subprocess.run(cmd, capture_output=True, text=True, env=self.env, input=stdin, timeout=60)
        return proc.returncode, proc.stdout, proc.stderr

    def code(self):
        with open(os.path.join(self.dir, "session-code")) as fh:
            return fh.read().strip()

    def text(self, name):
        try:
            with open(os.path.join(self.dir, name)) as fh:
                return fh.read()
        except OSError:
            return None

    def get(self, path):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            conn.request("GET", "%s%scode=%s" % (path, "&" if "?" in path else "?", self.code()))
            resp = conn.getresponse()
            return resp.status, resp.read().decode("utf-8", "replace")
        finally:
            conn.close()

    def stop(self):
        try:
            with open(os.path.join(self.dir, "listener.pid")) as fh:
                os.kill(int(fh.read().strip()), signal.SIGKILL)
        except (OSError, ValueError):
            pass


class Stream:
    """One page holding a stream: a baked page on /events, or an annotate page on
    /changes. A baked page answers each live event by fetching /live.css and
    reporting what it holds; every event it was sent is kept."""

    def __init__(self, port, code, page, path="/events", run=None, answer=True):
        self.port, self.code, self.page, self.path, self.run, self.answer = port, code, page, path, run, answer
        self.view = os.urandom(16).hex()
        self.data = b""
        self.sheets = []
        self.replies = []
        self.lock = threading.Lock()
        query = "code=%s&view=%s&page=%s" % (code, self.view, quote(page, safe=""))
        if run:
            query += "&run=" + quote(run, safe="")
        self.loaded = self.fetch("/live.css") if path == "/events" else None
        self.sock = socket.create_connection(("127.0.0.1", port), 5)
        self.sock.sendall(("GET %s?%s HTTP/1.1\r\nHost: 127.0.0.1:%d\r\n\r\n" % (path, query, port)).encode())
        threading.Thread(target=self._read, daemon=True).start()
        CLEANUP.append(self.close)
        self.wait_for(": connected")

    def fetch(self, path):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            conn.request("GET", "%s?code=%s" % (path, self.code))
            resp = conn.getresponse()
            return resp.read().decode("utf-8", "replace") if resp.status == 200 else None
        finally:
            conn.close()

    def _read(self):
        seen = set()
        while True:
            try:
                piece = self.sock.recv(65536)
            except OSError:
                piece = b""
            if not piece:
                return
            with self.lock:
                self.data += piece
                text = self.data.decode("latin-1")
            found = re.search(r"event: view\ndata: ([0-9a-f]+)\n", text)
            if found:
                self.view = found.group(1)
            for kind, raw in re.findall(r"event: (live|sheet)\ndata: (.*)\n", text):
                job = json.loads(raw)
                if job["id"] in seen:
                    continue
                seen.add(job["id"])
                self.sheets.append((kind, job))
                if self.answer and kind == "live":
                    threading.Thread(target=self._answer, args=(job,), daemon=True).start()

    def wait_for(self, needle, seconds=5):
        deadline = time.time() + seconds
        while time.time() < deadline:
            with self.lock:
                if needle in self.data.decode("latin-1"):
                    return True
            time.sleep(0.02)
        return False

    def _answer(self, job):
        css = self.fetch("/live.css") or ""
        self.replies.append(("css", css))
        blocks = {}
        for key in job.get("measure", []):
            here = ("/* annotate-key %s */" % key) in css
            blocks[key] = [{"selector": ".t", "matched": 1 if here else 0, "values": {"color": "rgb(9, 9, 9)"} if here else {},
                            "box": {"x": 0, "y": 0, "w": 100, "h": 20}, "top": True, "inView": True, "container": False}]
        body = {"id": job["id"], "view": self.view, "page": self.page, "run": None, "at": "/mockup.html",
                "size": {"w": 900, "h": 600}, "scroll": {"x": 0, "y": 0}, "pageSize": {"w": 900, "h": 700},
                "blocks": blocks, "probes": []}
        self.replies.append(("post", self.post("/applied", body)))

    def post(self, path, body):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            conn.request("POST", "%s?code=%s" % (path, self.code), body=json.dumps(body).encode(),
                         headers={"Content-Type": "application/json"})
            resp = conn.getresponse()
            return resp.status, json.loads(resp.read().decode("utf-8", "replace"))
        finally:
            conn.close()

    def close(self):
        for step in (lambda: self.sock.shutdown(socket.SHUT_RDWR), self.sock.close):
            try:
                step()
            except OSError:
                pass


def block(key, css=".t { color: rgb(9, 9, 9); }"):
    return "/* annotate-key %s */\n%s\n" % (key, css)


def armed(p):
    if p.port is None:
        check("the session arms", False)
        return False
    return True


def mockup_page(p):
    return "file://" + os.path.join(p.root, "mockup.html")


def case_annotate_never_shows():
    p = Project("annotate-then-mockup")
    if not armed(p):
        return
    p.run("begin", "--subject", "annotate first")
    p.run("apply", stdin=block("ann1", ".name { color: rgb(200, 0, 0); }"))
    p.run("clear")
    check("the annotate run's change is in the session's sheet", "annotate-key ann1" in (p.text("session.css") or ""),
          p.text("session.css"))
    page = Stream(p.port, p.code(), mockup_page(p))
    check("a mockup opened later fetches no annotate change at load", page.loaded == "", repr(page.loaded))
    rc, out, err = p.run("apply", "--no-run", stdin=block("tw1"))
    fetched = [css for kind, css in page.replies if kind == "css"]
    check("its tweak reaches it, and what it fetched holds the tweak and never the annotate change",
          rc == 0 and fetched and "annotate-key tw1" in fetched[0] and "ann1" not in fetched[0], "%s %s %s" % (rc, out, fetched))
    check("apply prints the mockup page's own numbers",
          out.splitlines() == ["APPLIED %s view 0,0 900x600 page 900x700" % mockup_page(p),
                               "tw1 .t x1 box 0,0 100x20 visible: color rgb(9, 9, 9)"], out + err)
    check("the page was told its report counts", ("post", (200, {"ok": True, "counted": True})) in page.replies, page.replies)


def case_second_mockup():
    p = Project("second-mockup")
    if not armed(p):
        return
    first = Stream(p.port, p.code(), mockup_page(p))
    p.run("apply", "--no-run", stdin=block("tw1"))
    check("the first mockup's tweak is in live.css", "annotate-key tw1" in (p.text("live.css") or ""), p.text("live.css"))
    first.close()
    rc, out, err = p.run("clear")
    check("clear empties live.css", rc == 0 and p.text("live.css") == "", "%s %r %s" % (rc, p.text("live.css"), err))
    second = Stream(p.port, p.code(), "file://" + os.path.join(p.root, "second.html"))
    check("a second mockup starts with no leftover tweaks", second.loaded == "", repr(second.loaded))


def case_not_open():
    p = Project("not-open")
    if not armed(p):
        return
    rc, out, err = p.run("apply", "--no-run", stdin=block("tw2"))
    check("no mockup page open: NO RECEIPT with the page-not-open reason, exit 0",
          rc == 0 and out.splitlines() == ["NO RECEIPT tw2 " + NOT_OPEN], "%s %r %s" % (rc, out, err))
    check("the tweak is still written to live.css", "annotate-key tw2" in (p.text("live.css") or ""), p.text("live.css"))


def case_isolated():
    p = Project("isolated")
    if not armed(p):
        return
    p.run("begin", "--subject", "annotate open")
    with open(os.path.join(p.dir, "run.json")) as fh:
        run = json.load(fh)
    run_id = "%d@%s" % (run["start_seq"], run["started_at"])
    annotate = Stream(p.port, p.code(), "http://localhost:3000/", path="/changes", run=run_id, answer=False)
    sheet_before = p.text("session.css")
    rc, out, err = p.run("apply", "--no-run", stdin=block("tw3"))
    check("an annotate page connected does not answer for a mockup tweak: NO RECEIPT, page not open",
          rc == 0 and out.splitlines() == ["NO RECEIPT tw3 " + NOT_OPEN], "%s %r %s" % (rc, out, err))
    time.sleep(0.3)
    check("the annotate page is sent no event for the mockup tweak", annotate.sheets == [], annotate.sheets)
    check("apply --no-run never writes session.css", p.text("session.css") == sheet_before, p.text("session.css"))
    status, body = p.get("/live.css")
    check("live.css serves the tweak on the listener's own port", status == 200 and "annotate-key tw3" in body, "%s %s" % (status, body))
    baked = Stream(p.port, p.code(), mockup_page(p), answer=False)
    rc, out, err = p.run("apply", "--no-run", stdin=block("tw4"))
    live_jobs = [job for kind, job in baked.sheets if kind == "live"]
    forged = annotate.post("/applied", {"id": live_jobs[0]["id"] if live_jobs else "x", "view": annotate.view,
                                        "page": mockup_page(p), "run": None, "blocks": {}, "probes": []})
    check("a report for a mockup tweak from an annotate page never counts", forged == (200, {"ok": True, "counted": False}), forged)
    rc, out, err = p.run("apply", stdin=block("ann2"))
    time.sleep(0.3)
    check("an annotate change is never sent to the mockup page, which got its own tweak alone",
          [k for k, _ in baked.sheets] == ["live"], baked.sheets)


def case_drop():
    p = Project("drop")
    if not armed(p):
        return
    page = Stream(p.port, p.code(), mockup_page(p))
    p.run("apply", "--no-run", stdin=block("tw5") + block("tw6", ".u { margin: 2px; }"))
    rc, out, err = p.run("apply", "--no-run", "--drop", "tw5", stdin="")
    live = p.text("live.css") or ""
    check("a dropped key leaves live.css and the other stays", "tw5" not in live and "annotate-key tw6" in live, live)
    check("apply prints the drop in the page's block",
          rc == 0 and out.splitlines() == ["APPLIED %s view 0,0 900x600 page 900x700" % mockup_page(p), "tw5 dropped"], "%s %r %s" % (rc, out, err))
    rc, out, err = p.run("apply", "--no-run", "--tried")
    check("--tried with --no-run is refused", rc == 1 and err.strip() == "annotate-run: --tried and --no-run do not go together", "%s %r" % (rc, err))


def case_flow_command():
    p = Project("flow-command")
    if not armed(p):
        return
    plugin = os.path.dirname(os.path.dirname(SCRIPTS_DIR))
    with open(os.path.join(plugin, "commands", "references", "mockup-inline.md"), encoding="utf-8") as fh:
        fences = re.findall(r"^```bash\n(.*?)^```$", fh.read(), re.M | re.S)
    tweak = [f for f in fences if 'apply --session "<id>" --no-run' in f]
    check("the flow shows one command for a live tweak", len(tweak) == 1, tweak)
    if len(tweak) != 1:
        return
    # Quotes, and what an unquoted heredoc would change: a variable, a backtick pair and backslashes.
    css = ".t::before { content: 'New $HOME `echo ran` \\\\ \\$5'; font-family: 'Source Sans 3', \"Old Face\"; }"
    command = tweak[0]
    for name, value in (("<id>", p.session), ("<key>", "quoted"), ("<selector> { <property>: <value>; }", css)):
        check("the command has a place for %s" % name, name in command, command)
        command = command.replace(name, value)
    proc = subprocess.run(["bash", "-c", command], capture_output=True, text=True, timeout=60, cwd=p.root,
                          env=dict(p.env, CLAUDE_PLUGIN_ROOT=plugin, CRAFT_PROJECT_ROOT=p.root))
    check("CSS holding quotes, $HOME, backticks and backslashes reaches live.css as written", p.text("live.css") == block("quoted", css),
          "%s %r %s" % (proc.returncode, p.text("live.css"), proc.stderr))


def case_show():
    p = Project("show")
    if not armed(p):
        return
    target = os.path.join(p.root, "my mockup.html")
    with open(target, "w") as fh:
        fh.write("<html><body>x</body></html>")
    before = len(opened())
    proc = subprocess.run(["bash", RUN, "show", "--file", target], capture_output=True, text=True, env=p.env,
                          cwd=p.root, timeout=30)
    check("show opens the file's address in the default browser, with no session",
          proc.returncode == 0 and opened()[before:] == ["open file://" + quote(target)], "%s %r %r" % (proc.returncode, opened()[before:], proc.stderr))
    proc = subprocess.run(["bash", RUN, "show", "--file", "my mockup.html"], capture_output=True, text=True, env=p.env,
                          cwd=p.root, timeout=30)
    check("a relative file name opens as its absolute address",
          proc.returncode == 0 and opened()[-1:] == ["open file://" + quote(os.path.realpath(target))], "%s %r" % (proc.returncode, opened()[-1:]))
    proc = subprocess.run(["bash", RUN, "show", "--file", os.path.join(p.root, "missing.html")], capture_output=True,
                          text=True, env=p.env, timeout=30)
    check("a missing file exits 1 with the exact line",
          proc.returncode == 1 and proc.stderr.strip() == "annotate-run: no such file: " + os.path.join(p.root, "missing.html"),
          "%s %r" % (proc.returncode, proc.stderr))


if __name__ == "__main__":
    try:
        globals()["case_" + sys.argv[1]]()
    finally:
        for stop in reversed(CLEANUP):
            try:
                stop()
            except Exception:
                pass
    if not RESULTS:
        check("the case made at least one check", False)
PY

# live_case <name> <description> - one named test: each line the harness case
# prints becomes one assertion here
live_case() {
  local name="$1" desc="$2" out rc=0 verdict what detail checks=0
  begin_test "$desc"
  out="$(cd "$LIVE_WORK" && SCRIPTS_DIR="$SCRIPTS_DIR" LIVE_WORK="$LIVE_WORK" python3 "$LIVE_HARNESS" "$name" 2>"$LIVE_WORK/$name.stderr")" || rc=$?
  while IFS=$'\t' read -r verdict what detail; do
    case "$verdict" in
      ok) assert_eq "$what" ok ok; checks=$((checks + 1)) ;;
      bad) assert_eq "$what" ok "$detail"; checks=$((checks + 1)) ;;
    esac
  done <<< "$out"
  if [ "$rc" -ne 0 ] || [ "$checks" -eq 0 ]; then
    assert_eq "the $name case ran to the end" "0" "$rc: $(tail -3 "$LIVE_WORK/$name.stderr" | tr '\n' ' ')"
  fi
}

live_case annotate_never_shows "a finished annotate run's changes never show on a mockup opened later in the same session"
live_case second_mockup "a second mockup starts with no leftover tweaks"
live_case not_open "with no mockup page open, apply --no-run says NO RECEIPT with the page-not-open reason"
live_case isolated "a mockup tweak and an annotate run in one session never answer for each other"
live_case drop "apply --no-run --drop removes a tweak, and --tried does not go with --no-run"
live_case flow_command "the mockup flow's own tweak command sends its CSS unchanged"
live_case show "show --file opens the mockup in the default browser"

finish_tests "test-annotate-bake"

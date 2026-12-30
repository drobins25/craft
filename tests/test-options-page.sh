#!/bin/bash
# test-options-page.sh - options-page.sh, which writes the page Creative Spark's
# options go on: the script's own answers first, then the page itself in headless
# Chrome (scripts/ci/options-page-probe.mjs). The Chrome part skips with a SKIP
# line when there is no Chrome or node, and on GitHub; CRAFT_CI_REQUIRE_BROWSER=1
# makes a missing browser a failure.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

PAGE_SH="$SCRIPTS_DIR/options-page.sh"
PROBE="$REPO_ROOT/scripts/ci/options-page-probe.mjs"
ARROW='’'

echo "=== test-options-page.sh ==="
echo ""

WORK=$(make_tmp) || exit 1
# A home of this file's own: one test sets question pages to never, and the
# suite's home folder is shared by every file running beside this one.
FAKE_HOME=$(make_tmp) || exit 1
trap 'rm_tmp "$WORK" "$FAKE_HOME"' EXIT

# Writes what Claude writes into a fresh frame: the pull, the options, the reason.
cat > "$WORK/fill.py" <<'PY'
import html, json, re, sys
page, spec = sys.argv[1], json.loads(sys.argv[2])
text = open(page, encoding="utf-8").read()
names = spec.get("names", ["Slow Tide", "Paper Trail", "Night Shift"])
picks = spec.get("picks", [0])
e = html.escape
opts = ['<div class="opts">']
for i, name in enumerate(names):
    drawing = spec.get("drawings", {}).get(str(i), '<div class="d-row"><b>Your cart is empty</b><p>Start with something small.</p></div>')
    full = '<template><pre>+--+ --&gt; wireframe %d</pre></template>\n' % (i + 1) if spec.get("templates", True) else ''
    opts.append('<article class="opt"%s>\n<div class="site" role="img" aria-label="A heading and one line.">%s</div>\n'
                '<div class="words">\n<h3>%s</h3>\n<p>What option %d is, in a sentence.</p>\n<p class="but">Its one cost.</p>\n</div>\n%s</article>'
                % (" data-pick" if i in picks else "", drawing, e(name), i + 1, full))
opts.append("</div>")
def region(key, body):
    global text
    pat = re.compile(r"(<!-- craft:%s -->).*(<!-- /craft:%s -->)" % (key, key), re.S)
    if not pat.search(text):
        sys.exit("no %s region" % key)
    text = pat.sub(lambda m: m.group(1) + "\n" + body + "\n" + m.group(2), text)
region("pull", '<p class="today">The pull is between calm and speed.</p>')
region("options", "\n".join(opts))
region("why", '<p class="why">it keeps the page quiet.</p>')
if spec.get("style"):
    text = text.replace('<style id="craft-drawings">', '<style id="craft-drawings">\n' + spec["style"])
open(page, "w", encoding="utf-8").write(text)
PY
fill() { python3 "$WORK/fill.py" "$1" "${2:-"{}"}"; }

PROJ="$WORK/a project"
mkdir -p "$PROJ/.craft/backlog" "$PROJ/.craft/design" "$PROJ/.craft/cycles/1-c/stories"
printf -- '---\nname: empty-cart\ntitle: "Checkout empty state"\nstatus: active\n---\n' > "$PROJ/.craft/backlog/empty-cart.md"
# run <args...>: the script from inside the project, with the fake home.
run() { (cd "$PROJ" && HOME="$FAKE_HOME" bash "$PAGE_SH" "$@"); }
# try <args...>: sets OUT (stdout), ERR and RC.
try() {
  RC=0
  OUT=$(run "$@" 2>"$WORK/err") || RC=$?
  ERR=$(cat "$WORK/err")
}
page_of() { printf '%s\n' "$1" | sed -n 's/^PAGE //p'; }
pages() { (cd "$PROJ/.craft/artifacts" 2>/dev/null && ls | wc -l | tr -d ' ') || echo 0; }
TODAY=$(date +%Y-%m-%d)

begin_test "new for a story in a folder with spaces, twice in a day"
try new --story "$PROJ/.craft/backlog/empty-cart.md"
assert_exit_code "exits 0" 0 "$RC"
FIRST="$PROJ/.craft/artifacts/$TODAY-empty-cart-options.html"
assert_eq "prints the page, then the look" "PAGE $FIRST
LOOK none saved" "$OUT"
assert_file_exists "the page is there" "$FIRST"
cp "$FIRST" "$WORK/first.copy" 2>/dev/null || true
try new --story ".craft/backlog/empty-cart.md"
assert_eq "the second gets -2 and an absolute path" "$PROJ/.craft/artifacts/$TODAY-empty-cart-options-2.html" "$(page_of "$OUT")"
assert_eq "the first is untouched" "same" "$(cmp -s "$FIRST" "$WORK/first.copy" && echo same || echo changed)"
echo ""

begin_test "tokens file with colors, with only {{ placeholders, and none"
TOKENS="$PROJ/.craft/design/tokens.yaml"
printf '# Unfilled values look like {{THIS}}\ncolors:\n  primary: "#2563EB"  # was {{PRIMARY}}\n' > "$TOKENS"
try new --story "$PROJ/.craft/backlog/empty-cart.md"
assert_eq "colors: the path" "LOOK $TOKENS" "$(printf '%s\n' "$OUT" | sed -n 2p)"
printf 'colors:\n  primary: "{{PRIMARY_COLOR}}"\n  text: "#111111"\n' > "$TOKENS"
try new --story "$PROJ/.craft/backlog/empty-cart.md"
assert_eq "a placeholder left: none saved" "LOOK none saved" "$(printf '%s\n' "$OUT" | sed -n 2p)"
cp "$TEMPLATES_DIR/craft/design/tokens.yaml" "$TOKENS"
try new --story "$PROJ/.craft/backlog/empty-cart.md"
assert_eq "the untouched template: none saved" "LOOK none saved" "$(printf '%s\n' "$OUT" | sed -n 2p)"
rm -f "$TOKENS"
try new --story "$PROJ/.craft/backlog/empty-cart.md"
assert_eq "no file: none saved" "LOOK none saved" "$(printf '%s\n' "$OUT" | sed -n 2p)"
echo ""

begin_test "question pages set to never"
BEFORE=$(pages)
mkdir -p "$FAKE_HOME/.config/craft"
echo never > "$FAKE_HOME/.config/craft/question-pages"
try new --story "$PROJ/.craft/backlog/empty-cart.md"
assert_exit_code "exits 0" 0 "$RC"
assert_eq "the IN CHAT line" "IN CHAT question pages are set to never" "$OUT"
assert_eq "and no file" "$BEFORE" "$(pages)"
echo always > "$FAKE_HOME/.config/craft/question-pages"
try new --story "$PROJ/.craft/backlog/empty-cart.md"
assert_contains_literal "Settings shows the saved choice" 'data-saved="always"' "$(cat "$(page_of "$OUT")" 2>/dev/null)"
rm -f "$FAKE_HOME/.config/craft/question-pages"
echo ""

begin_test "check on a fresh frame, on two options, on two picks, and on a finished page"
try new --title "Checks"
P=$(page_of "$OUT")
try check "$P"
assert_exit_code "fresh frame: exit 1" 1 "$RC"
assert_eq "fresh frame: NOT READY first" "NOT READY" "$(printf '%s\n' "$OUT" | head -1)"
assert_contains_literal "fresh frame: a slot still holds the frame's words" "a slot still holds the frame's own words" "$OUT"
assert_contains_literal "fresh frame: nothing marked as the pick" "0 options are marked as Claude's pick" "$OUT"
fill "$P" '{"names":["One","Two"]}' || true
try check "$P"
assert_exit_code "two options: exit 1" 1 "$RC"
assert_eq "two options: says so" "NOT READY
2 options; a page has 3 or 4" "$OUT"
fill "$P" '{"picks":[0,1]}' || true
try check "$P"
assert_exit_code "two picks: exit 1" 1 "$RC"
assert_eq "two picks: says so" "NOT READY
2 options are marked as Claude's pick; mark exactly one with data-pick" "$OUT"
fill "$P" '{}' || true
try check "$P"
assert_exit_code "finished: exit 0" 0 "$RC"
assert_eq "finished: READY" "READY 3 options" "$OUT"
fill "$P" '{"templates":false}' || true
try check "$P"
assert_exit_code "options with no template: exit 1" 1 "$RC"
assert_eq "options with no template: each is named" "NOT READY
option A has no <template> holding its full content
option B has no <template> holding its full content
option C has no <template> holding its full content" "$OUT"
fill "$P" '{"names":["One","Two","Three","Four","Five"]}' || true
try check "$P"
assert_contains_literal "five options" "5 options; a page has 3 or 4" "$OUT"
fill "$P" '{"names":["Same","Two","Same"]}' || true
try check "$P"
assert_contains_literal "a name used twice" 'the name "Same" is used twice' "$OUT"
fill "$P" '{"drawings":{"0":"","1":"<div class=\"card\">x</div>","2":"<button>Buy</button>"}}' || true
try check "$P"
assert_contains_literal "an option with no drawing" "option A has no drawing" "$OUT"
assert_contains_literal "a drawing using the page's own class" 'option B'"'"'s drawing uses the class "card"' "$OUT"
assert_contains_literal "a real button in a drawing" "option C's drawing holds a <button>" "$OUT"
fill "$P" '{"drawings":{"0":"<div><div>left open"}}' || true
try check "$P"
assert_exit_code "a tag left open in a drawing: exit 1" 1 "$RC"
assert_contains_literal "and it names the option" "option A has no name" "$OUT"
fill "$P" '{}' || true
python3 - "$P" <<'PY' || true
import re, sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
t = t.replace("The pull is between calm and speed.", " ").replace("it keeps the page quiet.", "")
t = t.replace("<p>What option 1 is, in a sentence.</p>", "").replace('<p class="but">Its one cost.</p>', "", 1)
t = t.replace("<h3>Paper Trail</h3>", "<h3></h3>")
open(p, "w", encoding="utf-8").write(t)
PY
try check "$P"
assert_eq "every missing part is named" "NOT READY
no paragraph about the pull
option A has no words
option A has no cost
option B has no name
no reason for the pick" "$OUT"
echo ""

begin_test "check refuses drawing styles that reach the page, and takes a reason written any way"
try new --title "Styles"
P=$(page_of "$OUT")
fill "$P" '{"style":":root{--surface:#000;--text:serif;--ink:#f00}"}' || true
try check "$P"
assert_eq "project tokens pasted as :root" "NOT READY
the drawing styles reach past the drawings: \":root\" must start with .site" "$OUT"
try new --title "Styles"
P=$(page_of "$OUT")
fill "$P" '{"style":"@import url(\"https://fonts.example/a.css\");\n/* body{} */\n.site{--ink:#f00}\n@media (max-width:500px){.site .d-a,body{margin:0}}\n@keyframes d-in{from{opacity:0}to{opacity:1}}\n.site:is(.ta,.tb) .d-b::after{content:\"}{\"}\n.sitemap p{color:red}"}' || true
try check "$P"
assert_eq "each selector outside .site is named, and only those" "NOT READY
the drawing styles reach past the drawings: \"body\" must start with .site
the drawing styles reach past the drawings: \".sitemap p\" must start with .site" "$OUT"
try new --title "Reason"
P=$(page_of "$OUT")
fill "$P" '{}' || true
python3 - "$P" <<'PY' || true
import re, sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
t = re.sub(r'<p class="why">.*?</p>', '<p class="why"><b>Why I\'d pick A:</b> it keeps the page quiet.</p>', t, flags=re.S)
open(p, "w", encoding="utf-8").write(t)
PY
try check "$P"
assert_eq "written the way the approved page wrote it" "READY 3 options" "$OUT"
echo ""

begin_test "round empties the options in the same file and raises the round"
try new --title "Another go"
P=$(page_of "$OUT")
fill "$P" '{}' || true
mkdir -p "$FAKE_HOME/.config/craft"
echo always > "$FAKE_HOME/.config/craft/question-pages"
BEFORE=$(pages)
try round "$P"
rm -f "$FAKE_HOME/.config/craft/question-pages"
assert_exit_code "exits 0" 0 "$RC"
assert_eq "the same file, and no new one" "PAGE $P $BEFORE" "$OUT $(pages)"
assert_contains_literal "round 2" 'data-round="2"' "$(cat "$P")"
assert_contains_literal "Settings shows the choice saved now" 'data-saved="always"' "$(cat "$P")"
assert_not_contains "the last round's options are gone" "Paper Trail" "$(cat "$P")"
assert_not_contains "and its reason" "keeps the page quiet" "$(cat "$P")"
try check "$P"
assert_contains_literal "check waits for the new ones" "a slot still holds the frame's own words" "$OUT"
echo ""

begin_test "a story file that isn't there, and a page new didn't make handed to round"
BEFORE=$(pages)
try new --story "$PROJ/.craft/backlog/nope.md"
assert_exit_code "missing story: exit 1" 1 "$RC"
assert_contains_literal "missing story: the reason" "options-page: no story file at" "$ERR"
assert_eq "missing story: nothing on stdout" "" "$OUT"
assert_eq "missing story: nothing written" "$BEFORE" "$(pages)"
printf '<html><body>mine</body></html>\n' > "$WORK/other.html"
cp "$WORK/other.html" "$WORK/other.copy"
try round "$WORK/other.html"
assert_exit_code "a foreign page: exit 1" 1 "$RC"
assert_contains_literal "a foreign page: the reason" "options-page: " "$ERR"
assert_contains_literal "a foreign page: says it isn't ours" "isn't a page options-page.sh made" "$ERR"
assert_eq "a foreign page: untouched" "same" "$(cmp -s "$WORK/other.html" "$WORK/other.copy" && echo same || echo changed)"
try new --title "   "
assert_exit_code "an empty title is refused" 1 "$RC"
printf -- '---\nname: cut\ntitle: Cut off\n' > "$PROJ/.craft/backlog/cut.md"
try new --story "$PROJ/.craft/backlog/cut.md"
assert_exit_code "a story cut off before its header closes is refused" 1 "$RC"
rm -f "$PROJ/.craft/backlog/cut.md"
assert_eq "still nothing written" "$BEFORE" "$(pages)"
echo ""

paste_story() { # <paste>: what `story` answers
  printf '%s' "$1" | run story 2>&1
}
MOCK_LINE="None of these, let${ARROW}s mock it up with /craft:mockup."

begin_test "a mockup paste handed to story"
printf -- '---\nname: saved-items\ntitle: Saved items\nstatus: active\n---\n' > "$PROJ/.craft/backlog/saved-items.md"
try new --story "$PROJ/.craft/backlog/saved-items.md"
assert_exit_code "page made" 0 "$RC"
PASTE="Saved items
Which direction speaks to you?
$MOCK_LINE
Stay away from: A. Slow Tide, B. Paper Trail, C. Night Shift
What was off: (blank)"
assert_eq "the story's name" "STORY saved-items" "$(paste_story "$PASTE")"
assert_eq "with Windows line ends and blank lines first" "STORY saved-items" "$(printf '\r\n\r\n%s\r\n' "$PASTE" | sed 's/$/\r/' | run story 2>&1)"
assert_eq "a go-with-all paste" "STORY saved-items" "$(paste_story "Saved items: go with all picks (A. Slow Tide).")"
mv "$PROJ/.craft/backlog/saved-items.md" "$PROJ/.craft/cycles/1-c/stories/3-saved-items.md"
assert_eq "after it moved into a cycle" "STORY saved-items" "$(paste_story "$PASTE")"
printf -- '---\nname: saved-items\ntitle: Wishlist\nstatus: active\n---\n' > "$PROJ/.craft/cycles/1-c/stories/3-saved-items.md"
assert_eq "after its title changed" "STORY saved-items" "$(paste_story "$PASTE")"
printf -- '---\ntitle: No name line\nstatus: active\n---\n' > "$PROJ/.craft/cycles/1-c/stories/7-gift-note.md"
try new --story "$PROJ/.craft/cycles/1-c/stories/7-gift-note.md"
assert_eq "a story with no name: line goes by its file name without the number" "STORY gift-note" "$(paste_story "No name line
Which direction speaks to you?
(blank)")"
echo ""

begin_test "a paste whose title two stories' pages share, one from a page with no story, and one no page has"
for n in first-half second-half; do
  printf -- '---\nname: %s\ntitle: Shared words\n---\n' "$n" > "$PROJ/.craft/backlog/$n.md"
  try new --story "$PROJ/.craft/backlog/$n.md"
done
assert_eq "two stories" "NOTE 2 stories have a page with that name: first-half, second-half" "$(paste_story "Shared words
Which direction speaks to you?
(blank)")"
try new --title "Just a thought"
assert_eq "no story" "NOTE That page wasn't made for a story." "$(paste_story "Just a thought
Which direction speaks to you?
(blank)")"
assert_eq "no page" "NOTE No options page has that name." "$(paste_story "Never made
Which direction speaks to you?
(blank)")"
assert_eq "an empty paste" "NOTE No options page has that name." "$(paste_story "")"
echo ""

begin_test "a title holding quotes, \$HOME and backticks handed to story"
# Written the way create-story.sh writes a title with quotes in it.
printf -- '---\nname: odd-title\ntitle: "Say "hi" to $HOME and `touch %s/ran` & <b>"\n---\n' "$WORK" > "$PROJ/.craft/backlog/odd-title.md"
ODD="Say \"hi\" to \$HOME and \`touch $WORK/ran\` & <b>"
try new --story "$PROJ/.craft/backlog/odd-title.md"
assert_eq "matched as written" "STORY odd-title" "$(paste_story "$ODD
Which direction speaks to you?
(blank)")"
assert_file_not_exists "nothing ran" "$WORK/ran"
printf -- '---\nname: yaml-title\ntitle: "A \\"quoted\\" word"\n---\n' > "$PROJ/.craft/backlog/yaml-title.md"
try new --story "$PROJ/.craft/backlog/yaml-title.md"
assert_eq "an escaped quote reads as a quote" "STORY yaml-title" "$(paste_story 'A "quoted" word
Which direction speaks to you?
(blank)')"
echo ""

# ---- The page itself ------------------------------------------------------

find_chrome() {
  if [ -n "${CRAFT_CI_CHROME:-}" ]; then
    [ -x "$CRAFT_CI_CHROME" ] && echo "$CRAFT_CI_CHROME"
    return
  fi
  local c
  for c in google-chrome google-chrome-stable chromium chromium-browser; do
    if command -v "$c" >/dev/null 2>&1; then command -v "$c"; return; fi
  done
  c="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  [ -x "$c" ] && echo "$c"
}

begin_test "the page in Chrome"
CHROME="$(find_chrome || true)"
NODE="$(command -v node || true)"
MAJOR=$([ -n "$NODE" ] && "$NODE" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)
if [ -n "${GITHUB_ACTIONS:-}" ] && [ "${CRAFT_CI_LIVE:-}" != "1" ] && [ "${CRAFT_CI_REQUIRE_BROWSER:-}" != "1" ]; then
  echo "  SKIP: the Chrome part runs on a maintainer's machine"
elif [ -z "$CHROME" ] || [ "$MAJOR" -lt 22 ]; then
  if [ "${CRAFT_CI_REQUIRE_BROWSER:-}" = "1" ]; then
    assert_eq "a browser and node 22 are there" "yes" "no"
  else
    echo "  SKIP: needs Chrome and node 22 or later"
  fi
else
  printf -- '---\nname: probe-story\ntitle: Checkout empty state\n---\n' > "$PROJ/.craft/backlog/probe-story.md"
  made() { page_of "$(run "$@" 2>/dev/null)"; }
  THREE=$(made new --story "$PROJ/.craft/backlog/probe-story.md") || true
  FOUR=$(made new --title "Four ways in") || true
  HOSTILE_TITLE='A <b>bold</b> & "quoted" 'ran\''s 🎯 </script> title'
  HOSTILE=$(made new --title "$HOSTILE_TITLE") || true
  TALL=$(made new --title "A very long unbroken title Supercalifragilisticexpialidocious_Supercalifragilisticexpialidocious") || true
  # Styled the way a drawing is: one plain .site rule in the drawings block.
  fill "$THREE" '{"style":".site{background:rgb(8, 8, 15);color:rgb(241, 245, 249)}"}' || true
  fill "$FOUR" '{"names":["Slow Tide","Paper Trail","Night Shift","Open\n   Door"],"picks":[1]}' || true
  fill "$HOSTILE" '{"names":["<b>Bold</b> & \"Co\"","It'\''s 🎯","</script><script>window.__bad=1</script>"]}' || true
  assert_eq "check takes names that try to be markup" "READY 3 options" "$(run check "$HOSTILE" 2>&1 || true)"
  BARE=$(made new --title "Bare reason") || true
  fill "$BARE" '{}' || true
  python3 - "$BARE" <<'PY' || true
import re, sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read()
t = re.sub(r'<p class="why">.*?</p>', '<p class="why">it keeps <b>one</b> thing loud.</p>', t, flags=re.S)
open(p, "w", encoding="utf-8").write(t)
PY
  assert_eq "check takes a bare reason" "READY 3 options" "$(run check "$BARE" 2>&1 || true)"
  LONG=$(printf 'unbroken%.0s' $(seq 1 30))
  TALLDRAW=$(printf '<p>A line of the drawing that runs on for a while.</p>%.0s' $(seq 1 40))
  # The approved sample fixed its window at 330px; a drawing copied from it must still grow.
  fill "$TALL" "{\"names\":[\"Slow Tide\",\"$LONG\",\"Night Shift\"],\"drawings\":{\"0\":\"$TALLDRAW\",\"1\":\"<p>$LONG</p><pre>$LONG</pre>\"},\"style\":\".site{height:330px}\"}" || true
  PROBE_OUT=$(cd "$PROJ" && HOME="$FAKE_HOME" CHROME="$CHROME" PROFILE="$WORK/chrome" PAGE_SH="$PAGE_SH" FILL="$WORK/fill.py" \
    THREE="$THREE" BARE="$BARE" FOUR="$FOUR" HOSTILE="$HOSTILE" HOSTILE_TITLE="$HOSTILE_TITLE" TALL="$TALL" "$NODE" "$PROBE" 2>&1) || true
  SEEN=0
  while IFS=$'\t' read -r verdict name detail; do
    case "$verdict" in
      ok) assert_eq "$name" ok ok; SEEN=$((SEEN + 1)) ;;
      bad) assert_eq "$name" "" "$detail"; SEEN=$((SEEN + 1)) ;;
      done) SEEN_DONE=1 ;;
      *) [ -z "$verdict" ] || echo "  probe: $verdict $name $detail" ;;
    esac
  done <<< "$PROBE_OUT"
  assert_eq "the probe ran to its end ($SEEN checks)" "1" "${SEEN_DONE:-0}"
fi
echo ""

finish_tests

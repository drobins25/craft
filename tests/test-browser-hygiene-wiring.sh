#!/bin/bash
# test-browser-hygiene-wiring.sh - Doc-grep coverage for browser hygiene
#
# Section 1: every page script in init and the walkthrough is a function
# expression handed over uncalled. The tool that runs it (evaluate_script, or
# playwright-cli eval) calls what it is given, so a self-invoking snippet runs
# but the tool reports that it is not a function and the returned data is lost.
#
# Later sections append below, above the Summary.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$SCRIPT_DIR/../plugins/craft"
REPO_ROOT="$SCRIPT_DIR/.."

PASS_COUNT=0; FAIL_COUNT=0; TOTAL=0
pass() { PASS_COUNT=$((PASS_COUNT+1)); TOTAL=$((TOTAL+1)); echo "  PASS: $1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT+1)); TOTAL=$((TOTAL+1)); echo "  FAIL: $1"; [ -n "${2:-}" ] && echo "    Expected: $2"; [ -n "${3:-}" ] && echo "    Got:      $3"; return 0; }
skip() { TOTAL=$((TOTAL+1)); echo "  SKIP: $1"; }


INIT="$REPO/commands/craft-init.md"
WALK="$REPO/agents/walkthrough-analyzer.md"

echo "-- Section 1: page scripts are uncalled functions --"

FENCE_DIR="$(mktemp -d)"
trap 'rm -rf "$FENCE_DIR"' EXIT
python3 -I - "$INIT" "$WALK" "$FENCE_DIR" <<'PY'
import re, sys
n = 0
for path in sys.argv[1:3]:
    text = open(path, encoding="utf-8").read()
    for m in re.finditer(r"^```javascript\n(.*?)^```", text, re.S | re.M):
        n += 1
        open(f"{sys.argv[3]}/{n:02d}.js", "w", encoding="utf-8").write(m.group(1))
PY

COUNT=$(ls "$FENCE_DIR" | wc -l | tr -d ' ')
[ "$COUNT" = "7" ] && pass "seven script fences across init and the walkthrough" || fail "seven script fences across init and the walkthrough" "7" "$COUNT"

SELF_CALLED=""
for f in "$FENCE_DIR"/*.js; do
  last=$(grep -v '^[[:space:]]*$' "$f" | tail -1)
  case "$last" in *')()'*|*')();') SELF_CALLED="$SELF_CALLED $(basename "$f")";; esac
done
[ -z "$SELF_CALLED" ] && pass "no fence ends in a self-call" || fail "no fence ends in a self-call" "no fence ending in )()" "$SELF_CALLED"

if command -v node >/dev/null 2>&1; then
  NOT_FN=""
  for f in "$FENCE_DIR"/*.js; do
    t=$(node -e 'const s=require("fs").readFileSync(process.argv[1],"utf8"); console.log(typeof eval("(" + s + ")"))' "$f" 2>/dev/null || echo "ran-or-threw")
    [ "$t" = "function" ] || NOT_FN="$NOT_FN $(basename "$f"):$t"
  done
  [ -z "$NOT_FN" ] && pass "every fence evaluates to a function without running" || fail "every fence evaluates to a function without running" "typeof function" "$NOT_FN"
else
  skip "every fence evaluates to a function without running (node absent)"
fi

grep -qF 'result is not a function' "$INIT" && pass "init states the function rule" || fail "init states the function rule" "phrase 'result is not a function'" "absent"

QUOTED=""
for f in "$FENCE_DIR"/*.js; do
  grep -q "'" "$f" && QUOTED="$QUOTED $(basename "$f")"
done
[ -z "$QUOTED" ] && pass "no fence holds a single quote, so each fits between eval's quotes" || fail "no fence holds a single quote, so each fits between eval's quotes" "none" "$QUOTED"

echo ""
echo "-- Section 3: dial and annotate drive no browser of their own --"

DIAL="$REPO/commands/references/dial-inline.md"
if grep -qiE "login beat|login screen|at most one login|fresh profile" "$DIAL"; then fail "dial has no login step: the page opens in the user's own browser" "no login step" "present"; else pass "dial has no login step: the page opens in the user's own browser"; fi
grep -qF "sign-in screen" "$DIAL" && pass "dial says so and waits when the page shows a sign-in screen" || fail "dial says so and waits when the page shows a sign-in screen" "sign-in screen" "absent"

ANN="$REPO/commands/references/annotate-inline.md"
STEP1=$(awk '/^## Step 1/{f=1;next} /^## Step 2/{f=0} f' "$ANN")
echo "$STEP1" | grep -qF "plain chat" && ! echo "$STEP1" | grep -qF "new_page" && pass "annotate asks for the address in plain chat and opens no DevTools page" || fail "annotate asks for the address in plain chat and opens no DevTools page" "plain chat, no new_page in Step 1" "missing"

for f in commands/references/dial-inline.md commands/references/mockup-inline.md; do
  if grep -q 'chrome-devtools' "$REPO/$f" || grep -q '—' "$REPO/$f"; then fail "$f has no chrome-devtools string or em dash" "neither" "found"; else pass "$f has no chrome-devtools string or em dash"; fi
done

echo ""
echo "-- Section 4: the analyzers check the app with playwright-cli --"

frontmatter() { awk 'NR==1 && $0!="---"{exit} NR>1 && $0=="---"{exit} NR>1{print}' "$1"; }
OLD_WORDS='devtools|mcp|toolsearch|evaluate_script|take_s|list_pages|navigate_page|review-clear|craft-dial|performance_'
SKIPPED_FIRST='Code review only - browser check skipped: <reason>'

for pair in \
  "qa-analyzer|Read, Glob, Grep, WebFetch, Bash" \
  "ux-analyzer|Read, Glob, Grep, WebFetch, Bash" \
  "creative-analyzer|Read, Glob, Grep, WebFetch, Bash" \
  "style-analyzer|Read, Glob, Grep, Bash"; do
  name="${pair%%|*}"
  file="$REPO/agents/$name.md"
  got="$(frontmatter "$file" | grep '^tools:' || true)"
  [ "$got" = "tools: ${pair#*|}" ] && pass "$name: tools are the built-in ones only" || fail "$name: tools are the built-in ones only" "tools: ${pair#*|}" "$got"
  frontmatter "$file" | grep -q '^mcpServers:' && fail "$name: declares no server" "no mcpServers" "present" || pass "$name: declares no server"
  grep -qF 'playwright-cli snapshot -s=<BROWSER>' "$file" && pass "$name: looks at the open page first" || fail "$name: looks at the open page first" "playwright-cli snapshot -s=<BROWSER>" "absent"
  grep -qF "$SKIPPED_FIRST" "$file" && pass "$name: a code review says so on its first line" || fail "$name: a code review says so on its first line" "$SKIPPED_FIRST" "absent"
  grep -qF 'playwright-cli was not allowed to run' "$file" && pass "$name: a refused command has its reason" || fail "$name: a refused command has its reason" "playwright-cli was not allowed to run" "absent"
done

for f in agents/qa-analyzer.md agents/ux-analyzer.md agents/style-analyzer.md agents/creative-analyzer.md commands/craft-analyze.md; do
  hits="$(grep -ciE "$OLD_WORDS" "$REPO/$f" || true)"
  [ "$hits" = 0 ] && pass "$f carries no DevTools or MCP wording" || fail "$f carries no DevTools or MCP wording" "0 lines" "$hits lines"
done

ANALYZE="$REPO/commands/craft-analyze.md"
for lit in 'commands/references/browser-check.md' 'BROWSER: <name>' 'SHOTS: <folder>' 'URL: <app address>' 'browser check skipped: <reason>'; do
  grep -qF -- "$lit" "$ANALYZE" && pass "craft-analyze names $lit" || fail "craft-analyze names $lit" "$lit" "absent"
done

echo ""
echo "-- Section 5: fixes, tweaks, init, taste pass, mockup and story chains --"

has() { # <file> <literal> <what>
  grep -qF -- "$2" "$REPO/$1" && pass "$3" || fail "$3" "$2 in $1" "absent"
}
lacks() { # <file> <extended regex, any case> <what>
  local hits
  hits="$(grep -ciE -- "$2" "$REPO/$1" || true)"
  [ "$hits" = 0 ] && pass "$3" || fail "$3" "0 lines matching $2 in $1" "$hits"
}

FIX=skills/adhoc/references/fix.md
HANDOFF=skills/adhoc/references/fix-handoff.md
TWEAK=skills/adhoc/references/tweak.md
SHELL_SKILL=skills/adhoc/SKILL.md
SMITH=agents/smith.md
INIT_F=commands/craft-init.md
TASTE=commands/references/taste-pass.md
MOCK=commands/references/mockup-inline.md
CHAIN=skills/story-implement/SKILL.md
FINAL=skills/story-build/references/story-final.md
SKIPLINE='browser check skipped: <reason>'

for f in "$SHELL_SKILL" "$FIX" "$HANDOFF" "$TWEAK" "$SMITH" "$INIT_F" hooks/scripts/setup-craft.sh "$TASTE" "$MOCK" "$CHAIN" "$FINAL"; do
  lacks "$f" 'devtools|evaluate_script|take_screenshot|navigate_page|review-clear' "$f names no DevTools tool or leftover clear"
done

got="$(frontmatter "$REPO/$SMITH" | grep '^tools:' || true)"
[ "$got" = "tools: Read, Write, Edit, Bash, Glob, Grep" ] && pass "smith: tools are the built-in ones only" || fail "smith: tools are the built-in ones only" "tools: Read, Write, Edit, Bash, Glob, Grep" "$got"
lacks "$SMITH" 'toolsearch|mcp' "smith loads no tools and no server"
has "$SMITH" 'browser-run.sh" open' "smith opens its own browser"
has "$SMITH" 'browser-run.sh" close' "smith closes its own browser"
has "$SMITH" 'BROWSER: ready' "smith takes the ready line from its brief"
has "$SMITH" 'BROWSER: none - <reason>' "smith takes the none line from its brief"
grep -E '^\*\*Notices:\*\*' "$REPO/$SMITH" | grep -qF 'NOTICE' && pass "smith's Notices field carries a NOTICE line" || fail "smith's Notices field carries a NOTICE line" "NOTICE on the Notices field" "absent"

has "$HANDOFF" 'commands/references/browser-check.md' "the fix hand-off follows the browser check steps"
has "$HANDOFF" 'BROWSER: ready' "the brief can say the browser is ready"
has "$HANDOFF" 'BROWSER: none - <reason>' "the brief can say why there is no browser"
has "$HANDOFF" "$SKIPLINE" "the done message carries the skipped line"
has "$HANDOFF" 'browser-run.sh" close' "the caller closes its own run"
has "$HANDOFF" 'the page needs a sign-in' "the caller signs in when Smith met a sign-in page"

has "$FIX" "$SKIPLINE" "a fix with no browser says so under Checked"
has "$FIX" 'the fix stays `status: applied`' "a fix with no browser stays applied"
has "$FIX" 'the page needs a sign-in' "a sign-in page mid-fix is reported as skipped"
has "$FIX" 'browser-run.sh" open' "the fix flow opens craft's browser"
has "$FIX" 'playwright-cli screenshot --filename="<SHOTS>/' "the fix flow takes pictures into SHOTS"

has "$SHELL_SKILL" 'browser-run.sh" open' "the look before sorting opens craft's browser"
has "$SHELL_SKILL" 'browser-run.sh" close' "the shell closes what it opened"

has "$TWEAK" 'browser-run.sh" open' "a tweak opens craft's browser"
has "$TWEAK" 'browser-run.sh" close' "a tweak closes craft's browser"
has "$TWEAK" 'from the before-picture until the record is accepted or abandoned' "a tweak keeps one run"
has "$TWEAK" 'what the pictures showed' "the tweak record says what the pictures showed"
has "$TWEAK" "$SKIPLINE" "a tweak with no browser says so"
has "$TWEAK" 'never send a command to a closed run' "a tweak sends nothing to a closed run"

INSPIRE="$(awk '/^\*\*Extract from the source site:\*\*/{f=1} /^\*\*After extraction, ask the loop question:\*\*/{f=0} f' "$REPO/$INIT_F")"
for lit in 'browser-run.sh" ready' 'open --fresh --url' 'WebFetch' 'playwright-cli eval' 'less accurate'; do
  printf '%s\n' "$INSPIRE" | grep -qF -- "$lit" && pass "init's inspiration step names $lit" || fail "init's inspiration step names $lit" "$lit" "absent"
done
printf '%s\n' "$INSPIRE" | grep -qE 'npm install|install-browser|Screenshot saved to|Restarting|restarting' && fail "init offers no install and names no saved picture" "none" "found" || pass "init offers no install and names no saved picture"
lacks "$INIT_F" 'inspiration/screenshots|screenshots/ .*Phase 3' "init keeps no inspiration screenshots folder"

has "$TASTE" 'browser-run.sh" ready' "the taste pass asks whether a browser is ready"
has "$TASTE" "I can't see it live, so I'm pointing from the code" "the taste pass keeps its code-only line"
lacks "$TASTE" 'npm install|install-browser|craft:browser' "the taste pass offers no install"

has "$MOCK" "open --fresh --url 'file://<mockup folder>/mockup.html'" "mockup checks the page in a fresh browser"
has "$MOCK" 'playwright-cli console error -s=<BROWSER>' "mockup reads the console errors"
has "$MOCK" 'playwright-cli eval ' "mockup runs one eval"
has "$MOCK" 'playwright-cli resize ' "mockup resizes for phone sizes"
has "$MOCK" 'browser-run.sh" close --name <BROWSER>' "mockup closes the check's browser"
has "$MOCK" "$SKIPLINE" "mockup says the skipped line"
lacks "$MOCK" 'about:blank|devtools-launch' "mockup keeps no tab to park and no launcher notice"

has "$CHAIN" 'commands/references/browser-check.md' "the story list asks for a sign-in once, up front"
has "$CHAIN" 'once for the whole list' "one sign-in covers the whole list"
sign_line="$(grep -nF 'once for the whole list' "$REPO/$CHAIN" | head -1 | cut -d: -f1 || true)"
launch_line="$(grep -nF 'Launch one background agent of type craft:wright' "$REPO/$CHAIN" | head -1 | cut -d: -f1 || true)"
[ -n "$sign_line" ] && [ "$sign_line" -lt "$launch_line" ] && pass "the sign-in comes before the first launch" || fail "the sign-in comes before the first launch" "before line $launch_line" "${sign_line:-absent}"

for lit in 'browser-run.sh' 'playwright-cli' 'hidden' 'a real blocker'; do
  grep -F 'browser-run.sh' "$REPO/$FINAL" | grep -qF -- "$lit" && pass "story-final's web page line names $lit" || fail "story-final's web page line names $lit" "$lit on the browser-run.sh line" "absent"
done

SETUP_DIR="$(mktemp -d)"
(cd "$SETUP_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_PLUGIN_ROOT="$REPO" bash "$REPO/hooks/scripts/setup-craft.sh" ui >/dev/null 2>&1) || true
[ -d "$SETUP_DIR/.craft/inspiration" ] && [ ! -e "$SETUP_DIR/.craft/inspiration/screenshots" ] \
  && pass "setup makes no inspiration screenshots folder" || fail "setup makes no inspiration screenshots folder" ".craft/inspiration without screenshots/" "$(ls "$SETUP_DIR/.craft/inspiration" 2>&1)"
rm -rf "$SETUP_DIR"

echo ""
echo "-- Section 6: craft ships nothing for the browser, and the public pages say so --"

README="$REPO_ROOT/README.md"

for gone in .mcp.json hooks/scripts/devtools-launch.cjs agents/playwright-browser.md skills/browser; do
  [ ! -e "$REPO/$gone" ] && pass "$gone is gone" || fail "$gone is gone" "absent" "present"
done

# The two files that match give advice about Chrome's own tools.
# Only files that ship: the engine writes ignored type stubs into the plugin folder.
HITS="$(cd "$REPO" && git ls-files -co --exclude-standard | while IFS= read -r f; do
    if [ -f "$f" ] && grep -qiE 'chrome[- ]devtools|devtools-launch|mcp__' "$f"; then printf '%s\n' "$f"; fi
  done | LC_ALL=C sort | tr '\n' ' ')"
[ "$HITS" = "agents/alchemist.md templates/craft/design/animations.md " ] \
  && pass "only the Chrome advice lines name DevTools" \
  || fail "only the Chrome advice lines name DevTools" "agents/alchemist.md templates/craft/design/animations.md" "$HITS"

STALE="$(grep -rnIE 'craft:browser|playwright-browser|review-clear|devtools-launch|CRAFT_DEVTOOLS|skills/browser' "$REPO" "$README" "$REPO_ROOT/DESIGN.md" || true)"
[ -z "$STALE" ] && pass "no shipped file or public page names a removed piece" \
  || fail "no shipped file or public page names a removed piece" "no line" "$(printf '%s' "$STALE" | cut -c1-140 | head -12)"

# take_snapshot is left out: an unrelated snapshot script has a function by that name.
TOOLS="$(cd "$REPO" && git ls-files -co --exclude-standard | while IFS= read -r f; do
    if [ -f "$f" ]; then grep -HnIE 'evaluate_script|take_screenshot|navigate_page|list_pages|new_page|accessibility_audit|lighthouse_|`lighthouse`' "$f" || true; fi
  done)"
[ -z "$TOOLS" ] && pass "no shipped file names a DevTools tool" \
  || fail "no shipped file names a DevTools tool" "no line" "$(printf '%s' "$TOOLS" | cut -c1-90)"

echo ""
echo "-- Section 7: a check covers this folder's app and stops no other --"
# These read the instructions. They do not show that Claude follows them.

CHECK=commands/references/browser-check.md
REASONS="$(awk '/^## 1\. /{exit} 1' "$REPO/$CHECK")"
ADDRESS="$(awk '/^## 2\. /{f=1;next} /^## /{f=0} f' "$REPO/$CHECK")"
for lit in 'lsof -a -p <pid> -d cwd -Fn' 'Get-NetTCPConnection -LocalPort <port> -State Listen' 'Get-CimInstance Win32_Process -Filter "ProcessId=<pid>"' '`node_modules` that another worktree also runs from' 'git rev-parse --show-toplevel' "Never stop another folder's app" 'never stop it either'; do
  printf '%s\n' "$ADDRESS" | grep -qF -- "$lit" && pass "step 2 keeps: $lit" || fail "step 2 keeps: $lit" "$lit" "absent"
done
for reason in "another folder's app is on this app's port" "could not tell which folder the running app came from"; do
  printf '%s\n' "$REASONS" | grep -qF -- "$reason" && printf '%s\n' "$ADDRESS" | grep -qF -- "$reason" \
    && pass "listed and used in step 2: $reason" || fail "listed and used in step 2: $reason" "in both places" "absent from one"
done
for f in commands/craft-analyze.md commands/craft-cycle-complete.md "$SHELL_SKILL" "$TWEAK" "$FIX" "$HANDOFF" "$CHAIN" "$FINAL" "$TASTE"; do
  has "$f" 'commands/references/browser-check.md' "$f reaches the browser check steps"
done
has "$FINAL" 'settle the address as step 2 of' "a story build settles whose app it opens"
has "$FINAL" 'give skipping the check as your pick' "a build that can't tell never picks yes"
has "$FIX" 'the reason step 2 of `browser-check.md` gave' "a fix can give the reason step 2 gave"
has "$TASTE" "needs this folder's app running" "the taste pass looks only at this folder's app"
has "$HANDOFF" 'the one step 2 settled' "Smith gets the address that was settled"
has commands/craft-cycle-complete.md '`SHOTS:` and `URL:`' "the cycle walkthrough gets the address that was settled"

# --- append new sections above this line ---

echo ""
echo "-- Summary --"
echo "Total:  $TOTAL"
echo "Passed: $PASS_COUNT"
echo "Failed: $FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ] || exit 1

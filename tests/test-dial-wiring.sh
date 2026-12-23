#!/bin/bash
# test-dial-wiring.sh — Doc-grep coverage for /craft:dial wiring
#
# Freezes three contracts:
#   1. Every chrome-devtools browser entry point runs the canonical dial clear
#      (the literal `craft-dial-style` is the fingerprint), and the live sweep
#      fails when a NEW browser-touching file appears that neither carries the
#      clear nor is excluded with a written reason.
#   2. The dial flow files keep their load-bearing rules (timid-candidate rule,
#      degradation rungs, no-AskUserQuestion discipline, injection handles).
#   3. The tweak record template carries dial lineage without disturbing the
#      mockup port path or the Taste Pass counter's input field.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$SCRIPT_DIR/../plugins/craft"

PASS_COUNT=0; FAIL_COUNT=0; TOTAL=0
pass() { PASS_COUNT=$((PASS_COUNT+1)); TOTAL=$((TOTAL+1)); echo "  PASS: $1"; }
fail() { FAIL_COUNT=$((FAIL_COUNT+1)); TOTAL=$((TOTAL+1)); echo "  FAIL: $1"; [ -n "${2:-}" ] && echo "    Expected: $2"; [ -n "${3:-}" ] && echo "    Got:      $3"; return 0; }

# The eight files that must carry the canonical clear, named literally. The
# annotate flow is not one: it opens the user's page through craft's own address
# and never drives a browser through chrome-devtools.
CLEAR_CARRIERS=(
  "agents/qa-analyzer.md"
  "agents/ux-analyzer.md"
  "agents/style-analyzer.md"
  "agents/walkthrough-analyzer.md"
  "agents/creative-analyzer.md"
  "skills/browser/SKILL.md"
  "skills/adhoc/references/tweak.md"
  "skills/adhoc/references/fix.md"
)

# Sweep coverage: files the live `grep -rliE "chrome[- ]devtools"` sweep finds that
# must carry the clear (the analyzer agents - their mcpServers frontmatter is
# the machine-readable lowercase marker, so a new browser agent always lands
# in this sweep).
REQUIRED_IN_SWEEP=(
  "agents/qa-analyzer.md"
  "agents/ux-analyzer.md"
  "agents/style-analyzer.md"
  "agents/walkthrough-analyzer.md"
  "agents/creative-analyzer.md"
  "skills/adhoc/references/fix.md"
  "skills/browser/SKILL.md"
)

# Sweep hits that deliberately do NOT carry the clear - each with its reason.
# A new hit that is neither required nor excluded fails the sweep until a
# conscious decision puts it in one of these arrays.
EXCLUSIONS=(
  "commands/craft-analyze.md"           # describes analyzer browser access; the analyzers themselves carry the clear
  "commands/craft-init.md"              # drives the browser but always navigates fresh URLs first - the reload wipes any injection
  "agents/alchemist.md"                 # names the DevTools product in performance advice; never drives a browser
  "agents/smith.md"                     # runs the fix flow in references/fix.md, which carries the clear
  "commands/references/taste-pass.md"   # prose reference; the actual browsing happens in the tweak flow, which carries the clear
)

echo "=== test-dial-wiring.sh ==="
echo ""

echo "-- Test: clear literal present in all eight browser-touching entry points --"
for f in "${CLEAR_CARRIERS[@]}"; do
  if grep -q "craft-dial-style" "$REPO/$f"; then
    pass "clear named in $f"
  else
    fail "clear named in $f" "literal craft-dial-style present" "absent"
  fi
done

echo "-- Test: live sweep finds no unaccounted browser entry point --"
SWEEP_HITS=$(cd "$REPO" && grep -rliE "chrome[- ]devtools" agents/ commands/ skills/ 2>/dev/null | sort)
ACCOUNTED=$(printf '%s\n' "${REQUIRED_IN_SWEEP[@]}" "${EXCLUSIONS[@]}" | sort)
if [ "$SWEEP_HITS" = "$ACCOUNTED" ]; then
  pass "sweep hits equal required-plus-exclusions"
else
  fail "sweep hits equal required-plus-exclusions" "$(echo "$ACCOUNTED" | tr '\n' ' ')" "$(echo "$SWEEP_HITS" | tr '\n' ' ')"
fi
if printf '%s\n' "${REQUIRED_IN_SWEEP[@]}" | grep -q "playwright-browser"; then
  fail "playwright-browser NOT in the required list" "absent - it drives playwright-cli, requiring it would be a false coverage claim" "present"
else
  pass "playwright-browser NOT in the required list"
fi

echo "-- Test: the annotate flow and its shell name no chrome-devtools connection --"
for f in commands/references/annotate-inline.md commands/craft-annotate.md; do
  if grep -qiE "chrome[- ]devtools" "$REPO/$f"; then
    fail "$f names no chrome-devtools connection" "absent" "present"
  else
    pass "$f names no chrome-devtools connection"
  fi
done

echo "-- Test: dial-inject.md names all three handles --"
for handle in "craft-dial-style" "craft-dial-panel" "dataset.craftDial"; do
  grep -q "$handle" "$REPO/commands/references/dial-inject.md" && pass "handle $handle named" || fail "handle $handle named"
done

echo "-- Test: tweak template carries dial lineage without disturbing its neighbors --"
grep -q "^dial: " "$REPO/skills/adhoc/references/tweak.md" && pass "dial: field in tweak template" || fail "dial: field in tweak template"
for field in "^mockup: " "^reapplies: " "^grew_from: " "taste:"; do
  grep -q "$field" "$REPO/skills/adhoc/references/tweak.md" && pass "tweak template still carries ${field#^}" || fail "tweak template still carries ${field#^}"
done

echo "-- Test: dial-inline.md states the load-bearing rules --"
grep -q "Never let every position be timid" "$REPO/commands/references/dial-inline.md" && pass "timid-candidate rule stated verbatim" || fail "timid-candidate rule stated verbatim"
for rung in "(a)" "(b)" "(c)" "(d)" "(e)"; do
  grep -qF -- "**$rung" "$REPO/commands/references/dial-inline.md" && pass "degradation rung $rung named" || fail "degradation rung $rung named"
done

echo "-- Test: AskUserQuestion appears in dial files only under a prohibition, and at least once --"
AUQ_LINES=$(grep -h "AskUserQuestion" "$REPO/commands/craft-dial.md" "$REPO/commands/references/dial-inline.md" || true)
AUQ_COUNT=$(printf '%s\n' "$AUQ_LINES" | grep -c "AskUserQuestion" || true)
if [ "$AUQ_COUNT" -eq 0 ]; then
  fail "prohibition lines exist" "at least one AskUserQuestion prohibition" "zero mentions - the prohibitions vanished"
else
  pass "prohibition lines exist ($AUQ_COUNT)"
  BAD=$(printf '%s\n' "$AUQ_LINES" | grep -iv "never" || true)
  if [ -z "$BAD" ]; then
    pass "every AskUserQuestion mention sits on a prohibition line"
  else
    fail "every AskUserQuestion mention sits on a prohibition line" "all lines contain never/NEVER" "$BAD"
  fi
fi

echo "-- Test: routing index lines, warm and cold --"
ORCH="$REPO/reference/orchestration-index.min"
COLD="$REPO/reference/cold-start-index.min"
DIAL_ROW=$(grep "inline-mention dial offer" "$ORCH" || true)
if [ -n "$DIAL_ROW" ] && printf '%s' "$DIAL_ROW" | grep -q "NOT AskUserQuestion"; then
  pass "orchestration-index has a dial routing line naming the inline-mention discipline"
else
  fail "orchestration-index dial routing line" "row with inline-mention dial offer (NOT AskUserQuestion)" "${DIAL_ROW:-absent}"
fi
MOCKUP_ROW=$(grep "inline-mention mockup offer" "$ORCH" || true)
DIAL_LEN=$(printf '%s' "$DIAL_ROW" | wc -c | tr -d ' ')
MOCKUP_LEN=$(printf '%s' "$MOCKUP_ROW" | wc -c | tr -d ' ')
if [ "$DIAL_LEN" -le "$MOCKUP_LEN" ] && [ "$DIAL_LEN" -gt 0 ]; then
  pass "dial routing line ($DIAL_LEN chars) no longer than the mockup-offer line ($MOCKUP_LEN)"
else
  fail "dial routing line no longer than mockup's" "<= $MOCKUP_LEN chars" "$DIAL_LEN chars"
fi
if grep -q "\.craft/dials" "$ORCH"; then
  fail "no .craft/dials STATE line in orchestration-index" "the corpus has no orchestrator-facing state - the omission is deliberate" "a .craft/dials line exists"
else
  pass "no .craft/dials STATE line in orchestration-index (deliberate omission held)"
fi
grep -q "|/craft:dial - runs cold" "$COLD" && pass "cold-start-index lists dial under WORKS-NOW" || fail "cold-start-index lists dial under WORKS-NOW"
RIFF_COLD='how does craft work / which flow fits|/craft:guide (explains) | /craft:ask (expert consult) | /craft:riff (thinking partner) - all run cold'
grep -qF -- "$RIFF_COLD" "$COLD" && pass "riff cold-start line byte-identical" || fail "riff cold-start line byte-identical" "$RIFF_COLD" "$(grep 'craft:riff' "$COLD" || echo absent)"

echo ""
echo "-- Test: the dial runs from one page script a dial door loads, asked through annotate-run.sh dial --"
DI="$REPO/commands/references/dial-inject.md"
DL="$REPO/commands/references/dial-inline.md"
DIAL_SOURCE="$(awk '$0 == "```dial-source" {on=1; next} on && $0 == "```" {exit} on {print}' "$DI")"
[ "$(grep -c '^```dial-source$' "$DI" || true)" = "1" ] && pass "dial-inject holds one dial-source fence" || fail "dial-inject holds one dial-source fence" "1" "$(grep -c '^```dial-source$' "$DI" || true)"
if command -v node >/dev/null 2>&1; then
  printf '%s\n' "$DIAL_SOURCE" > "${TMPDIR:-/tmp}/craft-dial-source-$$.js"
  node --check "${TMPDIR:-/tmp}/craft-dial-source-$$.js" 2>/dev/null && pass "the dial page script parses" || fail "the dial page script parses" "valid JavaScript" "a syntax error"
  rm -f "${TMPDIR:-/tmp}/craft-dial-source-$$.js"
fi
for f in "$DI" "$DL"; do
  if grep -q "evaluate_script" "$f"; then fail "$(basename "$f") names no evaluate_script" "absent" "present"; else pass "$(basename "$f") names no evaluate_script"; fi
done
for q in '--measure' '--show' '--letter' '--read' '--comments' '--clear'; do
  grep -qF -- "dial $q" "$DI" && pass "dial-inject names the dial $q question" || fail "dial-inject names the dial $q question" "dial $q" "absent"
done
for line in 'annotate-run: no dial page is open' 'annotate-run: the dial page did not answer' 'annotate-run: nothing is on the dial' 'annotate-run: letter <x> is missing'; do
  grep -qF -- "$line" "$DI" && pass "dial-inject states the line: $line" || fail "dial-inject states the line: $line" "$line" "absent"
done
printf '%s' "$DIAL_SOURCE" | grep -qF '.textContent = String(p.word' && printf '%s' "$DIAL_SOURCE" | grep -qF '.textContent = String(p.detail)' \
  && ! printf '%s' "$DIAL_SOURCE" | grep -qE 'innerHTML = (String\()?(p\.|state\.readout)' \
  && pass "a word, a detail and the readout are drawn as text" || fail "a word, a detail and the readout are drawn as text" "textContent for word and detail, no innerHTML of them" "other"
echo ""
echo "-- Test: what a chosen position showed is read from the page before it is cleared --"
SF="$REPO/commands/references/story-from-dial.md"
for op in MEASURE SHOW LETTER READ COMMENTS CLEAR; do
  grep -q "^### $op\$" "$DI" && pass "dial-inject defines $op" || fail "dial-inject defines $op" "a '### $op' heading" "absent"
done
STEP8_ORDER="$(python3 - "$DL" <<'PYEOF'
import sys
text = open(sys.argv[1], encoding="utf-8").read()
step = text[text.index("## Step 8"):]
read_at, clear_at = step.find("run READ"), step.find("Run CLEAR")
print("ok" if 0 <= read_at < clear_at else "read=%d clear=%d" % (read_at, clear_at))
PYEOF
)"
[ "$STEP8_ORDER" = "ok" ] && pass "Step 8 runs READ before CLEAR" || fail "Step 8 runs READ before CLEAR" "READ first" "$STEP8_ORDER"
grep -qF 'data-craft-dial-injected="<letter>"' "$DI" && pass "an added node's marker carries its position's letter" || fail "an added node's marker carries its position's letter" 'data-craft-dial-injected="<letter>"' "absent"
# READ runs inside the page script: its body is the read function there.
READ_BODY="$(printf '%s\n' "$DIAL_SOURCE" | awk '/const read = letter => /{on=1} on {print} on && /^  };/ {exit}')"
[ -n "$READ_BODY" ] && pass "the page script carries READ" || fail "the page script carries READ" "const read = letter => ..." "absent"
for field in showed applies matched visible added unlettered strays nested keyframes readable; do
  printf '%s' "$READ_BODY" | grep -q "$field" && grep -q "\`$field" "$DI" && pass "READ returns $field and the text explains it" || fail "READ returns $field and the text explains it" "$field in the payload and in the text" "missing from one"
done
grep -qF 'story-from-dial.md' "$DL" && pass "the story exit reads the dial-to-story reference" || fail "the story exit reads the dial-to-story reference" "story-from-dial.md" "absent"
for field in showed applies added unlettered strays nested keyframes readable; do
  grep -q "\`$field" "$SF" && pass "the dial-to-story reference acts on $field" || fail "the dial-to-story reference acts on $field" "$field" "absent"
done

echo ""
echo "-- Summary --"
echo "Total:  $TOTAL"
echo "Passed: $PASS_COUNT"
echo "Failed: $FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ] || exit 1

#!/bin/bash
# test-story-finish-wiring.sh - Pins how the build closes a chunk and how every
# stop leaves the record the progress band reads. Text checks on the command
# files, plus one run of the state script.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

REPO="$SCRIPT_DIR/../plugins/craft"
IMPL="$REPO/commands/craft-story-implement.md"
AUTO="$REPO/commands/craft-story-implement-auto.md"
LOOP="$REPO/commands/references/validate-fix-loop.md"
INDEX="$REPO/reference/orchestration-index.min"
STATE_SH="$REPO/hooks/scripts/update-cycle-state.sh"

# The lines of one section: from the line starting with <heading> up to the next heading.
section() { # <file> <heading>
  awk -v h="$2" 'index($0, h) == 1 { on = 1; print; next } on && (/^# / || /^## / || /^### /) { exit } on' "$1"
}
# The index's lines from one marker up to the next "=" section.
index_section() { # <marker>
  awk -v h="$1" '$0 == h { on = 1; next } on && /^=/ { exit } on' "$INDEX"
}

has() { # <desc> <text> <needle>
  if printf '%s\n' "$2" | grep -qF -- "$3"; then echo "  PASS: $1"; PASS=$((PASS + 1))
  else echo "  FAIL: $1"; echo "    '$3' not found"; FAIL=$((FAIL + 1)); fi
}
lacks() { # <desc> <text> <needle>
  if printf '%s\n' "$2" | grep -qF -- "$3"; then echo "  FAIL: $1"; echo "    '$3' should not be there"; FAIL=$((FAIL + 1))
  else echo "  PASS: $1"; PASS=$((PASS + 1)); fi
}

echo "=== test-story-finish-wiring.sh ==="
echo ""

EACH="$(section "$IMPL" '## Each chunk')"
[ -n "$EACH" ] || { echo "  FAIL: '## Each chunk' section found"; FAIL=$((FAIL + 1)); }

begin_test "Each chunk launches no validator"
others="$(printf '%s\n' "$EACH" | grep -o 'subagent_type: "[^"]*"' | grep -vF 'subagent_type: "craft:implementer"' || true)"
assert_eq "no subagent_type other than craft:implementer in Each chunk" "" "$others"
has "Each chunk still launches the implementer" "$EACH" 'subagent_type: "craft:implementer"'
echo ""

begin_test "a chunk's close appends no validation_completed"
lacks "Each chunk holds no validation_completed" "$EACH" 'validation_completed'
has "the close keeps complete-chunk.sh --not-done" "$EACH" 'complete-chunk.sh --not-done'
has "the close keeps the continuation write" "$EACH" '.craft/.continuation'
lacks "the ACTION line no longer says then validate" "$EACH" 'then validate'
has "the close is step 4, Close the chunk" "$EACH" '4. **Close the chunk**'
lacks "no step 5 or 6 is left in Each chunk" "$EACH" '5. **'
lacks "no step 6 reference is left in the file" "$(cat "$IMPL")" "step 6's"
echo ""

begin_test "the build reads no gate-reconcile"
assert_eq "craft-story-implement.md does not contain gate-reconcile.md" "0" "$(grep -cF 'gate-reconcile.md' "$IMPL" || true)"
echo ""

begin_test "resume reads a half-built chunk from implementer_launched or usage_recorded"
RESUME_D="$(grep -F '   d. Otherwise, chunk N is half-built' "$IMPL")"
has "Resume step d names implementer_launched" "$RESUME_D" 'implementer_launched'
has "Resume step d names usage_recorded" "$RESUME_D" 'usage_recorded'
lacks "Resume step d does not name validation_completed" "$RESUME_D" 'validation_completed'
echo ""

begin_test "step 3 says nothing checks a chunk"
lacks "the 'being checked' example is gone" "$(cat "$IMPL")" 'being checked'
has "step 3 names Story Final as the judge" "$EACH" 'Only Story Final decides whether the story passes.'
lacks "the chunk-validator judge line is gone" "$EACH" 'Only chunk-validator agent results'
echo ""

begin_test "the fix loop names no per-chunk entry"
assert_eq "validate-fix-loop.md has no per-chunk" "0" "$(grep -cF 'per-chunk' "$LOOP" || true)"
assert_eq "validate-fix-loop.md has no Each chunk, step 5" "0" "$(grep -cF 'Each chunk, step 5' "$LOOP" || true)"
has "the fix loop names Finish" "$(head -3 "$LOOP")" '## Finish'
has "the gate line is kept on one line" "$(grep -F 'Before invoking ANY fix skill' "$LOOP")" 'Hold This Session'
echo ""

begin_test "the index's per-chunk loop has no checker"
LOOP_LINES="$(index_section '=LOOP' | awk '/^After all/ { exit } { print }')"
lacks "the =LOOP per-chunk lines name no chunk-validator" "$LOOP_LINES" 'chunk-validator'
has "the =LOOP per-chunk lines keep complete-chunk.sh" "$LOOP_LINES" 'complete-chunk.sh'
CHAIN="$(index_section '=CHAINS' | grep '^story-implement' || true)"
has "the chain's per-chunk part is checkpoint, implementer, the look, complete-chunk" "$CHAIN" '[checkpoint→implementer(Task)→look at the chunk→complete-chunk.sh]×N'
has "the =LOOP per-chunk lines name the look" "$LOOP_LINES" "3.Look at the chunk's changes"
has "the =LOOP per-chunk lines name the snapshot" "$LOOP_LINES" 'story-snapshot.sh take'
echo ""

begin_test "every stop writes the stop record"
STOP='BUILD_STOPPED "<story name>"'
has "When something is off's stop call carries the record" "$(section "$IMPL" '## When something is off')" "$STOP"
has "After four fixes carries the record" "$(section "$IMPL" '### After four fixes')" "$STOP"
has "Contract mismatch carries the record" "$(section "$IMPL" '### Contract mismatch')" "$STOP"
has "the unattended REFINE_COUNT >= 4 stop carries the record" "$(grep -F 'REFINE_COUNT >= 4' "$AUTO")" "$STOP"
FOUR="$(grep -F 'REFINE_COUNT >= 4' "$AUTO")"
lacks "the unattended four-fix stop keeps the story current" "$FOUR" 'clear CURRENT_STORY'
lacks "the unattended four-fix stop keeps the write gate held" "$FOUR" 'write-gate.sh close'
has "the unattended Cycle Stop carries the record" "$(section "$AUTO" '## Cycle Stop')" "$STOP"
has "the stop goes through update-cycle-state.sh" "$(section "$IMPL" '## When something is off')" 'update-cycle-state.sh'
OFF="$(section "$IMPL" '## When something is off')"
has "the stop rule is tied to this session holding the story's gate" "$(printf '%s\n' "$OFF" | grep -F 'BUILD_STOPPED')" "while this session holds the story's write gate"
lacks "the stop rule no longer waits for the first checkpoint" "$OFF" "first checkpoint"
has "a stop after the gate printed other writes nothing" "$OFF" "Stop\" at the take-over question"
has "the take-over Stop answer says it writes no record" "$(section "$IMPL" '### Hold This Session')" "writes no stop record"
has "the unattended Cycle Stop is tied to holding the gate" "$(section "$AUTO" '## Cycle Stop')" "holds the story's write gate"
lacks "the unattended Cycle Stop no longer says the slot" "$(section "$AUTO" '## Cycle Stop')" "holds the slot"
echo ""

begin_test "start and resume clear the stop record"
CLEAR='BUILD_STOPPED ""'
has "the Start call clears it" "$(grep -F '**Start** a ready story' "$IMPL")" "$CLEAR"
has "Resume step b clears it" "$(grep -F '   b. The chunk to build, N' "$IMPL")" "$CLEAR"
echo ""

begin_test "the index lists the stop key"
has "the .state line names BUILD_STOPPED" "$(grep -F '.craft/cycles/{c}/.state|' "$INDEX")" 'CURRENT_CHUNK,TOTAL_CHUNKS,CURRENT_STORY,BUILD_STOPPED'
echo ""

begin_test "update-cycle-state.sh writes BUILD_STOPPED and an empty value"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CYC="$TMP/.craft/cycles/1-test"
mkdir -p "$CYC"
printf 'CURRENT_STORY="keep-me"\n' > "$CYC/.state"
bash "$STATE_SH" "$CYC" BUILD_STOPPED "my-story" >/dev/null
assert_eq "the key is added with the story name" "my-story" "$(grep '^BUILD_STOPPED=' "$CYC/.state" | cut -d'"' -f2)"
bash "$STATE_SH" "$CYC" BUILD_STOPPED "" >/dev/null
assert_eq "the key is emptied" 'BUILD_STOPPED=""' "$(grep '^BUILD_STOPPED=' "$CYC/.state")"
assert_eq "CURRENT_STORY is untouched" 'CURRENT_STORY="keep-me"' "$(grep '^CURRENT_STORY=' "$CYC/.state")"
assert_eq "the header lists the key" "yes" "$(head -9 "$STATE_SH" | grep -q 'BUILD_STOPPED' && echo yes || echo no)"
echo ""

# =====================================================================
# Story Final: the story-final file, the Spark and Pitch check, the command run
# =====================================================================

CHECK_PACKET="$REPO/hooks/scripts/check-packet.sh"
FINISH="$(section "$IMPL" '## Finish')"
[ -n "$FINISH" ] || { echo "  FAIL: '## Finish' section found"; FAIL=$((FAIL + 1)); }
LIST_CALL='bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/check-packet.sh" list "<story file>" "${CRAFT_PROJECT_ROOT:-.}"; echo "check-packet exit $?"'
line_of() { printf '%s\n' "$1" | grep -nF -- "$2" | head -1 | cut -d: -f1; }

begin_test "Story Final asks check-packet.sh list for the commands"
has "the exact list call is in Finish" "$FINISH" "$LIST_CALL"
echo ""

begin_test "exit 3, or every command let off for not starting, goes on to Commit with the Not done line"
has "the Not done line is in Finish" "$FINISH" "No command checked this story's work."
has "exit 3 is not a failure" "$FINISH" 'Exit 3: there is nothing to run. This is not a failure'
has "a command let off for not starting counts as not checked" "$FINISH" 'let off'
has "exit 2 or anything else stops" "$FINISH" 'Exit 2, or anything else: stop'
echo ""

begin_test "list on the project's checks prints the cannot-start sentence"
TMPP="$(mktemp -d)"
trap 'rm -rf "$TMP" "$TMPP"' EXIT
mkdir -p "$TMPP/.craft"
printf '{"scripts":{"lint":"echo lint"}}\n' > "$TMPP/package.json"
printf '%s\n' '---' 'name: s' '---' '' '## Acceptance' '- [ ] a' '' '## Chunks' '' '### Chunk 1: x' '' '**Done When:**' '- [ ] a' > "$TMPP/s.md"
out="$(bash "$CHECK_PACKET" list "$TMPP/s.md" "$TMPP" 2>&1 || true)"
has "the sentence is printed" "$out" 'A command that cannot start (exit 127) does not fail the run.'
echo ""

begin_test "list on a story's own commands never prints the cannot-start sentence"
printf '%s\n' '---' 'name: s' '---' '' '## Acceptance' '- [ ] a' '' '## Chunks' '' '### Chunk 1: x' '' '**Run:**' '- `echo hi`' '' '**Done When:**' '- [ ] a' > "$TMPP/own.md"
out="$(bash "$CHECK_PACKET" list "$TMPP/own.md" "$TMPP" 2>&1 || true)"
has "the story's command is listed" "$out" 'echo hi'
lacks "no cannot-start sentence" "$out" 'cannot start'
echo ""

begin_test "each command call echoes its exit"
has "the run rule carries echo exit" "$FINISH" '; echo "exit $?"'
echo ""

begin_test "the citation scan runs from the project root, single-quoted, test files included"
SCAN="$(printf '%s\n' "$FINISH" | grep -F 'check-craft-vocab.py' | head -1)"
has "the scan cds to the project root first" "$SCAN" 'cd "${CRAFT_PROJECT_ROOT:-.}" && python3 "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/check-craft-vocab.py" --scan'
has "every path is single-quoted" "$FINISH" "single-quoted argument"
has "test files are included" "$FINISH" 'test files included'
echo ""

begin_test "the order is the Story Final file, the Spark and Pitch check, the full command run, then complete-story.sh"
a="$(line_of "$FINISH" 'skills/story-coordinate/references/story-final.md')"
b="$(line_of "$FINISH" 'An intention in the Spark has no implementation')"
c="$(line_of "$FINISH" 'check-packet.sh" list')"
d="$(line_of "$FINISH" 'complete-story.sh" "<story file>"')"
if [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ -n "$d" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] && [ "$c" -lt "$d" ]; then
  echo "  PASS: story-final.md ($a) < Spark stop ($b) < list call ($c) < complete-story.sh ($d)"; PASS=$((PASS + 1))
else
  echo "  FAIL: order a=$a b=$b c=$c d=$d"; FAIL=$((FAIL + 1))
fi
echo ""

begin_test "the Spark and Pitch check stays"
has "the Spark-intention stop stays" "$FINISH" 'An intention in the Spark has no implementation'
has "an uncashed Pitch condition goes under Not done" "$FINISH" 'A Pitch condition is not cashed'
echo ""

begin_test "the chunk close's box rule is scoped to the close"
has "the box rule reads in a chunk's close" "$(cat "$IMPL")" "In a chunk's close, never tick or edit a box yourself"
lacks "the top line no longer bars writing at Story Final" "$(sed -n 9p "$IMPL")" 'You never write the story'
echo ""

begin_test "the command's own steps launch no agent in Finish"
lacks "Finish holds no subagent_type" "$FINISH" 'subagent_type'
echo ""

begin_test "nothing launches a checker or writes the receipt"
for f in "$IMPL" "$LOOP" "$AUTO"; do
  for w in 'craft:chunk-validator' 'craft:claims-auditor' 'claims-audit' 'claims audit' 'validation-receipt' 'validation_completed'; do
    assert_eq "$(basename "$f") has no $w" "0" "$(grep -cF -- "$w" "$f" || true)"
  done
done
echo ""

begin_test "Proven names no audit"
lacks "the end report section holds no claims audit" "$(section "$IMPL" '## The end report')" 'claims audit'
has "Proven says what was fixed at the end" "$(section "$IMPL" '## The end report')" 'what was fixed'
echo ""

begin_test "the fix loop counts under REFINE_CHUNK=final and salvages from chunk 1's checkpoint"
has "counts under final" "$(cat "$LOOP")" 'REFINE_CHUNK=final'
has "salvages from chunk 1's checkpoint" "$(cat "$LOOP")" '<story name>-chunk-1.yaml'
lacks "no Type parse" "$(cat "$LOOP")" '**Type:**'
echo ""

begin_test "a passing list keeps the fix count"
PASS_LINES="$(grep -n 'chunk-state' "$LOOP" | grep -F 'rm ' || true)"
assert_eq "exactly one rm of .chunk-state, in the four-fix exit" "1" "$(printf '%s\n' "$PASS_LINES" | grep -c . || true)"
has "that rm is at the four-fix exit" "$(printf '%s\n' "$PASS_LINES")" 'REFINE_COUNT'
echo ""

begin_test "the fix loop checks the count before it sends a fix"
LOOP_TXT="$(cat "$LOOP")"
e2="$(line_of "$LOOP_TXT" 'REFINE_COUNT >= 2')"
e4="$(line_of "$LOOP_TXT" 'REFINE_COUNT >= 4')"
inc="$(line_of "$LOOP_TXT" 'Increment `REFINE_COUNT`')"
inv="$(line_of "$LOOP_TXT" 'INVOKE `craft:test-fix`')"
if [ -n "$e2" ] && [ -n "$e4" ] && [ -n "$inc" ] && [ -n "$inv" ] && [ "$e2" -lt "$inc" ] && [ "$e4" -lt "$inc" ] && [ "$e4" -lt "$inv" ]; then
  echo "  PASS: check (>=2 line $e2, >=4 line $e4) < count and send (increment $inc, invoke $inv)"; PASS=$((PASS + 1))
else
  echo "  FAIL: order e2=$e2 e4=$e4 inc=$inc inv=$inv"; FAIL=$((FAIL + 1))
fi
echo ""

begin_test "the Spark and Pitch step records no event"
lacks "Finish holds no append-event.sh call" "$FINISH" 'append-event.sh'
echo ""

begin_test "after a fix that follows a failed command the whole list runs again and the Story Final file is not read again"
RET="$(grep -F 'follows a failed command' "$LOOP" || true)"
has "the return goes to step 3 of Finish" "$RET" 'step 3'
has "the Story Final file is not read again" "$RET" 'not read'
echo ""

begin_test "a fix from reading the Story Final file goes back to step 1 with no command run"
RET1="$(grep -F 'from reading the Story Final file' "$LOOP" || true)"
has "the return goes to step 1" "$RET1" 'step 1'
lacks "no command run follows it" "$RET1" 'runs the whole'
echo ""

begin_test "both fix skills hand back to validate-fix-loop"
total=0; bad=0
for f in skills/refine-chunk/SKILL.md skills/refine-chunk/references/output-templates.md skills/refine-chunk/references/refinement-patterns.md skills/test-fix/SKILL.md; do
  n="$(grep -c 'HAND BACK TO' "$REPO/$f" || true)"; total=$((total + n))
  b="$(grep 'HAND BACK TO' "$REPO/$f" | grep -vc 'HAND BACK TO validate-fix-loop' || true)"; bad=$((bad + b))
  assert_eq "$f names no validate-chunk" "0" "$(grep -c 'validate-chunk' "$REPO/$f" || true)"
done
assert_eq "every HAND BACK TO line reads validate-fix-loop" "0" "$bad"
[ "$total" -gt 0 ] && { echo "  PASS: $total hand-back lines found"; PASS=$((PASS + 1)); } || { echo "  FAIL: no hand-back lines"; FAIL=$((FAIL + 1)); }
echo ""

begin_test "unattended never rolls back at Story Final"
has "the REFINE_COUNT >= 2 line says no rollback" "$(grep -F 'REFINE_COUNT >= 2' "$AUTO")" 'no rollback'
echo ""

begin_test "the help text names no agent"
help="$(bash "$CHECK_PACKET" 2>&1 || true)"
lacks "no chunk-validator in the help" "$help" 'chunk-validator'
lacks "no agents/ in the help" "$help" 'agents/'
echo ""

begin_test "the index's Story Final runs the list and reads story-final.md"
IDX="$(cat "$INDEX")"
has "index names check-packet.sh list" "$IDX" 'check-packet.sh list'
has "index names story-final.md" "$IDX" 'story-final.md'
for w in chunk-validator claims-audit validate-chunk; do lacks "index names no $w" "$IDX" "$w"; done
echo ""

begin_test "no shipped file or doc names a removed agent or skill"
ROOT_REPO="$SCRIPT_DIR/.."
HITS="$(cd "$ROOT_REPO" && grep -rnE 'chunk-validator|claims-auditor|claims-audit|claims audit|validate-chunk' plugins/craft scripts README.md DESIGN.md CONTRIBUTING.md 2>/dev/null | grep -v '^plugins/craft/tests/' | grep -v '^plugins/craft/docs/plan-tdd-enforcement.md' || true)"
assert_eq "no line names a removed file" "" "$HITS"
echo ""

begin_test "the removed files are gone"
for f in agents/chunk-validator.md agents/claims-auditor.md skills/validate-chunk tests/plugin/hooks/validate-chunk.test.sh; do
  case "$f" in tests/*) p="$SCRIPT_DIR/../$f" ;; *) p="$REPO/$f" ;; esac
  [ ! -e "$p" ] && { echo "  PASS: $f is gone"; PASS=$((PASS + 1)); } || { echo "  FAIL: $f still exists"; FAIL=$((FAIL + 1)); }
done
echo ""

begin_test "gate-reconcile is read only at the unattended launch"
GR="$(cat "$REPO/commands/references/gate-reconcile.md")"
for w in 'Gates row' 'rot-warning' 'Re-verify it?' 'validator'; do lacks "gate-reconcile has no '$w'" "$GR" "$w"; done
has "its opening names the unattended launch" "$(head -3 "$REPO/commands/references/gate-reconcile.md")" 'Gate Pre-Flight'
echo ""

begin_test "no line promises the next attended validation"
for f in commands/craft-status.md commands/references/gate-reconcile.md commands/craft-story-implement-auto.md; do
  lacks "$f" "$(cat "$REPO/$f")" 'attended validation'
done
has "status says the next unattended launch asks" "$(cat "$REPO/commands/craft-status.md")" 'next unattended launch'
echo ""

begin_test "no line says validation enforces locked patterns"
lacks "craft-decisions.md" "$(cat "$REPO/commands/craft-decisions.md")" 'validation enforces'
lacks "craft-decisions.md validator" "$(cat "$REPO/commands/craft-decisions.md")" 'validator'
LD="$(cat "$REPO/skills/lock-decision/SKILL.md")"
lacks "lock-decision validator" "$LD" 'validator'
lacks "lock-decision validation enforces" "$LD" 'validation enforces'
echo ""

begin_test "the two README copies are identical"
if cmp -s "$SCRIPT_DIR/../README.md" "$REPO/README.md"; then echo "  PASS: identical"; PASS=$((PASS + 1)); else echo "  FAIL: READMEs differ"; FAIL=$((FAIL + 1)); fi
echo ""

begin_test "the cycle-start card says the whole story is checked before done"
has "card line" "$(cat "$REPO/commands/craft-cycle-start.md")" 'Check the whole story before it is called done'
lacks "old card line gone" "$(cat "$REPO/commands/craft-cycle-start.md")" 'Validate after each chunk'
echo ""

# =====================================================================
# What done means is read before the first chunk; Story Final holds only
# the finish. Each chunk gets a look and a snapshot.
# =====================================================================

DONE_REF="$REPO/skills/story-coordinate/references/story-done.md"
FINAL_REF="$REPO/skills/story-coordinate/references/story-final.md"
BEFORE="$(section "$IMPL" '## Before building')"
count_in() { grep -cF -- "$2" "$1" || true; }

begin_test "the build reads story-done.md before any chunk"
[ -f "$DONE_REF" ] && { echo "  PASS: story-done.md exists"; PASS=$((PASS + 1)); } || { echo "  FAIL: story-done.md is missing"; FAIL=$((FAIL + 1)); }
has "Before building reads story-done.md" "$BEFORE" 'skills/story-coordinate/references/story-done.md'
has "Story Final points back at it, so it stands alone after a compaction" "$(cat "$FINAL_REF")" 'inside the limits in `story-done.md` beside this file (Read it again if its text is gone)'
has "Finish says where the plugin root is for Story Final's command" "$FINISH" 'In its command, the plugin root is'
has "the chunk look reads it again when it has left the context" "$EACH" 'Read that file again first if its text is no longer in your context'
echo ""

begin_test "each sentence of the split lives in one file"
for s in \
  'The story is done when no leftover remains' \
  'A leftover is anything the story asks for that nothing proves' \
  'never remove a check, test or feature of theirs' \
  'A change you make or ask for must be to the product' \
  'Naming and style are not worth a change.' \
  'list it under `Settled:`'; do
  assert_eq "story-done.md holds it once: $s" "1" "$(count_in "$DONE_REF" "$s")"
  assert_eq "story-final.md does not repeat it: $s" "0" "$(count_in "$FINAL_REF" "$s")"
done
for s in \
  'You are the last one to touch this story.' \
  '**Acceptance:**' \
  '**Use:**' \
  'check-packet.sh" build' \
  'The full run gets two tries.' \
  'Tick one box per edit.'; do
  assert_eq "story-final.md holds it once: $s" "1" "$(count_in "$FINAL_REF" "$s")"
  assert_eq "story-done.md does not repeat it: $s" "0" "$(count_in "$DONE_REF" "$s")"
done
echo ""

begin_test "Story Final names the full run and counts no fixes"
has "the read order starts at the Spark" "$(cat "$FINAL_REF")" "Read the story's Spark, then its Acceptance"
has "the full run is named" "$(cat "$FINAL_REF")" 'do the full run'
lacks "no count of fixes is left" "$(cat "$FINAL_REF")" 'second fix'
lacks "the all-build file never holds the full run" "$(cat "$DONE_REF")" 'full run'
echo ""

begin_test "step 3 looks at the chunk and the look is not a gate"
CHANGES_CALL='bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/story-snapshot.sh" changes "<story file>" "${CRAFT_PROJECT_ROOT:-.}"; echo "story-snapshot exit $?"'
has "the exact changes call is in Each chunk" "$EACH" "$CHANGES_CALL"
has "the look judges only this chunk" "$EACH" 'Judge only what this chunk was planned to deliver'
has "a leftover goes back to its builder" "$EACH" 'SendMessage to that implementer'
has "the fix keeps later Contracts true" "$EACH" "leave every later chunk's Contracts true"
has "the look is not a gate" "$EACH" 'The look is not a gate'
lacks "the old claim that nothing checks a chunk is gone" "$(cat "$IMPL")" 'Nothing checks a chunk before Story Final'
a="$(line_of "$EACH" '3. **Read the implementer')"
b="$(line_of "$EACH" 'Then look at what this builder changed')"
c="$(line_of "$EACH" '4. **Close the chunk**')"
if [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ]; then
  echo "  PASS: the look sits inside step 3 ($a < $b < $c)"; PASS=$((PASS + 1))
else
  echo "  FAIL: the look is not between step 3 and step 4 ($a, $b, $c)"; FAIL=$((FAIL + 1))
fi
echo ""

begin_test "a builder's reply to the look cannot stop the build or tick a box by mistake"
has "the reply runs only the usage line" "$EACH" "From its reply, run only step 3's usage line, then go to step 4."
lacks "the reply is not read through the two reports that end a chunk" "$EACH" 'Read its reply as step 3 reads a report'
has "what would be stopped for waits for Story Final" "$EACH" 'including anything `story-done.md` would have you stop for or send up, is yours to finish at Story Final'
has "the not-done file reads the report and the reply together" "$EACH" 'after a message from the look, the report and the reply together'
echo ""

begin_test "the partner reads what Wright itself changed, on a finished story only"
COORD="$(cat "$REPO/skills/story-coordinate/SKILL.md")"
has "the read is for a finished story" "$COORD" 'On a finished story, one thing is yours to read first'
has "the partner runs the changes call" "$COORD" 'story-snapshot.sh" changes "<story file>" "${CRAFT_PROJECT_ROOT:-.}"'
has "it reads product files against the reply" "$COORD" 'read the product files its `changed:` lines list'
has "what does not match goes back to be explained" "$COORD" 'goes back to that same agent to explain'
lacks "nothing is fixed after the commit" "$COORD" 'to fix or explain'
has "every Next line is asked" "$COORD" 'has `Next:` lines, those are your questions'
has "a yes is made through adhoc in the main conversation" "$COORD" 'make it with the craft:adhoc skill in this conversation'
lacks "a yes no longer goes back to Wright" "$COORD" 'have that agent make the change'
echo ""

begin_test "the chunk's snapshot is taken after its boxes are ticked, and never stops the chain"
TAKE_LINE='{ bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/story-snapshot.sh" take "<story file>" "${CRAFT_PROJECT_ROOT:-.}" chunk-<N> || true; }'
has "the take line is in the close" "$EACH" "$TAKE_LINE"
a="$(line_of "$EACH" 'complete-chunk.sh --not-done ".craft/cycles/<cycle>"')"
b="$(line_of "$EACH" 'story-snapshot.sh" take')"
c="$(line_of "$EACH" "> .craft/.continuation")"
if [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ]; then
  echo "  PASS: complete-chunk.sh ($a) < take ($b) < continuation ($c)"; PASS=$((PASS + 1))
else
  echo "  FAIL: take is not between complete-chunk.sh and the continuation write ($a, $b, $c)"; FAIL=$((FAIL + 1))
fi
echo ""

begin_test "Finish hands Story Final the builders' changes as one diff"
has "the start call is in Finish" "$FINISH" 'story-snapshot.sh" changes "<story file>" "${CRAFT_PROJECT_ROOT:-.}" start || true'
a="$(line_of "$FINISH" 'story-snapshot.sh" changes')"
b="$(line_of "$FINISH" 'skills/story-coordinate/references/story-final.md')"
if [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; then
  echo "  PASS: the diff call ($a) comes before the Story Final read ($b)"; PASS=$((PASS + 1))
else
  echo "  FAIL: the diff call does not come before the Story Final read ($a, $b)"; FAIL=$((FAIL + 1))
fi
echo ""

begin_test "the release is recorded"
PJ_VER="$(grep '"version"' "$REPO/.claude-plugin/plugin.json" | sed -E 's/.*"([0-9.]+)".*/\1/')"
assert_eq "plugin.json version" "2.23.0" "$PJ_VER"
has "changelog heading" "$(cat "$SCRIPT_DIR/../CHANGELOG.md")" '## 2.23.0 - '
echo ""

finish_tests

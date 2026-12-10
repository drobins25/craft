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
has "the close keeps complete-chunk.sh --not-done" "$EACH" 'complete-chunk.sh" --not-done "<story file>" <N>'
lacks "the close writes no continuation note" "$EACH" '> .craft/.continuation'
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

begin_test "the index's per-chunk loop has no checker"
LOOP_LINES="$(index_section '=LOOP' | awk '/^After all/ { exit } { print }')"
lacks "the =LOOP per-chunk lines name no chunk-validator" "$LOOP_LINES" 'chunk-validator'
has "the =LOOP per-chunk lines keep complete-chunk.sh" "$LOOP_LINES" 'complete-chunk.sh'
CHAIN="$(index_section '=CHAINS' | grep '^story-implement' || true)"
has "the chain's per-chunk part is checkpoint, implementer, complete-chunk" "$CHAIN" '[checkpoint→implementer(Task)→look at the chunk→complete-chunk.sh]×N'
echo ""

begin_test "every stop writes the stop record"
STOP='BUILD_STOPPED "<story name>"'
has "When something is off's stop call carries the record" "$(section "$IMPL" '## When something is off')" "$STOP"
has "Contract mismatch carries the record" "$(section "$IMPL" '### Contract mismatch')" "$STOP"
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

begin_test "a stop writes the record only while this session still holds the story"
STOP_CALL="$(printf '%s\n' "$OFF" | grep -F 'BUILD_STOPPED "<story name>"' | sed -n 's/.*send one Bash call, `\([^`]*\)`.*/\1/p')"
has "the stop call checks the gate before it touches anything" "$STOP_CALL" '[ "$(bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh" check story "<story file>")" = mine ] && rm -f .craft/.continuation && bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/update-cycle-state.sh"'
has "anything but mine writes no record, keeps the resume note and commits nothing" "$OFF" 'no stop record is written, the resume note is left for the session that holds the story, nothing is committed, and Not done says another session holds the story'
# Run the call itself: session B took the story over from session A.
GP="$(mktemp -d)"
mkdir -p "$GP/.craft/cycles/c1/stories"
printf 'ACTIVE_CYCLE="c1"\n' > "$GP/.craft/.global-state"
printf 'CURRENT_STORY="s1"\n' > "$GP/.craft/cycles/c1/.state"
printf -- '---\nstatus: active\n---\n' > "$GP/.craft/cycles/c1/stories/s1.md"
RUN_STOP="$(printf '%s\n' "$STOP_CALL" | sed -e 's|<cycle>|c1|g' -e 's|<story name>|s1|g' -e 's|<story file>|.craft/cycles/c1/stories/s1.md|g')"
(cd "$GP" && CLAUDE_CODE_SESSION_ID=sessA CRAFT_PROJECT_ROOT="$GP" bash "$REPO/hooks/scripts/write-gate.sh" open story .craft/cycles/c1/stories/s1.md >/dev/null)
(cd "$GP" && CLAUDE_CODE_SESSION_ID=sessB CRAFT_PROJECT_ROOT="$GP" bash "$REPO/hooks/scripts/write-gate.sh" open story .craft/cycles/c1/stories/s1.md --take-over >/dev/null)
printf 'ACTION: B is building\n' > "$GP/.craft/.continuation"
RC=0; (cd "$GP" && CLAUDE_CODE_SESSION_ID=sessA CRAFT_PROJECT_ROOT="$GP" CLAUDE_PLUGIN_ROOT="$REPO" bash -c "$RUN_STOP") >/dev/null 2>&1 || RC=$?
assert_file_exists "the session that lost the story leaves the other session's resume note" "$GP/.craft/.continuation"
assert_not_eq "the session that lost the story: the call exits non-zero" "0" "$RC"
assert_eq "and writes no stop record on the other session's story" "" "$(grep '^BUILD_STOPPED=' "$GP/.craft/cycles/c1/.state" || true)"
RC=0; (cd "$GP" && CLAUDE_CODE_SESSION_ID=sessB CRAFT_PROJECT_ROOT="$GP" CLAUDE_PLUGIN_ROOT="$REPO" bash -c "$RUN_STOP") >/dev/null 2>&1 || RC=$?
assert_eq "the session holding the story: the call exits 0" "0" "$RC"
assert_eq "and writes the stop record" 'BUILD_STOPPED="s1"' "$(grep '^BUILD_STOPPED=' "$GP/.craft/cycles/c1/.state" || true)"
assert_file_not_exists "and removes the resume note" "$GP/.craft/.continuation"
rm -rf "$GP"
has "the unattended Cycle Stop checks the gate before writing the record" "$(section "$AUTO" '## Cycle Stop')" '[ "$(bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh" check story "<story file>")" = mine ] && bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/update-cycle-state.sh"'
has "and writes none after a takeover" "$(section "$AUTO" '## Cycle Stop')" 'When the check prints anything but `mine`, another session took the story over: no record is written'
has "the unattended contract-mismatch park sends the checked stop call" "$(section "$IMPL" '### Contract mismatch')" 'send When something is off'"'"'s stop call (it writes the stop record `BUILD_STOPPED "<story name>"` only while this session holds the story)'
echo ""

begin_test "the background builder's job ends at the commit, and its settled choices reach the user"
SC="$(cat "$REPO/skills/story-coordinate/SKILL.md")"
has "after the commit it skips Finish step 5" "$SC" 'run the Commit step, skip Finish step 5, and reply with the command'"'"'s end report.'
has "the Ready to commit: reply only has to hold the line" "$SC" 'end your turn before the Commit step with a reply that holds a line that starts `Ready to commit:`'
has "the job text says what it forbids about the cycle" "$SC" 'Build this story only: build no other story and run no cycle step'
lacks "Leave the cycle alone is gone" "$SC" 'Leave the cycle alone'
has "its last reply may carry Settled lines" "$SC" 'except each question you answered yourself, with what you chose and why, each `Settled:` line, and'
has "Decided without you takes the Settled lines" "$SC" '`Decided without you:` with every call made without asking, the agent'"'"'s `Settled:` lines among them;'
has "story-done still has the builder list them under Settled:" "$(cat "$REPO/skills/story-coordinate/references/story-done.md")" 'list it under `Settled:` in your reply'
has "Finish step 5 is the step after Commit" "$(cat "$IMPL")" '5. **The cycle**'
echo ""

begin_test "the coordinator reads every message from the background builder: Ready to commit: anywhere, and anything else is a stop"
SC="$(cat "$REPO/skills/story-coordinate/SKILL.md")"
has "a Ready to commit: line counts wherever it sits" "$SC" 'When the agent'"'"'s reply holds a line that starts `Ready to commit:`, wherever in the reply that line sits'
has "every message means the agent ended its turn" "$SC" 'Every message from the agent means it has ended its turn.'
has "anything else is reported as a stop" "$SC" 'A message with no `Ready to commit:` line, no question and no final report is the agent'"'"'s stop: tell the user in the Stopped form above'
lacks "no message is kept back as still building" "$SC" 'means it is still building'
has "the Stopped form it points to is there" "$SC" 'Stopped: "Sort the invoice table" is not finished.'
has "a resume with every chunk built opens with the cycle-switch and resume lines" "$(cat "$IMPL")" 'A resume that finds every chunk built launches nothing: the first message you send with no tool call opens with the cycle-switch line'
has "Wright's own reply form gives way to the command's for every reply in a job" "$(cat "$REPO/agents/wright.md")" 'When the job is a command or skill, every reply I send during it, its report included, whether it finished or stopped, takes the form the command or brief gives it'
echo ""

begin_test "no wire-up promise is left for a declined toolchain"
WIRE="$(grep -rniE 'wire up <glob>|wire up the|wire it up any time|by just asking|reopens it any time' "$REPO" "$SCRIPT_DIR/../README.md" "$SCRIPT_DIR/../DESIGN.md" 2>/dev/null || true)"
assert_eq "no file promises wire up on request" "" "$WIRE"
has "status still says the next unattended launch asks" "$(cat "$REPO/commands/craft-status.md")" 'the next unattended launch asks'
has "the decline question points to quality.yaml" "$(cat "$REPO/commands/references/gate-reconcile.md")" 'you can add a gate for it by hand in `.craft/quality.yaml` any time'
has "the README points to quality.yaml" "$(cat "$SCRIPT_DIR/../README.md")" 'To measure it later, add a gate for it by hand in `.craft/quality.yaml`.'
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
# Story Final
# =====================================================================

CHECK_PACKET="$REPO/hooks/scripts/check-packet.sh"
FINISH="$(section "$IMPL" '## Finish')"
[ -n "$FINISH" ] || { echo "  FAIL: '## Finish' section found"; FAIL=$((FAIL + 1)); }

begin_test "list on the project's checks makes no exception for a check that cannot start"
TMPP="$(mktemp -d)"
trap 'rm -rf "$TMP" "$TMPP"' EXIT
mkdir -p "$TMPP/.craft"
printf '{"scripts":{"lint":"echo lint"}}\n' > "$TMPP/package.json"
printf '%s\n' '---' 'name: s' '---' '' '## Acceptance' '- [ ] a' '' '## Chunks' '' '### Chunk 1: x' '' '**Done When:**' '- [ ] a' > "$TMPP/s.md"
out="$(bash "$CHECK_PACKET" list "$TMPP/s.md" "$TMPP" 2>&1 || true)"
lacks "a blocking check that cannot start is not excused" "$out" 'does not fail the run'
echo ""

begin_test "list on a story's own commands never prints the cannot-start sentence"
printf '%s\n' '---' 'name: s' '---' '' '## Acceptance' '- [ ] a' '' '## Chunks' '' '### Chunk 1: x' '' '**Run:**' '- `echo hi`' '' '**Done When:**' '- [ ] a' > "$TMPP/own.md"
out="$(bash "$CHECK_PACKET" list "$TMPP/own.md" "$TMPP" 2>&1 || true)"
has "the story's command is listed" "$out" 'echo hi'
lacks "no cannot-start sentence" "$out" 'cannot start'
echo ""

begin_test "the chunk close's box rule is scoped to the close"
has "the box rule reads in a chunk's close" "$(cat "$IMPL")" "In a chunk's close, never tick or edit a box yourself"
lacks "the top line no longer bars writing at Story Final" "$(sed -n 9p "$IMPL")" 'You never write the story'
echo ""

begin_test "the command's own steps launch no agent in Finish"
lacks "Finish holds no subagent_type" "$FINISH" 'subagent_type'
echo ""

begin_test "nothing launches a checker or writes the receipt"
for f in "$IMPL" "$AUTO"; do
  for w in 'craft:chunk-validator' 'craft:claims-auditor' 'claims-audit' 'claims audit' 'validation-receipt' 'validation_completed'; do
    assert_eq "$(basename "$f") has no $w" "0" "$(grep -cF -- "$w" "$f" || true)"
  done
done
echo ""

begin_test "Proven names no audit"
lacks "the end report section holds no claims audit" "$(section "$IMPL" '## The end report')" 'claims audit'
has "Proven says what was fixed at the end" "$(section "$IMPL" '## The end report')" 'what was fixed'
echo ""

begin_test "the commit refuses files changed after the full run"
has "Finish routes a refusal back to the full run" "$FINISH" 'When it printed `complete-story exit 4`, nothing was marked complete or committed'
has "the refusal gets one retry" "$FINISH" 'on exit 0 or 3, do this step again, once'
has "a second refusal stops" "$FINISH" '`complete-story exit 4` a second time: stop (When something is off)'
has "any other refusal stops" "$FINISH" 'When it printed `complete-story exit 5`, nothing was marked complete or committed, and the lines before it say why'
has "the record is never in the manifest" "$FINISH" '`.craft/.full-run`'
has "a failed read of Wright's changes stops the build" "$(cat "$REPO/skills/story-coordinate/SKILL.md")" 'when the call fails, nothing is committed: tell the same agent to stop the build'
echo ""

begin_test "an Acceptance item still open after Story Final stops before Commit; broken and exit 3 keep their routes"
STEP3="$(grep -F '3. **What Story Final left.**' "$IMPL")"
OPEN='If an Acceptance item is still open, stop (When something is off) with `incomplete:` and that item as the report'"'"'s first line, and its blocker under Not done; do not commit.'
has "an open Acceptance item stops with incomplete:, the item and its blocker" "$STEP3" "$OPEN"
has "a confirmed failed requirement keeps broken:" "$STEP3" 'leaves a confirmed story requirement broken, stop (When something is off) with `broken:`'
has "exit 3 alone still goes to Commit" "$STEP3" 'Its full run exited 3: the end report'"'"'s Not done carries exactly `No command checked this story'"'"'s work.`, and you go to Commit.'
pos() { awk -v s="$2" '{ i = index($0, s); print (i ? i : 0); exit }' <<< "$1"; }
P_OPEN="$(pos "$STEP3" 'If an Acceptance item is still open')"
P_EXIT3="$(pos "$STEP3" 'Its full run exited 3')"
P_ELSE="$(pos "$STEP3" 'Its full run exited 0: go to Commit.')"
assert_eq "the open-item stop is read before exit 3's route to Commit" "yes" "$([ "$P_OPEN" -gt 0 ] && [ "$P_OPEN" -lt "$P_EXIT3" ] && echo yes || echo no)"
assert_eq "and before exit 0 goes to Commit" "yes" "$([ "$P_OPEN" -gt 0 ] && [ "$P_OPEN" -lt "$P_ELSE" ] && echo yes || echo no)"
echo ""

begin_test "a full run that could not run (exit 2), or any unnamed ending, stops instead of going to Commit"
has "exit 2 stops with its STOP: line" "$STEP3" 'Its full run exited 2: stop (When something is off), with its `STOP:` line under Not done.'
has "only exit 0 and exit 3 go to Commit" "$STEP3" 'Its full run exited 0: go to Commit. Any other ending, or no full run at all: stop (When something is off)'
lacks "no catch-all sends an unnamed ending to Commit" "$STEP3" 'Anything else: go to Commit.'
has "Story Final names exit 2 as a stop" "$(cat "$REPO/skills/story-coordinate/references/story-final.md")" '2, the run itself could not start or finish, and its `STOP:` line says why: that is a stop, not a failure to fix'
echo ""

begin_test "only a commit step that exited 0 counts as this story's commit"
STEP4="$(sed -n '/^4\. \*\*Commit\*\*/,/^5\. \*\*The cycle\*\*/p' "$IMPL")"
has "any other non-zero exit stops" "$STEP4" 'Any other exit but 0: stop (When something is off), with the script'"'"'s message under Not done'
has "the HEAD rule is read only after exit 0" "$STEP4" 'On `complete-story exit 0`, the story'"'"'s outcome is known'
has "done needs this story's status to read complete" "$STEP4" 'This story'"'"'s `status:` line in the call'"'"'s output reads `complete`, and HEAD moved'
lacks "a non-zero exit no longer goes on to done" "$STEP4" 'If the script exited non-zero, its message goes under Not done. Go to step 5.'
echo ""

begin_test "Start is one call to start-story.sh, and a second session cannot start a story already active"
START_LINE="$(grep -F '**Start** a ready story' "$IMPL")"
has "Start is the script call" "$START_LINE" 'Then run one Bash call: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/start-story.sh" "<story file>"`'
lacks "the prompt takes no snapshot of its own" "$START_LINE" 'fix-checks.sh'
lacks "and appends no event of its own" "$START_LINE" 'append-event.sh'
has "already active goes to Resume, whose gate asks" "$START_LINE" 'except a line that says `already active`: another session started the story first, so go to Resume, whose gate asks before taking it over, and start nothing'
SP="$(mktemp -d)"
mkdir -p "$SP/.craft/cycles/c1/stories" "$SP/.craft/cycles/c1/.events"
git -C "$SP" init -q
printf 'ACTIVE_CYCLE="c1"\n' > "$SP/.craft/.global-state"
printf 'CURRENT_STORY="s1"\nCURRENT_CHUNK="3"\n' > "$SP/.craft/cycles/c1/.state"
printf -- '---\nstatus: active\ncycle: c1\nstory_number: 1\ncurrent_chunk: 3\nchunks_total: 4\n---\n' > "$SP/.craft/cycles/c1/stories/s1.md"
printf '{"type":"story_snapshot","story":"s1","data":{"snapshot":"0123456789abcdef0123456789abcdef01234567"}}\n' > "$SP/.craft/cycles/c1/.events/s1.jsonl"
RUN_START="$(printf '%s\n' "$START_LINE" | sed -n 's/.*Then run one Bash call: `\([^`]*\)`.*/\1/p' | sed -e 's|<story file>|.craft/cycles/c1/stories/s1.md|g')"
RC=0; OUT="$(cd "$SP" && CLAUDE_PLUGIN_ROOT="$REPO" CRAFT_PROJECT_ROOT="$SP" bash -c "$RUN_START" 2>&1)" || RC=$?
assert_eq "the Start call refuses an active story" "1" "$RC"
has "and says it is already active" "$OUT" 'already active'
assert_eq "the chunk the other session is on is untouched" 'CURRENT_CHUNK="3"' "$(grep '^CURRENT_CHUNK=' "$SP/.craft/cycles/c1/.state")"
assert_eq "the first start snapshot stands alone" "1" "$(grep -c '"snapshot"' "$SP/.craft/cycles/c1/.events/s1.jsonl" || true)"
rm -rf "$SP"
SF="$(cat "$REPO/skills/story-coordinate/references/story-final.md")"
has "Story Final keeps working until each item is proved" "$SF" 'Keep working until each item is proved, by a test or by other evidence; a missing automated test is not a reason to stop.'
has "only a named blocker leaves an item open" "$SF" 'Only a real blocker leaves an item open: name the blocker.'
has "a read counts only when it establishes the item" "$SF" '`(read, not run)` counts as evidence only when actually inspecting the relevant product/code/contract establishes that particular Acceptance item.'
has "exit 3 alone is not a failure" "$SF" 'No runnable automated checks (exit 3) alone remain permitted and are not evidence of failure.'
lacks "the old stop-early line is gone" "$SF" 'Unproved, it stays open: say what stopped you.'
echo ""

begin_test "Finish records no event"
lacks "Finish holds no append-event.sh call" "$FINISH" 'append-event.sh'
echo ""

begin_test "the help text names no agent"
help="$(bash "$CHECK_PACKET" 2>&1 || true)"
lacks "no chunk-validator in the help" "$help" 'chunk-validator'
lacks "no agents/ in the help" "$help" 'agents/'
echo ""

begin_test "the index's Story Final reads story-final.md"
IDX="$(cat "$INDEX")"
has "index names story-final.md" "$IDX" 'story-final.md'
for w in chunk-validator claims-audit validate-chunk; do lacks "index names no $w" "$IDX" "$w"; done
echo ""

begin_test "no shipped file or doc names a removed agent or skill"
ROOT_REPO="$SCRIPT_DIR/.."
HITS="$(cd "$ROOT_REPO" && grep -rnE 'chunk-validator|claims-auditor|claims-audit|claims audit|validate-chunk' plugins/craft scripts README.md DESIGN.md CONTRIBUTING.md 2>/dev/null | grep -v '^plugins/craft/tests/' | grep -v '^plugins/craft/docs/plan-tdd-enforcement.md' || true)"
assert_eq "no line names a removed file" "" "$HITS"
echo ""

begin_test "the removed files are gone"
for f in agents/chunk-validator.md agents/claims-auditor.md skills/validate-chunk tests/plugin/hooks/validate-chunk.test.sh skills/refine-chunk skills/test-fix commands/references/validate-fix-loop.md; do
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

begin_test "the release is recorded"
PJ_VER="$(grep '"version"' "$REPO/.claude-plugin/plugin.json" | sed -E 's/.*"([0-9.]+)".*/\1/')"
assert_eq "plugin.json version" "2.23.0" "$PJ_VER"
has "changelog heading" "$(cat "$SCRIPT_DIR/../CHANGELOG.md")" '## 2.23.0 - '
echo ""

finish_tests

#!/bin/bash
# test-coordinator-routes.sh - every way into a build hands the work to
# craft:story-implement. One seam per flow file: the file's own route invokes the
# coordinator, and the old direct-to-builder route is gone. The coordinator's own
# launch rules are pinned in test-story-readiness.sh and test-story-finish-wiring.sh.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

CMD="$PLUGIN_ROOT/commands"
CRAFT="$CMD/craft.md"
START="$CMD/craft-cycle-start.md"
ASSIGN="$CMD/craft-cycle-assign.md"
STORY_NEW="$CMD/craft-story-new.md"
REFRESH="$CMD/references/tracker-refresh.md"
SKILL="$PLUGIN_ROOT/skills/plan-chunks/SKILL.md"
BATCH="$PLUGIN_ROOT/skills/plan-chunks/references/batch-triage.md"
INDEX="$PLUGIN_ROOT/reference/orchestration-index.min"

# section <file> <start prefix> <end prefix>: from the first line that starts with
# the start prefix up to, not including, the next line that starts with the end prefix
section() {
  awk -v s="$2" -v e="$3" '
    !on && index($0, s) == 1 { on = 1; print; next }
    on && index($0, e) == 1 { exit }
    on { print }
  ' "$1"
}

# bare_builder_refs <file>: lines naming the builder's skill name
bare_builder_refs() { grep -c 'craft:craft-story-implement\($\|[^-]\)' "$1" || true; }

echo "=== test-coordinator-routes.sh ==="
echo ""

begin_test "/craft hands build work to craft:story-implement and names craft:craft-story-implement nowhere"
FAST1="$(section "$CRAFT" '**Fast path 1: Build work waiting' '### Step 2.5')"
assert_eq "craft.md never names the builder by its skill name" "0" "$(bare_builder_refs "$CRAFT")"
assert_contains_literal "fast path 1 invokes the coordinator" 'craft:story-implement' "$FAST1"
assert_not_contains "fast path 1 asks no question" 'question:' "$FAST1"
assert_not_contains "fast path 1 shows no Continue card" 'Continue (Recommended)' "$FAST1"
assert_contains_literal "only planning left goes to plan-chunks" 'craft:plan-chunks' "$FAST1"
# Each load-time line is pre-approved: craft.md's allowed-tools list holds that exact call.
CRAFT_RULES=$(awk 'NR==1 && /^---/ {fm=1; next} fm && /^---/ {exit} fm && /^allowed-tools:/' "$CRAFT")
CRAFT_LOADS=$(grep -E '^!`.*`$' "$CRAFT" | sed -e 's/^!`//' -e 's/`$//')
assert_eq "craft.md has three load-time lines" "3" "$(printf '%s\n' "$CRAFT_LOADS" | grep -c .)"
while IFS= read -r LOAD; do
  assert_contains_literal "pre-approved: $LOAD" "\"Bash($(printf '%s' "$LOAD" | sed 's/"/\\"/g'))\"" "$CRAFT_RULES"
done <<< "$CRAFT_LOADS"
CRAFT_LOAD=$(printf '%s\n' "$CRAFT_LOADS" | grep -F 'story-readiness.sh')
assert_contains_literal "one runs story-implement's readiness script" 'skills/story-implement/scripts/story-readiness.sh' "$CRAFT_LOAD"
assert_file_exists "which exists" "$(dirname "$CRAFT")/../skills/story-implement/scripts/story-readiness.sh"
# plan-chunks preloads the same script, and its allowed-tools list holds that exact call.
PLAN="$(dirname "$CRAFT")/../skills/plan-chunks/SKILL.md"
PLAN_LOAD=$(grep -E '^!`.*`$' "$PLAN" | head -1 | sed -e 's/^!`//' -e 's/`$//')
assert_eq "plan-chunks preloads the readiness script /craft runs" "$CRAFT_LOAD" "$PLAN_LOAD"
assert_contains_literal "and pre-approves that call" "\"Bash($(printf '%s' "$PLAN_LOAD" | sed 's/"/\\"/g'))\"" "$(awk 'NR==1 && /^---/ {fm=1; next} fm && /^---/ {exit} fm && /^allowed-tools:/' "$PLAN")"
assert_not_contains "no Continue story row" '| Continue story |' "$(cat "$CRAFT")"
assert_not_contains "no Start a story row" '| Start a story |' "$(cat "$CRAFT")"
assert_not_contains "no Pick a different story row" '| Pick a different story |' "$(cat "$CRAFT")"
assert_not_contains "no story chaining after a story completes" 'continue to next story' "$(cat "$CRAFT")"
echo ""

begin_test "/craft prints the preloaded Also waiting line before the hand-off, and asks nothing"
WAITING="$(section "$CRAFT" '**Also waiting' '### Step 2.5')"
assert_contains_literal "the line is preloaded from also-waiting.sh" '!`bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/also-waiting.sh"`' "$WAITING"
assert_file_exists "which exists" "$(dirname "$CRAFT")/../hooks/scripts/also-waiting.sh"
assert_not_contains "no /craft requests argument" '/craft requests' "$(cat "$CRAFT")"
assert_contains_literal "asks nothing" 'asking nothing' "$WAITING"
assert_contains_literal "prints no line when nothing is waiting" 'or no line when it says `Also waiting: nothing`' "$WAITING"
assert_contains_literal "fast path 1 prints it before the hand-off" 'Also waiting' "$FAST1"
echo ""

begin_test "the routing index sends in-progress and ready stories to craft:story-implement"
assert_contains_literal "line 3" 'in-progress story or ready stories|craft:story-implement' "$(sed -n 3p "$INDEX")"
assert_contains_literal "line 7" 'status:ready (with chunks)|craft:story-implement' "$(sed -n 7p "$INDEX")"
assert_contains_literal "the chain starts at the coordinator" \
  'story-implement→readiness script→Wright→story-build→' "$(grep -F 'story-build→[' "$INDEX")"
assert_not_contains "no row continues to the next story" 'continue to next chunk or next story' "$(cat "$INDEX")"
assert_not_contains "no row routes straight to story-implement" '→ story-implement$' "$(cat "$INDEX")"
echo ""

begin_test "plan-chunks S-6 hands every start-implementing answer to craft:story-implement, and places no story"
S6="$(section "$SKILL" '## S-6: Hand off' '## Batch Planning')"
assert_contains_literal "the hand-back rule covers the coordinator" '`craft:story-implement`' "$S6"
assert_contains_literal "the hand-back rule covers story-new" 'story-new' "$S6"
assert_contains_literal "both answers invoke the coordinator with the story path" 'skill: "craft:story-implement"' "$S6"
assert_not_contains "no direct hand to the builder" 'craft:craft-story-implement' "$S6"
assert_not_contains "plan-chunks places no story itself" 'move-story.sh' "$S6"
echo ""

begin_test "batch BT-7's Start implementing invokes craft:story-implement"
BT7="$(section "$BATCH" '- **Start implementing** applies' '- **Re-plan adjusted stories**')"
assert_contains_literal "BT-7 invokes the coordinator" 'skill: "craft:story-implement"' "$BT7"
assert_contains_literal "with the lowest-numbered ready story's path" "lowest-numbered ready story's path" "$BT7"
assert_contains_literal "the hand-back covers the coordinator and story-new" 'story-new' "$BT7"
assert_not_contains "no direct hand to the builder" 'craft:craft-story-implement' "$BT7"
echo ""

begin_test "cycle-start Step 4 invokes craft:story-implement, and Steps 3 and 4 ask no question"
STEP3="$(section "$START" '### Step 3: Activate' '### Step 4')"
STEP4="$(section "$START" '### Step 4' '## Quick Start')"
assert_contains_literal "step 4 invokes the coordinator" 'skill: "craft:story-implement"' "$STEP4"
assert_not_contains "step 3 asks no question" '[Qq]uestion:' "$STEP3"
assert_not_contains "step 4 asks no question" '[Qq]uestion:' "$STEP4"
assert_not_contains "no cruise banner" 'Cruise mode' "$(cat "$START")"
assert_not_contains "no Ready to start question" 'Ready to start?' "$STEP3"
assert_not_contains "no Ready to implement question" 'Ready to implement this story?' "$STEP4"
assert_contains_literal "the Go paragraph hands the coordinator the ready stories in the cycle" 'skip Step 4, and invoke `craft:story-implement` with args `the ready stories in [cycle-name]`' "$STEP3"
assert_eq "the file never names the builder by its skill name" "0" "$(bare_builder_refs "$START")"
assert_not_contains "no story-implement arrival" 'story-implement called cycle-start' "$STEP3"
echo ""

begin_test "cycle-assign's Yes, start implementing invokes craft:story-implement"
ASSIGN4="$(section "$ASSIGN" '### Step 4' '## Batch Assignment')"
ASSIGN3="$(section "$ASSIGN" '### Step 3' '### Step 4')"
assert_contains_literal "the Yes hands the moved path to the coordinator" 'Skill `craft:story-implement`' "$ASSIGN4"
assert_contains_literal "step 3 keeps a planned story ready" 'a planned story stays `ready`' "$ASSIGN3"
assert_contains_literal "step 3 sets planning otherwise" 'becomes `planning`' "$ASSIGN3"
echo ""

begin_test "story-new invokes craft:story-implement when planning says the build comes next"
STEP11="$(section "$STORY_NEW" '### Step 11: Plan Chunks' '### Step 12')"
STEP12="$(section "$STORY_NEW" '### Step 12: Place Story' '## Story Naming')"
assert_contains_literal "step 11 invokes the coordinator with the new path" 'Skill `craft:story-implement`' "$STEP11"
assert_contains_literal "step 12 still runs otherwise" 'Otherwise Step 12 runs' "$STEP11"
assert_contains_literal "step 12 keeps its question" 'Where should this story go?' "$STEP12"
echo ""

begin_test "tracker refresh's active cycle invokes craft:story-implement"
assert_contains_literal "active hands the cycle to the coordinator" '- **active:** invoke `craft:story-implement` with args `cycle <cycle-dir>`.' "$(cat "$REFRESH")"
assert_eq "no bare builder name" "0" "$(bare_builder_refs "$REFRESH")"
assert_contains_literal "its Go-run line hands the coordinator the ready stories in the cycle" 'that invokes `craft:story-implement` with `the ready stories in <cycle-dir>` directly' "$(cat "$REFRESH")"
echo ""

begin_test "no file under plugins/craft names story-coordinate or craft:craft-story-implement, and neither do DESIGN.md or CONTRIBUTING.md"
INCLUDES=(--include='*.md' --include='*.sh' --include='*.py' --include='*.min' --include='*.json' --include='*.ts' --include='*.tsx' --include='*.yaml' --include='*.yml')
OLD_NAMES='story-coordinate|craft:craft-story-implement|commands/craft-story-implement\.md'
OLD_HITS="$(cd "$PLUGIN_ROOT" && grep -rnE "${INCLUDES[@]}" "$OLD_NAMES" . 2>/dev/null || true)"
assert_eq "no old coordinator or builder name under plugins/craft" "" "$OLD_HITS"
OLD_DOCS="$(grep -nE "$OLD_NAMES" "$REPO_ROOT/DESIGN.md" "$REPO_ROOT/CONTRIBUTING.md" || true)"
assert_eq "no old name in DESIGN.md or CONTRIBUTING.md" "" "$OLD_DOCS"
echo ""

begin_test "nothing on Wright's side names craft:story-implement or /craft:story-implement"
# The builder's frontmatter description is the one line that names the coordinator on
# purpose: it steers the main model away from the builder. Wright never reads it as a step.
WRIGHT_SIDE=("$PLUGIN_ROOT"/skills/story-build/references/*.md "$PLUGIN_ROOT/agents/wright.md" "$PLUGIN_ROOT/agents/implementer.md")
BUILDER_BODY="$(awk 'BEGIN { fm = 0 } /^---$/ && fm < 2 { fm++; next } fm >= 2 { print }' "$PLUGIN_ROOT/skills/story-build/SKILL.md")"
assert_not_contains "the builder's flow names the coordinator nowhere" 'craft:story-implement' "$BUILDER_BODY"
assert_not_contains "the builder's flow names the coordinator's slash command nowhere" '/craft:story-implement' "$BUILDER_BODY"
for wf in "${WRIGHT_SIDE[@]}"; do
  assert_not_contains "$(basename "$wf") names neither the skill nor the slash command" 'craft:story-implement' "$(cat "$wf")"
done
assert_eq "the builder body was extracted" "yes" "$([ -n "$BUILDER_BODY" ] && echo yes || echo no)"
echo ""

begin_test "craft:story-build is named only by the coordinator's SKILL.md, the gate's scripts and the decision tree; README and CHANGELOG never name story-build"
NAMERS="$(cd "$PLUGIN_ROOT" && grep -rlF 'craft:story-build' . 2>/dev/null | sed 's|^\./||' | sort | tr '\n' ' ')"
assert_eq "who names craft:story-build" "hooks/scripts/builder-gate.py skills/story-implement/SKILL.md " "$NAMERS"
assert_not_contains "README.md never names story-build" 'story-build' "$(cat "$REPO_ROOT/README.md")"
assert_not_contains "plugins/craft/README.md never names story-build" 'story-build' "$(cat "$PLUGIN_ROOT/README.md")"
assert_not_contains "CHANGELOG.md never names story-build" 'story-build' "$(cat "$REPO_ROOT/CHANGELOG.md")"
echo ""

begin_test "story-implement is the coordinator and story-build the hidden builder; the old command and folder are gone"
COORD_FM="$(sed -n '1,/^---$/p;' "$PLUGIN_ROOT/skills/story-implement/SKILL.md" | sed -n '2,/^---$/p')"
BUILD_FM="$(sed -n '2,/^---$/p' "$PLUGIN_ROOT/skills/story-build/SKILL.md")"
assert_contains "the coordinator's name" '^name: story-implement$' "$COORD_FM"
assert_contains "the builder's name" '^name: story-build$' "$BUILD_FM"
assert_contains "the builder is hidden" '^user-invocable: false$' "$BUILD_FM"
assert_not_contains "the builder has no argument-hint" '^argument-hint:' "$BUILD_FM"
assert_not_contains "the builder has no allowed-tools" '^allowed-tools:' "$BUILD_FM"
assert_file_not_exists "the old builder command is gone" "$CMD/craft-story-implement.md"
assert_file_not_exists "the old coordinator folder is gone" "$PLUGIN_ROOT/skills/story-coordinate"
assert_file_exists "story-done.md sits beside the builder" "$PLUGIN_ROOT/skills/story-build/references/story-done.md"
assert_file_exists "story-final.md sits beside the builder" "$PLUGIN_ROOT/skills/story-build/references/story-final.md"
assert_file_not_exists "story-done.md left the coordinator's folder" "$PLUGIN_ROOT/skills/story-implement/references/story-done.md"
echo ""

begin_test "the builder's Before building invokes no skill"
BUILDER="$PLUGIN_ROOT/skills/story-build/SKILL.md"
BEFORE="$(section "$BUILDER" '## Before building' '## Each chunk')"
for skill_name in craft:craft-cycle-assign craft:craft-cycle-design craft:craft-cycle-start craft:plan-chunks craft:craft-story-new; do
  assert_not_contains "Before building never names $skill_name" "$skill_name" "$BEFORE"
done
assert_not_contains "no Skill call in Before building" 'Skill `' "$BEFORE"
echo ""

begin_test "the builder refuses a story with no chunks in one line, with no question"
BSTEP1="$(section "$BUILDER" '1. **Which story.**' '2. **The cycle')"
BSTEP4="$(section "$BUILDER" '3. **The story' '**Start** a ready story.')"
assert_contains_literal "args still count as chosen" 'named in the arguments' "$BSTEP1"
assert_contains_literal "no-chunks refusal" '"[story title]" is not ready to build: it needs its chunks planned.' "$BSTEP4"
assert_not_contains "no-chunks step asks nothing" '"questions"' "$BSTEP4"
assert_not_contains "no-chunks step offers no design or planning" 'Plan chunks directly' "$BSTEP4"
COMPLETE_AT="$(printf '%s\n' "$BSTEP4" | grep -n 'complete' | head -1 | cut -d: -f1)"
NOCHUNKS_AT="$(printf '%s\n' "$BSTEP4" | grep -n 'No chunks' | head -1 | cut -d: -f1)"
assert_eq "complete is still checked before no chunks" "1" "$([ -n "$COMPLETE_AT" ] && [ -n "$NOCHUNKS_AT" ] && [ "$COMPLETE_AT" -lt "$NOCHUNKS_AT" ] && echo 1 || echo 0)"
echo ""

begin_test "the coordinator's before-the-build examples no longer name the builder's questions"
COORD="$PLUGIN_ROOT/skills/story-implement/SKILL.md"
assert_not_contains "no cycle question example" 'which cycle a story belongs to' "$(cat "$COORD")"
assert_not_contains "no no-chunks question example" 'a story with no chunks planned' "$(cat "$COORD")"
assert_contains_literal "before the build means before the first chunk's builder launches" \
  "before the first chunk's builder is launched" "$(cat "$COORD")"
echo ""

begin_test "go-run's build stage hands craft:story-implement the ready stories in the cycle, and the coordinator is told how a Go run answers"
CEILING="$(section "$CMD/references/go-run.md" '## At the stage ceiling' '## After compaction')"
assert_contains_literal "the build stage hands the coordinator the ready stories in the cycle" 'hands `craft:story-implement` the args `the ready stories in <cycle-dir-name>`' "$CEILING"
echo ""

begin_test "no file under plugins/craft names the retired unattended command or its gate offer file, and RUN_MODE survives only in the cleanup block"
RETIRED="$(cd "$PLUGIN_ROOT" && grep -rnE 'story-implement-auto|gate-reconcile' . 2>/dev/null || true)"
assert_eq "no retired name is left" "" "$RETIRED"
RUNMODE_FILES="$(cd "$PLUGIN_ROOT" && grep -rl 'RUN_MODE' . 2>/dev/null | sort || true)"
assert_eq "RUN_MODE appears only in the cleanup block" "./hooks/scripts/update-global-state.sh" "$RUNMODE_FILES"
assert_file_not_exists "the unattended command is gone" "$CMD/craft-story-implement-auto.md"
assert_file_not_exists "the gate offer reference is gone" "$CMD/references/gate-reconcile.md"
echo ""

BUILDER_ALL="$(cat "$PLUGIN_ROOT/skills/story-build/SKILL.md")"

begin_test "the coordinator names story-done.md's Four rules heading, and story-done.md has it"
COORD_ALL="$(cat "$PLUGIN_ROOT/skills/story-implement/SKILL.md")"
DONE_ALL="$(cat "$PLUGIN_ROOT/skills/story-build/references/story-done.md")"
assert_contains "story-done.md has the heading" '^## Four rules$' "$DONE_ALL"
assert_contains_literal "the coordinator names the heading" '## Four rules' "$COORD_ALL"
assert_contains_literal "the coordinator names the file by its plugin path" '${CLAUDE_PLUGIN_ROOT}/skills/story-build/references/story-done.md' "$COORD_ALL"
echo ""

begin_test "the coordinator names observations-surfacing.md, and the builder does not"
assert_contains_literal "the coordinator reads the surfacing file" 'commands/references/observations-surfacing.md' "$COORD_ALL"
assert_not_contains "the builder never names it" 'observations-surfacing' "$BUILDER_ALL"
echo ""

begin_test "cycle-design records the cycle it is designing through planning-cycle.sh, which the prompt line reads"
PC_SCRIPT="$PLUGIN_ROOT/hooks/scripts/planning-cycle.sh"
assert_file_exists "planning-cycle.sh exists" "$PC_SCRIPT"
assert_contains_literal "cycle-design Step 1 sets it" 'hooks/scripts/planning-cycle.sh" set "$cycle_dir"' "$(cat "$CMD/craft-cycle-design.md")"
assert_contains_literal "detailing's pre-check sets it" 'hooks/scripts/planning-cycle.sh" set ".craft/cycles/[arg]"' "$(cat "$CMD/references/cycle-design/detailing-mode.md")"
assert_eq "cycle-design's dispatch to Step 8 sets it too" "1" "$(section "$CMD/craft-cycle-design.md" '## Phase Dispatch' '## Philosophy' | grep -c 'hooks/scripts/planning-cycle.sh" set ".craft/cycles/\[arg\]"')"
assert_contains_literal "the prompt line reads the record it writes" '/planning-cycle"' "$(cat "$PLUGIN_ROOT/hooks/scripts/inject-craft-context.sh")"
assert_contains_literal "the script writes that record" '/planning-cycle"' "$(cat "$PC_SCRIPT")"
echo ""

begin_test "cycle values travel in the call: no flow names a values file, and none ends its values on a fixed marker"
for f in "$CMD/craft-cycle-design.md" "$CMD/references/tracker-follow.md" "$CMD/references/cycle-design/default-mode.md"; do
  assert_not_contains "$(basename "$f") names no cycle-values.txt" 'cycle-values\.txt' "$(cat "$f")"
  assert_eq "$(basename "$f") never opens a here-document on the fixed marker VALUES" "0" "$(grep -c "<<'VALUES'" "$f" || true)"
done
echo ""

begin_test "/craft names the mark story-readiness.sh prints for a story another session holds"
assert_contains_literal "story-readiness.sh prints the mark" '| held by another session"' "$(cat "$PLUGIN_ROOT/skills/story-implement/scripts/story-readiness.sh")"
assert_contains_literal "fast path 1 names that mark" '`held by another session`' "$(section "$CRAFT" '**Fast path 1: Build work waiting' '### Step 2.5')"
echo ""

begin_test "a story another session holds: the takeover ask word for word, before any launch, wherever the story comes from"
FP1="$(section "$CRAFT" '**Fast path 1: Build work waiting' '### Step 2.5')"
SI_TEXT="$(cat "$PLUGIN_ROOT/skills/story-implement/SKILL.md")"
assert_contains_literal "the held line, word for word, with the story number" 'Its held line is `Story [N], "[title]", is held by another session.`, where [N] is the number its file name starts with, or `"[title]" is held by another session.` for a story whose file name has no number.' "$SI_TEXT"
assert_contains_literal "the one question marks a held story" 'then ` (held by another session)` when its line is marked so' "$SI_TEXT"
assert_contains_literal "the ask opens with the held line, then the warning, word for word" 'The ask'"'"'s text is: its held line, then `If that session is still building it, taking it over here cuts that build off at its next step.`, then `What it was in the middle of stays half-built, and this terminal finishes it.`' "$SI_TEXT"
assert_contains_literal "the two answers, in order, none recommended" 'in this order every time and neither marked recommended, are `Leave it with the other session` and `Take it over here`' "$SI_TEXT"
assert_contains_literal "Take it over here takes it over before the launch" 'On `Take it over here`, run `${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh open story "<its full path>" --take-over`, then launch it' "$SI_TEXT"
assert_contains_literal "Leave it drops it for the conversation, then goes on" 'On `Leave it with the other session`, launch nothing for it, and for the rest of this conversation treat its line as not there until the user names it; then go on with what is left, by the rules above.' "$SI_TEXT"
assert_contains_literal "a bare call: a held line counts as the resume line it is, and asks" 'counts in the rules above as the `resume` line it is. When it is the one answer, or the user picks it on the one question, it is a takeover (below).' "$SI_TEXT"
assert_contains_literal "a cycle's ready stories: asked before the first launch" 'with no question but the takeover ask (below) for each line marked `held by another session`, all asked before the first launch' "$SI_TEXT"
assert_contains_literal "a held story is never the recommended pick" 'and never a story marked `held by another session`' "$SI_TEXT"
assert_contains_literal "a builder's held stop reaches the user with the way to take it over, once" 'Wherever an agent'"'"'s message carries a held line (`Story [N], "[title]", is held by another session.`, or `"[title]" is held by another session.`), what you pass on puts `To take it over, run /craft:story-implement [title].` under it, once.' "$SI_TEXT"
assert_contains_literal "a Go run never answers it" 'A takeover ask is never answered by a Go run.' "$SI_TEXT"
assert_contains_literal "/craft routes a held line like any resume line" 'counts like any other `resume` line: `craft:story-implement` asks whether to take that story over before it builds it.' "$FP1"
assert_contains_literal "/craft skips one the user left" 'One the user left with the other session in this conversation counts as not there.' "$FP1"
assert_not_contains "/craft offers no Take over option" 'Take over \[title\]' "$(cat "$CRAFT")"
# assert_not_contains greps with no --, so a needle starting with a dash is written [-]-.
for f in "$CRAFT" "$PLUGIN_ROOT/skills/story-implement/SKILL.md" "$PLUGIN_ROOT/skills/story-build/SKILL.md" "$PLUGIN_ROOT/skills/story-implement/scripts/story-readiness.sh" "$PLUGIN_ROOT/commands/references/go-run.md" "$PLUGIN_ROOT/docs/decision-tree.md"; do
  for gone_text in 'being built in another terminal' 'Claude process' 'terminal is gone' '[-]-alive' '[-]-pick-up'; do
    assert_not_contains "$(basename "$f") no longer says $gone_text" "$gone_text" "$(cat "$f")"
  done
done
echo ""

begin_test "the two README copies are identical"
assert_eq "the two README copies are identical" "same" "$(cmp -s "$REPO_ROOT/README.md" "$PLUGIN_ROOT/README.md" && echo same || echo differ)"
echo ""

finish_tests "test-coordinator-routes"

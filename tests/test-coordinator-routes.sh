#!/bin/bash
# test-coordinator-routes.sh - every way into a build hands the work to
# craft:story-coordinate. One seam per flow file: the file's own route invokes the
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

# bare_builder_refs <file>: lines naming the builder's skill name that are not the unattended command
bare_builder_refs() { grep -c 'craft:craft-story-implement\($\|[^-]\)' "$1" || true; }

echo "=== test-coordinator-routes.sh ==="
echo ""

begin_test "/craft hands build work to craft:story-coordinate and names craft:craft-story-implement nowhere"
FAST1="$(section "$CRAFT" '**Fast path 1: Story in progress' '### Step 2.5')"
STEP4_READY="$(section "$CRAFT" '**If ACTIVE_CYCLE with ready stories:**' '**If no active cycle (or active cycle all-complete)')"
assert_eq "craft.md never names the builder by its skill name" "0" "$(bare_builder_refs "$CRAFT")"
assert_contains_literal "fast path 1 invokes the coordinator" 'craft:story-coordinate' "$FAST1"
assert_not_contains "fast path 1 asks no question" 'question:' "$FAST1"
assert_not_contains "fast path 1 shows no Continue card" 'Continue (Recommended)' "$FAST1"
assert_contains_literal "fast path 1 keeps clearing an orphaned story" 'update-global-state.sh CURRENT_STORY ""' "$FAST1"
assert_contains_literal "step 4's ready branch invokes the coordinator" 'craft:story-coordinate' "$STEP4_READY"
assert_not_contains "step 4's ready branch asks no question" 'question:' "$STEP4_READY"
assert_contains_literal "step 5 has one build row" \
  '| Build work in the active cycle (an active story, or ready stories) | `Skill tool: craft:story-coordinate` with no args |' "$(cat "$CRAFT")"
assert_not_contains "no Continue story row" '| Continue story |' "$(cat "$CRAFT")"
assert_not_contains "no Start a story row" '| Start a story |' "$(cat "$CRAFT")"
assert_not_contains "no Pick a different story row" '| Pick a different story |' "$(cat "$CRAFT")"
assert_not_contains "no story chaining after a story completes" 'continue to next story' "$(cat "$CRAFT")"
echo ""

begin_test "/craft prints one Also waiting line naming a planning cycle, pending requests or an unfinished inspiration session before the hand-off, and asks nothing"
WAITING="$(section "$CRAFT" '**Also waiting' '### Step 2.5')"
assert_contains_literal "the line starts Also waiting:" 'Also waiting: ' "$WAITING"
assert_contains_literal "names a cycle still being planned, with its command" '[cycle title] is still being planned (/craft:cycle-design)' "$WAITING"
assert_contains_literal "names pending requests, with the route and when it works" '[N] request(s) (/craft, once nothing is waiting to build)' "$WAITING"
assert_not_contains "no /craft requests argument" '/craft requests' "$(cat "$CRAFT")"
assert_contains_literal "names an unfinished inspiration session, with a command that works while a story is in progress" 'an unfinished inspiration session (/craft:init RESUME_INSPIRATION=true)' "$WAITING"
assert_contains_literal "ready stories wait: step 2.5 and fast paths 2 and 3 ask nothing and go to the build" 'Step 2.5 and fast paths 2 and 3 then ask nothing and change no state: go to Step 4'"'"'s ready branch' "$WAITING"
STEP25="$(section "$CRAFT" '### Step 2.5' '**Fast path 2')"
assert_contains_literal "step 2.5 is skipped when ready stories wait" 'If ready stories wait (see "Ready stories wait" above), skip this step' "$STEP25"
FAST2="$(section "$CRAFT" '**Fast path 2' '**Fast path 3')"
FAST3="$(section "$CRAFT" '**Fast path 3' '### Step 3')"
assert_contains_literal "fast path 2 is skipped when ready stories wait" 'If ready stories wait (see "Ready stories wait" above), skip this path.' "$FAST2"
assert_contains_literal "fast path 3 is skipped when ready stories wait" 'If ready stories wait (see "Ready stories wait" above), skip this path.' "$FAST3"
assert_contains_literal "asks nothing" 'asks nothing' "$WAITING"
assert_contains_literal "prints no line when nothing is waiting" 'With nothing else waiting, print no line.' "$WAITING"
assert_contains_literal "fast path 1 prints it before the hand-off" 'Also waiting' "$FAST1"
assert_contains_literal "step 4's ready branch prints it before the hand-off" 'Also waiting' "$STEP4_READY"
echo ""

begin_test "the routing index sends in-progress and ready stories to craft:story-coordinate"
assert_contains_literal "line 3" 'in-progress story or ready stories|craft:story-coordinate' "$(sed -n 3p "$INDEX")"
assert_contains_literal "line 7" 'status:ready (with chunks)|craft:story-coordinate' "$(sed -n 7p "$INDEX")"
assert_contains_literal "the chain starts at the coordinator" \
  'story-coordinate→readiness script→Wright→story-implement→' "$(grep -F 'story-implement→[checkpoint' "$INDEX")"
assert_contains_literal "the continuation rule" \
  '!stop after a chunk completes—continue to the next chunk; after a story the coordinator offers one next step and nothing starts without a yes' "$(cat "$INDEX")"
assert_not_contains "no row continues to the next story" 'continue to next chunk or next story' "$(cat "$INDEX")"
assert_not_contains "no row routes straight to story-implement" '→ story-implement$' "$(cat "$INDEX")"
echo ""

begin_test "plan-chunks S-6 invokes craft:story-coordinate and moves a backlog story with move-story.sh"
S6="$(section "$SKILL" '## S-6: Hand off' '## Batch Planning')"
assert_contains_literal "the hand-back rule covers the coordinator" '`craft:story-coordinate`' "$S6"
assert_contains_literal "the hand-back rule covers story-new" 'story-new' "$S6"
assert_contains_literal "both answers invoke the coordinator with the story path" 'skill: "craft:story-coordinate"' "$S6"
assert_not_contains "no direct hand to the builder" 'craft:craft-story-implement' "$S6"
assert_contains_literal "the backlog question text" 'This story is in the backlog. Which cycle should it be built in?' "$S6"
assert_contains_literal "the backlog question header" 'header `Cycle`' "$S6"
assert_contains_literal "the placement runs move-story.sh" 'hooks/scripts/move-story.sh" "<story path>" "<cycle folder>"' "$S6"
assert_contains_literal "one open cycle is used without asking" '"[title]" goes into [cycle title].' "$S6"
assert_contains_literal "a declined question places nothing" '"[title]" is ready and stays in the backlog.' "$S6"
assert_contains_literal "no open cycle" '"[title]" is ready, but no cycle is open to build it in: /craft:cycle-design makes one.' "$S6"
# the placement it describes really keeps a planned story ready, then the coordinator's script calls it build
FIX="$(mktemp -d)"; trap 'rm -rf "$FIX"' EXIT
mkdir -p "$FIX/.craft/backlog" "$FIX/.craft/cycles/1-a/stories"
printf 'ACTIVE_CYCLE="1-a"\n' > "$FIX/.craft/.global-state"
printf 'title: A\nstatus: active\n' > "$FIX/.craft/cycles/1-a/cycle.yaml"
printf -- '---\ntitle: "Planned"\nstatus: ready\nchunks_total: 2\n---\n' > "$FIX/.craft/backlog/planned.md"
MOVED="$(cd "$FIX" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT bash "$SCRIPTS_DIR/move-story.sh" .craft/backlog/planned.md 1-a 2>/dev/null | tail -1)"
READY="$(cd "$FIX" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT bash "$PLUGIN_ROOT/skills/story-coordinate/scripts/story-readiness.sh" 2>/dev/null)"
assert_contains_literal "the moved story reads build" 'build .craft/cycles/1-a/stories/' "$READY"
echo ""

begin_test "batch BT-7's Start implementing invokes craft:story-coordinate"
BT7="$(section "$BATCH" '- **Start implementing** applies' '- **Re-plan adjusted stories**')"
assert_contains_literal "BT-7 invokes the coordinator" 'skill: "craft:story-coordinate"' "$BT7"
assert_contains_literal "with the lowest-numbered ready story's path" "lowest-numbered ready story's path" "$BT7"
assert_contains_literal "the hand-back covers the coordinator and story-new" 'story-new' "$BT7"
assert_not_contains "no direct hand to the builder" 'craft:craft-story-implement' "$BT7"
echo ""

begin_test "cycle-start Step 4 invokes craft:story-coordinate, and Steps 3 and 4 ask no question"
STEP3="$(section "$START" '### Step 3: Activate' '### Step 4')"
STEP4="$(section "$START" '### Step 4' '## Quick Start')"
assert_contains_literal "step 4 invokes the coordinator" 'skill: "craft:story-coordinate"' "$STEP4"
assert_not_contains "step 3 asks no question" '[Qq]uestion:' "$STEP3"
assert_not_contains "step 4 asks no question" '[Qq]uestion:' "$STEP4"
assert_not_contains "no cruise banner" 'Cruise mode' "$(cat "$START")"
assert_not_contains "no Ready to start question" 'Ready to start?' "$STEP3"
assert_contains_literal "no Ready to start in the Go pointer either" 'skip Step 4, and invoke `craft:craft-story-implement-auto`' "$STEP3"
assert_not_contains "no Ready to implement question" 'Ready to implement this story?' "$STEP4"
assert_contains_literal "activation is one line" '[cycle title] is now the active cycle.' "$STEP3"
assert_contains_literal "the Go paragraph still hands to the unattended command" 'invoke `craft:craft-story-implement-auto` with no args' "$STEP3"
assert_eq "the file names the builder only through the unattended command" "0" "$(bare_builder_refs "$START")"
assert_not_contains "no story-implement arrival" 'story-implement called cycle-start' "$STEP3"
echo ""

begin_test "cycle-assign's Yes, start implementing invokes craft:story-coordinate"
ASSIGN4="$(section "$ASSIGN" '### Step 4' '## Batch Assignment')"
ASSIGN3="$(section "$ASSIGN" '### Step 3' '### Step 4')"
assert_contains_literal "the Yes hands the moved path to the coordinator" 'Skill `craft:story-coordinate`' "$ASSIGN4"
assert_contains_literal "step 3 keeps a planned story ready" 'a planned story stays `ready`' "$ASSIGN3"
assert_contains_literal "step 3 sets planning otherwise" 'becomes `planning`' "$ASSIGN3"
echo ""

begin_test "story-new invokes craft:story-coordinate after planning placed the story"
STEP11="$(section "$STORY_NEW" '### Step 11: Plan Chunks' '### Step 12')"
STEP12="$(section "$STORY_NEW" '### Step 12: Place Story' '## Story Naming')"
assert_contains_literal "step 11 invokes the coordinator with the new path" 'Skill `craft:story-coordinate`' "$STEP11"
assert_contains_literal "step 11 skips step 12 when plan-chunks placed the story" 'skip Step 12' "$STEP11"
assert_contains_literal "step 12 still runs otherwise" 'Otherwise Step 12 runs' "$STEP11"
assert_contains_literal "step 12 keeps its question" 'Where should this story go?' "$STEP12"
echo ""

begin_test "tracker refresh's active cycle invokes craft:story-coordinate"
assert_contains_literal "active hands the cycle to the coordinator" '- **active:** invoke `craft:story-coordinate` with no args.' "$(cat "$REFRESH")"
assert_eq "no bare builder name" "0" "$(bare_builder_refs "$REFRESH")"
assert_contains_literal "its Go-run line still names the unattended command" '`craft:craft-story-implement-auto`' "$(cat "$REFRESH")"
echo ""

begin_test "no route hands a story to the builder by its skill name"
# Every match of the builder's skill name that is not the unattended command's name,
# as "relative/file: line". Exactly three are allowed: the builder's own breadcrumb,
# its unattended Finish step 5, and the unattended command's hand-off.
SWEEP="$(cd "$PLUGIN_ROOT" && grep -rn --include='*.md' --include='*.sh' --include='*.py' --include='*.min' \
  'craft:craft-story-implement\($\|[^-]\)' . | sed -e 's|^\./||' -e 's|^\([^:]*\):[0-9]*:|\1: |')"
assert_eq "the sweep finds exactly three matches" "3" "$(printf '%s\n' "$SWEEP" | grep -c . || true)"
assert_eq "one match is the builder's Story Final breadcrumb" "1" \
  "$(printf '%s\n' "$SWEEP" | grep -c "^commands/craft-story-implement.md: *'SKILL: craft:craft-story-implement'" || true)"
assert_eq "one match in the builder is its unattended Finish step 5" "1" \
  "$(printf '%s\n' "$SWEEP" | grep -c '^commands/craft-story-implement.md: .*Skill `craft:craft-story-implement` with that story' || true)"
assert_eq "one match is the unattended command's hand-off" "1" \
  "$(printf '%s\n' "$SWEEP" | grep -c '^commands/craft-story-implement-auto.md: *skill: "craft:craft-story-implement"' || true)"
echo ""

begin_test "the builder's Before building invokes no skill"
BUILDER="$CMD/craft-story-implement.md"
BEFORE="$(section "$BUILDER" '## Before building' '## Each chunk')"
for skill_name in craft:craft-cycle-assign craft:craft-cycle-design craft:craft-cycle-start craft:plan-chunks craft:craft-story-new; do
  assert_not_contains "Before building never names $skill_name" "$skill_name" "$BEFORE"
done
assert_not_contains "no Skill call in Before building" 'Skill `' "$BEFORE"
echo ""

begin_test "the builder refuses a backlog story and a story with no chunks in one line, with no question"
BSTEP1="$(section "$BUILDER" '1. **Which story.**' '2. **A backlog story**')"
BSTEP2="$(section "$BUILDER" '2. **A backlog story**' '3. **The cycle')"
BSTEP4="$(section "$BUILDER" '4. **The story' '**The cycle switch.**')"
assert_not_contains "the picker lists no backlog story" 'backlog' "$BSTEP1"
assert_not_contains "the picker has no cycle-assignment option" 'will need cycle assignment' "$BSTEP1"
assert_not_contains "a chosen story is not handed over by plan-chunks or cycle-start" 'handed over by plan-chunks or cycle-start' "$BSTEP1"
assert_not_contains "the /craft card picks no story" 'picked on the /craft card' "$BSTEP1"
assert_contains_literal "args still count as chosen" 'named in the arguments' "$BSTEP1"
assert_contains_literal "the picker phrase stays" 'Otherwise, and for arguments that name no story such as `pick a story`, list the stories with `status: ready`' "$BSTEP1"
assert_contains_literal "backlog refusal" '"[story title]" is not ready to build: it needs a cycle.' "$BSTEP2"
assert_contains_literal "backlog refusal with no chunks" '"[story title]" is not ready to build: it needs a cycle and its chunks planned.' "$BSTEP2"
assert_not_contains "backlog step asks nothing" 'AskUserQuestion\|"questions"' "$BSTEP2"
assert_contains_literal "no-chunks refusal" '"[story title]" is not ready to build: it needs its chunks planned.' "$BSTEP4"
assert_not_contains "no-chunks step asks nothing" '"questions"' "$BSTEP4"
assert_not_contains "no-chunks step offers no design or planning" 'Plan chunks directly' "$BSTEP4"
COMPLETE_AT="$(printf '%s\n' "$BSTEP4" | grep -n 'complete' | head -1 | cut -d: -f1)"
NOCHUNKS_AT="$(printf '%s\n' "$BSTEP4" | grep -n 'No chunks' | head -1 | cut -d: -f1)"
assert_eq "complete is still checked before no chunks" "1" "$([ -n "$COMPLETE_AT" ] && [ -n "$NOCHUNKS_AT" ] && [ "$COMPLETE_AT" -lt "$NOCHUNKS_AT" ] && echo 1 || echo 0)"
echo ""

begin_test "the builder's Finish step 5 runs only in an unattended run"
STEP5="$(section "$BUILDER" '5. **The cycle**' '**When the chain ends**')"
assert_contains_literal "step 5 runs only when RUN_MODE=autonomous" 'RUN_MODE=autonomous' "$STEP5"
assert_contains_literal "otherwise it goes to When the chain ends" 'When the chain ends' "$STEP5"
assert_contains_literal "the unattended body keeps chaining through the builder" 'Skill `craft:craft-story-implement` with that story' "$STEP5"
echo ""

begin_test "the coordinator's before-the-build examples no longer name the builder's questions"
COORD="$PLUGIN_ROOT/skills/story-coordinate/SKILL.md"
assert_not_contains "no cycle question example" 'which cycle a story belongs to' "$(cat "$COORD")"
assert_not_contains "no no-chunks question example" 'a story with no chunks planned' "$(cat "$COORD")"
assert_contains_literal "before the build means before the first chunk's builder launches" \
  "before the first chunk's builder is launched" "$(cat "$COORD")"
echo ""

begin_test "plan-chunks' backlog step runs only on the start-implementing answers, never on Yes, mark ready alone"
BSTEP="$(section "$SKILL" '**Backlog step.**' '- Exactly one open cycle')"
assert_contains_literal "the step names its two triggering answers" \
  'only on a "start implementing" answer (`Mark ready and start implementing now` or `Yes, implement now`)' "$BSTEP"
assert_contains_literal "Yes, mark ready alone places nothing" \
  'never on `Yes, mark ready` alone, which places nothing' "$BSTEP"
assert_contains_literal "the hand-off bullets follow the step only for a start-implementing answer" \
  'With nothing waiting (for a "start implementing" answer, after the backlog step above' "$(cat "$SKILL")"
echo ""

finish_tests "test-coordinator-routes"

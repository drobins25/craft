#!/bin/bash
# test-inject-craft-context.sh — Tests for inject-craft-context.sh
# Validates UserPromptSubmit hook: context string generation

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/minimal.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"
source "$SCRIPT_DIR/fixtures/with-cycle.sh"

INJECT_CONTEXT_SCRIPT="$SCRIPTS_DIR/inject-craft-context.sh"

# plan_record <project> <session id> <cycle folder>: the record planning-cycle.sh
# writes for the cycle that terminal is designing.
plan_record() {
  mkdir -p "$1/.craft/.session/$2"
  printf '%s\n' "$3" > "$1/.craft/.session/$2/planning-cycle"
}

# --- Tests ---

echo "=== test-inject-craft-context.sh ==="
echo ""

# Test 1: Active story — shows cycle + story + chunk
begin_test "Active story — shows cycle, story, chunk"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
trap cleanup_test_dir EXIT

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY="test-story"
PLANNING_CYCLE=""
EOF

# Create cycle.yaml for title lookup
mkdir -p "$TEST_DIR/.craft/cycles/1-test-cycle"
echo 'title: "Test Cycle"' > "$TEST_DIR/.craft/cycles/1-test-cycle/cycle.yaml"

# This session's gate names the story, and the story has closed one chunk.
STORY="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
hold_story "$TEST_DIR" sessA "$STORY"
chunks_done "$STORY" 1

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessA | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "shows cycle name" "Test Cycle" "$RESULT"
assert_contains "shows story name" "test-story" "$RESULT"
assert_contains "shows chunk progress" "2/3" "$RESULT"

# Another session in the same project names no story; this one names its own.
OTHER=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessB | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "a session whose gate names no story shows no story" "[Craft:No story in progress]" "$OTHER"

# After the last chunk (Story Final), the real total, never 4/3.
chunks_done "$STORY" 3
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessA | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "every chunk built" "[Craft:Cycle 'Test Cycle', Story '1-test-story', all 3 chunks built]" "$RESULT"

cleanup_test_dir
echo ""

# Test 2: Planning cycle - only the terminal designing it sees the PLANNING line
begin_test "Planning cycle - the designing terminal's own record prints the PLANNING line, and no other terminal's does"

TEST_DIR=$(create_craft_with_cycle "plan-cycle" "Plan Cycle" "1")
echo 'title: "Plan Cycle"' > "$TEST_DIR/.craft/cycles/1-plan-cycle/cycle.yaml"
ROOT_SEEN=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT PROJECT_ROOT && source "$SCRIPTS_DIR/find-workshop.sh" >/dev/null 2>&1; printf '%s' "$PROJECT_ROOT")
plan_record "$TEST_DIR" sessP 1-plan-cycle

RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessP | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "the line, word for word" "[Craft:PLANNING cycle 'Plan Cycle' — stories go to ${ROOT_SEEN}.craft/cycles/1-plan-cycle/stories/]" "$RESULT"

RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessOther | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "another terminal: no PLANNING line" "[Craft:No story in progress]" "$RESULT"
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null </dev/null | head -1)
assert_eq "no session id: no PLANNING line" "[Craft:No story in progress]" "$RESULT"

# A record whose cycle has no title shows the folder name.
printf 'status: planning\n' > "$TEST_DIR/.craft/cycles/1-plan-cycle/cycle.yaml"
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessP | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_contains_literal "no title: the folder name" "PLANNING cycle '1-plan-cycle'" "$RESULT"

cleanup_test_dir
echo ""

begin_test "An old shared PLANNING_CYCLE line prints nothing, and no .global-state still prints the line"

TEST_DIR=$(create_craft_with_cycle "plan-cycle" "Plan Cycle" "1")
printf 'PLANNING_CYCLE="1-plan-cycle"\n' > "$TEST_DIR/.craft/.global-state"
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessP | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "a stale shared value names no cycle" "[Craft:No story in progress]" "$RESULT"
rm -f "$TEST_DIR/.craft/.global-state"
printf -- '---\nname: p\n---\n' > "$TEST_DIR/.craft/project.md"
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessP | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "no .global-state: the no-story line" "[Craft:No story in progress]" "$RESULT"
plan_record "$TEST_DIR" sessP 1-plan-cycle
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessP | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_contains_literal "no .global-state: the PLANNING line" "PLANNING cycle 'Plan Cycle'" "$RESULT"

cleanup_test_dir
echo ""

# Test 3: No .craft/ — exits 0, emits the cold-start index (not silence)
begin_test "No .craft/ — exits 0, emits the cold-start index"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && unset PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "cold index header" "v1|craft-cold-start-index" "$RESULT"
assert_not_contains "no full orchestration index" "v1|craft-orchestration-index" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 4: no story and no planning - the line says so, with the package manager
begin_test "No story and no planning - No story in progress, with the package manager when there is one"

TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
PLANNING_CYCLE=""
EOF
BREADCRUMB=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null </dev/null | head -1)
assert_eq "no package manager" "[Craft:No story in progress]" "$BREADCRUMB"
printf -- '---\npackage_manager: pnpm\n---\n' > "$TEST_DIR/.craft/project.md"
BREADCRUMB=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null </dev/null | head -1)
assert_eq "with a package manager" "[Craft:No story in progress (pnpm)]" "$BREADCRUMB"

cleanup_test_dir
echo ""

# Test 5: an old ACTIVE_CYCLE never names a cycle, and backlog stories are not counted
begin_test "An old ACTIVE_CYCLE never names its cycle; backlog stories are not counted on the line"

TEST_DIR=$(create_minimal_craft)
mkdir -p "$TEST_DIR/.craft/cycles/1-c/stories" "$TEST_DIR/.craft/backlog"
printf 'title: "Cycle One"\nstatus: active\n' > "$TEST_DIR/.craft/cycles/1-c/cycle.yaml"
printf -- '---\nstatus: ready\n---\n' > "$TEST_DIR/.craft/cycles/1-c/stories/1-s.md"
printf -- '---\nstatus: ready\n---\n' > "$TEST_DIR/.craft/backlog/story-1.md"
printf -- '---\nstatus: ready\n---\n' > "$TEST_DIR/.craft/backlog/story-2.md"
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-c"
PLANNING_CYCLE=""
EOF

BREADCRUMB=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null </dev/null | head -1)
assert_eq "the line" "[Craft:No story in progress]" "$BREADCRUMB"
assert_not_contains "no cycle named" "Cycle One" "$BREADCRUMB"

cleanup_test_dir
echo ""

# Workflow line: it comes from this session's own write gate, so only the session
# running the workflow sees it, always with "writes allowed"
begin_test "Active workflow session - the line shows only in the session whose gate names it"

TEST_DIR=$(create_minimal_craft)
WF="$(cd "$TEST_DIR" && pwd -P)/.craft/workflows/wf/sessions/s1"
mkdir -p "$WF" "$TEST_DIR/.craft/.gate" "$TEST_DIR/.craft/cycles/1-c/stories"
printf -- '---\nname: One\nworkflow: wf\nstatus: active\ncurrent_stage: 1\n---\n| 1 | A | active |\n| 2 | B | pending |\n' > "$WF/session.md"
printf 'ACTIVE_CYCLE=""\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
WF_LINE="[Craft:Workflow 'wf' session 'One' - stage 1/2 - writes allowed (active session)]"
inject_as() { # <stdin session id> [environment id]: sets OUT and RC
  set +e
  OUT=$(cd "$TEST_DIR" && printf '{"session_id":"%s"}' "$1" | env -u CRAFT_PROJECT_ROOT CLAUDE_CODE_SESSION_ID="${2-}" bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null); RC=$?
  set -e
}

printf 'workflow %s\n' "$WF" > "$TEST_DIR/.craft/.gate/holder-session"
inject_as holder-session other-session
assert_contains "a gate whose line 1 names the workflow prints the line with writes allowed" "$WF_LINE" "$OUT"

STORY="$(cd "$TEST_DIR" && pwd -P)/.craft/cycles/1-c/stories/s.md"
printf -- '---\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$STORY"
printf '%s\nworkflow %s\n' "$STORY" "$WF" > "$TEST_DIR/.craft/.gate/story-session"
inject_as story-session
assert_contains "a story on line 1 with the workflow on line 2 prints it too" "$WF_LINE" "$OUT"

inject_as other-session holder-session
assert_not_contains "another session's workflow gate prints nothing here" "Craft:Workflow" "$OUT"

rm -f "$TEST_DIR/.craft/.gate/holder-session" "$TEST_DIR/.craft/.gate/story-session"
printf 'ACTIVE_CYCLE=""\nPLANNING_CYCLE=""\nCURRENT_WORKFLOW_SESSION="%s"\n' "$WF" > "$TEST_DIR/.craft/.global-state"
inject_as holder-session
assert_not_contains "a .global-state that still names the workflow prints nothing" "Craft:Workflow" "$OUT"

set +e
NOSTDIN=$(cd "$TEST_DIR" && env -u CRAFT_PROJECT_ROOT CLAUDE_CODE_SESSION_ID=holder-session bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null </dev/null)
NOSTDIN_RC=$?
set -e
assert_eq "no stdin exits 0" "0" "$NOSTDIN_RC"
assert_not_contains "no stdin never borrows the environment's id" "Craft:Workflow" "$NOSTDIN"

cleanup_test_dir
rm -rf "$TEST_DIR"
echo ""

# Test 6: Always exits 0
begin_test "Always exits 0"

TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft"
# Broken state — no .global-state

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 even with broken state" "0" "$EXIT_CODE"

rm -rf "$TEST_DIR"
echo ""

# Test 7: Orchestration index — present when .craft/ exists
begin_test "Orchestration index — present when .craft/ exists"

TEST_DIR=$(create_craft_with_cycle "idx-cycle" "Index Cycle" "1")

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-idx-cycle"
CURRENT_STORY=""
PLANNING_CYCLE=""
EOF

echo 'title: "Index Cycle"' > "$TEST_DIR/.craft/cycles/1-idx-cycle/cycle.yaml"

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
set -e

assert_contains "has routing section" "=ROUTING" "$RESULT"
assert_contains "has rules section" "=RULES" "$RESULT"
assert_contains "has chains section" "=CHAINS" "$RESULT"
assert_contains "has version line" "v1|craft-orchestration-index" "$RESULT"
assert_contains "states the resolved plugin root" "Craft plugin root:" "$RESULT"
assert_contains "carries the failed-Read stop-rule" "File does not exist" "$RESULT"

cleanup_test_dir
echo ""

# Test 8: Full orchestration index — absent when no .craft/ (cold index instead)
begin_test "Full orchestration index — absent when no .craft/"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && unset PROJECT_ROOT && bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null)
set -e

assert_not_contains "no full-index routing section" "=ROUTING" "$RESULT"
assert_not_contains "no full-index header" "v1|craft-orchestration-index" "$RESULT"
assert_not_contains "no plugin-root line" "Craft plugin root:" "$RESULT"
assert_contains "cold index emitted instead" "v1|craft-cold-start-index" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 9: Orchestration index file — size ceiling
# Ceiling history: 3584 was set at the initial commit when the index was 3373 bytes.
# Shipped routing (notebook, riff-as-skill, claims-audit) grew it to 4470 bytes of
# load-bearing content; the ceiling was re-evaluated and raised to 5120 (current +
# ~14% headroom). The dial-offer routing row grew it to 5257; raised to 5632 with
# deliberately tighter (~7%) headroom, sized so one more offer-row-length addition
# fits and anything larger forces this re-evaluation again. The budget still bounds
# per-prompt injection cost — the inject hook cats the whole file into
# UserPromptSubmit output on every prompt.
begin_test "Orchestration index file — size ceiling"

INDEX_FILE="$PLUGIN_ROOT/reference/orchestration-index.min"
assert_file_exists "index file exists" "$INDEX_FILE"

FILE_SIZE=$(wc -c < "$INDEX_FILE" | tr -d ' ')
if [ "$FILE_SIZE" -lt 5632 ]; then
  echo "  PASS: file is ${FILE_SIZE} bytes (< 5632)"
  PASS=$((PASS + 1))
else
  echo "  FAIL: file is ${FILE_SIZE} bytes (>= 5632 limit)"
  FAIL=$((FAIL + 1))
fi

echo ""

# Test 10: Orchestration index — all 5 sections present
begin_test "Orchestration index — all 5 sections present"

INDEX_FILE="$PLUGIN_ROOT/reference/orchestration-index.min"

assert_file_contains "has =ROUTING" "=ROUTING" "$INDEX_FILE"
assert_file_contains "has =CHAINS" "=CHAINS" "$INDEX_FILE"
assert_file_contains "has =RULES" "=RULES" "$INDEX_FILE"
assert_file_contains "has =SCRIPTS" "=SCRIPTS" "$INDEX_FILE"
assert_file_contains "has =STATE" "=STATE" "$INDEX_FILE"

echo ""

# Test 12: Orchestration index - Story Final reads story-final.md
begin_test "Orchestration index - Story Final reads story-final.md"

INDEX_FILE="$PLUGIN_ROOT/reference/orchestration-index.min"

assert_file_contains "names story-final.md" "story-final.md" "$INDEX_FILE"
assert_file_not_contains "names no chunk-validator" "chunk-validator" "$INDEX_FILE"
assert_file_not_contains "names no claims-audit" "claims-audit" "$INDEX_FILE"
assert_file_not_contains "names no validate-chunk" "validate-chunk" "$INDEX_FILE"

echo ""

# --- Summary ---
# Two sessions, two stories: each terminal's line names its own story, its own
# numbers and its own story's cycle, whichever cycle is active.
begin_test "two sessions building two stories: each index line names its own story, numbers and cycle"
TEST_DIR=$(create_craft_with_story "test-cycle" "a" "A" "3" "active")
mkdir -p "$TEST_DIR/.craft/cycles/2-other/stories"
echo 'title: "Other Cycle"' > "$TEST_DIR/.craft/cycles/2-other/cycle.yaml"
A="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-a.md"
B="$TEST_DIR/.craft/cycles/2-other/stories/4-b.md"
sed -e 's/^chunks_total:.*/chunks_total: 5/' "$A" > "$B"
hold_story "$TEST_DIR" sessA "$A"
hold_story "$TEST_DIR" sessB "$B"
chunks_done "$B" 2
LINE_A=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessA | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
LINE_B=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessB | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "A's line" "[Craft:Cycle 'Test Cycle', Story '1-a', Chunk 1/3]" "$LINE_A"
assert_eq "B's line, with B's own cycle" "[Craft:Cycle 'Other Cycle', Story '4-b', Chunk 3/5]" "$LINE_B"

# While this session designs a cycle, the planning line still names this session's story.
plan_record "$TEST_DIR" sessA 2-other
LINES=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessA | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -2)
assert_contains "line 1 is the planning line" "PLANNING cycle 'Other Cycle'" "$(printf '%s\n' "$LINES" | sed -n 1p)"
assert_not_contains "and holds no story" "Story '" "$(printf '%s\n' "$LINES" | sed -n 1p)"
assert_eq "line 2 names this session's story in its own cycle" "[Craft:Cycle 'Test Cycle', Story '1-a', Chunk 1/3]" "$(printf '%s\n' "$LINES" | sed -n 2p)"
cleanup_test_dir
echo ""

begin_test "a session building a backlog story: its line says Backlog, never an empty cycle"
TEST_DIR=$(create_craft_with_story "test-cycle" "a" "A" "3" "active")
mkdir -p "$TEST_DIR/.craft/backlog"
BL="$TEST_DIR/.craft/backlog/later.md"
printf -- '---\nname: later\nstatus: active\nchunks_total: 2\nchunks_complete: 1\ncurrent_chunk: 2\n---\n' > "$BL"
hold_story "$TEST_DIR" sessL "$BL"
LINE=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessL | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "the backlog line, with the active cycle set" "[Craft:Backlog, Story 'later', Chunk 2/2]" "$LINE"
printf 'ACTIVE_CYCLE=""\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
LINE=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessL | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -1)
assert_eq "the backlog line, with no active cycle" "[Craft:Backlog, Story 'later', Chunk 2/2]" "$LINE"
plan_record "$TEST_DIR" sessL 1-test-cycle
LINES=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input sessL | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | head -2)
assert_eq "under a planning cycle, line 2 names the backlog story" "[Craft:Backlog, Story 'later', Chunk 2/2]" "$(printf '%s\n' "$LINES" | sed -n 2p)"
cleanup_test_dir
echo ""

begin_test "no prompt carries an unread-notes line: notes reach the user through the end report, cycle-complete, or by asking"
TEST_DIR=$(create_craft_with_story "test-cycle" "a" "A" "3" "active")
mkdir -p "$TEST_DIR/.craft/backlog"
A="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-a.md"
bash "$SCRIPTS_DIR/observations-append.sh" "$TEST_DIR/.craft/backlog" later confirmed medium 'src/a.ts:3' 'a note' >/dev/null
bash "$SCRIPTS_DIR/observations-append.sh" "$TEST_DIR/.craft/cycles/1-test-cycle" 1-a confirmed medium 'src/b.ts:1' 'a cycle note' >/dev/null
lines() { (cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && session_input "$1" | bash "$INJECT_CONTEXT_SCRIPT" 2>/dev/null | sed '/^$/,$d'); }
assert_not_contains "an idle session, with the active cycle set" "unread" "$(lines sessIdle)"
hold_story "$TEST_DIR" sessA "$A"
assert_not_contains "a session building a story" "unread" "$(lines sessA)"
printf 'ACTIVE_CYCLE=""\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
assert_not_contains "an idle session, with no active cycle" "unread" "$(lines sessIdle)"
cleanup_test_dir
echo ""

# A monorepo whose top level registers sub-projects a and b. Session sessB builds
# story 1-bee of b's cycle 1-d; the hook runs with project a as its own.
make_mono() {
  TOP=$(make_tmp) || exit 1
  (
    cd "$TOP" && git init -q && git config user.name t && git config user.email t@example.com
    mkdir -p .craft/projects A/.craft/cycles/1-c/stories B/.craft/cycles/1-d/stories
    printf 'ACTIVE_CYCLE=""\n' > .craft/.global-state
    printf -- '---\nname: a\npath: A\n---\n' > .craft/projects/a.md
    printf -- '---\nname: b\npath: B\n---\n' > .craft/projects/b.md
    printf 'ACTIVE_CYCLE="1-c"\n' > A/.craft/.global-state
    printf 'title: "C"\n' > A/.craft/cycles/1-c/cycle.yaml
    printf 'ACTIVE_CYCLE="1-d"\n' > B/.craft/.global-state
    printf 'title: "D"\n' > B/.craft/cycles/1-d/cycle.yaml
    printf -- '---\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > B/.craft/cycles/1-d/stories/1-bee.md
  )
  (unset CRAFT_PROJECT_ROOT; CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/write-gate.sh" --root "$TOP/B" open story "$TOP/B/.craft/cycles/1-d/stories/1-bee.md" >/dev/null)
}

begin_test "monorepo: the line tags this session's story with the sub-project that holds it"
make_mono
LINE=$(cd "$TOP/A" && CRAFT_PROJECT_ROOT="$TOP/A" CRAFT_PROJECT_NAME=a bash "$INJECT_CONTEXT_SCRIPT" <<< '{"session_id":"sessB"}' 2>/dev/null | head -1)
assert_eq "b's story carries b's name" "[Craft:b Cycle 'D', Story '1-bee', Chunk 1/2]" "$LINE"
LINE=$(cd "$TOP/A" && CRAFT_PROJECT_ROOT="$TOP/A" CRAFT_PROJECT_NAME=a bash "$INJECT_CONTEXT_SCRIPT" <<< '{"session_id":"sessNone"}' 2>/dev/null | head -1)
assert_eq "a session with no story keeps a's tag" "[Craft:a No story in progress]" "$LINE"
rm_tmp "$TOP"
echo ""

begin_test "monorepo: a story under a's own root keeps a's tag; one at the unregistered top level carries none"
make_mono
mkdir -p "$TOP/A/.craft/cycles/1-c/stories" "$TOP/.craft/cycles/1-t/stories"
printf -- '---\nstatus: active\nchunks_total: 3\nchunks_complete: 1\n---\n' > "$TOP/A/.craft/cycles/1-c/stories/1-ay.md"
(unset CRAFT_PROJECT_ROOT; CLAUDE_CODE_SESSION_ID=sessA bash "$SCRIPTS_DIR/write-gate.sh" --root "$TOP/A" open story "$TOP/A/.craft/cycles/1-c/stories/1-ay.md" >/dev/null)
LINE=$(cd "$TOP/A" && CRAFT_PROJECT_ROOT="$TOP/A" CRAFT_PROJECT_NAME=a bash "$INJECT_CONTEXT_SCRIPT" <<< '{"session_id":"sessA"}' 2>/dev/null | head -1)
assert_eq "a's own story keeps a's tag" "[Craft:a Cycle 'C', Story '1-ay', Chunk 2/3]" "$LINE"
printf 'title: "T"\n' > "$TOP/.craft/cycles/1-t/cycle.yaml"
printf -- '---\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$TOP/.craft/cycles/1-t/stories/1-top.md"
(unset CRAFT_PROJECT_ROOT; CLAUDE_CODE_SESSION_ID=sessT bash "$SCRIPTS_DIR/write-gate.sh" --root "$TOP" open story "$TOP/.craft/cycles/1-t/stories/1-top.md" >/dev/null)
LINE=$(cd "$TOP/A" && CRAFT_PROJECT_ROOT="$TOP/A" CRAFT_PROJECT_NAME=a bash "$INJECT_CONTEXT_SCRIPT" <<< '{"session_id":"sessT"}' 2>/dev/null | head -1)
assert_eq "the top level's story is never tagged a" "[Craft:Cycle 'T', Story '1-top', Chunk 1/2]" "$LINE"
rm_tmp "$TOP"
echo ""

begin_test "monorepo top: this terminal's pick is found by the id on stdin; another terminal there still has none"
make_mono
mkdir -p "$TOP/.craft/.session/sessB"
printf '%s\nb\n' "$TOP/B" > "$TOP/.craft/.session/sessB/pinned-project"
LINE=$(cd "$TOP" && env -u CRAFT_PROJECT_ROOT -u CRAFT_PROJECT_NAME -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID bash "$INJECT_CONTEXT_SCRIPT" <<< '{"session_id":"sessB"}' 2>/dev/null | head -1)
assert_eq "the picked project's story" "[Craft:b Cycle 'D', Story '1-bee', Chunk 1/2]" "$LINE"
LINE=$(cd "$TOP" && env -u CRAFT_PROJECT_ROOT -u CRAFT_PROJECT_NAME -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID bash "$INJECT_CONTEXT_SCRIPT" <<< '{"session_id":"sessQ"}' 2>/dev/null | head -1)
assert_contains_literal "no pick: asked to choose" "[Craft: No project selected" "$LINE"
rm_tmp "$TOP"
echo ""

finish_tests

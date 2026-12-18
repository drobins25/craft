#!/bin/bash
# test-session-start-go-line.sh - session start (which also fires after compaction)
# names a Go run's rule file only for a cycle whose copied Go says Craft answers
# its own prompts, so go-run.md's "After compaction" step has its line to read.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

HOOK="$SCRIPTS_DIR/session-start.sh"
ROOT="$(cd "$SCRIPT_DIR/../plugins/craft" && pwd)"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "=== test-session-start-go-line.sh ==="
echo ""

# make_project <planning|active> <tracker|freeform> <answer|bring>
# Builds a temp project; PROJECT is its root, CYCLE its cycle dir. The cycle's
# status is in its cycle.yaml; .global-state keeps the old shared value too.
make_project() {
  local where="$1" kind="$2" verdict="$3"
  PROJECT=$(mktemp -d "$WORK/proj.XXXXXX")
  CYCLE="$PROJECT/.craft/cycles/1-x"
  mkdir -p "$CYCLE/stories" "$CYCLE/context" "$PROJECT/.craft/backlog"
  if [ "$where" = planning ]; then
    printf 'ACTIVE_CYCLE=""\nCURRENT_STORY=""\nPLANNING_CYCLE="1-x"\n' > "$PROJECT/.craft/.global-state"
  else
    printf 'ACTIVE_CYCLE="1-x"\nCURRENT_STORY=""\nPLANNING_CYCLE=""\n' > "$PROJECT/.craft/.global-state"
  fi
  if [ "$kind" = tracker ]; then
    cat > "$CYCLE/cycle.yaml" <<YAML
name: x
title: "Cycle 01: X"
status: $where
source_concept: []
source_issue: 'DRO-21'
authorized_stage: 'build'
go_author: 'Darin'
go_date: '2026-10-31T18:40:00.000Z'

goals:
  - TBD
YAML
    local phrase='Workflow prompts: answer them yourself.'
    [ "$verdict" = bring ] && phrase='Workflow prompts: bring them to me.'
    printf '## Go - build (Wright, May 20, 2026)\n\nStage: build\nScope: Ship it\nRun rules: none saved\n%s\n' "$phrase" \
      > "$CYCLE/context/dro-21-go-20261031T1840Z.md"
  else
    printf 'name: x\ntitle: "Cycle 01: X"\nstatus: %s\nsource_concept: []\n\ngoals:\n  - TBD\n' "$where" > "$CYCLE/cycle.yaml"
  fi
}

run_hook() {
  set +e
  OUT=$(cd "$PROJECT" && unset PROJECT_ROOT CRAFT_MULTI_PROJECT && CRAFT_PROJECT_ROOT="$PROJECT" CLAUDE_ENV_FILE="$PROJECT/env" bash "$HOOK" 2>/dev/null)
  EXIT_CODE=$?
  set -e
}

GO_LINE_PREFIX='Go on DRO-21: its run rules say Craft answers its own prompts up to stage build. If this conversation was running that Go, re-read '
GO_RUN_PATH="$ROOT/commands/references/go-run.md"

begin_test "session start: answer Go on a planning cycle"
make_project planning tracker answer
run_hook
assert_eq "exits 0" "0" "$EXIT_CODE"
GO_LINES=$(printf '%s\n' "$OUT" | grep '^Go on ' || true)
assert_eq "one Go line, exact text" "${GO_LINE_PREFIX}${GO_RUN_PATH} before the next prompt." "$GO_LINES"
assert_contains "absolute path ends in go-run.md" "/commands/references/go-run.md before" "$GO_LINES"

begin_test "session start: answer Go on an active cycle"
make_project active tracker answer
run_hook
assert_contains "Go line present" "Go on DRO-21: its run rules say Craft answers its own prompts up to stage build." "$OUT"

begin_test "session start: bring Go prints no Go line"
make_project planning tracker bring
run_hook
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_not_contains "no Go line" "Go on " "$OUT"

begin_test "session start: freeform cycle prints no Go line"
make_project planning freeform answer
run_hook
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_not_contains "no Go line" "Go on " "$OUT"

begin_test "session start: a complete tracker cycle prints no Go line, whatever the old shared values name"
make_project planning tracker answer
sed -i.bak 's/^status: .*/status: complete/' "$CYCLE/cycle.yaml" && rm -f "$CYCLE/cycle.yaml.bak"
run_hook
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_not_contains "no Go line" "Go on " "$OUT"

begin_test "session start survives a broken go-brief"
make_project planning tracker answer
chmod 000 "$CYCLE/cycle.yaml"
run_hook
chmod 644 "$CYCLE/cycle.yaml"
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_not_contains "no Go line" "Go on " "$OUT"
assert_contains_literal "banner still prints" "Craft: " "$OUT"
rm -f "$CYCLE/cycle.yaml"
run_hook
assert_eq "missing cycle.yaml exits 0" "0" "$EXIT_CODE"
assert_not_contains "missing cycle.yaml, no Go line" "Go on " "$OUT"

begin_test "session start: a build keeps its own cycle's Go while another cycle is being planned"
make_project active tracker answer
mkdir -p "$PROJECT/.craft/cycles/2-y/stories"
printf 'name: y\ntitle: "Cycle 02: Y"\nstatus: planning\nsource_concept: []\n\ngoals:\n  - TBD\n' > "$PROJECT/.craft/cycles/2-y/cycle.yaml"
printf 'ACTIVE_CYCLE="1-x"\nPLANNING_CYCLE="2-y"\n' > "$PROJECT/.craft/.global-state"
printf -- '---\ntitle: "S"\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$CYCLE/stories/1-s.md"
(cd "$PROJECT" && env -u CRAFT_PROJECT_ROOT CLAUDE_CODE_SESSION_ID=sessG bash "$SCRIPTS_DIR/write-gate.sh" --root "$PROJECT" open story "$CYCLE/stories/1-s.md" >/dev/null)
set +e
OUT=$(cd "$PROJECT" && unset PROJECT_ROOT CRAFT_MULTI_PROJECT && printf '{"session_id":"sessG","source":"compact"}' | CRAFT_PROJECT_ROOT="$PROJECT" CLAUDE_ENV_FILE="$PROJECT/env" bash "$HOOK" 2>/dev/null)
set -e
assert_contains "the build's own Go line" "Go on DRO-21: its run rules say Craft answers its own prompts up to stage build." "$OUT"
OUT=$(cd "$PROJECT" && unset PROJECT_ROOT CRAFT_MULTI_PROJECT && printf '{"session_id":"other"}' | CRAFT_PROJECT_ROOT="$PROJECT" CLAUDE_ENV_FILE="$PROJECT/env" bash "$HOOK" 2>/dev/null) || true
assert_contains "a session with no story gets the Go line of every tracker cycle" "Go on DRO-21: its run rules say Craft answers its own prompts up to stage build." "$OUT"
echo ""

begin_test "session start: two tracker cycles whose Gos answer give two lines"
make_project active tracker answer
mkdir -p "$PROJECT/.craft/cycles/2-y/stories" "$PROJECT/.craft/cycles/2-y/context"
sed -e "s/DRO-21/DRO-22/" -e 's/^status: .*/status: ready/' "$CYCLE/cycle.yaml" > "$PROJECT/.craft/cycles/2-y/cycle.yaml"
sed 's/DRO-21/DRO-22/' "$CYCLE/context/dro-21-go-20261031T1840Z.md" > "$PROJECT/.craft/cycles/2-y/context/dro-22-go-20261031T1840Z.md"
run_hook
assert_eq "two Go lines" "2" "$(printf '%s\n' "$OUT" | grep -c '^Go on ')"
assert_contains "DRO-21" "Go on DRO-21:" "$OUT"
assert_contains "DRO-22" "Go on DRO-22:" "$OUT"
printf -- '---\ntitle: "S"\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$CYCLE/stories/1-s.md"
(cd "$PROJECT" && env -u CRAFT_PROJECT_ROOT CLAUDE_CODE_SESSION_ID=sessO bash "$SCRIPTS_DIR/write-gate.sh" --root "$PROJECT" open story "$CYCLE/stories/1-s.md" >/dev/null)
OUT=$(cd "$PROJECT" && unset PROJECT_ROOT CRAFT_MULTI_PROJECT && printf '{"session_id":"sessO"}' | CRAFT_PROJECT_ROOT="$PROJECT" CLAUDE_ENV_FILE="$PROJECT/env" bash "$HOOK" 2>/dev/null) || true
assert_eq "a terminal building a story in 1-x gets only that cycle's Go line" "1" "$(printf '%s\n' "$OUT" | grep -c '^Go on ')"
assert_contains "and it is DRO-21" "Go on DRO-21:" "$OUT"
echo ""

begin_test "session start: a cycle with no tracker issue never runs go-brief.py"
make_project active freeform answer
COPY=$(mktemp -d "$WORK/plugin.XXXXXX")
cp -R "$ROOT/." "$COPY/"
LOG="$WORK/go-brief-calls"
: > "$LOG"
printf 'import sys\nopen(%s, "a").write(" ".join(sys.argv[1:]) + "\\n")\nprint("prompts=none")\n' "'$LOG'" > "$COPY/hooks/scripts/go-brief.py"
set +e
OUT=$(cd "$PROJECT" && unset PROJECT_ROOT CRAFT_MULTI_PROJECT && CRAFT_PROJECT_ROOT="$PROJECT" CLAUDE_ENV_FILE="$PROJECT/env" bash "$COPY/hooks/scripts/session-start.sh" 2>/dev/null)
EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "go-brief.py never ran" "" "$(cat "$LOG")"
make_project active tracker answer
OUT=$(cd "$PROJECT" && unset PROJECT_ROOT CRAFT_MULTI_PROJECT && CRAFT_PROJECT_ROOT="$PROJECT" CLAUDE_ENV_FILE="$PROJECT/env" bash "$COPY/hooks/scripts/session-start.sh" 2>/dev/null) || true
assert_eq "a tracker cycle runs it once" "1" "$(grep -c . "$LOG")"
echo ""

begin_test "session start: a terminal building a backlog story prints no other cycle's Go line"
make_project active tracker answer
printf -- '---\ntitle: "L"\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$PROJECT/.craft/backlog/later.md"
(cd "$PROJECT" && env -u CRAFT_PROJECT_ROOT CLAUDE_CODE_SESSION_ID=sessL bash "$SCRIPTS_DIR/write-gate.sh" --root "$PROJECT" open story "$PROJECT/.craft/backlog/later.md" >/dev/null)
set +e
OUT=$(cd "$PROJECT" && unset PROJECT_ROOT CRAFT_MULTI_PROJECT && printf '{"session_id":"sessL"}' | CRAFT_PROJECT_ROOT="$PROJECT" CLAUDE_ENV_FILE="$PROJECT/env" bash "$HOOK" 2>/dev/null)
EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_not_contains "no Go line" "Go on " "$OUT"
assert_contains "the backlog story is this terminal's" "later (chunk 1/2) in the backlog" "$OUT"
echo ""

finish_tests

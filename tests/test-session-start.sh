#!/bin/bash
# test-session-start.sh — Tests for session-start.sh
# Validates session bootstrap resolves correct project root
#
# Key behavior: "nearest wins" — session-start sources find-workshop.sh
# which walks up from CWD and finds the nearest .craft/.global-state.
# In a monorepo with multiple .craft/ dirs, each sub-project owns its own.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-shadow.sh"
source "$SCRIPT_DIR/fixtures/minimal.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

# --- Tests ---

echo "=== test-session-start.sh ==="
echo ""

# Test 1: Nearest wins — session-start from child resolves to child
# When CWD is inside a sub-project with its own .craft/, session-start
# should resolve to that sub-project (nearest .craft/).
begin_test "Nearest wins — session-start from child resolves to child"

TEST_DIR=$(create_craft_with_shadow)
trap cleanup_test_dir EXIT
PARENT_DIR="$TEST_DIR/project"
CHILD_DIR="$TEST_DIR/project/apps/web"

# Create a fake CLAUDE_ENV_FILE to capture what session-start persists
ENV_FILE=$(mktemp)

# Run session-start.sh from the child directory
# Nearest wins: should resolve to CHILD, not PARENT
set +e
RESULT=$(cd "$CHILD_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
SESSION_EXIT=$?
set -e

# Check what CRAFT_PROJECT_ROOT was persisted to the env file
if [ -f "$ENV_FILE" ] && [ -s "$ENV_FILE" ]; then
  PERSISTED_ROOT=$(grep "CRAFT_PROJECT_ROOT=" "$ENV_FILE" | head -1 | sed 's/.*CRAFT_PROJECT_ROOT="//' | sed 's/".*//')

  if [ -z "$PERSISTED_ROOT" ]; then
    echo "  FAIL: CRAFT_PROJECT_ROOT not written to CLAUDE_ENV_FILE"
    echo "    env file contents: $(cat "$ENV_FILE")"
    FAIL=$((FAIL + 1))
  elif [ "$PERSISTED_ROOT" = "$CHILD_DIR" ]; then
    echo "  PASS: session-start resolved to nearest (child) project root"
    PASS=$((PASS + 1))
  else
    echo "  FAIL: session-start did not resolve to nearest .craft/"
    echo "    expected: $CHILD_DIR"
    echo "    actual:   $PERSISTED_ROOT"
    FAIL=$((FAIL + 1))
  fi
else
  echo "  FAIL: CLAUDE_ENV_FILE is empty — session-start may have exited early"
  echo "    exit code: $SESSION_EXIT"
  FAIL=$((FAIL + 1))
fi

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 2: Happy path — single .craft/ resolves correctly
begin_test "Happy path — single .craft/ resolves and persists correctly"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)

# Add enough state for session-start to produce output
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
SESSION_EXIT=$?
set -e

assert_eq "exits 0" "0" "$SESSION_EXIT"

# Check the env file has CRAFT_PROJECT_ROOT
if [ -f "$ENV_FILE" ] && grep -q "CRAFT_PROJECT_ROOT" "$ENV_FILE"; then
  PERSISTED_ROOT=$(grep "CRAFT_PROJECT_ROOT=" "$ENV_FILE" | head -1 | sed 's/.*CRAFT_PROJECT_ROOT="//' | sed 's/".*//')
  assert_eq "persisted root matches" "$TEST_DIR" "$PERSISTED_ROOT"
else
  echo "  FAIL: CRAFT_PROJECT_ROOT not found in CLAUDE_ENV_FILE"
  FAIL=$((FAIL + 1))
fi

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 3: No .craft/ — exits cleanly without writing env
begin_test "No .craft/ — exits 0 without writing to env file"

TEST_DIR=$(mktemp -d)
ENV_FILE=$(mktemp)

set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
SESSION_EXIT=$?
set -e

assert_eq "exits 0" "0" "$SESSION_EXIT"

# CLAUDE_ENV_FILE should be empty (no CRAFT_PROJECT_ROOT to persist)
if [ -s "$ENV_FILE" ] && grep -q "CRAFT_PROJECT_ROOT" "$ENV_FILE"; then
  echo "  FAIL: CRAFT_PROJECT_ROOT written when no .craft/ exists"
  FAIL=$((FAIL + 1))
else
  echo "  PASS: no CRAFT_PROJECT_ROOT written"
  PASS=$((PASS + 1))
fi

rm -f "$ENV_FILE"
rm -rf "$TEST_DIR"
echo ""

# Test 4: Session output includes cycle info when active cycle exists
begin_test "Output includes active cycle context"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF

# Create the cycle for session-start to report on
mkdir -p "$TEST_DIR/.craft/cycles/1-test-cycle/stories"
cat > "$TEST_DIR/.craft/cycles/1-test-cycle/cycle.yaml" << 'EOF'
title: "Test Cycle"
status: active
EOF
cat > "$TEST_DIR/.craft/cycles/1-test-cycle/.state" << 'EOF'
CYCLE_NAME="test-cycle"
CYCLE_STATUS="active"
CURRENT_STORY=""
CURRENT_CHUNK="0"
TOTAL_CHUNKS="0"
EOF

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

# Session output should mention the active cycle
assert_contains "output mentions Craft" "Craft:" "$RESULT"
assert_contains "output mentions active cycle" "Test Cycle" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Helper: write N loved tweak records into a test project
seed_loved_tweaks() {
  local root="$1" n="$2" i
  mkdir -p "$root/.craft/tweaks"
  for i in $(seq 1 "$n"); do
    printf -- '---\nname: tweak-%s\nstatus: accepted\ncreated: 2026-07-%02d\ntaste: loved\n---\nbody\n' "$i" "$i" > "$root/.craft/tweaks/tweak-$i.md"
  done
}

# Test 6: ripe line appears when enabled and count >= effective threshold (default 3)
begin_test "ripe >=N line appears when enabled and count >= effective threshold"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF
seed_loved_tweaks "$TEST_DIR" 3

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_contains "ripe line present at 3 loved records" "Taste: >=" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 7: no ripe line when taste_pass_enabled is false
begin_test "no ripe line when taste_pass_enabled is false"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF
seed_loved_tweaks "$TEST_DIR" 3
printf 'taste_pass_enabled: false\n' > "$TEST_DIR/.craft/settings.yaml"

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_not_contains "no ripe line when disabled" "Taste: >=" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 7b: a trailing comment after false still disables
begin_test "no ripe line when taste_pass_enabled is false with a trailing comment"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF
seed_loved_tweaks "$TEST_DIR" 3
printf 'taste_pass_enabled: false  # off for now\n' > "$TEST_DIR/.craft/settings.yaml"

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_not_contains "no ripe line when disabled with a comment" "Taste: >=" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 8: no ripe line when count is below the effective threshold
begin_test "no ripe line when count < effective threshold"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF
seed_loved_tweaks "$TEST_DIR" 2

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_not_contains "no ripe line at 2 < 3" "Taste: >=" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 9: .taste-pass-state survives a session-start run (durable, off cleanup)
begin_test ".taste-pass-state survives a session-start run"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF
seed_loved_tweaks "$TEST_DIR" 3
printf 'last_asked: 2026-01-01\nsnooze_offset: 0\n' > "$TEST_DIR/.craft/tweaks/.taste-pass-state"

set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
set -e

assert_file_exists ".taste-pass-state not cleaned up" "$TEST_DIR/.craft/tweaks/.taste-pass-state"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 10: the taste offer never enters the every-prompt routing block
begin_test "taste offer stays out of inject-craft-context.sh (every-prompt block)"

assert_file_not_contains "no taste_pass logic in the routing block" "taste_pass" "$SCRIPTS_DIR/inject-craft-context.sh"
assert_file_not_contains "no ripe line in the routing block" "Taste:" "$SCRIPTS_DIR/inject-craft-context.sh"

echo ""

# Helper: read a key's value back out of a project's .global-state
read_state_key() {
  local key="$1" root="$2"
  grep "^${key}=" "$root/.craft/.global-state" 2>/dev/null | sed "s/${key}=\"\(.*\)\"/\1/"
}

# Gate files: session start never touches them. Two sessions' files and the
# folder's ignore file are written, a session start runs, and every byte must be
# the same afterwards.
gate_fixture() { # <project dir>
  mkdir -p "$1/.craft/.gate"
  printf '/some/story.md\nworkflow /some/session\n' > "$1/.craft/.gate/session-a"
  printf 'docs\n' > "$1/.craft/.gate/session-b"
  printf '*\n' > "$1/.craft/.gate/.gitignore"
}
gate_snapshot() { # <project dir>
  (cd "$1/.craft/.gate" && for f in .gitignore session-a session-b; do printf '== %s\n' "$f"; cat "$f"; done; ls -A)
}

# Test 11: no story, no workflow - the gate files stay
begin_test "session start leaves gate files alone with no story"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
CURRENT_WORKFLOW_SESSION=""
EOF
gate_fixture "$TEST_DIR"
BEFORE=$(gate_snapshot "$TEST_DIR")

set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
SESSION_EXIT=$?
set -e

assert_eq "exits 0" "0" "$SESSION_EXIT"
assert_eq "gate files byte-identical" "$BEFORE" "$(gate_snapshot "$TEST_DIR")"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 12: a story in progress
begin_test "session start leaves gate files alone with a story in progress"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY="some-story"
PLANNING_CYCLE=""
LAST_ACTIVITY=""
CURRENT_WORKFLOW_SESSION=""
EOF
gate_fixture "$TEST_DIR"
BEFORE=$(gate_snapshot "$TEST_DIR")

set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
SESSION_EXIT=$?
set -e

assert_eq "exits 0" "0" "$SESSION_EXIT"
assert_eq "gate files byte-identical" "$BEFORE" "$(gate_snapshot "$TEST_DIR")"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 13: a live workflow session
begin_test "session start leaves gate files alone with a live workflow session"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)

WF_DIR="$TEST_DIR/.craft/workflows/wf/sessions/s"
mkdir -p "$WF_DIR"
cat > "$WF_DIR/session.md" << 'EOF'
---
status: active
---
EOF

cat > "$TEST_DIR/.craft/.global-state" << EOF
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
CURRENT_WORKFLOW_SESSION="$WF_DIR"
EOF
gate_fixture "$TEST_DIR"
BEFORE=$(gate_snapshot "$TEST_DIR")

set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
SESSION_EXIT=$?
set -e

assert_eq "exits 0" "0" "$SESSION_EXIT"
assert_eq "gate files byte-identical" "$BEFORE" "$(gate_snapshot "$TEST_DIR")"
assert_eq "the old shared workflow pointer is dropped, the session's own folder kept" "|yes" "$(read_state_key CURRENT_WORKFLOW_SESSION "$TEST_DIR")|$([ -f "$WF_DIR/session.md" ] && echo yes)"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 14: the old shared workflow pointer is no longer repaired at session start:
# a stale one goes with the other retired keys, and the gate files stay
begin_test "a stale workflow pointer is dropped, and gate files stay"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)

WF_DIR="$TEST_DIR/.craft/workflows/wf/sessions/s"
mkdir -p "$WF_DIR"
cat > "$WF_DIR/session.md" << 'EOF'
---
status: complete
---
EOF

cat > "$TEST_DIR/.craft/.global-state" << EOF
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
CURRENT_WORKFLOW_SESSION="$WF_DIR"
EOF
gate_fixture "$TEST_DIR"
BEFORE=$(gate_snapshot "$TEST_DIR")

set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
SESSION_EXIT=$?
set -e

assert_eq "exits 0" "0" "$SESSION_EXIT"
WF_VALUE=$(read_state_key CURRENT_WORKFLOW_SESSION "$TEST_DIR")
assert_eq "the stale pointer is dropped" "" "$WF_VALUE"
assert_eq "gate files byte-identical" "$BEFORE" "$(gate_snapshot "$TEST_DIR")"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 14b: a session start with no gate folder never creates one
begin_test "session start creates no gate folder"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
set -e
assert_dir_not_exists "no gate folder created" "$TEST_DIR/.craft/.gate"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Test 15: a keyless state file never gains a CRAFT_WRITE_ENABLED key
begin_test "a keyless state file never gains a CRAFT_WRITE_ENABLED key"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF

set +e
(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" >/dev/null 2>&1)
SESSION_EXIT=$?
KEY_COUNT=$(grep -c "^CRAFT_WRITE_ENABLED=" "$TEST_DIR/.craft/.global-state")
set -e

assert_eq "exits 0" "0" "$SESSION_EXIT"
assert_eq "key not appended to a keyless state file" "0" "$KEY_COUNT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# Bugs segment: shown with the open count, absent at zero
begin_test "session start shows Bugs: 2 open with two open records"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
mkdir -p "$TEST_DIR/.craft/bugs"
for slug in first second; do
  printf -- '---\ntype: bug\nfound_during: conversation\n---\n\nthe %s thing is broken\n' "$slug" \
    > "$TEST_DIR/.craft/bugs/2026-10-03-$slug.md"
done
printf '# Bugs\n' > "$TEST_DIR/.craft/bugs/README.md"

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_contains_literal "status line carries | Bugs: 2 open" "| Bugs: 2 open" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

begin_test "session start shows no Bugs segment at zero"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
mkdir -p "$TEST_DIR/.craft/bugs/closed"
printf -- '---\ntype: bug\n---\n\nalready closed\n' > "$TEST_DIR/.craft/bugs/closed/2026-10-03-done.md"

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_not_contains "no Bugs segment when nothing is open" "Bugs:" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

begin_test "session start shows Annotations: 1 awaiting destination with one open record"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
mkdir -p "$TEST_DIR/.craft/annotations/2026-10-04-a" "$TEST_DIR/.craft/annotations/2026-10-04-b" "$TEST_DIR/.craft/annotations/live-1"
printf -- '---\nsource: annotate\nstatus: open\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-a/record.md"
printf -- '---\nsource: annotate\nstatus: graduated\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-b/record.md"
echo '{}' > "$TEST_DIR/.craft/annotations/live-1/current.json"

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_contains_literal "status line carries the open record only" "| Annotations: 1 awaiting destination (2026-10-04-a)" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

begin_test "session start shows no Annotations segment for graduated, abandoned or live-only folders"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
mkdir -p "$TEST_DIR/.craft/annotations/2026-10-04-b" "$TEST_DIR/.craft/annotations/2026-10-04-c" "$TEST_DIR/.craft/annotations/live-1"
printf -- '---\nstatus: graduated\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-b/record.md"
printf -- '---\nstatus: abandoned\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-c/record.md"

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_not_contains "no Annotations segment" "Annotations:" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# --- Before init: the annotate sweep runs without setting the project up ---

# run_session <dir> - session start from <dir> with no pinned root; sets RESULT, SESSION_EXIT and ENV_FILE
run_session() {
  ENV_FILE=$(mktemp)
  set +e
  RESULT=$(cd "$1" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CRAFT_ANNOTATE_BOUNDARY_DIR="$1/.boundary-test" CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
  SESSION_EXIT=$?
  set -e
}

# assert_nothing_set_up <dir> - the folder gained no state file, no project.md and no env line
assert_nothing_set_up() {
  assert_file_not_exists "no .global-state" "$1/.craft/.global-state"
  assert_file_not_exists "no project.md" "$1/.craft/project.md"
  assert_eq "no CLAUDE_ENV_FILE line" "0" "$(wc -c < "$ENV_FILE" | tr -d ' ')"
}

begin_test "before init, session start sweeps a dead session and writes no state file"

# A real detached listener whose owner (999999) is dead, with a run that never
# reached an exit: the sweep must file the run, stop the listener and remove the
# folder - a bare rm -rf would leave the process and file nothing.
TEST_DIR=$(cd "$(mktemp -d)" && pwd -P)
ANNOTATE_RUN="$SCRIPTS_DIR/annotate-run.sh"
(cd "$TEST_DIR" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_MULTI_PROJECT CRAFT_ANNOTATE_BOUNDARY_DIR="$TEST_DIR/.boundary-test" \
  bash "$ANNOTATE_RUN" arm --root "$TEST_DIR" --session dead-1 --owner-pid 999999 >/dev/null 2>&1 \
  && bash "$ANNOTATE_RUN" begin --root "$TEST_DIR" --session dead-1 --subject "cold run" >/dev/null 2>&1) || true
DEAD_LISTENER="$(cat "$TEST_DIR/.craft/annotations/dead-1/listener.pid" 2>/dev/null || true)"
assert_eq "fixture: the listener is running before the sweep" "1" "$(ps -ax -o command= 2>/dev/null | grep -F "annotate-channel.py --dir $TEST_DIR/" | grep -vc grep || true)"
assert_file_exists "fixture: the run exists before the sweep" "$TEST_DIR/.craft/annotations/dead-1/run.json"
run_session "$TEST_DIR"

assert_eq "exits 0" "0" "$SESSION_EXIT"
sleep 0.3
assert_eq "its listener was stopped" "0" "$(ps -ax -o command= 2>/dev/null | grep -F "annotate-channel.py --dir $TEST_DIR/" | grep -vc grep || true)"
assert_eq "the empty run was filed as a record" "1" "$(ls "$TEST_DIR"/.craft/annotations/*/record.md 2>/dev/null | wc -l | tr -d ' ')"
assert_dir_not_exists "the dead session was reaped" "$TEST_DIR/.craft/annotations/dead-1"
assert_nothing_set_up "$TEST_DIR"
case "$DEAD_LISTENER" in ''|*[!0-9]*) ;; *) kill "$DEAD_LISTENER" 2>/dev/null || true ;; esac

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

begin_test "before init, a live owner's session is left alone"

TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft/annotations/live-1"
echo $$ > "$TEST_DIR/.craft/annotations/live-1/owner.pid"
run_session "$TEST_DIR"

assert_eq "exits 0" "0" "$SESSION_EXIT"
assert_dir_exists "the live session stays" "$TEST_DIR/.craft/annotations/live-1"
assert_nothing_set_up "$TEST_DIR"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

begin_test "a folder with no .craft at all still exits 0 and writes nothing"

TEST_DIR=$(mktemp -d)
run_session "$TEST_DIR"

assert_eq "exits 0" "0" "$SESSION_EXIT"
assert_eq "prints nothing" "" "$RESULT"
assert_dir_not_exists "no .craft created" "$TEST_DIR/.craft"
assert_eq "no CLAUDE_ENV_FILE line" "0" "$(wc -c < "$ENV_FILE" | tr -d ' ')"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

begin_test "a monorepo top with set-up children and no annotations writes nothing"

TEST_DIR=$(create_craft_with_shadow)
rm -rf "$TEST_DIR/project/.craft"
run_session "$TEST_DIR/project"

assert_eq "exits 0" "0" "$SESSION_EXIT"
assert_file_not_exists "no .global-state at the top" "$TEST_DIR/project/.craft/.global-state"
assert_dir_not_exists "no .craft at the top" "$TEST_DIR/project/.craft"
assert_eq "no CLAUDE_ENV_FILE line" "0" "$(wc -c < "$ENV_FILE" | tr -d ' ')"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

begin_test "cut-short and awaiting records are counted apart"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
mkdir -p "$TEST_DIR/.craft/annotations/2026-10-04-a" "$TEST_DIR/.craft/annotations/2026-10-04-b" "$TEST_DIR/.craft/annotations/2026-10-04-c"
printf -- '---\nstatus: open\noutcome: nothing\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-a/record.md"
printf -- '---\nstatus: open\noutcome: error\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-b/record.md"
printf -- '---\noutcome: error\nstatus: open\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-c/record.md"

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_contains_literal "both halves, awaiting first" "| Annotations: 1 awaiting destination (2026-10-04-a), 2 cut short (2026-10-04-b, 2026-10-04-c)" "$RESULT"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

begin_test "only cut-short records show the cut-short half"

TEST_DIR=$(create_minimal_craft)
ENV_FILE=$(mktemp)
mkdir -p "$TEST_DIR/.craft/annotations/2026-10-04-b" "$TEST_DIR/.craft/annotations/2026-10-04-g"
printf -- '---\nstatus: open\noutcome: error\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-b/record.md"
printf -- '---\nstatus: graduated\noutcome: error\n---\n' > "$TEST_DIR/.craft/annotations/2026-10-04-g/record.md"

set +e
RESULT=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$ENV_FILE" && bash "$SESSION_SCRIPT" 2>/dev/null)
set -e

assert_contains_literal "cut short alone" "| Annotations: 1 cut short (2026-10-04-b)" "$RESULT"
assert_not_contains "no awaiting half" "awaiting destination (2026-10-04" "$(printf '%s' "$RESULT" | grep -o 'Annotations:.*')"

rm -f "$ENV_FILE"
cleanup_test_dir
echo ""

# --- Summary ---
# Stories in work: each named with its own numbers, this session's own first.
begin_test "the session-start line names each story in work, this session's own first, with its own numbers"
TEST_DIR=$(create_craft_with_story "test-cycle" "a" "A" "3" "active")
CYC="$TEST_DIR/.craft/cycles/1-test-cycle"
printf 'ACTIVE_CYCLE="1-test-cycle"\nPLANNING_CYCLE=""\nLAST_ACTIVITY=""\n' > "$TEST_DIR/.craft/.global-state"
chunks_done "$CYC/stories/1-a.md" 1
start_line() { # <stdin text>
  local env_file out
  env_file=$(mktemp)
  out=$(cd "$TEST_DIR" && unset PROJECT_ROOT && unset CRAFT_PROJECT_ROOT && unset CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$env_file" && printf '%s' "$1" | bash "$SESSION_SCRIPT" 2>/dev/null)
  rm -f "$env_file"
  printf '%s\n' "$out" | grep -o 'Stor[a-z]* in progress: [^|]*' | sed 's/ *$//'
}
assert_eq "one story in work keeps today's form" "Story in progress: 1-a (chunk 2/3)" "$(start_line "$(session_input sessZ)")"
sed -e 's/^chunks_total:.*/chunks_total: 2/' "$CYC/stories/1-a.md" > "$CYC/stories/2-b.md"
chunks_done "$CYC/stories/2-b.md" 2
hold_story "$TEST_DIR" sessB "$CYC/stories/2-b.md"
assert_eq "this session's own story first, naming its cycle, then the other" "Stories in progress: 2-b (all 2 chunks built) in Test Cycle, 1-a (chunk 2/3)" "$(start_line "$(session_input sessB)")"
assert_eq "another session: each story in work, in file order" "Stories in progress: 1-a (chunk 2/3), 2-b (all 2 chunks built)" "$(start_line "$(session_input sessZ)")"
cleanup_test_dir
echo ""

begin_test "this session's story is always named with its own cycle, active or not"
TEST_DIR=$(create_craft_with_story "test-cycle" "alpha" "Alpha" "3" "active")
mkdir -p "$TEST_DIR/.craft/cycles/2-b/stories"
printf 'title: "Cycle B"\n' > "$TEST_DIR/.craft/cycles/2-b/cycle.yaml"
ALPHA="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-alpha.md"
chunks_done "$ALPHA" 1
hold_story "$TEST_DIR" sessA "$ALPHA"
printf 'ACTIVE_CYCLE="2-b"\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
assert_eq "named with its own cycle, under another active cycle" "Story in progress: 1-alpha (chunk 2/3) in Test Cycle" "$(start_line "$(session_input sessA)")"
printf 'ACTIVE_CYCLE=""\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
assert_eq "shown with no active cycle" "Story in progress: 1-alpha (chunk 2/3) in Test Cycle" "$(start_line "$(session_input sessA)")"
printf 'ACTIVE_CYCLE="1-test-cycle"\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
assert_eq "in an active cycle, its cycle is named too" "Story in progress: 1-alpha (chunk 2/3) in Test Cycle" "$(start_line "$(session_input sessA)")"
printf 'ACTIVE_CYCLE="2-b"\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
printf 'title: "Fix, polish"\n' > "$TEST_DIR/.craft/cycles/1-test-cycle/cycle.yaml"
assert_eq "one story stays singular whatever its cycle title holds" "Story in progress: 1-alpha (chunk 2/3) in Fix, polish" "$(start_line "$(session_input sessA)")"
cleanup_test_dir
echo ""

begin_test "this session's backlog story is named in the backlog, whether or not a cycle is active"
TEST_DIR=$(create_craft_with_story "test-cycle" "alpha" "Alpha" "3" "active")
mkdir -p "$TEST_DIR/.craft/backlog"
BL="$TEST_DIR/.craft/backlog/later.md"
printf -- '---\nname: later\nstatus: active\nchunks_total: 2\nchunks_complete: 1\ncurrent_chunk: 2\n---\n' > "$BL"
hold_story "$TEST_DIR" sessL "$BL"
assert_contains "under an active cycle" "later (chunk 2/2) in the backlog" "$(start_line "$(session_input sessL)")"
sed -i.bak 's/^status: active$/status: ready/' "$TEST_DIR/.craft/cycles/1-test-cycle/cycle.yaml"; rm -f "$TEST_DIR/.craft/cycles/1-test-cycle/cycle.yaml.bak"
assert_eq "with no active cycle" "Story in progress: later (chunk 2/2) in the backlog" "$(start_line "$(session_input sessL)")"
cleanup_test_dir
echo ""

begin_test "a start removes ended sessions' folders under the project and the git top, and records itself as its own folder's owner again"
TOP=$(make_tmp)
git -C "$TOP" init -q
mkdir -p "$TOP/.craft" "$TOP/apps/web/.craft"
printf 'ACTIVE_CYCLE=""\nPLANNING_CYCLE=""\n' > "$TOP/.craft/.global-state"
printf 'ACTIVE_CYCLE=""\nPLANNING_CYCLE=""\n' > "$TOP/apps/web/.craft/.global-state"
sleep 0 & DEAD=$!; wait "$DEAD" 2>/dev/null || true
# A live session's terminal is a process whose command reads as claude.
( exec -a claude-max sleep 60 ) & LIVE=$!
for _i in 1 2 3 4 5 6 7 8 9 10; do case "$(ps -o command= -p "$LIVE" 2>/dev/null)" in claude-max*) break ;; esac; sleep 0.1; done
for r in "$TOP" "$TOP/apps/web"; do
  mkdir -p "$r/.craft/.session/gone" "$r/.craft/.session/other"
  printf '%s\n' "$DEAD" > "$r/.craft/.session/gone/owner.pid"
  printf '%s\n' "$LIVE" > "$r/.craft/.session/other/owner.pid"
done
mkdir -p "$TOP/apps/web/.craft/.session/sessR"
printf '%s\n' "$DEAD" > "$TOP/apps/web/.craft/.session/sessR/owner.pid"
# The start runs under a process named like Claude Code, as the hook does.
FAKE_OUT="$( ( cd "$TOP/apps/web" && unset PROJECT_ROOT CRAFT_PROJECT_ROOT CRAFT_MULTI_PROJECT CLAUDE_ENV_FILE && exec -a claude-max bash -c 'echo "FAKEPID $$"; printf "{\"session_id\":\"sessR\"}" | bash "$1" >/dev/null 2>&1' claude-max "$SESSION_SCRIPT" ) )"
FAKE_PID="${FAKE_OUT#FAKEPID }"
assert_dir_not_exists "an ended session's folder goes, in the project" "$TOP/apps/web/.craft/.session/gone"
assert_dir_not_exists "an ended session's folder goes, at the git top" "$TOP/.craft/.session/gone"
assert_dir_exists "a live session's folder stays, in the project" "$TOP/apps/web/.craft/.session/other"
assert_dir_exists "a live session's folder stays, at the git top" "$TOP/.craft/.session/other"
assert_dir_exists "this session's own folder stays, its old owner dead" "$TOP/apps/web/.craft/.session/sessR"
assert_eq "its owner is this session again" "$FAKE_PID" "$(cat "$TOP/apps/web/.craft/.session/sessR/owner.pid" 2>/dev/null)"
kill "$LIVE" 2>/dev/null || true; wait "$LIVE" 2>/dev/null || true
rm_tmp "$TOP"
echo ""

# --- A monorepo: each terminal's own project pick ---

# mono_repo - a git top registering two set-up sub-projects, apps/api and apps/web
mono_repo() {
  TOP=$(make_tmp)
  TOP=$(cd "$TOP" && pwd -P)
  git -C "$TOP" init -q
  mkdir -p "$TOP/.craft/projects" "$TOP/apps/api/.craft" "$TOP/apps/web/.craft"
  printf 'PLANNING_CYCLE=""\n' > "$TOP/.craft/.global-state"
  for p in api web; do
    printf 'PLANNING_CYCLE=""\n' > "$TOP/apps/$p/.craft/.global-state"
    printf -- '---\nname: %s\n---\n' "$p" > "$TOP/apps/$p/.craft/project.md"
    printf -- '---\nname: %s\npath: apps/%s\nstatus: active\n---\n' "$p" "$p" > "$TOP/.craft/projects/$p.md"
  done
}

# mono_start <dir> <session id>: a start from <dir> with that id on stdin; sets
# RESULT and ENV_FILE
mono_start() {
  ENV_FILE=$(mktemp)
  RESULT=$(cd "$1" && env -u PROJECT_ROOT -u CRAFT_PROJECT_ROOT -u CRAFT_PROJECT_NAME -u CRAFT_MULTI_PROJECT \
    -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID CLAUDE_ENV_FILE="$ENV_FILE" \
    bash -c 'printf "{\"session_id\":\"%s\"}" "$2" | bash "$1" 2>/dev/null' _ "$SESSION_SCRIPT" "$2")
}

begin_test "a start refreshes this session's owner record in every root where it has a gate, not only this project and the git top"
mono_repo
sleep 0 & DEAD=$!; wait "$DEAD" 2>/dev/null || true
for p in api web; do
  mkdir -p "$TOP/apps/$p/.craft/cycles/1-c/stories" "$TOP/apps/$p/.craft/.gate" "$TOP/apps/$p/.craft/.session/sessM"
  printf -- '---\nstatus: active\n---\n' > "$TOP/apps/$p/.craft/cycles/1-c/stories/1-s.md"
  printf '%s\n' "$TOP/apps/$p/.craft/cycles/1-c/stories/1-s.md" > "$TOP/apps/$p/.craft/.gate/sessM"
  printf '%s\n' "$DEAD" > "$TOP/apps/$p/.craft/.session/sessM/owner.pid"
done
mkdir -p "$TOP/apps/api/.craft/.session/sessOther"
printf '%s\n' "$DEAD" > "$TOP/apps/api/.craft/.session/sessOther/owner.pid"
# A resumed session starts at the monorepo top with gates in two sub-projects (a
# build stopped in one, another started in the second). The start runs under a
# process named like Claude Code, as the hook does.
FAKE_OUT="$( ( cd "$TOP" && unset PROJECT_ROOT CRAFT_PROJECT_ROOT CRAFT_MULTI_PROJECT CLAUDE_ENV_FILE CRAFT_PROJECT_NAME && exec -a claude-max bash -c 'echo "FAKEPID $$"; printf "{\"session_id\":\"sessM\"}" | bash "$1" >/dev/null 2>&1' claude-max "$SESSION_SCRIPT" ) )"
FAKE_PID="${FAKE_OUT#FAKEPID }"
assert_eq "the record beside its gate in apps/api names the new process" "$FAKE_PID" "$(cat "$TOP/apps/api/.craft/.session/sessM/owner.pid" 2>/dev/null || echo MISSING)"
assert_eq "the record beside its gate in apps/web names the new process" "$FAKE_PID" "$(cat "$TOP/apps/web/.craft/.session/sessM/owner.pid" 2>/dev/null || echo MISSING)"
assert_eq "another session's record there is not this start's to write" "$DEAD" "$(cat "$TOP/apps/api/.craft/.session/sessOther/owner.pid" 2>/dev/null || echo MISSING)"
assert_dir_not_exists "a root where this session has no gate gets no folder" "$TOP/.craft/.session/sessM"
echo ""

begin_test "a start inside a monorepo's sub-project records that project as this terminal's pick at the top, and no last pick"
mono_repo
mono_start "$TOP/apps/api" sessA
assert_eq "this terminal's pick names the sub-project" "$TOP/apps/api" "$(head -1 "$TOP/.craft/.session/sessA/pinned-project" 2>/dev/null)"
assert_file_not_exists "no last-pick note" "$TOP/.craft/.session/last-picked-project"
assert_file_not_exists "no shared pin" "$TOP/.craft/.pinned-project"
assert_contains "the env file names the sub-project" "CRAFT_PROJECT_ROOT=\"$TOP/apps/api\"" "$(cat "$ENV_FILE")"
rm -f "$ENV_FILE"; rm_tmp "$TOP"
echo ""

begin_test "a project from another repository, handed in as CRAFT_PROJECT_ROOT, is never recorded as a pick here"
mono_repo
OTHER=$(make_tmp)
mkdir -p "$OTHER/.craft"
printf 'PLANNING_CYCLE=""\n' > "$OTHER/.craft/.global-state"
ENV_FILE=$(mktemp)
(cd "$TOP/apps/api" && env -u PROJECT_ROOT -u CRAFT_PROJECT_NAME -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID \
  CRAFT_PROJECT_ROOT="$OTHER" CLAUDE_ENV_FILE="$ENV_FILE" \
  bash -c 'printf "{\"session_id\":\"sessA\"}" | bash "$1" >/dev/null 2>&1' _ "$SESSION_SCRIPT")
assert_dir_not_exists "no pick at this top" "$TOP/.craft/.session/sessA"
rm -f "$ENV_FILE"; rm_tmp "$TOP" "$OTHER"
echo ""

begin_test "a start in a single-project repository writes no pick at all"
TOP=$(make_tmp)
git -C "$TOP" init -q
mkdir -p "$TOP/.craft"
printf 'PLANNING_CYCLE=""\n' > "$TOP/.craft/.global-state"
mono_start "$TOP" sessA
assert_dir_not_exists "no session folder" "$TOP/.craft/.session/sessA"
assert_file_not_exists "no shared pin" "$TOP/.craft/.pinned-project"
rm -f "$ENV_FILE"; rm_tmp "$TOP"
echo ""

begin_test "a start at a monorepo top with no pick exports no project and asks for one"
mono_repo
mono_start "$TOP" sessA
assert_contains "asks for a pick" "Multiple projects detected" "$RESULT"
assert_not_contains "the env file names no project" "CRAFT_PROJECT_ROOT" "$(cat "$ENV_FILE")"
assert_dir_not_exists "no session folder is made" "$TOP/.craft/.session/sessA"
rm -f "$ENV_FILE"; rm_tmp "$TOP"
echo ""

begin_test "a start at a monorepo top reads its id before resolving: its own pick is used, and not exported"
mono_repo
mkdir -p "$TOP/.craft/.session/sessA"
printf '%s\nweb\n' "$TOP/apps/web" > "$TOP/.craft/.session/sessA/pinned-project"
mono_start "$TOP" sessA
assert_not_contains "no pick asked for" "Multiple projects detected" "$RESULT"
assert_contains_literal "the summary names the picked project" "Craft: [web] " "$RESULT"
assert_not_contains "the pick is read on every call, never exported" "CRAFT_PROJECT_ROOT" "$(cat "$ENV_FILE")"
mono_start "$TOP" sessB
assert_contains "another terminal at the top still asks" "Multiple projects detected" "$RESULT"
rm -f "$ENV_FILE"; rm_tmp "$TOP"
echo ""

# start_summary <project> <stdin>: the session-start line's summary, up to the
# package manager.
start_summary() {
  local env_file out
  env_file=$(mktemp)
  out=$(cd "$1" && unset PROJECT_ROOT CRAFT_PROJECT_ROOT CRAFT_MULTI_PROJECT && export CLAUDE_ENV_FILE="$env_file" && printf '%s' "$2" | bash "$SESSION_SCRIPT" 2>/dev/null)
  rm -f "$env_file"
  printf '%s\n' "$out" | grep '^Craft: ' | sed -e 's/^Craft: //' -e 's/ | Routing index.*//' -e 's/ | Package manager.*//'
}

begin_test "the summary counts the open cycles and names the newest, then every story in progress across active cycles and the backlog, this session's first"
TEST_DIR=$(make_tmp)
mkdir -p "$TEST_DIR/.craft/cycles/1-old/stories" "$TEST_DIR/.craft/cycles/2-new/stories" "$TEST_DIR/.craft/cycles/3-plan/stories" "$TEST_DIR/.craft/backlog"
printf 'ACTIVE_CYCLE="3-plan"\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
printf 'title: "Old"\nstatus: active\nupdated: 2026-01-01\n' > "$TEST_DIR/.craft/cycles/1-old/cycle.yaml"
printf 'title: "New"\nstatus: active\nupdated: 2026-06-01\n' > "$TEST_DIR/.craft/cycles/2-new/cycle.yaml"
printf 'title: "Plan"\nstatus: planning\nupdated: 2026-12-01\n' > "$TEST_DIR/.craft/cycles/3-plan/cycle.yaml"
printf -- '---\nstatus: complete\nchunks_total: 2\nchunks_complete: 2\n---\n' > "$TEST_DIR/.craft/cycles/2-new/stories/1-done.md"
printf -- '---\nstatus: active\nchunks_total: 3\nchunks_complete: 1\n---\n' > "$TEST_DIR/.craft/cycles/2-new/stories/2-mine.md"
printf -- '---\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$TEST_DIR/.craft/cycles/1-old/stories/1-old-work.md"
printf -- '---\nstatus: active\nchunks_total: 4\nchunks_complete: 2\n---\n' > "$TEST_DIR/.craft/backlog/bl-work.md"
printf -- '---\nstatus: active\nchunks_total: 4\nchunks_complete: 2\n---\n' > "$TEST_DIR/.craft/cycles/3-plan/stories/1-not-counted.md"
hold_story "$TEST_DIR" sessM "$TEST_DIR/.craft/cycles/2-new/stories/2-mine.md"
assert_eq "the summary" "Open cycles: 2, newest New (1 of 2 done) | Stories in progress: 2-mine (chunk 2/3) in New, 1-old-work (chunk 1/2), bl-work (chunk 3/4)" "$(start_summary "$TEST_DIR" "$(session_input sessM)")"
assert_eq "another session: no own story first" "Open cycles: 2, newest New (1 of 2 done) | Stories in progress: 2-mine (chunk 2/3), 1-old-work (chunk 1/2), bl-work (chunk 3/4)" "$(start_summary "$TEST_DIR" "$(session_input sessZ)")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "with no open cycle, the summary counts the backlog and the cycles, whatever ACTIVE_CYCLE names"
TEST_DIR=$(make_tmp)
mkdir -p "$TEST_DIR/.craft/cycles/1-p/stories" "$TEST_DIR/.craft/backlog"
printf 'ACTIVE_CYCLE="1-p"\nPLANNING_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"
printf 'title: "Planned"\nstatus: planning\n' > "$TEST_DIR/.craft/cycles/1-p/cycle.yaml"
printf -- '---\nstatus: ready\nchunks_total: 2\n---\n' > "$TEST_DIR/.craft/backlog/one.md"
assert_eq "the summary" "No open cycle | Backlog: 1 stories | Cycles: 1" "$(start_summary "$TEST_DIR" "$(session_input sessZ)")"
rm_tmp "$TEST_DIR"
echo ""

finish_tests

#!/bin/bash
# test-start-story.sh — Tests for start-story.sh
# Validates story activation: status transition, global/cycle state updates

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"
source "$SCRIPT_DIR/fixtures/with-cycle.sh"

START_SCRIPT="$SCRIPTS_DIR/start-story.sh"

# start-story.sh takes the story's start snapshot with git, so every project it
# starts is a git repository (no commit needed).
create_story_repo() { local d; d=$(create_craft_with_story "$@"); git -C "$d" init -q; echo "$d"; }

# --- Tests ---

echo "=== test-start-story.sh ==="
echo ""

# Test 1: Happy path — ready story becomes active, state updated
begin_test "Happy path — ready story transitions to active"

TEST_DIR=$(create_story_repo "test-cycle" "login-form" "Login Form" "3" "ready")
trap cleanup_test_dir EXIT
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"

# Reset state so start-story sets it fresh
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY=""
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF
cat > "$CYCLE_DIR/.state" << 'EOF'
CYCLE_NAME="test-cycle"
CYCLE_STATUS="active"
CURRENT_STORY=""
CURRENT_CHUNK="0"
TOTAL_CHUNKS="0"
LAST_VALIDATION=""
LAST_CHECKPOINT=""
EOF

set +e
RESULT=$(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"

# Story frontmatter should now say status: active
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "story status is active" "active" "$STATUS"

# Global state should have CURRENT_STORY set
source "$TEST_DIR/.craft/.global-state"
assert_eq "global CURRENT_STORY set" "1-login-form" "$CURRENT_STORY"

# Cycle state should have CURRENT_STORY, CURRENT_CHUNK=1, TOTAL_CHUNKS=3
source "$CYCLE_DIR/.state"
assert_eq "cycle CURRENT_STORY set" "1-login-form" "$CURRENT_STORY"
assert_eq "cycle CURRENT_CHUNK is 1" "1" "$CURRENT_CHUNK"
assert_eq "cycle TOTAL_CHUNKS is 3" "3" "$TOTAL_CHUNKS"

cleanup_test_dir
echo ""

# Test 2: The session's gate file holds the story's canonical path
begin_test "Writes this session's gate file holding the story's canonical path"

TEST_DIR=$(create_story_repo "test-cycle" "signup" "Signup" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-signup.md"
CANON_STORY="$(cd "$(dirname "$STORY_FILE")" && pwd -P)/1-signup.md"

set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" 2>/dev/null)
set -e

assert_file_exists "gate file for the session" "$TEST_DIR/.craft/.gate/craft-test-session"
assert_eq "gate file holds the story path" "$CANON_STORY" "$(cat "$TEST_DIR/.craft/.gate/craft-test-session")"
assert_file_not_contains "no shared write flag in the state file" "CRAFT_WRITE_ENABLED" "$TEST_DIR/.craft/.global-state"

cleanup_test_dir
echo ""

# Test 2b: An unusable session id stops the start before anything changes
begin_test "No session id - stops with the gate message and changes nothing"

TEST_DIR=$(create_story_repo "test-cycle" "signup" "Signup" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-signup.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
STATE_BEFORE=$(cat "$CYCLE_DIR/.state")
GLOBAL_BEFORE=$(cat "$TEST_DIR/.craft/.global-state")

set +e
ERR=$(cd "$TEST_DIR" && env -u CLAUDE_CODE_SESSION_ID bash "$START_SCRIPT" "$STORY_FILE" 2>&1 >/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1" "1" "$EXIT_CODE"
assert_contains "names the gate script's message" "write-gate: CLAUDE_CODE_SESSION_ID is empty or not a session id - the gate was not opened" "$ERR"
assert_eq "story stays ready" "ready" "$(grep '^status:' "$STORY_FILE" | sed 's/status: *//')"
assert_eq "cycle state unchanged" "$STATE_BEFORE" "$(cat "$CYCLE_DIR/.state")"
assert_eq "global state unchanged" "$GLOBAL_BEFORE" "$(cat "$TEST_DIR/.craft/.global-state")"
assert_dir_not_exists "no gate folder" "$TEST_DIR/.craft/.gate"

cleanup_test_dir
echo ""

# Test 2c: A failure after the id check leaves no gate file and keeps a held gate
begin_test "Later failure leaves no gate file and a held gate as it was"

TEST_DIR=$(create_story_repo "test-cycle" "signup" "Signup" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-signup.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
rm -f "$CYCLE_DIR/.state"
mkdir "$CYCLE_DIR/.state"

set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_not_eq "start fails when the cycle state cannot be written" "0" "$EXIT_CODE"
assert_file_not_exists "no gate file" "$TEST_DIR/.craft/.gate/craft-test-session"

mkdir -p "$TEST_DIR/.craft/.gate"
printf 'workflow /some/session\n' > "$TEST_DIR/.craft/.gate/craft-test-session"
HELD_BEFORE=$(cat "$TEST_DIR/.craft/.gate/craft-test-session")
set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
set -e
assert_eq "held gate is byte-identical" "$HELD_BEFORE" "$(cat "$TEST_DIR/.craft/.gate/craft-test-session")"

cleanup_test_dir
echo ""

# Test 2d: Starting over a fix's gate keeps the fix on line 2; completing gives it back
begin_test "Start over an adhoc gate keeps it on line 2; the write hook allows after each step"

TEST_DIR=$(create_story_repo "test-cycle" "signup" "Signup" "2" "ready")
TEST_DIR=$(cd "$TEST_DIR" && pwd -P)
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-signup.md"
mkdir -p "$TEST_DIR/.craft/.gate"
printf 'adhoc %s/.craft/fixes/fix-x.md\n' "$TEST_DIR" > "$TEST_DIR/.craft/.gate/craft-test-session"

hook_allows() {
  local json out
  json="{\"session_id\":\"${1:-craft-test-session}\",\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"$TEST_DIR/src/app.ts\"},\"cwd\":\"$TEST_DIR\"}"
  out=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && python3 "$SCRIPTS_DIR/check-write-permission.py" <<< "$json" 2>/dev/null || true)
  case "$out" in *deny*) echo denied ;; *) echo allowed ;; esac
}

set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
set -e
assert_eq "line 1 is the story" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-signup.md" "$(sed -n 1p "$TEST_DIR/.craft/.gate/craft-test-session")"
assert_eq "line 2 keeps the fix" "adhoc $TEST_DIR/.craft/fixes/fix-x.md" "$(sed -n 2p "$TEST_DIR/.craft/.gate/craft-test-session")"
assert_eq "write allowed while the story builds" "allowed" "$(hook_allows)"
assert_eq "another session is denied while the story builds" "denied" "$(hook_allows craft-other-session)"

# The start needed git for its snapshot; the finish here is the plain-folder
# completion this test is about (the gate handing back), not a build's commit.
rm -rf "$TEST_DIR/.git"
set +e
(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/complete-story.sh" "$STORY_FILE" >/dev/null 2>&1)
set -e
assert_eq "the fix holds the gate again" "adhoc $TEST_DIR/.craft/fixes/fix-x.md" "$(cat "$TEST_DIR/.craft/.gate/craft-test-session")"
assert_eq "write allowed after the story ends" "allowed" "$(hook_allows)"
assert_eq "another session is denied after the story ends" "denied" "$(hook_allows craft-other-session)"

cleanup_test_dir
echo ""

# Test 3: Missing file — exits 1
begin_test "Missing file — exits 1"

TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")

set +e
RESULT=$(cd "$TEST_DIR" && bash "$START_SCRIPT" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/nonexistent.md" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 for missing file" "1" "$EXIT_CODE"

cleanup_test_dir
echo ""

# Test 4: No arguments — exits 1
begin_test "No arguments — exits 1 with usage"

TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")

set +e
RESULT=$(cd "$TEST_DIR" && bash "$START_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 with no args" "1" "$EXIT_CODE"

cleanup_test_dir
echo ""

# Test 5: Story with chunks_total=0 — still starts
begin_test "Story with chunks_total=0 — starts with 0 chunks"

TEST_DIR=$(create_story_repo "test-cycle" "no-chunks" "No Chunks" "0" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-no-chunks.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"

set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" 2>/dev/null)
set -e

source "$CYCLE_DIR/.state"
assert_eq "TOTAL_CHUNKS is 0" "0" "$TOTAL_CHUNKS"

cleanup_test_dir
echo ""

# --- The start snapshot: taken and recorded before the story becomes active ---

# Snapshot of a project's state that must not move when a start is refused.
state_of() { # <dir>
  cat "$1/.craft/.global-state" "$1/.craft/cycles/1-test-cycle/.state" 2>/dev/null
  grep '^status:' "$1/.craft/cycles/1-test-cycle/stories/"*.md
}
log_of() { cat "$1/.craft/cycles/1-test-cycle/.events/$2.jsonl" 2>/dev/null || true; }
IS_ROOT=0; [ "$(id -u)" = "0" ] && IS_ROOT=1

begin_test "A started story's log holds its start snapshot, before story_started"
TEST_DIR=$(create_story_repo "test-cycle" "snap" "Snap" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-snap.md"
echo "user work" > "$TEST_DIR/user.txt"
set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
LOG="$(log_of "$TEST_DIR" 1-snap)"
assert_contains "the log holds a start snapshot" '"type":"story_snapshot","story":"1-snap","data":{"snapshot":"[0-9a-f]\{40,\}"}' "$LOG"
SNAP_LINE=$(grep -n '"type":"story_snapshot"' <<< "$LOG" | cut -d: -f1)
STARTED_LINE=$(grep -n '"type":"story_started"' <<< "$LOG" | cut -d: -f1)
assert_eq "the snapshot is recorded before story_started" "yes" "$([ -n "$SNAP_LINE" ] && [ -n "$STARTED_LINE" ] && [ "$SNAP_LINE" -lt "$STARTED_LINE" ] && echo yes || echo no)"
echo "story work" > "$TEST_DIR/story.txt"
CHANGED=$(bash "$SCRIPTS_DIR/fix-checks.sh" changed "$TEST_DIR" "$(grep -o '"snapshot":"[0-9a-f]*"' <<< "$LOG" | tail -1 | cut -d'"' -f4)")
assert_contains "work after the start is the story's" "story.txt" "$CHANGED"
assert_not_contains "work already in the folder is not" "user.txt" "$CHANGED"
cleanup_test_dir
echo ""

begin_test "A snapshot that cannot be taken stops the start with nothing moved"
if [ "$IS_ROOT" = "1" ]; then
  echo "  SKIP: running as root, which reads any file"
else
  TEST_DIR=$(create_story_repo "test-cycle" "snap" "Snap" "2" "ready")
  STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-snap.md"
  echo "secret" > "$TEST_DIR/locked.txt"; chmod 000 "$TEST_DIR/locked.txt"
  BEFORE="$(state_of "$TEST_DIR")"
  set +e
  ERR=$(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" 2>&1)
  EXIT_CODE=$?
  set -e
  assert_eq "exits 1" "1" "$EXIT_CODE"
  assert_contains "fix-checks.sh's own error is shown" "fix-checks: could not read the working tree" "$ERR"
  assert_contains "it says the story was not started" "could not take the start snapshot" "$ERR"
  assert_eq "story, global and cycle state are unchanged" "$BEFORE" "$(state_of "$TEST_DIR")"
  assert_eq "no start snapshot is logged" "" "$(log_of "$TEST_DIR" 1-snap)"
  assert_dir_not_exists "no gate is opened" "$TEST_DIR/.craft/.gate"
  chmod 644 "$TEST_DIR/locked.txt"
  set +e
  (cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
  EXIT_CODE=$?
  set -e
  assert_eq "once the file can be read, starting again works" "0" "$EXIT_CODE"
  cleanup_test_dir
fi
echo ""

begin_test "A snapshot that does not reach the log stops the start with nothing moved"
if [ "$IS_ROOT" = "1" ]; then
  echo "  SKIP: running as root, which writes any file"
else
  TEST_DIR=$(create_story_repo "test-cycle" "snap" "Snap" "2" "ready")
  STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-snap.md"
  mkdir -p "$TEST_DIR/.craft/cycles/1-test-cycle/.events"
  echo '{"timestamp":"2026-01-01T00:00:00Z","type":"story_created","story":"1-snap"}' > "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-snap.jsonl"
  chmod 444 "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-snap.jsonl"
  BEFORE="$(state_of "$TEST_DIR")"
  set +e
  ERR=$(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" 2>&1)
  EXIT_CODE=$?
  set -e
  assert_eq "exits 1" "1" "$EXIT_CODE"
  assert_contains "it says the snapshot did not reach the log" "the start snapshot did not reach" "$ERR"
  assert_eq "story, global and cycle state are unchanged" "$BEFORE" "$(state_of "$TEST_DIR")"
  assert_dir_not_exists "no gate is opened" "$TEST_DIR/.craft/.gate"
  chmod 644 "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-snap.jsonl"
  cleanup_test_dir
fi
echo ""

begin_test "A refused start (the story is already active) appends nothing and moves nothing"
TEST_DIR=$(create_story_repo "test-cycle" "snap" "Snap" "4" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-snap.md"
mkdir -p "$TEST_DIR/.craft/cycles/1-test-cycle/.events"
echo '{"timestamp":"2026-01-01T00:00:00Z","type":"story_snapshot","story":"1-snap","data":{"snapshot":"0123456789abcdef0123456789abcdef01234567"}}' > "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-snap.jsonl"
LOG_BEFORE="$(log_of "$TEST_DIR" 1-snap)"
BEFORE="$(state_of "$TEST_DIR")"
set +e
OUT=$(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "exits 1" "1" "$EXIT_CODE"
assert_contains "it says the story is already active" "already active" "$OUT"
assert_eq "the log is byte for byte the same: the first start snapshot stands" "$LOG_BEFORE" "$(log_of "$TEST_DIR" 1-snap)"
assert_eq "story, global and cycle state are unchanged" "$BEFORE" "$(state_of "$TEST_DIR")"
cleanup_test_dir
echo ""

# --- One story builds at a time: a start is refused while another story builds ---

# add_story <dir> <cycle folder> <story name> <title> <status>
add_story() {
  mkdir -p "$1/.craft/cycles/$2/stories"
  printf -- '---\nname: %s\ntitle: "%s"\nstatus: %s\ncycle: x\nstory_number: 1\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\n---\n\n# Story\n' \
    "$3" "$4" "$5" >"$1/.craft/cycles/$2/stories/$3.md"
}
# set_state <dir> <cycle folder> <CURRENT_STORY> <BUILD_STOPPED>
set_state() {
  printf 'CYCLE_STATUS="active"\nCURRENT_STORY="%s"\nBUILD_STOPPED="%s"\n' "$3" "$4" > "$1/.craft/cycles/$2/.state"
}
# Everything a start could move: pointers, statuses, event logs, the gate.
everything_of() { # <dir>
  cat "$1/.craft/.global-state" "$1"/.craft/cycles/*/.state
  grep -H '^status:' "$1"/.craft/cycles/*/stories/*.md
  find "$1/.craft" -name '*.jsonl' -o -path '*/.gate/*' | sort
}
# busy_project <other story's cycle folder> -> prints a project where story A
# is being built in that cycle and story B (in 1-test-cycle) is ready.
busy_project() {
  local d; d=$(create_story_repo "test-cycle" "story-b" "Story B" "2" "ready")
  add_story "$d" "$1" "1-story-a" "Story A" "active"
  set_state "$d" "$1" "1-story-a" ""
  echo "$d"
}
refused_start_leaves_nothing() { # <dir> <story B file>
  local before out rc
  before="$(everything_of "$1")"
  set +e
  out=$(cd "$1" && bash "$START_SCRIPT" "$2" 2>&1)
  rc=$?
  set -e
  assert_eq "exits 1" "1" "$rc"
  assert_eq "it names the story that was not started and the one building" \
    'Error: story 1-story-b was not started: "Story A" is being built, and one story builds at a time. Start it when that build finishes or stops.' "$out"
  assert_not_contains "it does not say already active" "already active" "$out"
  assert_eq "story B is still ready" "ready" "$(grep '^status:' "$2" | sed 's/status: *//')"
  assert_eq "nothing changed: pointers, statuses, event logs, gate" "$before" "$(everything_of "$1")"
}

begin_test "Another story is being built in the same cycle - the start is refused and nothing changes"
TEST_DIR=$(busy_project "1-test-cycle")
refused_start_leaves_nothing "$TEST_DIR" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-story-b.md"
cleanup_test_dir
echo ""

begin_test "Another story is being built in a different open cycle - the start is refused and nothing changes"
TEST_DIR=$(busy_project "2-pay")
refused_start_leaves_nothing "$TEST_DIR" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-story-b.md"
cleanup_test_dir
echo ""

begin_test "The other story's build stopped - the start goes ahead"
TEST_DIR=$(busy_project "2-pay")
set_state "$TEST_DIR" "2-pay" "1-story-a" "1-story-a"
set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-story-b.md" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "story B is active" "active" "$(grep '^status:' "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-story-b.md" | sed 's/status: *//')"
cleanup_test_dir
echo ""

begin_test "A cycle pointer to a complete story or a missing file never blocks a start"
TEST_DIR=$(busy_project "2-pay")
sed -i.bak 's/^status: active/status: complete/' "$TEST_DIR/.craft/cycles/2-pay/stories/1-story-a.md"
rm -f "$TEST_DIR/.craft/cycles/2-pay/stories/1-story-a.md.bak"
set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-story-b.md" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "a complete story: exits 0" "0" "$EXIT_CODE"
cleanup_test_dir

TEST_DIR=$(busy_project "2-pay")
rm "$TEST_DIR/.craft/cycles/2-pay/stories/1-story-a.md"
set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-story-b.md" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "a missing story file: exits 0" "0" "$EXIT_CODE"
cleanup_test_dir
echo ""

# --- Two sessions starting one story, interleaved deterministically ---
# A copy of the scripts folder whose scripts are the real ones, except one
# wrapper that stops at a chosen moment until the test lets that session go.
PAUSE_DIR=""
paused_scripts() { # <which: snapshot|preflight> -> prints the folder
  local d; d="$(mktemp -d)"
  for f in "$SCRIPTS_DIR"/*; do ln -s "$f" "$d/$(basename "$f")"; done
  local wait_line='touch "$PAUSE_DIR/$CLAUDE_CODE_SESSION_ID.at"; i=0; while [ ! -e "$PAUSE_DIR/$CLAUDE_CODE_SESSION_ID.go" ] && [ $i -lt 400 ]; do sleep 0.05; i=$((i+1)); done'
  local wrapper
  if [ "$1" = snapshot ]; then
    wrapper="$d/fix-checks.sh"; rm "$wrapper"
    printf '#!/bin/bash\nbash "%s/fix-checks.sh" "$@"; rc=$?\n[ "$1" = snapshot ] && { %s; }\nexit $rc\n' "$SCRIPTS_DIR" "$wait_line" > "$wrapper"
  else
    wrapper="$d/write-gate.sh"; rm "$wrapper"
    printf '#!/bin/bash\ncase " $* " in *" preflight "*) %s ;; esac\nexec bash "%s/write-gate.sh" "$@"\n' "$wait_line" "$SCRIPTS_DIR" > "$wrapper"
  fi
  # Only the wrapper this test wrote: every other entry is a symlink, and chmod
  # follows a symlink to the real script.
  chmod +x "$wrapper"
  echo "$d"
}
wait_at() { local i=0; while [ ! -e "$PAUSE_DIR/$1.at" ] && [ $i -lt 400 ]; do sleep 0.05; i=$((i+1)); done; }

begin_test "Interleaved: B takes its snapshot, A starts and edits, then B is refused and A's edit stays in the story's changes"
TEST_DIR=$(create_story_repo "test-cycle" "race" "Race" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-race.md"
PAUSE_DIR="$(mktemp -d)"; export PAUSE_DIR
PAUSED="$(paused_scripts snapshot)"
(cd "$TEST_DIR" && { CLAUDE_CODE_SESSION_ID=sessB bash "$PAUSED/start-story.sh" "$STORY_FILE" > "$PAUSE_DIR/B.out" 2>&1 && echo 0 || echo $?; } > "$PAUSE_DIR/B.rc") &
B_PID=$!
wait_at sessB
assert_file_exists "B has taken its snapshot and is held before its active check" "$PAUSE_DIR/sessB.at"
set +e
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessA bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
A_RC=$?
set -e
assert_eq "A starts the story" "0" "$A_RC"
echo "A's early work" > "$TEST_DIR/a.txt"
touch "$PAUSE_DIR/sessB.go"
wait "$B_PID" || true
assert_eq "B is refused" "1" "$(cat "$PAUSE_DIR/B.rc")"
assert_contains "because the story is already active" "already active" "$(cat "$PAUSE_DIR/B.out")"
assert_eq "only A's start snapshot is in the log" "1" "$(log_of "$TEST_DIR" 1-race | grep -c '"type":"story_snapshot"' || true)"
CHANGES=$(bash "$SCRIPTS_DIR/story-snapshot.sh" changes "$STORY_FILE" "$TEST_DIR" start)
assert_contains "A's early edit is in the story's changes" "a.txt" "$CHANGES"
assert_eq "A holds the story" "mine" "$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessA bash "$SCRIPTS_DIR/write-gate.sh" --root "$TEST_DIR" check story "$STORY_FILE")"
assert_eq "B does not" "other" "$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/write-gate.sh" --root "$TEST_DIR" check story "$STORY_FILE")"
rm -rf "$PAUSED" "$PAUSE_DIR"
cleanup_test_dir
echo ""

begin_test "Known limit, demonstrated: A and B both pass the active check before either sets the story active"
# Not closed by design: it needs two sessions starting one story within the
# same moment. This test pins exactly what happens then.
TEST_DIR=$(create_story_repo "test-cycle" "race" "Race" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-race.md"
PAUSE_DIR="$(mktemp -d)"; export PAUSE_DIR
PAUSED="$(paused_scripts preflight)"
PIDS=""
for s in sessA sessB; do
  (cd "$TEST_DIR" && { CLAUDE_CODE_SESSION_ID=$s bash "$PAUSED/start-story.sh" "$STORY_FILE" > "$PAUSE_DIR/$s.out" 2>&1 && echo 0 || echo $?; } > "$PAUSE_DIR/$s.rc") &
  PIDS="$PIDS $!"
done
wait_at sessA; wait_at sessB
assert_file_exists "A is held after its active check" "$PAUSE_DIR/sessA.at"
assert_file_exists "B is held after its active check" "$PAUSE_DIR/sessB.at"
# One at a time, so the outcome never depends on two writers at once: A goes
# through to the end, then B, which has already passed its active check.
A_PID="${PIDS# }"; A_PID="${A_PID%% *}"; B_PID="${PIDS##* }"
touch "$PAUSE_DIR/sessA.go"; wait "$A_PID" || true
assert_eq "the story is active once A is through" "active" "$(grep '^status:' "$STORY_FILE" | sed 's/status: *//')"
touch "$PAUSE_DIR/sessB.go"; wait "$B_PID" || true
assert_eq "A's start succeeds" "0" "$(cat "$PAUSE_DIR/sessA.rc")"
assert_eq "B's start succeeds too" "0" "$(cat "$PAUSE_DIR/sessB.rc")"
assert_eq "the log holds two start snapshots" "2" "$(log_of "$TEST_DIR" 1-race | grep -c '"type":"story_snapshot"' || true)"
assert_eq "both sessions' gates name the story" "mine mine" \
  "$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessA bash "$SCRIPTS_DIR/write-gate.sh" --root "$TEST_DIR" check story "$STORY_FILE") $(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/write-gate.sh" --root "$TEST_DIR" check story "$STORY_FILE")"
echo "work after both starts" > "$TEST_DIR/a.txt"
CHANGES=$(bash "$SCRIPTS_DIR/story-snapshot.sh" changes "$STORY_FILE" "$TEST_DIR" start)
assert_contains "both snapshots predate any work, so the story's changes still hold it" "a.txt" "$CHANGES"
rm -rf "$PAUSED" "$PAUSE_DIR"
cleanup_test_dir
echo ""

# --- Summary ---
finish_tests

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
PLANNING_CYCLE=""
LAST_ACTIVITY=""
EOF
cat > "$CYCLE_DIR/.state" << 'EOF'
CYCLE_NAME="test-cycle"
CYCLE_STATUS="active"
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

# This session's gate names the story; no shared state does
assert_eq "this session's gate names the story" "$(cd "$(dirname "$STORY_FILE")" && pwd -P)/1-login-form.md" "$(head -1 "$TEST_DIR/.craft/.gate/craft-test-session")"
assert_eq "the cycle's state is as it was" 'CYCLE_NAME="test-cycle"
CYCLE_STATUS="active"
LAST_VALIDATION=""
LAST_CHECKPOINT=""' "$(cat "$CYCLE_DIR/.state")"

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

if [ "$(id -u)" = "0" ]; then
  echo "  SKIP: running as root, which writes any folder"
else
TEST_DIR=$(create_story_repo "test-cycle" "signup" "Signup" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-signup.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
# The global state cannot be rewritten: its folder takes no new file. The gate
# folder already exists, so only the step after the status change fails.
mkdir -p "$TEST_DIR/.craft/.gate"
chmod 555 "$TEST_DIR/.craft"

set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
chmod 755 "$TEST_DIR/.craft"
assert_not_eq "start fails when the global state cannot be written" "0" "$EXIT_CODE"
assert_file_not_exists "no gate file" "$TEST_DIR/.craft/.gate/craft-test-session"

sed -i.bak 's/^status:.*/status: ready/' "$STORY_FILE"; rm -f "$STORY_FILE.bak"
printf 'workflow /some/session\n' > "$TEST_DIR/.craft/.gate/craft-test-session"
HELD_BEFORE=$(cat "$TEST_DIR/.craft/.gate/craft-test-session")
chmod 555 "$TEST_DIR/.craft"
set +e
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
set -e
chmod 755 "$TEST_DIR/.craft"
assert_eq "held gate is byte-identical" "$HELD_BEFORE" "$(cat "$TEST_DIR/.craft/.gate/craft-test-session")"
fi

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

assert_eq "the story is active" "active" "$(grep '^status:' "$STORY_FILE" | sed 's/status: *//')"

cleanup_test_dir
echo ""

# --- A backlog story is in no cycle, so it never starts ---

# refused <label> <story file>: the start exits 1 and nothing moves: the story
# keeps its status, no event log or gate file appears, and neither the cycle's
# nor the backlog's event folder gains anything.
refused() {
  local before
  before=$(grep '^status:' "$2")
  set +e
  (cd "$TEST_DIR" && bash "$START_SCRIPT" "$2" >/dev/null 2>&1)
  EXIT_CODE=$?
  set -e
  assert_eq "$1: exits 1" "1" "$EXIT_CODE"
  assert_eq "$1: the story keeps its status" "$before" "$(grep '^status:' "$2")"
  assert_file_not_exists "$1: no event log under .craft" "$TEST_DIR/.craft/.events"
  assert_file_not_exists "$1: no gate file" "$TEST_DIR/.craft/.gate/craft-test-session"
  assert_eq "$1: the cycle's events gain nothing" "" "$(ls "$TEST_DIR/.craft/cycles/1-test-cycle/.events" 2>/dev/null || true)"
  assert_eq "$1: the backlog's events gain nothing" "" "$(ls "$TEST_DIR/.craft/backlog/.events" 2>/dev/null || true)"
}

# started_in_backlog <label> <story file> <name>: the start exits 0, the story is
# active where it is, its start snapshot is in the backlog's log, and the cycle's
# event folder and .global-state are untouched.
started_in_backlog() {
  local global_before
  global_before=$(cat "$TEST_DIR/.craft/.global-state")
  set +e
  (cd "$TEST_DIR" && bash "$START_SCRIPT" "$2" >/dev/null 2>&1)
  EXIT_CODE=$?
  set -e
  assert_eq "$1: exits 0" "0" "$EXIT_CODE"
  assert_eq "$1: the story is active where it is" "status: active" "$(grep '^status:' "$2")"
  assert_contains "$1: its start snapshot is in the backlog's log" '"type":"story_snapshot"' "$(cat "$TEST_DIR/.craft/backlog/.events/$3.jsonl" 2>/dev/null)"
  assert_eq "$1: the cycle's events gain nothing" "" "$(ls "$TEST_DIR/.craft/cycles/1-test-cycle/.events" 2>/dev/null || true)"
  assert_eq "$1: .global-state is unchanged" "$global_before" "$(cat "$TEST_DIR/.craft/.global-state")"
}

begin_test "A backlog story starts where it is"
TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
git -C "$TEST_DIR" init -q
mkdir -p "$TEST_DIR/.craft/backlog"
printf -- '---\nname: plain\nstatus: ready\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\n---\n' > "$TEST_DIR/.craft/backlog/plain.md"
started_in_backlog "plain backlog story" "$TEST_DIR/.craft/backlog/plain.md" plain
cleanup_test_dir
echo ""

begin_test "A backlog story carrying cycle and story number lines starts in the backlog, not in that cycle"
TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
git -C "$TEST_DIR" init -q
mkdir -p "$TEST_DIR/.craft/backlog"
printf -- '---\nname: edited\nstatus: ready\ncycle: test-cycle\nstory_number: 2\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\n---\n' > "$TEST_DIR/.craft/backlog/edited.md"
started_in_backlog "edited backlog story" "$TEST_DIR/.craft/backlog/edited.md" edited
cleanup_test_dir
echo ""

begin_test "A backlog story with no current_chunk line is refused, with nothing moved"
TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
git -C "$TEST_DIR" init -q
mkdir -p "$TEST_DIR/.craft/backlog"
printf -- '---\nname: bare\nstatus: ready\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$TEST_DIR/.craft/backlog/bare.md"
refused "backlog story missing current_chunk" "$TEST_DIR/.craft/backlog/bare.md"
cleanup_test_dir
echo ""

begin_test "A story in a backlog sub-folder naming a cycle is refused, not started in that cycle"
TEST_DIR=$(create_craft_with_cycle "test-cycle" "Test Cycle" "1")
git -C "$TEST_DIR" init -q
mkdir -p "$TEST_DIR/.craft/backlog/sub"
printf -- '---\nname: nested\nstatus: ready\ncycle: test-cycle\nstory_number: 2\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 0\n---\n' > "$TEST_DIR/.craft/backlog/sub/nested.md"
refused "backlog sub-folder story" "$TEST_DIR/.craft/backlog/sub/nested.md"
cleanup_test_dir
echo ""

begin_test "A story started in a cycle that is not active marks that cycle active"
TEST_DIR=$(create_story_repo "test-cycle" "wake" "Wake" "2" "ready")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
sed -i.bak 's/^status:.*/status: ready/' "$CYCLE_DIR/cycle.yaml"; rm -f "$CYCLE_DIR/cycle.yaml.bak"
printf 'DEFAULT_MODE="creative"\n' > "$TEST_DIR/.craft/.global-state"
set +e
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessW bash "$START_SCRIPT" "$CYCLE_DIR/stories/1-wake.md" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "the cycle is active" "status: active" "$(grep '^status:' "$CYCLE_DIR/cycle.yaml")"
assert_eq ".global-state is unchanged" 'DEFAULT_MODE="creative"' "$(cat "$TEST_DIR/.craft/.global-state")"
assert_contains "the cycle's start is in its log" '"type":"cycle_started"' "$(cat "$CYCLE_DIR/.events/_cycle.jsonl" 2>/dev/null)"
cleanup_test_dir
echo ""

begin_test "A story started in an active cycle leaves the cycle's files as they were"
TEST_DIR=$(create_story_repo "test-cycle" "calm" "Calm" "2" "ready")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
BEFORE=$(cat "$CYCLE_DIR/cycle.yaml")
(cd "$TEST_DIR" && bash "$START_SCRIPT" "$CYCLE_DIR/stories/1-calm.md" >/dev/null 2>&1)
assert_eq "cycle.yaml unchanged" "$BEFORE" "$(cat "$CYCLE_DIR/cycle.yaml")"
assert_file_not_exists "no cycle_started event" "$CYCLE_DIR/.events/_cycle.jsonl"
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

begin_test "Interleaved: A holds the story lock past its active check; B waits, then is refused with nothing written"
TEST_DIR=$(create_story_repo "test-cycle" "race" "Race" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-race.md"
PAUSE_DIR="$(mktemp -d)"; export PAUSE_DIR
PAUSED="$(paused_scripts preflight)"
(cd "$TEST_DIR" && { CLAUDE_CODE_SESSION_ID=sessA bash "$PAUSED/start-story.sh" "$STORY_FILE" > "$PAUSE_DIR/sessA.out" 2>&1 && echo 0 || echo $?; } > "$PAUSE_DIR/sessA.rc") &
A_PID=$!
wait_at sessA
assert_file_exists "A is held after its active check" "$PAUSE_DIR/sessA.at"
(cd "$TEST_DIR" && { CLAUDE_CODE_SESSION_ID=sessB bash "$PAUSED/start-story.sh" "$STORY_FILE" > "$PAUSE_DIR/sessB.out" 2>&1 && echo 0 || echo $?; } > "$PAUSE_DIR/sessB.rc") &
B_PID=$!
sleep 1
assert_file_not_exists "B waits for A's lock and never reaches its own active check" "$PAUSE_DIR/sessB.at"
touch "$PAUSE_DIR/sessA.go"; wait "$A_PID" || true
touch "$PAUSE_DIR/sessB.go"; wait "$B_PID" || true
assert_eq "A's start succeeds" "0" "$(cat "$PAUSE_DIR/sessA.rc")"
assert_eq "B is refused" "1" "$(cat "$PAUSE_DIR/sessB.rc")"
assert_contains "because the story is already active" "already active" "$(cat "$PAUSE_DIR/sessB.out")"
assert_eq "the log holds A's start snapshot alone" "1" "$(log_of "$TEST_DIR" 1-race | grep -c '"type":"story_snapshot"' || true)"
assert_eq "and one story_started" "1" "$(log_of "$TEST_DIR" 1-race | grep -c '"type":"story_started"' || true)"
assert_eq "A holds the story and B does not" "mine other" \
  "$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessA bash "$SCRIPTS_DIR/write-gate.sh" --root "$TEST_DIR" check story "$STORY_FILE") $(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/write-gate.sh" --root "$TEST_DIR" check story "$STORY_FILE")"
assert_file_not_exists "B opened no gate" "$TEST_DIR/.craft/.gate/sessB"
assert_eq "no lock is left behind" "" "$(ls "$TEST_DIR/.craft" | grep commit-lock || true)"
rm -rf "$PAUSED" "$PAUSE_DIR"
cleanup_test_dir
echo ""

begin_test "A lock left by a crashed start does not stop the next start"
TEST_DIR=$(create_story_repo "test-cycle" "race" "Race" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-race.md"
sh -c 'exit 0' & DEAD=$!; wait "$DEAD" 2>/dev/null || true
printf '%s\n' "$DEAD" > "$TEST_DIR/.craft/.commit-lock.1-race"
set +e
OUT=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessA bash "$START_SCRIPT" "$STORY_FILE" 2>&1)
RC=$?
set -e
assert_eq "the start succeeds" "0" "$RC"
assert_eq "the story is active" "active" "$(grep '^status:' "$STORY_FILE" | sed 's/status: *//')"
assert_eq "and the dead lock is gone" "" "$(ls "$TEST_DIR/.craft" | grep commit-lock || true)"
cleanup_test_dir
echo ""

begin_test "A start whose dashboard refresh outlasts the wait: a second start is still told already active"
TEST_DIR=$(create_story_repo "test-cycle" "race" "Race" "2" "ready")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-race.md"
# A plugin folder whose scripts are the real ones and whose dashboard refresh
# takes 7 seconds, longer than a waiting start's 5.
SLOW="$(make_tmp)"
mkdir -p "$SLOW/hooks/scripts" "$SLOW/scripts/dashboard"
for f in "$SCRIPTS_DIR"/*; do ln -s "$f" "$SLOW/hooks/scripts/$(basename "$f")"; done
printf '#!/bin/bash\nsleep 7\n' > "$SLOW/scripts/dashboard/dashboard-run.sh"
OUTS="$(make_tmp)"
(cd "$TEST_DIR" && { CLAUDE_CODE_SESSION_ID=sessA bash "$SLOW/hooks/scripts/start-story.sh" "$STORY_FILE" > "$OUTS/A.out" 2>&1 && echo 0 || echo $?; } > "$OUTS/A.rc") &
A_PID=$!
sleep 0.3
set +e
B_OUT=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$START_SCRIPT" "$STORY_FILE" 2>&1)
B_RC=$?
set -e
wait "$A_PID" || true
assert_eq "A starts the story" "0" "$(cat "$OUTS/A.rc")"
assert_eq "B is refused" "1" "$B_RC"
assert_contains "as already active, so it goes to Resume and its gate claim" "already active" "$B_OUT"
rm_tmp "$SLOW" "$OUTS"
cleanup_test_dir
echo ""

# race_rounds <form>: 50 rounds of two sessions starting one ready story at the same
# moment, run from the project root; <form> says how each names the story file:
# absolute, relative (the readiness script's .craft/... form) or mixed (one each).
race_rounds() {
  local form="$1" round s rcs loser gates started snaps path_a path_b
  TEST_DIR=$(create_story_repo "test-cycle" "race" "Race" "2" "ready")
  STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-race.md"
  local rel=".craft/cycles/1-test-cycle/stories/1-race.md" ready_text race_dir
  ready_text="$(cat "$STORY_FILE")"
  race_dir="$(make_tmp)" || exit 1
  case "$form" in
    absolute) path_a="$STORY_FILE"; path_b="$STORY_FILE" ;;
    relative) path_a="$rel"; path_b="$rel" ;;
    mixed) path_a="$STORY_FILE"; path_b="$rel" ;;
  esac
  GOOD=0; BAD=""
  for round in $(seq 1 50); do
    printf '%s\n' "$ready_text" > "$STORY_FILE"
    rm -rf "${TEST_DIR:?}/.craft/.gate" "${TEST_DIR:?}/.craft/cycles/1-test-cycle/.events" "${TEST_DIR:?}"/.craft/.commit-lock.*
    rm -f "${race_dir:?}"/*
    (cd "$TEST_DIR" && { CLAUDE_CODE_SESSION_ID=sessA bash "$START_SCRIPT" "$path_a" > "$race_dir/sessA.out" 2>&1 && echo 0 || echo $?; } > "$race_dir/sessA.rc") &
    (cd "$TEST_DIR" && { CLAUDE_CODE_SESSION_ID=sessB bash "$START_SCRIPT" "$path_b" > "$race_dir/sessB.out" 2>&1 && echo 0 || echo $?; } > "$race_dir/sessB.rc") &
    wait
    rcs="$(cat "$race_dir/sessA.rc") $(cat "$race_dir/sessB.rc")"
    loser=""; [ "$rcs" = "0 1" ] && loser=sessB; [ "$rcs" = "1 0" ] && loser=sessA
    gates=$(grep -l "1-race.md" "$TEST_DIR"/.craft/.gate/* 2>/dev/null | wc -l | tr -d ' ')
    started=$(grep -c '"type":"story_started"' "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-race.jsonl" 2>/dev/null || true)
    snaps=$(grep -c '"type":"story_snapshot"' "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-race.jsonl" 2>/dev/null || true)
    if [ -n "$loser" ] && grep -q "already active" "$race_dir/$loser.out" && [ "$gates" = 1 ] && [ "$started" = 1 ] && [ "$snaps" = 1 ]; then
      GOOD=$((GOOD + 1))
    else
      # What each session was told, so a bad round names its cause.
      BAD="${BAD:-round $round: exits $rcs, gates $gates, started $started, snapshots $snaps; A was told: $(tr '\n' ' ' < "$race_dir/sessA.out"); B was told: $(tr '\n' ' ' < "$race_dir/sessB.out")}"
    fi
  done
  rm_tmp "$race_dir"
  cleanup_test_dir
}

for FORM in absolute relative mixed; do
  begin_test "Two sessions start one ready story at the same moment, 50 times, $FORM paths: each time exactly one starts it"
  race_rounds "$FORM"
  echo "  race rounds with exactly one start ($FORM): $GOOD of 50"
  assert_eq "every round: one exits 0, the other is told already active, one gate, one story_started, one start snapshot" "50" "$GOOD"
  [ -z "$BAD" ] || echo "    first bad round: $BAD"
  echo ""
done

# --- Summary ---
# --- A project never set up: the first start turns its write gate on ---

# never_set_up: a git repository whose .craft holds stories and nothing init writes.
never_set_up() {
  TEST_DIR=$(make_tmp)
  git -C "$TEST_DIR" init -q
  mkdir -p "$TEST_DIR/.craft/cycles/1-c/stories" "$TEST_DIR/.craft/backlog" "$TEST_DIR/src"
  printf 'name: c\ntitle: C\nstatus: ready\n' > "$TEST_DIR/.craft/cycles/1-c/cycle.yaml"
}

# never_story <cycle|backlog>: writes a ready story of that kind and sets STORY_FILE.
never_story() {
  if [ "$1" = cycle ]; then
    STORY_FILE="$TEST_DIR/.craft/cycles/1-c/stories/1-s.md"
    printf -- '---\nname: s\nstatus: ready\ncycle: c\nstory_number: 1\nchunks_total: 1\nchunks_complete: 0\ncurrent_chunk: 1\n---\n' > "$STORY_FILE"
  else
    STORY_FILE="$TEST_DIR/.craft/backlog/s.md"
    printf -- '---\nname: s\nstatus: ready\nchunks_total: 1\nchunks_complete: 0\ncurrent_chunk: 1\n---\n' > "$STORY_FILE"
  fi
}

# may_edit <folder> <session id>: what the write hook says to that session editing src/a
may_edit() {
  local out
  out=$(cd "$1" && printf '{"session_id":"%s","tool_name":"Write","cwd":"%s","tool_input":{"file_path":"%s","content":"x"}}' "$2" "$1" "$TEST_DIR/src/a" \
    | python3 "$SCRIPTS_DIR/check-write-permission.py" 2>/dev/null)
  case "$out" in *'"deny"'*) echo blocked ;; *) echo allowed ;; esac
}

# gate_count: the sessions holding a gate anywhere under the project
gate_count() { find "$TEST_DIR" -path '*/.craft/.gate/*' -type f ! -name '.*' | wc -l | tr -d ' '; }

for KIND in cycle backlog; do
  for FROM in top src; do
    begin_test "A folder never set up: starting its first $KIND story from $FROM turns the gate on, and it stays on"
    never_set_up; never_story "$KIND"
    AT="$TEST_DIR"; [ "$FROM" = top ] || AT="$TEST_DIR/src"
    assert_eq "before the start an edit is allowed" "allowed" "$(may_edit "$AT" sessA)"
    set +e
    (cd "$AT" && CLAUDE_CODE_SESSION_ID=sessA bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
    RC=$?
    set -e
    assert_eq "the start succeeds" "0" "$RC"
    assert_file_exists ".global-state is created" "$TEST_DIR/.craft/.global-state"
    assert_eq "one gate is open" "1" "$(gate_count)"
    assert_eq "the starting session may edit" "allowed" "$(may_edit "$AT" sessA)"
    assert_eq "a second session is told the story is held" "other" \
      "$(cd "$AT" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/write-gate.sh" claim story "$STORY_FILE")"
    assert_eq "and may not edit" "blocked" "$(may_edit "$AT" sessB)"
    (cd "$AT" && CLAUDE_CODE_SESSION_ID=sessA bash "$SCRIPTS_DIR/complete-story.sh" --no-commit "$STORY_FILE" </dev/null >/dev/null 2>&1) || true
    assert_eq "the story is complete" "status: complete" "$(grep '^status:' "$STORY_FILE")"
    assert_eq "no gate is left" "0" "$(gate_count)"
    assert_eq "with no story open an edit is blocked" "blocked" "$(may_edit "$AT" sessA)"
    cleanup_test_dir
    echo ""
  done
done

begin_test "A folder never set up: saving a story turns nothing on"
never_set_up
(cd "$TEST_DIR" && bash "$SCRIPTS_DIR/create-story.sh" saved "Saved" >/dev/null 2>&1) || true
assert_file_exists "the story was saved" "$TEST_DIR/.craft/backlog/saved.md"
assert_file_not_exists "no .global-state" "$TEST_DIR/.craft/.global-state"
assert_eq "an edit is still allowed" "allowed" "$(may_edit "$TEST_DIR" sessA)"
cleanup_test_dir
echo ""

# refused_start <label> <session id or -> [status the story keeps]: the start
# fails and leaves no .global-state, no gate and the story as it was.
refused_start() {
  local label="$1" sid="$2" keeps="${3:-status: ready}" rc
  set +e
  if [ "$sid" = - ]; then
    (cd "$TEST_DIR" && env -u CLAUDE_CODE_SESSION_ID bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
  else
    (cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID="$sid" bash "$START_SCRIPT" "$STORY_FILE" >/dev/null 2>&1)
  fi
  rc=$?
  set -e
  assert_eq "$label: the start is refused" "1" "$rc"
  assert_file_not_exists "$label: no .global-state" "$TEST_DIR/.craft/.global-state"
  assert_eq "$label: no gate" "0" "$(gate_count)"
  assert_eq "$label: the story is as it was" "$keeps" "$(grep '^status:' "$STORY_FILE")"
}

begin_test "A folder never set up: a refused start leaves no .global-state it created"
never_set_up; never_story cycle
refused_start "no session id" -
refused_start "unusable session id" 'a/b'
printf 'x\n' > "$TEST_DIR/.craft/.gate"
refused_start "gate folder is a file" sessA
rm -f "$TEST_DIR/.craft/.gate"
if [ "$(id -u)" != "0" ]; then
  mkdir "$TEST_DIR/.craft/.gate"; chmod 500 "$TEST_DIR/.craft/.gate"
  refused_start "gate folder takes no file" sessA
  chmod 700 "$TEST_DIR/.craft/.gate"; rmdir "$TEST_DIR/.craft/.gate"
fi
printf 'x\n' > "$TEST_DIR/.craft/cycles/1-c/.events"
refused_start "start snapshot cannot be recorded" sessA
rm -f "$TEST_DIR/.craft/cycles/1-c/.events"
printf '%s\n' "$$" > "$TEST_DIR/.craft/.commit-lock.1-s"
refused_start "story lock held" sessA
rm -f "$TEST_DIR/.craft/.commit-lock.1-s"
sed -i.bak 's/^status:.*/status: active/' "$STORY_FILE"; rm -f "$STORY_FILE.bak"
refused_start "story already active" sessA "status: active"
never_story cycle
rm -rf "$TEST_DIR/.git"
refused_start "no start snapshot without git" sessA
cleanup_test_dir
echo ""

finish_tests

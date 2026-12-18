#!/bin/bash
# test-gate-open-warning.sh - Tests for gate-open-warning.sh, the Stop hook
# Validates the gate rail and the stopped-story gate warning

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

STOP_HOOK_SCRIPT="$SCRIPTS_DIR/gate-open-warning.sh"

# --- Tests ---

echo "=== test-gate-open-warning.sh ==="
echo ""

# Test 1: No active story — exits 0 quietly
begin_test "No active story — exits 0"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
trap cleanup_test_dir EXIT

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY=""
EOF

JSON='{"stop_hook_active": false}'
set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && echo "$JSON" | bash "$STOP_HOOK_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"

cleanup_test_dir
echo ""

# stop_twice <dir> <session id>: two stops in a row, as within a minute of each
# other; sets FIRST, SECOND and EXIT_CODE (the second's).
stop_twice() {
  local json='{"stop_hook_active": false,"session_id":"'"$2"'"}'
  set +e
  FIRST=$(cd "$1" && unset CRAFT_PROJECT_ROOT && echo "$json" | bash "$STOP_HOOK_SCRIPT" 2>/dev/null)
  SECOND=$(cd "$1" && unset CRAFT_PROJECT_ROOT && echo "$json" | bash "$STOP_HOOK_SCRIPT" 2>/dev/null)
  EXIT_CODE=$?
  set -e
}

# Test 2: this session's story is being built - no stop says anything about it
begin_test "A story being built, in a cycle or the backlog - the first and the second stop print nothing"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
STORY="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
hold_story "$TEST_DIR" sessA "$STORY"
# Older versions left a per-session marker here; none may appear now.
rm -f /tmp/craft-chunk-continue-sessA /tmp/craft-chunk-continue-sessL
stop_twice "$TEST_DIR" sessA
assert_eq "cycle: exits 0" "0" "$EXIT_CODE"
assert_eq "cycle: the first stop prints nothing" "" "$FIRST"
assert_eq "cycle: the second stop prints nothing" "" "$SECOND"

mkdir -p "$TEST_DIR/.craft/backlog"
BL="$TEST_DIR/.craft/backlog/later.md"
printf -- '---\nname: later\nstatus: active\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 1\n---\n' > "$BL"
hold_story "$TEST_DIR" sessL "$BL"
stop_twice "$TEST_DIR" sessL
assert_eq "backlog: the first stop prints nothing" "" "$FIRST"
assert_eq "backlog: the second stop prints nothing" "" "$SECOND"
assert_eq "no marker file is written" "" "$(ls /tmp/craft-chunk-continue-sessA /tmp/craft-chunk-continue-sessL 2>/dev/null || true)"
cleanup_test_dir
echo ""

# Test 2b: a stopped build keeps its gate: every stop says so, in a cycle or the backlog
begin_test "A stopped story (build_stopped: true), in a cycle or the backlog - every stop says the gate is open"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
STORY="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
hold_story "$TEST_DIR" sessA "$STORY"
bash "$SCRIPTS_DIR/build-stopped.sh" "$STORY" set >/dev/null
stop_twice "$TEST_DIR" sessA
assert_eq "cycle: exits 0" "0" "$EXIT_CODE"
assert_eq "cycle: the first stop warns" '{"systemMessage": "⚠ write gate open · 1-test-story stopped"}' "$FIRST"
assert_eq "cycle: the second stop warns too" '{"systemMessage": "⚠ write gate open · 1-test-story stopped"}' "$SECOND"
bash "$SCRIPTS_DIR/build-stopped.sh" "$STORY" clear >/dev/null
stop_twice "$TEST_DIR" sessA
assert_eq "cycle: once a resume clears the stop, nothing again" "" "$FIRST$SECOND"

mkdir -p "$TEST_DIR/.craft/backlog"
BL="$TEST_DIR/.craft/backlog/later.md"
printf -- '---\nname: later\nstatus: active\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 1\nbuild_stopped: true\n---\n' > "$BL"
hold_story "$TEST_DIR" sessL "$BL"
stop_twice "$TEST_DIR" sessL
assert_eq "backlog: the first stop warns" '{"systemMessage": "⚠ write gate open · later stopped"}' "$FIRST"
assert_eq "backlog: the second stop warns too" '{"systemMessage": "⚠ write gate open · later stopped"}' "$SECOND"

# Only the story's front matter counts: the same words in its body are not a stop.
printf -- '---\nname: later\nstatus: active\nchunks_total: 2\n---\nbuild_stopped: true\n' > "$BL"
stop_twice "$TEST_DIR" sessL
assert_eq "backlog: build_stopped in the body only prints nothing" "" "$FIRST$SECOND"
cleanup_test_dir
echo ""

# Test 3: stop_hook_active=true — exits 0 immediately (loop prevention)
begin_test "stop_hook_active=true — exits 0 immediately"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")

cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY="test-story"
EOF

JSON='{"stop_hook_active": true}'
set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && echo "$JSON" | bash "$STOP_HOOK_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 immediately" "0" "$EXIT_CODE"
# Should NOT warn when stop_hook_active is true
assert_not_contains "no warning when stop_hook_active" "test-story" "$RESULT"

cleanup_test_dir
echo ""

# Test 5: No .craft/ — exits 0 quietly
begin_test "No .craft/ — exits 0 quietly"

TEST_DIR=$(mktemp -d)

# Clean marker

JSON='{"stop_hook_active": false}'
set +e
RESULT=$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && unset PROJECT_ROOT && echo "$JSON" | bash "$STOP_HOOK_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 with no .craft/" "0" "$EXIT_CODE"
rm -rf "$TEST_DIR"
echo ""

# The status line reads this session's own gate file, with the session id taken
# from the hook's stdin JSON.
SESS_A="session-a"
SESS_B="session-b"

# stop_json <session id|-> [extra json fields]
stop_json() {
  if [ "$1" = "-" ]; then
    printf '{"stop_hook_active": false%s}' "${2:-}"
  else
    printf '{"stop_hook_active": false,"session_id":"%s"%s}' "$1" "${2:-}"
  fi
}

# run_stop <dir> <json>: as Claude Code runs it, cwd in the project, no CRAFT_PROJECT_ROOT
run_stop() {
  (cd "$1" && unset CRAFT_PROJECT_ROOT && printf '%s' "$2" | bash "$STOP_HOOK_SCRIPT" 2>/dev/null)
}

# hold_gate <dir> <session id> <line 1> [line 2]
hold_gate() {
  mkdir -p "$1/.craft/.gate"
  if [ -n "${4:-}" ]; then
    printf '%s\n%s\n' "$3" "$4" > "$1/.craft/.gate/$2"
  else
    printf '%s\n' "$3" > "$1/.craft/.gate/$2"
  fi
}

# A craft project with no current story
no_story_project() {
  local d
  d=$(mktemp -d)
  mkdir -p "$d/.craft"
  cat > "$d/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
CURRENT_STORY=""
EOF
  printf '%s' "$d"
}

# Test 6: Gate open, no story - adhoc rail stamps, bypassing warn-once marker
begin_test "Session A's adhoc gate, no story - rail stamps every stop; session B is silent"

TEST_DIR=$(no_story_project)
hold_gate "$TEST_DIR" "$SESS_A" "adhoc"


set +e
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "rail line prints despite recent marker" "{\"systemMessage\": \"◔ Adhoc in flight · ⚠ write gate open\"}" "$RESULT"

RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_B)")
assert_eq "session B holds no gate and prints nothing" "" "$RESULT"
rm -rf "$TEST_DIR"
echo ""

# Test 7: the record's folder gives the flavor word, never its name
begin_test "adhoc with a record path - Tweak or Fix word, never the record's name"

TEST_DIR=$(no_story_project)
hold_gate "$TEST_DIR" "$SESS_A" "adhoc $TEST_DIR/.craft/tweaks/tweak-sample.md"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
assert_contains "names the tweak flavor" "◔ Tweak in flight · ⚠ write gate open" "$RESULT"
assert_not_contains "never names the record" "tweak-sample" "$RESULT"

hold_gate "$TEST_DIR" "$SESS_A" "adhoc $TEST_DIR/.craft/fixes/fix-sample.md"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
assert_contains "names the fix flavor" "◔ Fix in flight · ⚠ write gate open" "$RESULT"
assert_not_contains "never names the record" "fix-sample" "$RESULT"

hold_gate "$TEST_DIR" "$SESS_A" "adhoc $TEST_DIR/elsewhere/notes.md"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
assert_contains "other record folder is plain Adhoc" "◔ Adhoc in flight" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 7b: every named holder shows its own word
begin_test "Each gate holder names itself on the rail"

TEST_DIR=$(no_story_project)
for PAIR in "docs|◔ Docs in flight" "rule-pass|◔ Rule pass in flight" "approve|◔ Approval in flight" "reflect|◔ Reflect in flight" "become|◔ Become in flight" "research|◔ Research in flight" "workflow $TEST_DIR/.craft/workflows/w/sessions/s|◔ Workflow in flight"; do
  HOLDER="${PAIR%%|*}"
  WANT="${PAIR##*|}"
  hold_gate "$TEST_DIR" "$SESS_A" "$HOLDER"
  RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
  assert_eq "$HOLDER" "{\"systemMessage\": \"$WANT · ⚠ write gate open\"}" "$RESULT"
done

mkdir -p "$TEST_DIR/.craft/cycles/1-c/stories"
printf -- '---\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$TEST_DIR/.craft/cycles/1-c/stories/my-story.md"
hold_gate "$TEST_DIR" "$SESS_A" "$TEST_DIR/.craft/cycles/1-c/stories/my-story.md" "workflow $TEST_DIR/.craft/workflows/w/sessions/s"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
assert_eq "a two-line story gate, the story being built, prints nothing" "" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 7c: a story file name that is hostile to JSON
begin_test "Story file name with a quote and a backslash still prints valid JSON"

TEST_DIR=$(no_story_project)
BS='\'
NASTY="we\"ird${BS}name"
hold_gate "$TEST_DIR" "$SESS_A" "$TEST_DIR/stories/$NASTY.md"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
MESSAGE=$(printf '%s' "$RESULT" | python3 -c 'import json,sys; sys.stdout.write(json.loads(sys.stdin.read())["systemMessage"])' 2>/dev/null || echo "INVALID JSON")
assert_eq "parses and names the file" "◔ ${NASTY} in flight · ⚠ write gate open" "$MESSAGE"

rm -rf "$TEST_DIR"
echo ""

# Test 7d: another session's story is current - a non-story holder keeps its own rail
begin_test "Another session's story is current - B's adhoc rail shows, A's gate keeps its own line"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
cat > "$TEST_DIR/.craft/.global-state" << 'EOF'
ACTIVE_CYCLE="1-test-cycle"
CURRENT_STORY="test-story"
EOF
hold_gate "$TEST_DIR" "$SESS_A" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/test-story.md"
hold_gate "$TEST_DIR" "$SESS_B" "adhoc"
RAIL_B="{\"systemMessage\": \"◔ Adhoc in flight · ⚠ write gate open\"}"

for CHUNK in 0 2; do
  sed -i.bak "s/^CURRENT_CHUNK=.*/CURRENT_CHUNK=\"$CHUNK\"/" "$TEST_DIR/.craft/cycles/1-test-cycle/.state"
  rm -f "$TEST_DIR/.craft/cycles/1-test-cycle/.state.bak"
  RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_B)")
  assert_eq "chunk $CHUNK: B's first stop shows the adhoc rail" "$RAIL_B" "$RESULT"
  RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_B)")
  assert_eq "chunk $CHUNK: B's second stop shows it too" "$RAIL_B" "$RESULT"
  RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
  assert_contains "chunk $CHUNK: A's gate, naming a story path that is not a story file, still shows it" "test-story in flight · ⚠ write gate open" "$RESULT"
  assert_not_contains "chunk $CHUNK: A's line is not the adhoc rail" "Adhoc in flight" "$RESULT"
done

cleanup_test_dir
echo ""

# Test 8: two sessions - only the session whose gate names the stopped story sees it
begin_test "Two sessions - A's stopped story warns A; B, holding no gate, sees nothing"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
STORY="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-test-story.md"
hold_story "$TEST_DIR" "$SESS_A" "$STORY"
bash "$SCRIPTS_DIR/build-stopped.sh" "$STORY" set >/dev/null
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
assert_eq "A's line names the story and the open gate" '{"systemMessage": "⚠ write gate open · 1-test-story stopped"}' "$RESULT"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_B)")
assert_eq "B sees no story" "" "$RESULT"

cleanup_test_dir
echo ""

# Test 9: No session id and no story - silent
begin_test "Input with no session_id and no story stays silent"

TEST_DIR=$(no_story_project)
hold_gate "$TEST_DIR" "$SESS_A" "adhoc"

set +e
RESULT=$(run_stop "$TEST_DIR" "$(stop_json -)")
EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "no output without a session id" "" "$RESULT"
rm -rf "$TEST_DIR"
echo ""

# Test 10: A blank or unrecognized gate file - unclaimed, never "in flight"
begin_test "Blank and hand-written gate files - unclaimed"

TEST_DIR=$(no_story_project)
mkdir -p "$TEST_DIR/.craft/.gate"
: > "$TEST_DIR/.craft/.gate/$SESS_A"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
assert_contains "blank file names the unclaimed gate" "write gate open · unclaimed" "$RESULT"
assert_not_contains "blank file claims no work" "in flight" "$RESULT"

hold_gate "$TEST_DIR" "$SESS_A" "hand-written"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
assert_contains "hand-written line names the unclaimed gate" "write gate open · unclaimed" "$RESULT"
assert_not_contains "hand-written line claims no work" "in flight" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 10b: the id comes from the JSON field, not from text the input quotes
begin_test "Quoted session_id inside last_assistant_message does not pick the gate"

TEST_DIR=$(no_story_project)
hold_gate "$TEST_DIR" "$SESS_A" "docs"
QUOTE=',"last_assistant_message":"the hook input said \"session_id\": \"session-a\" earlier"'
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_B "$QUOTE")")
assert_eq "B reads B's (missing) gate and prints nothing" "" "$RESULT"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A "$QUOTE")")
assert_contains "A still reads A's gate" "◔ Docs in flight" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 10c: an old shared value in the state file opens nothing
begin_test "Leftover CRAFT_WRITE_ENABLED with no gate file prints nothing"

TEST_DIR=$(no_story_project)
echo 'CRAFT_WRITE_ENABLED="true"' >> "$TEST_DIR/.craft/.global-state"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
assert_eq "no rail from the old value" "" "$RESULT"

rm -rf "$TEST_DIR"
echo ""

# Test 10d: monorepo - the gate sits under a sub-project the stop hook's own root does not name
begin_test "Monorepo - a gate opened for sub-project A shows on the status line from the top level"

TOP=$(mktemp -d)
TOP=$(cd "$TOP" && pwd -P)
(
  cd "$TOP"
  git init -q
  git config user.name "Test"
  git config user.email "test@example.com"
  mkdir -p .craft/projects A/.craft B/.craft
  printf 'ACTIVE_CYCLE=""\nCURRENT_STORY=""\n' > .craft/.global-state
  printf 'ACTIVE_CYCLE="c1"\nCURRENT_STORY=""\n' > A/.craft/.global-state
  printf 'ACTIVE_CYCLE="c1"\nCURRENT_STORY=""\n' > B/.craft/.global-state
  printf -- '---\nname: a\npath: A\n---\n' > .craft/projects/a.md
  printf -- '---\nname: b\npath: B\n---\n' > .craft/projects/b.md
)
(unset CRAFT_PROJECT_ROOT; CLAUDE_CODE_SESSION_ID=$SESS_A "$SCRIPTS_DIR/write-gate.sh" --root "$TOP/A" open docs >/dev/null)
RESULT=$(run_stop "$TOP" "$(stop_json $SESS_A)")
assert_contains "A sees its holder" "◔ Docs in flight · ⚠ write gate open" "$RESULT"
RESULT=$(run_stop "$TOP" "$(stop_json $SESS_B)")
assert_eq "B sees nothing" "" "$RESULT"

rm -rf "$TOP"
echo ""

# Test 11: a stopped story whose name holds a quote and a backslash still gives
# a valid JSON message, and the name reads back exactly
begin_test "Stopped story named with a quote and a backslash stays valid JSON"

TEST_DIR=$(no_story_project)
BS='\'
NASTY="we\"ird${BS}name"
mkdir -p "$TEST_DIR/.craft/backlog"
printf -- '---\nname: x\nstatus: active\nchunks_total: 2\nchunks_complete: 0\nbuild_stopped: true\n---\n' > "$TEST_DIR/.craft/backlog/$NASTY.md"
hold_story "$TEST_DIR" "$SESS_A" "$TEST_DIR/.craft/backlog/$NASTY.md"
RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
MESSAGE=$(printf '%s' "$RESULT" | python3 -c 'import json,sys; sys.stdout.write(json.loads(sys.stdin.read())["systemMessage"])' 2>/dev/null || echo "INVALID JSON")
assert_eq "parses and names the story" "⚠ write gate open · ${NASTY} stopped" "$MESSAGE"

rm -rf "$TEST_DIR"
echo ""

# A stopped story whose file name is not UTF-8 (Linux file systems allow one):
# the stop hook still exits 0 and prints valid JSON. A file system that refuses
# the name (macOS) skips the case.
begin_test "Stopped story whose file name is not UTF-8 - exits 0 with valid JSON"
TEST_DIR=$(no_story_project)
mkdir -p "$TEST_DIR/.craft/cycles/1-c/stories"
BADNAME=$(printf 'a\xff')
if { printf -- '---\nname: a\nstatus: active\nchunks_total: 2\nchunks_complete: 0\nbuild_stopped: true\n---\n' > "$TEST_DIR/.craft/cycles/1-c/stories/$BADNAME.md"; } 2>/dev/null; then
  hold_gate "$TEST_DIR" "$SESS_A" "$TEST_DIR/.craft/cycles/1-c/stories/$BADNAME.md"
  set +e
  RESULT=$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")
  EXIT_CODE=$?
  set -e
  assert_eq "exits 0" "0" "$EXIT_CODE"
  assert_eq "prints one line" "1" "$(printf '%s\n' "$RESULT" | grep -c .)"
  assert_eq "the line is valid JSON" "ok" "$(printf '%s' "$RESULT" | python3 -c 'import json,sys; json.loads(sys.stdin.read()); print("ok")' 2>/dev/null || echo "INVALID JSON")"
else
  echo "  SKIP: this file system refuses a file name that is not UTF-8"
fi
rm -rf "$TEST_DIR"
echo ""

# Two terminals in one folder, one story stopped and one being built: each reads
# only its own story
begin_test "Two sessions in one folder: A's stopped story warns only A; B, building, sees nothing"
TEST_DIR=$(create_craft_with_story "test-cycle" "a" "A" "3" "active")
A="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-a.md"
B="$TEST_DIR/.craft/cycles/1-test-cycle/stories/2-b.md"
sed -e 's/^chunks_total:.*/chunks_total: 2/' "$A" > "$B"
hold_story "$TEST_DIR" "$SESS_A" "$A"
hold_story "$TEST_DIR" "$SESS_B" "$B"
bash "$SCRIPTS_DIR/build-stopped.sh" "$A" set >/dev/null
assert_eq "A's stop warns about A" '{"systemMessage": "⚠ write gate open · 1-a stopped"}' "$(run_stop "$TEST_DIR" "$(stop_json $SESS_A)")"
assert_eq "B's stop prints nothing" "" "$(run_stop "$TEST_DIR" "$(stop_json $SESS_B)")"
cleanup_test_dir
echo ""

finish_tests

#!/bin/bash
# test-snapshot-fail-closed.sh - A story's snapshots are the only way the build
# tells the story's changes apart from what was already in the folder. When one
# cannot be written or compared (after a chunk, at a chunk's close, on Resume
# and at Story Final), the build stops before the next builder or the finish
# starts, and never lists the files another way. The start snapshot is
# start-story.sh's: test-start-story.sh runs its cases against the real script.
#
# Each test runs the build's own command text, read out of
# skills/story-build/SKILL.md, in a scratch project. The real snapshot scripts run;
# a stand-in line after each call shows whether the build moved on.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

REAL_SCRIPTS="$(cd "$SCRIPT_DIR/../plugins/craft/hooks/scripts" && pwd)"
IMPL="$SCRIPT_DIR/../plugins/craft/skills/story-build/SKILL.md"

echo "=== test-snapshot-fail-closed.sh ==="
echo ""

# --- The build's command text ---

# Start: the one Bash call.
START_CMD="$(grep -F '**Start** a ready story.' "$IMPL" | sed -n 's/.*Run one Bash call: `\([^`]*\)`.*/\1/p')"
# Each chunk, step 3: the changed-files call.
CHANGED_CMD="$(grep -E '^ *bash "\$\{CLAUDE_PLUGIN_ROOT\}/hooks/scripts/fix-checks.sh" changed' "$IMPL" | sed 's/^ *//')"
# Resume step b: the start-snapshot check.
RESUME_CMD="$(grep -F "Then check the story's start snapshot" "$IMPL" \
  | sed -n 's/.*Then check the story.s start snapshot[^`]*`\([^`]*\)`.*/\1/p')"
# Finish step 1: the whole story's changes for Story Final.
FINAL_CMD="$(grep -F 'story-snapshot.sh" changes "<story file>" "<project root>" start' "$IMPL" | sed 's/^ *//')"
# Each chunk, step 4: the close call, its last line standing in for whatever runs next.
CLOSE_CMD="$(awk '/Then this Bash call\./ { on = 1; next }
  on && /```bash/ { inside = 1; next }
  inside && /```/ { exit }
  inside { print }' "$IMPL" | sed 's/^ *//; s/^&& \[chunks left:.*/\&\& echo NEXT-LAUNCH/')"

begin_test "the build's three snapshot calls are found in the command file"
assert_contains_literal "Start runs start-story.sh" 'start-story.sh' "$START_CMD"
assert_contains_literal "the changed-files call compares with the snapshot" 'fix-checks.sh" changed' "$CHANGED_CMD"
assert_contains_literal "the close is one call to complete-chunk.sh, which takes the chunk's snapshot" 'complete-chunk.sh" --not-done "<story file>" <N> <<'"'"'LIST'"'"'' "$CLOSE_CMD"
assert_not_contains "the prompt takes no chunk snapshot of its own" 'story-snapshot.sh" take' "$CLOSE_CMD"
assert_not_contains "and writes no continuation note" '.craft/.continuation' "$CLOSE_CMD"
assert_contains_literal "the close's next step stands in as NEXT-LAUNCH" 'echo NEXT-LAUNCH' "$CLOSE_CMD"
assert_not_contains "the changed-files call has no whole-tree fallback" 'git diff --name-only HEAD;' "$CHANGED_CMD"
assert_not_contains "the close does not ignore a failure" '|| true' "$CLOSE_CMD"
assert_contains_literal "Resume checks the start snapshot" 'fix-checks.sh" changed' "$RESUME_CMD"
assert_not_contains "Resume never remakes a chunk's snapshot" 'story-snapshot.sh" take' "$RESUME_CMD"
assert_contains_literal "Finish compares from the start" 'changes "<story file>"' "$FINAL_CMD"
assert_not_contains "Finish does not ignore a failed compare" '|| true' "$FINAL_CMD"
echo ""

# --- Fixture ---

TMP_ROOT="$(mktemp -d)"
trap 'chmod -R u+rwX "$TMP_ROOT" 2>/dev/null; rm -rf "$TMP_ROOT"' EXIT

# A plugin root whose scripts are the real ones.
PLUGIN="$TMP_ROOT/plugin"
mkdir -p "$PLUGIN/hooks/scripts"
for f in "$REAL_SCRIPTS"/*; do
  ln -s "$f" "$PLUGIN/hooks/scripts/$(basename "$f")"
done

STORY_FILE=".craft/cycles/c/stories/s1.md"
LOG=".craft/cycles/c/.events/s1.jsonl"

# Fills the placeholders the way the build would for story s1: chunk 1 closing,
# or a resume at chunk 2 (so <N-1> is chunk 1).
fill() {
  printf '%s\n' "$1" | sed -e 's|<build dir>|.craft/cycles/c|g' -e 's|<cycle>|c|g' -e 's|<story name>|s1|g' \
    -e "s|<story file>|$STORY_FILE|g" -e 's|<N>|1|g' -e 's|<N-1>|1|g'
}

# The tree a story's log records for a name, or nothing.
logged_tree() { grep -F "\"name\":\"$1\"" "$LOG" 2>/dev/null | tail -1 | sed -n 's/.*"tree":"\([0-9a-f]*\)".*/\1/p'; }

# A project with the user's own work already in it: a changed tracked file and
# a new untracked one. Neither is the story's.
make_project() {
  PROJ="$TMP_ROOT/proj-$1"
  mkdir -p "$PROJ/src" "$PROJ/.craft/cycles/c/stories"
  cd "$PROJ"
  git init -q
  git config user.name "Test"
  git config user.email "test@example.com"
  echo "one" > src/app.txt
  git add src/app.txt
  git commit -q -m init
  echo "user edit" >> src/app.txt
  echo "user note" > user-note.txt
  echo "# s1" > "$STORY_FILE"
}

# The project with story s1 being built: active, on chunk 1 of 2, named by the
# cycle, with its start snapshot recorded.
make_building() {
  make_project "$1"
  printf -- '---\nstatus: active\nchunks_total: 2\nchunks_complete: 0\ncurrent_chunk: 1\n---\n# s1\n' > "$STORY_FILE"
  printf 'CURRENT_STORY="s1"\nCURRENT_CHUNK="1"\n' > .craft/cycles/c/.state
  good_start
}
fm() { grep -m1 "^$1:" "$STORY_FILE" | sed "s/^$1: *//"; }

# Runs one command in the project. Sets OUT, ERR and RC.
run_cmd() {
  RC=0
  CLAUDE_PLUGIN_ROOT="$PLUGIN" CRAFT_PROJECT_ROOT="$PROJ" \
    bash -c "${1//<project root>/$PROJ}" >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || RC=$?
  OUT="$(cat "$TMP_ROOT/out")"
  ERR="$(cat "$TMP_ROOT/err")"
}

# Records a start snapshot the way a good Start does.
good_start() {
  bash "$REAL_SCRIPTS/append-event.sh" .craft/cycles/c/.events story_snapshot s1 \
    snapshot="$(bash "$REAL_SCRIPTS/fix-checks.sh" snapshot "$PROJ")"
}

IS_ROOT=0
[ "$(id -u)" = "0" ] && IS_ROOT=1

# --- 1. The start snapshot ---
# start-story.sh takes and records it; its fail-closed cases run against the
# real script in test-start-story.sh. Here: the build's Start is that one call.

begin_test "Start is one call to start-story.sh, which owns the start snapshot"
assert_eq "Start is the script call alone" 'bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/start-story.sh" "<story file>"' "$START_CMD"
assert_contains_literal "start-story.sh takes the snapshot" 'fix-checks.sh" snapshot' "$(cat "$REAL_SCRIPTS/start-story.sh")"
echo ""

# --- 2. The changed-files comparison ---

begin_test "Changed files: with a start snapshot, only the story's files are listed"
make_project changed-ok
good_start
echo "story work" > src/new.txt
run_cmd "$(fill "$CHANGED_CMD")"
assert_eq "the call exits 0" "0" "$RC"
assert_contains_literal "the story's file is listed" "src/new.txt" "$OUT"
assert_not_contains "the user's untracked file is not" "user-note.txt" "$OUT"
assert_not_contains "the user's earlier edit is not" "src/app.txt" "$OUT"
echo ""

begin_test "Changed files: a log with no start snapshot stops, and lists nothing"
make_project changed-nolog
echo "story work" > src/new.txt
run_cmd "$(fill "$CHANGED_CMD")"
assert_not_eq "the call exits non-zero" "0" "$RC"
assert_contains_literal "fix-checks.sh says why" "fix-checks: no snapshot id given" "$ERR"
assert_eq "nothing is listed" "" "$OUT"
echo ""

begin_test "Changed files: an empty start snapshot (left by an older build) stops, and lists nothing"
make_project changed-empty
bash "$REAL_SCRIPTS/append-event.sh" .craft/cycles/c/.events story_snapshot s1 snapshot=""
echo "story work" > src/new.txt
run_cmd "$(fill "$CHANGED_CMD")"
assert_not_eq "the call exits non-zero" "0" "$RC"
assert_contains_literal "fix-checks.sh says why" "fix-checks: no snapshot id given" "$ERR"
assert_not_contains "the user's untracked file is not listed" "user-note.txt" "$OUT"
assert_not_contains "the user's earlier edit is not listed" "src/app.txt" "$OUT"
echo ""

begin_test "Changed files: a snapshot git no longer has stops, and lists nothing"
make_project changed-gone
bash "$REAL_SCRIPTS/append-event.sh" .craft/cycles/c/.events story_snapshot s1 \
  snapshot=0123456789abcdef0123456789abcdef01234567
run_cmd "$(fill "$CHANGED_CMD")"
assert_not_eq "the call exits non-zero" "0" "$RC"
assert_contains_literal "fix-checks.sh says why" "fix-checks: unknown snapshot id" "$ERR"
assert_eq "nothing is listed" "" "$OUT"
echo ""

begin_test "Changed files: a folder that cannot be read at compare time stops, and lists nothing"
if [ "$IS_ROOT" = "1" ]; then
  echo "  SKIP: running as root, which reads any file"
else
  make_project changed-unreadable
  good_start
  echo "secret" > locked.txt
  chmod 000 locked.txt
  run_cmd "$(fill "$CHANGED_CMD")"
  assert_not_eq "the call exits non-zero" "0" "$RC"
  assert_contains_literal "fix-checks.sh's own error is shown" "fix-checks: could not read the working tree" "$ERR"
  assert_not_contains "the user's untracked file is not listed" "user-note.txt" "$OUT"
  assert_not_contains "the user's earlier edit is not listed" "src/app.txt" "$OUT"
  chmod 644 locked.txt
fi
echo ""

# --- 3. The chunk snapshot ---

begin_test "Close: the script takes the chunk's snapshot, closes the chunk, and the build goes on"
make_building close-ok
echo "chunk work" > src/new.txt
run_cmd "$(fill "$CLOSE_CMD")"
assert_eq "the call exits 0" "0" "$RC"
assert_contains_literal "the chunk closes" "Chunk 1 complete. Now on chunk 2 of 2." "$OUT"
assert_contains_literal "its snapshot is in the log" '"name":"chunk-1"' "$(cat "$LOG")"
assert_eq "the story's count moved" "1" "$(fm chunks_complete)"
assert_file_not_exists "no continuation note is written" ".craft/.continuation"
assert_contains_literal "the build goes on" "NEXT-LAUNCH" "$OUT"
echo ""

begin_test "Close: a chunk snapshot that cannot be taken moves nothing and stops the build; the same call is the retry"
if [ "$IS_ROOT" = "1" ]; then
  echo "  SKIP: running as root, which reads any file"
else
  make_building close-unreadable
  echo "chunk work" > src/new.txt
  echo "secret" > locked.txt
  chmod 000 locked.txt
  run_cmd "$(fill "$CLOSE_CMD")"
  assert_not_eq "the call exits non-zero" "0" "$RC"
  assert_contains_literal "it says why, in one refused: line" "refused: chunk 1's snapshot could not be taken" "$OUT"
  assert_not_contains "no builder is launched" "NEXT-LAUNCH" "$OUT"
  assert_eq "no chunk-1 snapshot is logged" "" "$(logged_tree chunk-1)"
  assert_eq "the story's count did not move, so a resume rebuilds nothing past chunk 1" "0" "$(fm chunks_complete)"
  assert_eq "the chunk's work is kept" "chunk work" "$(cat src/new.txt)"
  chmod 644 locked.txt
  run_cmd "$(fill "$CLOSE_CMD")"
  assert_eq "the same call run again exits 0" "0" "$RC"
  assert_contains_literal "and closes the chunk" "Chunk 1 complete." "$OUT"
  NOW_TREE="$(bash "$REAL_SCRIPTS/fix-checks.sh" snapshot "$PROJ")"
  assert_eq "its snapshot holds the product files as they are now" "" \
    "$(git diff --name-only "$(logged_tree chunk-1)" "$NOW_TREE" -- . ':(exclude).craft')"
  assert_contains_literal "and only then does a builder start" "NEXT-LAUNCH" "$OUT"
fi
echo ""

# --- 4. Resume ---

begin_test "Resume: a story with no start snapshot stops before any builder starts"
make_project resume-nolog
run_cmd "$(fill "$RESUME_CMD") && echo NEXT-LAUNCH"
assert_not_eq "the call exits non-zero" "0" "$RC"
assert_contains_literal "fix-checks.sh says why" "fix-checks: no snapshot id given" "$ERR"
assert_not_contains "no builder is launched" "NEXT-LAUNCH" "$OUT"
assert_eq "no chunk snapshot is taken on top" "" "$(logged_tree chunk-1)"
echo ""

begin_test "Resume: an empty start snapshot (left by an older build) stops before any builder starts"
make_project resume-empty
bash "$REAL_SCRIPTS/append-event.sh" .craft/cycles/c/.events story_snapshot s1 snapshot=""
run_cmd "$(fill "$RESUME_CMD") && echo NEXT-LAUNCH"
assert_not_eq "the call exits non-zero" "0" "$RC"
assert_contains_literal "fix-checks.sh says why" "fix-checks: no snapshot id given" "$ERR"
assert_not_contains "no builder is launched" "NEXT-LAUNCH" "$OUT"
echo ""

begin_test "Resume: a start snapshot git no longer has stops before any builder starts"
make_project resume-gone
bash "$REAL_SCRIPTS/append-event.sh" .craft/cycles/c/.events story_snapshot s1 \
  snapshot=0123456789abcdef0123456789abcdef01234567
run_cmd "$(fill "$RESUME_CMD") && echo NEXT-LAUNCH"
assert_not_eq "the call exits non-zero" "0" "$RC"
assert_contains_literal "fix-checks.sh says why" "fix-checks: unknown snapshot id" "$ERR"
assert_not_contains "no builder is launched" "NEXT-LAUNCH" "$OUT"
echo ""

begin_test "Resume checks the start snapshot and leaves every chunk snapshot as it is"
make_building resume-leaves
echo "chunk work" > src/new.txt
run_cmd "$(fill "$CLOSE_CMD")"
LOG_BEFORE="$(cat "$LOG")"
echo "later" > src/later.txt
run_cmd "$(fill "$RESUME_CMD") && echo NEXT-LAUNCH"
assert_eq "the call exits 0" "0" "$RC"
assert_eq "the log is untouched: no snapshot is remade from later work" "$LOG_BEFORE" "$(cat "$LOG")"
assert_contains_literal "a builder starts" "NEXT-LAUNCH" "$OUT"
echo ""

# --- 5. Story Final's view of the whole story ---

begin_test "Story Final: with a start snapshot, the story's changes come back with a diff"
make_project final-ok
good_start
echo "story work" > src/new.txt
run_cmd "$(fill "$FINAL_CMD")"
assert_eq "the call exits 0" "0" "$RC"
assert_contains_literal "the story's file is listed" "src/new.txt" "$OUT"
assert_not_contains "the user's untracked file is not" "user-note.txt" "$OUT"
assert_contains "a diff file is named" "^diff: /" "$OUT"
echo ""

begin_test "Story Final: nothing changed is diff: none with exit 0"
make_project final-none
good_start
run_cmd "$(fill "$FINAL_CMD")"
assert_eq "the call exits 0" "0" "$RC"
assert_contains_literal "diff: none" "diff: none" "$OUT"
echo ""

begin_test "Story Final: no start snapshot exits non-zero with a story-snapshot: line"
make_project final-nolog
echo "story work" > src/new.txt
run_cmd "$(fill "$FINAL_CMD")"
assert_not_eq "the call exits non-zero" "0" "$RC"
assert_contains "the stop line starts story-snapshot:" "^story-snapshot:" "$ERR"
assert_eq "nothing is listed" "" "$OUT"
echo ""

cd "$SCRIPT_DIR"
finish_tests "test-snapshot-fail-closed"

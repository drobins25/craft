#!/bin/bash
# test-snapshot-fail-closed.sh - A story's snapshots are the only way the build
# tells the story's changes apart from what was already in the folder. When one
# cannot be taken, written or compared (at Start, after a chunk, at a chunk's
# close, on Resume and at Story Final), the build stops before the next builder
# or the finish starts, and never lists the files another way.
#
# Each test runs the build's own command text, read out of
# craft-story-implement.md, in a scratch project. The real snapshot scripts run;
# start-story.sh and complete-chunk.sh are stubs that leave a mark, so a test
# can see whether the build moved on.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

REAL_SCRIPTS="$(cd "$SCRIPT_DIR/../plugins/craft/hooks/scripts" && pwd)"
IMPL="$SCRIPT_DIR/../plugins/craft/commands/craft-story-implement.md"

echo "=== test-snapshot-fail-closed.sh ==="
echo ""

# --- The build's command text ---

# Start: the one Bash call, up to start-story.sh.
START_CMD="$(grep -F '**Start** a ready story.' "$IMPL" | sed -n 's/.*Then run one Bash call: `\([^`]*\)`.*/\1/p')"
# Each chunk, step 3: the changed-files call.
CHANGED_CMD="$(grep -F 'fix-checks.sh" changed' "$IMPL" | grep -F 'git ls-files' | sed 's/^ *//')"
# Resume step b: the snapshot check, with its take for a resume at chunk 2.
RESUME_CMD="$(grep -F "Then check the story's snapshots" "$IMPL" \
  | sed -n 's/.*Then check the story.s snapshots[^`]*`\([^`]*\)`, and when N is more than 1 add `\([^`]*\)`.*/\1 \2/p')"
# Finish step 1: the whole story's changes for Story Final.
FINAL_CMD="$(grep -F 'story-snapshot.sh" changes "<story file>" "${CRAFT_PROJECT_ROOT:-.}" start' "$IMPL" | sed 's/^ *//')"
# Each chunk, step 4: the close call, its last line standing in for whatever runs next.
CLOSE_CMD="$(awk '/Then this Bash call\./ { on = 1; next }
  on && /```bash/ { inside = 1; next }
  inside && /```/ { exit }
  inside { print }' "$IMPL" | sed 's/^ *//; s/^&& \[chunks left:.*/\&\& echo NEXT-LAUNCH/')"

begin_test "the build's three snapshot calls are found in the command file"
assert_contains_literal "Start takes the snapshot" 'fix-checks.sh" snapshot' "$START_CMD"
assert_contains_literal "Start runs start-story.sh" 'start-story.sh' "$START_CMD"
assert_contains_literal "the changed-files call compares with the snapshot" 'fix-checks.sh" changed' "$CHANGED_CMD"
assert_contains_literal "the close takes the chunk's snapshot" 'story-snapshot.sh" take' "$CLOSE_CMD"
assert_contains_literal "the close's next step stands in as NEXT-LAUNCH" 'echo NEXT-LAUNCH' "$CLOSE_CMD"
assert_not_contains "the changed-files call has no whole-tree fallback" 'git diff --name-only HEAD;' "$CHANGED_CMD"
assert_not_contains "the close does not ignore a failed take" 'chunk-<N> || true' "$CLOSE_CMD"
assert_contains_literal "Resume checks the start snapshot" 'fix-checks.sh" changed' "$RESUME_CMD"
assert_contains_literal "Resume takes the last built chunk's snapshot" 'take "<story file>" "${CRAFT_PROJECT_ROOT:-.}" chunk-<N-1>' "$RESUME_CMD"
assert_contains_literal "Finish compares from the start" 'changes "<story file>"' "$FINAL_CMD"
assert_not_contains "Finish does not ignore a failed compare" '|| true' "$FINAL_CMD"
echo ""

# --- Fixture ---

TMP_ROOT="$(mktemp -d)"
trap 'chmod -R u+rwX "$TMP_ROOT" 2>/dev/null; rm -rf "$TMP_ROOT"' EXIT

# A plugin root whose snapshot scripts are the real ones.
PLUGIN="$TMP_ROOT/plugin"
mkdir -p "$PLUGIN/hooks/scripts"
for f in fix-checks.sh append-event.sh story-snapshot.sh; do
  ln -s "$REAL_SCRIPTS/$f" "$PLUGIN/hooks/scripts/$f"
done
MARK="$TMP_ROOT/marks"
printf '#!/bin/bash\necho start-story >> "%s"\n' "$MARK" > "$PLUGIN/hooks/scripts/start-story.sh"
printf '#!/bin/bash\necho complete-chunk >> "%s"\n' "$MARK" > "$PLUGIN/hooks/scripts/complete-chunk.sh"
chmod +x "$PLUGIN/hooks/scripts/"*.sh

STORY_FILE=".craft/cycles/c/stories/s1.md"
LOG=".craft/cycles/c/.events/s1.jsonl"

# Fills the placeholders the way the build would for story s1: chunk 1 closing,
# or a resume at chunk 2 (so <N-1> is chunk 1).
fill() {
  printf '%s\n' "$1" | sed -e 's|<cycle>|c|g' -e 's|<story name>|s1|g' \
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
  rm -f "$MARK"
}

# Runs one command in the project. Sets OUT, ERR and RC.
run_cmd() {
  RC=0
  CLAUDE_PLUGIN_ROOT="$PLUGIN" CRAFT_PROJECT_ROOT="$PROJ" \
    bash -c "$1" >"$TMP_ROOT/out" 2>"$TMP_ROOT/err" || RC=$?
  OUT="$(cat "$TMP_ROOT/out")"
  ERR="$(cat "$TMP_ROOT/err")"
}

marks() { cat "$MARK" 2>/dev/null || true; }

# Records a start snapshot the way a good Start does.
good_start() {
  bash "$REAL_SCRIPTS/append-event.sh" .craft/cycles/c/.events story_snapshot s1 \
    snapshot="$(bash "$REAL_SCRIPTS/fix-checks.sh" snapshot "$PROJ")"
}

IS_ROOT=0
[ "$(id -u)" = "0" ] && IS_ROOT=1

# --- 1. The start snapshot ---

begin_test "Start: a good snapshot is logged, then the story starts and the build goes on"
make_project start-ok
run_cmd "$(fill "$START_CMD") && echo NEXT-LAUNCH"
assert_eq "the call exits 0" "0" "$RC"
assert_eq "start-story.sh ran" "start-story" "$(marks)"
assert_contains_literal "the build goes on" "NEXT-LAUNCH" "$OUT"
assert_contains "the log's last line holds the start snapshot" '"snapshot":"[0-9a-f]\{40,\}"' "$(tail -n 1 "$LOG")"
echo ""

begin_test "Start: a snapshot that cannot be taken stops before the story starts"
if [ "$IS_ROOT" = "1" ]; then
  echo "  SKIP: running as root, which reads any file"
else
  make_project start-unreadable
  echo "secret" > locked.txt
  chmod 000 locked.txt
  run_cmd "$(fill "$START_CMD") && echo NEXT-LAUNCH"
  assert_not_eq "the call exits non-zero" "0" "$RC"
  assert_contains_literal "fix-checks.sh's own error is shown" "fix-checks: could not read the working tree" "$ERR"
  assert_eq "start-story.sh did not run, so the story stays ready" "" "$(marks)"
  assert_not_contains "no builder is launched" "NEXT-LAUNCH" "$OUT"
  assert_eq "no start snapshot is logged" "0" "$(cat "$LOG" 2>/dev/null | grep -c '"type":"story_snapshot"' || true)"
  chmod 644 locked.txt
  run_cmd "$(fill "$START_CMD") && echo NEXT-LAUNCH"
  assert_eq "once the file can be read, starting again works" "0" "$RC"
  assert_eq "and the story starts" "start-story" "$(marks)"
fi
echo ""

begin_test "Start: a snapshot that does not reach the log stops before the story starts"
if [ "$IS_ROOT" = "1" ]; then
  echo "  SKIP: running as root, which writes any file"
else
  make_project start-unwritten
  mkdir -p .craft/cycles/c/.events
  echo '{"timestamp":"2026-01-01T00:00:00Z","type":"story_created","story":"s1"}' > "$LOG"
  chmod 444 "$LOG"
  run_cmd "$(fill "$START_CMD") && echo NEXT-LAUNCH"
  assert_not_eq "the call exits non-zero" "0" "$RC"
  assert_contains_literal "it says the snapshot did not reach the log" "the start snapshot did not reach" "$ERR"
  assert_eq "start-story.sh did not run" "" "$(marks)"
  assert_not_contains "no builder is launched" "NEXT-LAUNCH" "$OUT"
  chmod 644 "$LOG"
fi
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

begin_test "Close: the chunk's snapshot is taken, then the chunk closes and the build goes on"
make_project close-ok
good_start
echo "chunk work" > src/new.txt
run_cmd "$(fill "$CLOSE_CMD")"
assert_eq "the call exits 0" "0" "$RC"
assert_contains_literal "the snapshot is taken" "taken: chunk-1" "$OUT"
assert_eq "complete-chunk.sh ran" "complete-chunk" "$(marks)"
assert_file_exists "the continuation is written" ".craft/.continuation"
assert_contains_literal "the build goes on" "NEXT-LAUNCH" "$OUT"
echo ""

begin_test "Close: a chunk snapshot that cannot be taken stops before the next builder; the resume takes it fresh"
if [ "$IS_ROOT" = "1" ]; then
  echo "  SKIP: running as root, which reads any file"
else
  make_project close-unreadable
  good_start
  echo "chunk work" > src/new.txt
  echo "secret" > locked.txt
  chmod 000 locked.txt
  run_cmd "$(fill "$CLOSE_CMD")"
  assert_not_eq "the call exits non-zero" "0" "$RC"
  assert_contains_literal "the snapshot script's own error is shown" "story-snapshot: could not take a snapshot" "$ERR"
  assert_file_not_exists "no continuation is written" ".craft/.continuation"
  assert_not_contains "no builder is launched" "NEXT-LAUNCH" "$OUT"
  assert_eq "no chunk-1 snapshot is logged" "" "$(logged_tree chunk-1)"
  assert_eq "the chunk's work is kept" "chunk work" "$(cat src/new.txt)"
  # The chunk was marked complete, so the resume is at chunk 2.
  chmod 644 locked.txt
  rm -f "$MARK"
  run_cmd "$(fill "$RESUME_CMD") && echo NEXT-LAUNCH"
  assert_eq "the resume's check exits 0" "0" "$RC"
  assert_contains_literal "the resume takes chunk-1 fresh, not kept" "taken: chunk-1" "$OUT"
  NOW_TREE="$(bash "$REAL_SCRIPTS/fix-checks.sh" snapshot "$PROJ")"
  assert_eq "the tree logged holds the product files as they are now" "" \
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

begin_test "Resume: a chunk snapshot its close already took is kept as it was"
make_project resume-kept
good_start
echo "chunk work" > src/new.txt
run_cmd "$(fill "$CLOSE_CMD")"
CLOSED_TREE="$(logged_tree chunk-1)"
echo "later" > src/later.txt
run_cmd "$(fill "$RESUME_CMD") && echo NEXT-LAUNCH"
assert_eq "the call exits 0" "0" "$RC"
assert_contains_literal "it says kept" "kept: chunk-1" "$OUT"
assert_eq "the tree is still the one taken at the close" "$CLOSED_TREE" "$(logged_tree chunk-1)"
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

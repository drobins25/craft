#!/bin/bash
# test-story-snapshot.sh - Evals for hooks/scripts/story-snapshot.sh, which names
# moments of a story's build and shows what changed between two of them.
#
# Every project here lives in a folder made with mktemp, and TMPDIR points inside
# it, so the script's own diff folders and index files land there too and are
# removed with it. Nothing is written into the real repository.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

# STORY_SNAPSHOT_SCRIPT lets a broken copy be tried against the same tests.
SS="${STORY_SNAPSHOT_SCRIPT:-$SCRIPT_DIR/../plugins/craft/hooks/scripts/story-snapshot.sh}"
FIX_CHECKS="$SCRIPT_DIR/../plugins/craft/hooks/scripts/fix-checks.sh"
APPEND_EVENT="$SCRIPT_DIR/../plugins/craft/hooks/scripts/append-event.sh"

echo "=== test-story-snapshot.sh ==="
echo ""

ORIG_TMPDIR="${TMPDIR:-/tmp}"
SANDBOX=""
cleanup() { [ -n "$SANDBOX" ] && rm -rf "$SANDBOX"; export TMPDIR="$ORIG_TMPDIR"; }
trap cleanup EXIT

# A project with one commit, the user's own uncommitted work, a story with a
# start snapshot in its log.
#   $1 ignored | tracked : whether git ignores .craft/
#   $2 below (optional)  : the project root sits one folder below the git root
build_project() {
  [ -z "$SANDBOX" ] || rm -rf "$SANDBOX"
  export TMPDIR="$ORIG_TMPDIR"
  SANDBOX="$(mktemp -d)"
  SANDBOX="$(cd "$SANDBOX" && pwd -P)"
  mkdir -p "$SANDBOX/tmp"
  export TMPDIR="$SANDBOX/tmp"
  GITROOT="$SANDBOX/repo"
  PROJ="$GITROOT"
  [ "${2:-}" = below ] && PROJ="$GITROOT/app"
  mkdir -p "$PROJ/src" "$PROJ/with space" "$PROJ/.craft/design" "$PROJ/.craft/cycles/c1/stories"
  (
    cd "$GITROOT"
    git init -q .
    git config user.email "test@example.com"
    git config user.name "Test"
    [ "$1" = ignored ] && echo ".craft/" > .gitignore
    echo "outside" > outside.txt
  )
  (
    cd "$PROJ"
    echo "a" > src/a.txt
    echo "b" > src/b.txt
    echo "gone" > src/gone.txt
    echo "dirty" > src/dirty.txt
    echo "s" > "with space/f.txt"
    cat > .craft/cycles/c1/stories/s1.md <<'EOF'
---
name: s1
status: active
updated: 2026-01-01
planning_stage: done
---
# Story
- [ ] first
- [ ] second
Some line
EOF
    echo "other story" > .craft/cycles/c1/stories/s2.md
    echo 'CURRENT_STORY="s1"' > .craft/cycles/c1/.state
    echo "locked" > .craft/design/locked.md
    echo "gates: []" > .craft/quality.yaml
  )
  (cd "$GITROOT" && git add -A && git commit -qm init)
  (
    cd "$PROJ"
    echo "user edit" >> src/dirty.txt       # uncommitted before the start snapshot
    echo "user note" > pre.txt              # untracked before the start snapshot
  )
  STORY="$PROJ/.craft/cycles/c1/stories/s1.md"
  EVENTS="$PROJ/.craft/cycles/c1/.events"
  LOG="$EVENTS/s1.jsonl"
  START_ID="$(bash "$FIX_CHECKS" snapshot "$PROJ")"
  bash "$APPEND_EVENT" "$EVENTS" story_snapshot s1 snapshot="$START_ID"
}

# Runs the script; sets OUT (stdout), ERR (stderr) and RC (exit code).
run() {
  local errf="$SANDBOX/err.txt"
  OUT="$(bash "$SS" "$@" 2>"$errf")" && RC=0 || RC=$?
  ERR="$(cat "$errf")"
}

take() { run take "$STORY" "$PROJ" "$1"; }
changes() { run changes "$STORY" "$PROJ" "$@"; }

line_of() { # <label> : the first line of OUT that starts with it
  printf '%s\n' "$OUT" | grep -m1 -- "^$1" || true
}

# Everything after the first line starting with <label>, up to the next
# top-level line (one that does not start with two spaces).
section_of() {
  printf '%s\n' "$OUT" | awk -v l="$1" 'index($0, l) == 1 { on = 1; next } on && /^  / { print; next } { on = 0 }'
}

last_line() { printf '%s\n' "$OUT" | tail -1; }

# --- 1 ---
begin_test "after takes, the build's own grep still returns the start snapshot"
build_project ignored
take chunk-1
assert_exit_code "take exits 0" 0 "$RC"
assert_eq "take says so" "taken: chunk-1" "$OUT"
echo "x" >> "$PROJ/src/a.txt"
take chunk-2
GOT="$(grep -o '"snapshot":"[0-9a-f]*"' "$LOG" | tail -1 | cut -d'"' -f4)"
assert_eq "line 145's grep returns the start id" "$START_ID" "$GOT"
assert_eq "the log holds the start line and two named lines" "3" "$(wc -l < "$LOG" | tr -d ' ')"
assert_contains_literal "the named event has its own type" '"type":"story_snapshot_named"' "$(sed -n 2p "$LOG")"
assert_contains_literal "the event holds the name" '"name":"chunk-1"' "$(sed -n 2p "$LOG")"
echo ""

# --- 2 ---
begin_test "the same name twice is kept, not taken again"
build_project ignored
take chunk-1
BEFORE="$(cat "$LOG")"
echo "x" >> "$PROJ/src/a.txt"
take chunk-1
assert_exit_code "second take exits 0" 0 "$RC"
assert_eq "second take says kept" "kept: chunk-1" "$OUT"
assert_eq "the log is byte for byte the same" "$BEFORE" "$(cat "$LOG")"
take chunk-10
assert_eq "chunk-10 is a different name from chunk-1" "taken: chunk-10" "$OUT"
echo ""

# --- a story started twice ---
second_start() { bash "$APPEND_EVENT" "$EVENTS" story_snapshot s1 snapshot="$(bash "$FIX_CHECKS" snapshot "$PROJ")"; }

begin_test "a story started twice: a name can be taken again after the second start"
build_project ignored
echo "one" >> "$PROJ/src/a.txt"
take chunk-1
assert_eq "first start, first take" "taken: chunk-1" "$OUT"
second_start
echo "two" >> "$PROJ/src/a.txt"
take chunk-1
assert_eq "after the second start the name is free again" "taken: chunk-1" "$OUT"
assert_eq "the log holds two chunk-1 lines" "2" "$(grep -c '"name":"chunk-1"' "$LOG")"
echo "g" > "$PROJ/src/g.txt"
changes
assert_eq "from the second chunk-1" "from: chunk-1" "$(line_of 'from:')"
assert_eq "only the file added after it" "  src/g.txt  +1 -0 (new)" "$(section_of 'changed:')"
take chunk-1
assert_eq "a repeat within this start is kept" "kept: chunk-1" "$OUT"
assert_eq "and adds no line" "2" "$(grep -c '"name":"chunk-1"' "$LOG")"
echo ""

begin_test "a story started twice: start to chunk-1 compares the second start with the second chunk-1"
build_project ignored
echo "one" >> "$PROJ/src/a.txt"
take chunk-1
second_start
echo "two" >> "$PROJ/src/b.txt"
take chunk-1
echo "late" > "$PROJ/src/late.txt"
changes start chunk-1
assert_eq "only what changed between the second start and the second chunk-1" "  src/b.txt  +1 -0" "$(section_of 'changed:')"
changes chunk-1
assert_eq "chunk-1 to now: the later file" "  src/late.txt  +1 -0 (new)" "$(section_of 'changed:')"
echo ""

begin_test "a name taken before the second start is not found after it"
build_project ignored
take chunk-1
second_start
changes start chunk-1
assert_exit_code "exit 3" 3 "$RC"
assert_eq "stdout empty" "" "$OUT"
echo ""

begin_test "a resumed story (no second start line): a repeated take is kept"
build_project ignored
take chunk-1
echo "x" >> "$PROJ/src/a.txt"
take chunk-2
echo "y" >> "$PROJ/src/a.txt"
take chunk-1
assert_eq "kept" "kept: chunk-1" "$OUT"
assert_eq "no line added" "3" "$(wc -l < "$LOG" | tr -d ' ')"
echo ""

# --- 3 ---
begin_test "take refuses start, now and a bad name"
build_project ignored
take start
assert_exit_code "start is refused" 2 "$RC"
assert_contains "the message starts story-snapshot:" "^story-snapshot:" "$ERR"
assert_eq "nothing on stdout" "" "$OUT"
take now
assert_exit_code "now is refused" 2 "$RC"
take "Chunk 1"
assert_exit_code "a name with a capital and a space is refused" 2 "$RC"
assert_eq "the log still holds only the start line" "1" "$(wc -l < "$LOG" | tr -d ' ')"
echo ""

# --- 4 ---
begin_test "changes with no name compares the newest snapshot to now"
build_project ignored
echo "one" >> "$PROJ/src/a.txt"
take chunk-1
echo "two" >> "$PROJ/src/b.txt"
changes
assert_exit_code "exit 0" 0 "$RC"
assert_eq "story line" "story: s1" "$(line_of 'story:')"
assert_eq "from the newest snapshot" "from: chunk-1" "$(line_of 'from:')"
assert_eq "to now" "to: now" "$(line_of 'to:')"
assert_eq "one file, one added line" "changed: 1 files, +1 -0" "$(line_of 'changed:')"
assert_eq "only the later edit is listed" "  src/b.txt  +1 -0" "$(section_of 'changed:')"
echo ""

# --- 5 ---
begin_test "changes from start lists everything since, and leaves out work from before"
build_project ignored
echo "one" >> "$PROJ/src/a.txt"
take chunk-1
echo "two" >> "$PROJ/src/b.txt"
changes start
assert_eq "from start" "from: start" "$(line_of 'from:')"
assert_eq "two files" "changed: 2 files, +2 -0" "$(line_of 'changed:')"
assert_eq "both edits listed" "  src/a.txt  +1 -0
  src/b.txt  +1 -0" "$(section_of 'changed:')"
assert_not_contains "the file untracked before start is not listed" "pre.txt" "$OUT"
assert_not_contains "the file edited before start is not listed" "dirty.txt" "$OUT"
echo ""

# --- 6 ---
begin_test "changes between two names lists only what changed between them"
build_project ignored
echo "one" >> "$PROJ/src/a.txt"
take chunk-1
echo "two" >> "$PROJ/src/b.txt"
take chunk-2
echo "three" >> "$PROJ/src/gone.txt"
changes start chunk-1
assert_eq "to chunk-1" "to: chunk-1" "$(line_of 'to:')"
assert_eq "only a.txt" "  src/a.txt  +1 -0" "$(section_of 'changed:')"
changes chunk-1 chunk-2
assert_eq "from chunk-1 to chunk-2: only b.txt" "  src/b.txt  +1 -0" "$(section_of 'changed:')"
assert_eq "to chunk-2" "to: chunk-2" "$(line_of 'to:')"
echo ""

# --- 7 ---
begin_test "a name that is not in the log exits 3 with one stderr line and no stdout"
build_project ignored
changes start nosuch
assert_exit_code "exit 3" 3 "$RC"
assert_eq "one stderr line" "1" "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')"
assert_contains "it says so" "^story-snapshot:" "$ERR"
assert_eq "stdout empty" "" "$OUT"
changes nosuch
assert_exit_code "also as <from>: exit 3" 3 "$RC"
assert_eq "stdout empty" "" "$OUT"
echo ""

# --- 8 ---
begin_test "a snapshot whose tree is gone from git exits 3 with one stderr line"
build_project ignored
bash "$APPEND_EVENT" "$EVENTS" story_snapshot_named s1 name=ghost tree=0123456789abcdef0123456789abcdef01234567
changes ghost
assert_exit_code "exit 3 for a made-up named tree" 3 "$RC"
assert_eq "one stderr line" "1" "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')"
assert_eq "stdout empty" "" "$OUT"
build_project ignored
bash "$APPEND_EVENT" "$EVENTS" story_snapshot s1 snapshot=0123456789abcdef0123456789abcdef01234567
changes start
assert_exit_code "exit 3 for a made-up start tree" 3 "$RC"
assert_eq "one stderr line" "1" "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')"
assert_eq "stdout empty" "" "$OUT"
build_project ignored
rm -f "$LOG"
changes
assert_exit_code "no snapshot in the log at all: exit 3" 3 "$RC"
assert_eq "stdout empty" "" "$OUT"
echo ""

# --- 9 ---
begin_test "a path with a space is listed as it is"
build_project ignored
take chunk-1
echo "more" >> "$PROJ/with space/f.txt"
echo "n" > "$PROJ/with space/new file.txt"
changes
assert_eq "both paths, spaces intact" "  with space/f.txt  +1 -0
  with space/new file.txt  +1 -0 (new)" "$(section_of 'changed:')"
echo ""

# --- 10 ---
begin_test "a project root below the git root"
build_project ignored below
take chunk-1
echo "in" >> "$PROJ/src/a.txt"
echo "out" >> "$GITROOT/outside.txt"
changes
assert_exit_code "exit 0" 0 "$RC"
assert_eq "only the file inside the project root, relative to it" "  src/a.txt  +1 -0" "$(section_of 'changed:')"
changes start
assert_eq "from start: the same" "  src/a.txt  +1 -0" "$(section_of 'changed:')"
assert_not_contains "the user's earlier work is not listed" "pre.txt" "$OUT"
echo ""

# --- .craft/ is left out, tracked or ignored ---
for MODE in tracked ignored; do
begin_test ".craft/ changes appear nowhere in the output ($MODE)"
build_project "$MODE"
take chunk-1
sed -i.bak 's/^- \[ \] first/- [x] first/' "$STORY"; rm -f "$STORY.bak"
echo "rule" >> "$PROJ/.craft/design/locked.md"
echo "more" >> "$PROJ/.craft/cycles/c1/stories/s2.md"
echo "new" > "$PROJ/.craft/notes.md"
changes
assert_exit_code "exit 0" 0 "$RC"
assert_eq "exactly the six fixed lines" "story: s1
from: chunk-1
to: now
changed: 0 files, +0 -0
diff: none" "$OUT"
changes start
assert_eq "the same from start" "story: s1
from: start
to: now
changed: 0 files, +0 -0
diff: none" "$OUT"
echo "p" >> "$PROJ/src/a.txt"
changes
assert_eq "with a product file changed, only it is listed" "  src/a.txt  +1 -0" "$(section_of 'changed:')"
assert_not_contains "no .craft path in the output" "craft" "$(printf '%s\n' "$OUT" | grep -v '^diff:')"
DIFF="$(last_line | sed 's/^diff: //')"
assert_file_exists "the diff file exists" "$DIFF"
assert_contains "the diff holds the product edit" "^+p" "$(cat "$DIFF")"
assert_not_contains "the diff mentions no .craft path" "\.craft" "$(cat "$DIFF")"
assert_not_contains "the diff holds no rule edit" "^+rule" "$(cat "$DIFF")"
echo ""
done

begin_test "the take event holds the name and the tree and nothing else"
build_project ignored
take chunk-1
EV="$(sed -n 2p "$LOG")"
TREE_ID="$(printf '%s\n' "$EV" | sed -n 's/.*"tree":"\([0-9a-f]*\)".*/\1/p')"
assert_contains "the tree id is a hex id" '^[0-9a-f]\{40,64\}$' "$TREE_ID"
assert_contains_literal "data is exactly name and tree" "\"data\":{\"name\":\"chunk-1\",\"tree\":\"$TREE_ID\"}}" "$EV"
assert_not_contains "no copies key" "copies" "$EV"
assert_not_contains "no at key" '"at"' "$EV"
echo ""

# --- 14 ---
begin_test "the last line is diff: with an absolute path to a real file, or diff: none"
build_project ignored
take chunk-1
echo "x" >> "$PROJ/src/a.txt"
changes
assert_contains "the last line starts diff: /" "^diff: /" "$(last_line)"
DIFF="$(last_line | sed 's/^diff: //')"
assert_file_exists "the diff file exists" "$DIFF"
[ -s "$DIFF" ] && assert_eq "the diff file is not empty" "ok" "ok" || assert_eq "the diff file is not empty" "ok" "empty"
assert_contains "it is a unified diff of the edit" "^+x" "$(cat "$DIFF")"
assert_eq "it is called changes.diff" "changes.diff" "$(basename "$DIFF")"
case "$DIFF" in "$PROJ"/*) assert_eq "the diff folder is outside the project" "outside" "inside" ;;
  *) assert_eq "the diff folder is outside the project" "outside" "outside" ;; esac
build_project ignored
take chunk-1
changes
assert_eq "last line when nothing changed" "diff: none" "$(last_line)"
assert_eq "counts read zero" "changed: 0 files, +0 -0" "$(line_of 'changed:')"
assert_eq "no diff folder is left behind" "0" "$(find "$TMPDIR" -name 'story-snapshot-*' | wc -l | tr -d ' ')"
echo ""

# --- 15 ---
begin_test "a new file and a deleted file carry (new) and (deleted)"
build_project ignored
take chunk-1
echo "n" > "$PROJ/src/new.txt"
rm "$PROJ/src/gone.txt"
changes
assert_eq "both marked" "  src/gone.txt  +0 -1 (deleted)
  src/new.txt  +1 -0 (new)" "$(section_of 'changed:')"
assert_eq "totals" "changed: 2 files, +1 -1" "$(line_of 'changed:')"
echo ""

begin_test "a binary file says binary"
build_project ignored
take chunk-1
printf '\000\001\002\003' > "$PROJ/src/blob.bin"
changes
assert_eq "binary where the counts go" "  src/blob.bin  binary (new)" "$(section_of 'changed:')"
echo ""

# --- 16 ---
begin_test "a bad call exits 2"
build_project ignored
NOREPO="$SANDBOX/norepo"
mkdir -p "$NOREPO/.craft/cycles/c1/stories"
echo "# s" > "$NOREPO/.craft/cycles/c1/stories/s1.md"
run take "$NOREPO/.craft/cycles/c1/stories/s1.md" "$NOREPO" chunk-1
assert_exit_code "take outside a git repository" 2 "$RC"
assert_contains "named on stderr" "^story-snapshot:" "$ERR"
run changes "$NOREPO/.craft/cycles/c1/stories/s1.md" "$NOREPO"
assert_exit_code "changes outside a git repository" 2 "$RC"
run take "$PROJ/.craft/cycles/c1/stories/none.md" "$PROJ" chunk-1
assert_exit_code "take with a missing story file" 2 "$RC"
run changes "$PROJ/.craft/cycles/c1/stories/none.md" "$PROJ"
assert_exit_code "changes with a missing story file" 2 "$RC"
run changes "$STORY" "$SANDBOX/no-such-folder"
assert_exit_code "a project root that is not a folder" 2 "$RC"
run
assert_exit_code "no arguments" 2 "$RC"
assert_contains "the header is printed" "story-snapshot.sh take" "$OUT"
run frobnicate
assert_exit_code "an unknown command" 2 "$RC"
assert_contains "the header is printed" "story-snapshot.sh changes" "$OUT"
run take "$STORY" "$PROJ"
assert_exit_code "take without a name" 2 "$RC"
run changes "$STORY" "$PROJ" a b c
assert_exit_code "changes with too many arguments" 2 "$RC"
echo ""

begin_test "a project-relative story path is found from a folder below the project root"
build_project ignored
(cd "$PROJ/src" && bash "$SS" changes ".craft/cycles/c1/stories/s1.md" "$PROJ" >"$SANDBOX/rel.out" 2>"$SANDBOX/rel.err") && RC=0 || RC=$?
assert_exit_code "changes from src/ with the relative path exits 0" 0 "$RC"
assert_contains "it names the story" "^story: s1" "$(cat "$SANDBOX/rel.out")"
echo ""

begin_test "a .craft linked from another checkout: take and changes run for this checkout"
build_project ignored
OTHER="$SANDBOX/other"
mkdir -p "$OTHER"
mv "$PROJ/.craft" "$OTHER/.craft" && ln -s "$OTHER/.craft" "$PROJ/.craft"
echo "new here" > "$PROJ/src/here.txt"
take chunk-1
assert_exit_code "take exits 0" 0 "$RC"
assert_eq "take prints taken" "taken: chunk-1" "$OUT"
changes start
assert_exit_code "changes exits 0" 0 "$RC"
assert_contains "this checkout's new file is listed" "^  src/here.txt  +1 -0 (new)$" "$OUT"
run changes "$STORY" "$OTHER" start
assert_exit_code "run for the checkout the link points to: exit 2" 2 "$RC"
assert_contains "it names the story's own root" "the story's project root is $PROJ" "$ERR"
echo ""

# --- 17 ---
begin_test "take when the log cannot be written exits 2"
build_project ignored
rm -rf "$EVENTS"
echo "not a folder" > "$EVENTS"
take chunk-1
assert_exit_code "exit 2, not a silent success" 2 "$RC"
assert_contains "named on stderr" "^story-snapshot:" "$ERR"
assert_eq "nothing on stdout" "" "$OUT"
build_project ignored
rm -rf "$EVENTS"
mkdir -p "$LOG"
take chunk-1
assert_exit_code "a log that is a folder: exit 2" 2 "$RC"
echo ""

# --- extra ---
begin_test "take and changes leave the project's files, index and ignored folder alone"
build_project ignored
(cd "$PROJ" && git status --porcelain) > "$SANDBOX/status.before"
(cd "$GITROOT" && git diff --cached --name-only) > "$SANDBOX/staged.before"
FILES_BEFORE="$(cd "$PROJ" && find . -path ./.git -prune -o -type f -print | grep -v '/.events/' | sort | xargs -I{} shasum {} 2>/dev/null)"
take chunk-1
echo "e" >> "$PROJ/src/a.txt"
changes start
changes
FILES_AFTER="$(cd "$PROJ" && find . -path ./.git -prune -o -type f -print | grep -v '/.events/' | sort | xargs -I{} shasum {} 2>/dev/null)"
echo "x" > /dev/null
(cd "$PROJ" && git status --porcelain) > "$SANDBOX/status.after"
(cd "$GITROOT" && git diff --cached --name-only) > "$SANDBOX/staged.after"
# the one edit above is the only difference
assert_contains "only src/a.txt differs in git status" "src/a.txt" "$(diff "$SANDBOX/status.before" "$SANDBOX/status.after" || true)"
assert_eq "nothing staged" "$(cat "$SANDBOX/staged.before")" "$(cat "$SANDBOX/staged.after")"
assert_eq "no file but the edited one changed" "1" "$(diff <(echo "$FILES_BEFORE") <(echo "$FILES_AFTER") | grep -c '^>' | tr -d ' ')"
assert_eq "no file appeared in .craft besides the log" "" \
  "$(cd "$PROJ/.craft" && find . -newer "$SANDBOX/status.before" -type f | grep -v '^./cycles/c1/.events/' || true)"
echo ""

begin_test "run under /bin/bash (3.2 on macOS) gives the same answer"
build_project ignored
take chunk-1
echo "x" >> "$PROJ/src/a.txt"
OUT="$(/bin/bash "$SS" changes "$STORY" "$PROJ" 2>&1)" || true
assert_contains "changed line" "^changed: 1 files, +1 -0" "$OUT"
echo ""

finish_tests "test-story-snapshot"

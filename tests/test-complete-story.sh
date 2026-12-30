#!/bin/bash
# test-complete-story.sh — Tests for complete-story.sh
# Validates story completion: status transition, state cleanup

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

COMPLETE_STORY_SCRIPT="$SCRIPTS_DIR/complete-story.sh"
CHECK_PACKET_SCRIPT="$SCRIPTS_DIR/check-packet.sh"

# The commit list the build sends on standard input. A project's list is kept
# outside its folder, under the folder's name, so no test reads another's.
LIST_DIR=$(make_tmp)
list_file() { echo "$LIST_DIR/${TEST_DIR##*/}"; }
# complete_story [args]: the build's call, with the project's list on standard
# input, or an empty input when the test wrote none.
complete_story() {
  local in; in=$(list_file)
  [ -f "$in" ] || in=/dev/null
  bash "$COMPLETE_STORY_SCRIPT" "$@" < "$in"
}

# A build commits only on a full run taken after its last change: take one, the way
# Story Final does, so .craft/.full-run.<story name> covers the files as they are now.
record_full_run() { # <project-dir> <story-file>
  local out; out=$(mktemp -d)
  bash "$CHECK_PACKET_SCRIPT" build "$2" "$1" "$out" >/dev/null 2>&1 || true
  rm -rf "$out"
}

# A refused completion changes nothing: the story stays active, and no commit
# is made.
assert_still_active() { # <label> <test-dir> <story-file> <commits expected>
  local status
  status=$(grep "^status:" "$3" | sed 's/status: *//')
  assert_eq "$1: story is still active" "active" "$status"
  assert_eq "$1: no story commit" "$4" "$(cd "$2" && git log --oneline | wc -l | tr -d ' ')"
}

# --- Tests ---

echo "=== test-complete-story.sh ==="
echo ""

# Test 1: Happy path — active story becomes complete, state cleared
begin_test "Happy path — story status set to complete"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
trap 'cleanup_test_dir; rm_tmp "$LIST_DIR"' EXIT
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"

set +e
RESULT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"

# Story status should be complete
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "story status is complete" "complete" "$STATUS"

cleanup_test_dir
echo ""

# Test 4: Closes only this session's gate naming the story
begin_test "Removes this session's gate naming the story, keeps B's and a gate naming docs"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
CANON_STORY="$(cd "$(dirname "$STORY_FILE")" && pwd -P)/1-login-form.md"
mkdir -p "$TEST_DIR/.craft/.gate"
printf '%s\n' "$CANON_STORY" > "$TEST_DIR/.craft/.gate/craft-test-session"
printf '%s\n' "$CANON_STORY" > "$TEST_DIR/.craft/.gate/other-session"

set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
set -e

assert_file_not_exists "this session's gate removed" "$TEST_DIR/.craft/.gate/craft-test-session"
assert_eq "session B's gate untouched" "$CANON_STORY" "$(cat "$TEST_DIR/.craft/.gate/other-session")"
cleanup_test_dir

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
mkdir -p "$TEST_DIR/.craft/.gate"
printf 'docs\n' > "$TEST_DIR/.craft/.gate/craft-test-session"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
set -e
assert_eq "a gate naming docs stays" "docs" "$(cat "$TEST_DIR/.craft/.gate/craft-test-session")"

cleanup_test_dir
echo ""

# Test 4b: Story end never fails on a missing session id
begin_test "Completes with the session id unset"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"

set +e
RESULT=$(cd "$TEST_DIR" && env -u CLAUDE_CODE_SESSION_ID bash "$COMPLETE_STORY_SCRIPT" "$STORY_FILE" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "last line unchanged" "Story completed: $STORY_FILE" "$(printf '%s\n' "$RESULT" | tail -1)"
assert_eq "status is complete" "complete" "$(grep '^status:' "$STORY_FILE" | sed 's/status: *//')"

cleanup_test_dir
echo ""

# Test 5: Missing file — exits 1
begin_test "Missing file — exits 1"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(cd "$TEST_DIR" && complete_story "$TEST_DIR/nonexistent.md" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 for missing file" "1" "$EXIT_CODE"

rm -rf "$TEST_DIR"
echo ""

# Test 6: No arguments — exits 1
begin_test "No arguments — exits 1"

set +e
RESULT=$(complete_story 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 with no args" "1" "$EXIT_CODE"
echo ""

# --- Manifest staging tests (commit custody) ---

# Test 7: Manifest staging — only manifest paths staged, untracked untouched
begin_test "Manifest staging — stages only manifest paths, leaves untracked untouched"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"

echo "tracked change" >> "$TEST_DIR/f1.txt"
echo "SECRET=hunter2" > "$TEST_DIR/secret.env"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"

set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
COMMIT_COUNT=$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')
assert_eq "story commit created" "2" "$COMMIT_COUNT"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_contains "commit contains f1.txt" "f1.txt" "$COMMITTED"
if echo "$COMMITTED" | grep -q "secret.env"; then
  echo "  FAIL: secret.env was swept into the commit"
  FAIL=$((FAIL + 1))
else
  echo "  PASS: secret.env not in commit"
  PASS=$((PASS + 1))
fi
UNTRACKED=$(cd "$TEST_DIR" && git status --porcelain secret.env)
assert_contains "secret.env still untracked" "?? secret.env" "$UNTRACKED"

cleanup_test_dir
echo ""

begin_test "A finished story's commit holds no .craft/ path; the story file stays on disk at status: complete"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
STORY_REL=".craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"

echo "feature" > "$TEST_DIR/f1.txt"
printf -- '- [x] ticked at Story Final\n' >> "$STORY_FILE"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"

set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_contains "commit contains f1.txt" "f1.txt" "$COMMITTED"
assert_not_contains "the commit holds no .craft/ path" ".craft/" "$COMMITTED"
assert_eq "the story file is at status: complete on disk" "status: complete" "$(grep -m1 '^status:' "$STORY_FILE")"
assert_eq "with its Story Final edit, on disk" "- [x] ticked at Story Final" "$(tail -1 "$STORY_FILE")"
assert_contains "the story file is left for the user to commit" "$STORY_REL" "$(cd "$TEST_DIR" && git status --porcelain -- "$STORY_REL")"

# Listed as well: still left out of the commit.
cleanup_test_dir
TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "feature" > "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n%s\n' "$STORY_REL" > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "listed too: exits 0" "0" "$EXIT_CODE"
assert_eq "listed too: the commit holds the work only" "f1.txt" "$(cd "$TEST_DIR" && git show --name-only --format= HEAD)"

cleanup_test_dir
echo ""

begin_test "A .craft/ deeper in the project, named in the list, is not committed"
TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
mkdir -p "$TEST_DIR/apps/a/.craft/backlog"
echo "before" > "$TEST_DIR/apps/a/.craft/backlog/login.md"
git_init_repo "$TEST_DIR"
echo "feature" > "$TEST_DIR/f1.txt"
echo "changed" >> "$TEST_DIR/apps/a/.craft/backlog/login.md"
printf 'story: 1-login-form\nf1.txt\napps/a/.craft/backlog/login.md\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "nested: exits 0" "0" "$EXIT_CODE"
assert_eq "nested: the commit holds the work only" "f1.txt" "$(cd "$TEST_DIR" && git show --name-only --format= HEAD)"
assert_contains "nested: the nested .craft/ file is left for the user" "apps/a/.craft/backlog/login.md" "$(cd "$TEST_DIR" && git status --porcelain -- apps/a/.craft)"
cleanup_test_dir
echo ""

begin_test "A list of only .craft/ paths commits nothing; the story still completes and its files stay on disk"
TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
BEFORE=$(cd "$TEST_DIR" && git rev-parse HEAD)
echo "learnings: []" > "$TEST_DIR/.craft/.learnings.yaml"
echo "a failure" > "$TEST_DIR/.craft/cycles/1-test-cycle/.failures"
printf 'story: 1-login-form\n%s\n.craft/.learnings.yaml\n.craft/cycles/1-test-cycle/.failures\n' "$STORY_REL" > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "only .craft/: exits 0" "0" "$EXIT_CODE"
assert_eq "only .craft/: no commit made" "$BEFORE" "$(cd "$TEST_DIR" && git rev-parse HEAD)"
assert_eq "only .craft/: the story is complete" "status: complete" "$(grep -m1 '^status:' "$STORY_FILE")"
assert_file_exists "only .craft/: learnings stay on disk" "$TEST_DIR/.craft/.learnings.yaml"
assert_file_exists "only .craft/: failures stay on disk" "$TEST_DIR/.craft/cycles/1-test-cycle/.failures"

cleanup_test_dir
echo ""

# Test 8: Gitignored manifest entry — skipped with warning, commit proceeds
begin_test "Gitignored manifest entry — skip-and-warn, commit proceeds"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
echo "build/" > "$TEST_DIR/.gitignore"
git_init_repo "$TEST_DIR"

echo "feature" > "$TEST_DIR/f1.txt"
mkdir -p "$TEST_DIR/build" && echo "output" > "$TEST_DIR/build/out.log"
printf 'story: 1-login-form\nf1.txt\nbuild/out.log\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"

set +e
STDERR_OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1 >/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "warns about gitignored entry" "skipping gitignored commit list entry" "$STDERR_OUT"
COMMIT_COUNT=$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')
assert_eq "commit still created" "2" "$COMMIT_COUNT"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_contains "commit contains f1.txt" "f1.txt" "$COMMITTED"
assert_not_contains "the ignored file is not committed" "build/" "$COMMITTED"

cleanup_test_dir
echo ""

# Test 9: A manifest line git has no record of — refused, nothing changes
begin_test "Manifest line git has no record of — refused with exit 5, story still active"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"

echo "feature" > "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\ndoes-not-exist.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"

set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "names the failing entry" "failed to stage commit list entry 'does-not-exist.txt'" "$OUT"
assert_still_active "bad line" "$TEST_DIR" "$STORY_FILE" "1"

cleanup_test_dir
echo ""

# Test 9b: A manifest entry that is the OLD name of a staged rename is skipped, not an abort
begin_test "Manifest entry that git already recorded as a staged-rename source is skipped - the rename rides the commit"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
echo "feature" > "$TEST_DIR/old-name.txt"
git_init_repo "$TEST_DIR"
(cd "$TEST_DIR" && git mv old-name.txt new-name.txt)
# The story-final manifest can carry the OLD name when a chunk spec listed a
# file the implementer later renamed - so both names land in the manifest.
printf 'story: 1-login-form\nold-name.txt\nnew-name.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"

set +e
STDERR_OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1 >/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 - a staged-rename source is not a bad manifest line" "0" "$EXIT_CODE"
if echo "$STDERR_OUT" | grep -q "failed to stage commit list entry"; then
  echo "  FAIL: stderr reports a staging failure for the renamed-away path"
  FAIL=$((FAIL + 1))
else
  echo "  PASS: no staging failure reported for the renamed-away path"
  PASS=$((PASS + 1))
fi
COMMIT_COUNT=$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')
assert_eq "the story commit was made" "2" "$COMMIT_COUNT"
RENAME_IN_COMMIT=$(cd "$TEST_DIR" && git show --name-status --format= -M HEAD | grep -c $'^R[0-9]*\told-name.txt\tnew-name.txt$' || true)
assert_eq "the commit carries the rename old-name.txt -> new-name.txt" "1" "$RENAME_IN_COMMIT"
MISSING_STILL_ABORTS=$(cd "$TEST_DIR" && git diff --cached --name-status -M | awk -F'\t' '$1 ~ /^R/ {print $2}' | grep -c 'does-not-exist' || true)
assert_eq "a path git never recorded is not mistaken for a rename source" "0" "$MISSING_STILL_ABORTS"

cleanup_test_dir
echo ""

# Test 9c: A manifest entry already staged as a deletion (git rm) is skipped, not an abort
begin_test "Manifest entry that git already recorded as a staged deletion is skipped - the deletion rides the commit"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
echo "retired" > "$TEST_DIR/gone.txt"
echo "feature" > "$TEST_DIR/f1.txt"
git_init_repo "$TEST_DIR"
echo "changed" >> "$TEST_DIR/f1.txt"
# An implementer that retires a tracked file with `git rm` leaves it in the
# index as a staged deletion and out of the worktree - the manifest still
# names it because the chunk spec listed it as a delete target.
(cd "$TEST_DIR" && git rm -q gone.txt)
printf 'story: 1-login-form\nf1.txt\ngone.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"

set +e
STDERR_OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1 >/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0 - a staged deletion is not a bad manifest line" "0" "$EXIT_CODE"
if echo "$STDERR_OUT" | grep -q "failed to stage commit list entry"; then
  echo "  FAIL: stderr reports a staging failure for the git-rm'd path"
  FAIL=$((FAIL + 1))
else
  echo "  PASS: no staging failure reported for the git-rm'd path"
  PASS=$((PASS + 1))
fi
COMMIT_COUNT=$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')
assert_eq "the story commit was made" "2" "$COMMIT_COUNT"
DELETION_IN_COMMIT=$(cd "$TEST_DIR" && git show --name-status --format= HEAD | grep -c $'^D\tgone.txt$' || true)
assert_eq "the commit carries the deletion of gone.txt" "1" "$DELETION_IN_COMMIT"
F1_IN_COMMIT=$(cd "$TEST_DIR" && git show --name-status --format= HEAD | grep -c $'^M\tf1.txt$' || true)
assert_eq "the commit still carries the ordinary modified entry" "1" "$F1_IN_COMMIT"

cleanup_test_dir
echo ""

# Test 10: Malformed manifest (comma body line) — refused, nothing changes
begin_test "Malformed manifest (unsplit comma line) — refused with exit 5, story still active"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"

printf 'story: 1-login-form\nsrc/a.ts,src/b.ts,tests/c.sh\n' > "$(list_file)"

set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "says the list is malformed" "refused: malformed commit list" "$OUT"
assert_still_active "malformed" "$TEST_DIR" "$STORY_FILE" "1"

cleanup_test_dir
echo ""

# Test 11: Story-identity mismatch — refused, nothing changes
begin_test "Manifest for another story — refused with exit 5, story still active"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
git_init_repo "$TEST_DIR"

echo "feature" > "$TEST_DIR/f1.txt"
printf 'story: other-story\nf1.txt\n' > "$(list_file)"

set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "names both stories" "is for story 'other-story', not '1-login-form'" "$OUT"
assert_still_active "other story" "$TEST_DIR" "$STORY_FILE" "1"

cleanup_test_dir
echo ""

# Test 12: Absent manifest in a git repository — refused; --no-commit completes with no commit
begin_test "Absent manifest — refused with exit 5; --no-commit completes with no commit and no sweep"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"

echo "SECRET=hunter2" > "$TEST_DIR/secret.env"

set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "no manifest: exits 5" "5" "$EXIT_CODE"
assert_contains "no manifest: says so" "refused: no commit list was given for this story" "$OUT"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "no manifest: story is still active" "active" "$STATUS"

set +e
OUT=$(cd "$TEST_DIR" && complete_story --no-commit "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "--no-commit: exits 0" "0" "$EXIT_CODE"
COMMIT_COUNT=$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')
assert_eq "--no-commit: no commit created" "1" "$COMMIT_COUNT"
UNTRACKED=$(cd "$TEST_DIR" && git status --porcelain secret.env)
assert_contains "--no-commit: untracked secret never swept" "?? secret.env" "$UNTRACKED"

cleanup_test_dir
echo ""

# Test 13: Dashboard page never opened — the one-shot offer flag prints
begin_test "Dashboard offer flag prints when the page has never been created"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"

set +e
STDOUT_OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "offer flag printed" "DASHBOARD_OFFER=1" "$STDOUT_OUT"
assert_contains "story-completed line survives the addition" "Story completed:" "$STDOUT_OUT"

cleanup_test_dir
echo ""

# Test 14: Dashboard page already exists — the offer never fires again
begin_test "Dashboard offer flag is absent once the page exists"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
touch "$TEST_DIR/.craft/dashboard.html"

set +e
STDOUT_OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_not_contains "no offer flag once the page exists" "DASHBOARD_OFFER=1" "$STDOUT_OUT"

cleanup_test_dir
echo ""

# Test 15: Refused commit — no offer flag rides the refusal
begin_test "Dashboard offer flag never prints on a refused commit"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
printf 'story: other-story\nf1.txt\n' > "$(list_file)"

set +e
STDOUT_OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 5" "5" "$EXIT_CODE"
assert_not_contains "no offer flag on the refused path" "DASHBOARD_OFFER=1" "$STDOUT_OUT"

cleanup_test_dir
echo ""

# Test 15a2: A first story in a repo that has no index yet still creates the shared index
begin_test "The first story in a repo with no index creates the shared index and leaves a clean status"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
(cd "$TEST_DIR" && git init -q && git config user.name "craft-test" && git config user.email "craft-test@example.com")
echo "story work" > "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
assert_file_not_exists "no index before the story completes" "$TEST_DIR/.git/index"

set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_not_contains "no shared-index warning" "shared index could not be updated" "$OUT"
assert_file_exists "the shared index now exists" "$TEST_DIR/.git/index"
assert_eq "the story's file is tracked once, not deleted and untracked" "" "$(cd "$TEST_DIR" && git status --short -- f1.txt)"

cleanup_test_dir
echo ""

# Test 15b: Work someone else staged stays out of the story's commit, and stays staged
begin_test "A file staged before the story completes is not committed with it and stays staged"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "story work" >> "$TEST_DIR/f1.txt"
echo "another session's work" > "$TEST_DIR/unrelated.txt"
(cd "$TEST_DIR" && git add unrelated.txt)
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"

set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_contains "the commit holds the story's file" "f1.txt" "$COMMITTED"
assert_not_contains "the commit leaves the staged file out" "unrelated.txt" "$COMMITTED"
STAGED=$(cd "$TEST_DIR" && git diff --cached --name-only)
assert_eq "the other file is still staged, and only it" "unrelated.txt" "$STAGED"

cleanup_test_dir
echo ""

# Test 15c: A failed git commit changes nothing, and a later try completes the story
begin_test "git commit fails — refused with exit 5, story still active; once it can commit, it completes"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "story work" >> "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
# No author identity: git commit refuses.
(cd "$TEST_DIR" && git config user.useConfigOnly true && git config --unset user.name && git config --unset user.email)

set +e
OUT=$(cd "$TEST_DIR" && HOME="$TEST_DIR" XDG_CONFIG_HOME="$TEST_DIR" GIT_CONFIG_GLOBAL=/dev/null \
  GIT_AUTHOR_NAME= GIT_AUTHOR_EMAIL= GIT_COMMITTER_NAME= GIT_COMMITTER_EMAIL= \
  complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "reports the commit failure" "refused: git commit failed" "$OUT"
assert_still_active "failed commit" "$TEST_DIR" "$STORY_FILE" "1"

(cd "$TEST_DIR" && git config user.name "craft-test" && git config user.email "craft-test@example.com")
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "retry: exits 0" "0" "$EXIT_CODE"
assert_eq "retry: the story is committed" "2" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "retry: story is complete" "complete" "$STATUS"

cleanup_test_dir
echo ""

# Test 19: A file changed after the full run blocks the commit, and nothing changes
begin_test "A manifest file changed after the full run - refused with exit 4, story still active, nothing committed"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "feature" >> "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
echo "a correction after the run" >> "$TEST_DIR/f1.txt"

set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 4" "4" "$EXIT_CODE"
assert_contains "names the changed file" "f1.txt" "$OUT"
assert_contains "says nothing was marked or committed" "Nothing was marked complete or committed." "$OUT"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "story is still active" "active" "$STATUS"
COMMIT_COUNT=$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')
assert_eq "no story commit" "1" "$COMMIT_COUNT"

# The full run taken again after the correction covers it
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "after a fresh run: exits 0" "0" "$EXIT_CODE"
COMMIT_COUNT=$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')
assert_eq "after a fresh run: the story is committed" "2" "$COMMIT_COUNT"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_not_contains "the record is never committed" ".full-run" "$COMMITTED"
if [ -f "$TEST_DIR/.craft/.full-run.1-login-form" ]; then
  echo "  FAIL: the record is left behind after the commit"; FAIL=$((FAIL + 1))
else
  echo "  PASS: the record is removed after the commit"; PASS=$((PASS + 1))
fi

cleanup_test_dir
echo ""

# Test 20: No run on record, or a run with no fingerprint, never commits
begin_test "No full run on record - exit 4; a run with no fingerprint - exit 5; nothing changes"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "feature" >> "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"

set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "no record: exits 4" "4" "$EXIT_CODE"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "no record: story is still active" "active" "$STATUS"

printf 'story: 1-login-form\nexit: 0\nfingerprint: none (git could not read every file)\n' > "$TEST_DIR/.craft/.full-run.1-login-form"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "no fingerprint: exits 5" "5" "$EXIT_CODE"
assert_contains "no fingerprint: says it cannot verify" "cannot verify:" "$OUT"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "no fingerprint: story is still active" "active" "$STATUS"
COMMIT_COUNT=$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')
assert_eq "no fingerprint: no story commit" "1" "$COMMIT_COUNT"

cleanup_test_dir
echo ""

# Test 21: Outside a git repository there is no commit to guard - behavior as before
begin_test "Manifest outside a git repository - no check, story completes as before"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
echo "feature" > "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"

set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
if [ "$EXIT_CODE" = "4" ] || [ "$EXIT_CODE" = "5" ]; then
  echo "  FAIL: the check ran outside a git repository (exit $EXIT_CODE)"; FAIL=$((FAIL + 1))
else
  echo "  PASS: the check does not run outside a git repository"; PASS=$((PASS + 1))
fi
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "story is marked complete as before" "complete" "$STATUS"

cleanup_test_dir
echo ""

# Test 22: Another session commits while the story's commit is being built
# A stand-in git on PATH makes "another session's" commit right before the story's
# commit object is made, which is the window between building the story's index
# and publishing it. The other commit must survive.
make_race_git() { # <bin-dir> <repo>: git that commits another file before the story commit is made
  local real; real=$(command -v git)
  mkdir -p "$1"
  cat > "$1/git" <<EOF
#!/bin/bash
if { [ "\$1" = "commit-tree" ] || [ "\$1" = "commit" ]; } && { [ ! -f "$1/raced" ] || [ "\${RACE_ALWAYS:-0}" = 1 ]; }; then
  n=\$(( \$(cat "$1/count" 2>/dev/null || echo 0) + 1 )); echo "\$n" > "$1/count"; touch "$1/raced"
  ( unset GIT_INDEX_FILE; cd "$2" && echo "other \$n" > "other-\$n.txt" && "$real" add -- "other-\$n.txt" \\
      && "$real" commit -q --no-verify -m "other session \$n" ) >/dev/null 2>&1
fi
exec "$real" "\$@"
EOF
  chmod +x "$1/git"
}

begin_test "Another session commits mid-way - its commit survives under the story's commit"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "story work" >> "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
RACE_BIN="$(mktemp -d)"; make_race_git "$RACE_BIN" "$TEST_DIR"

set +e
OUT=$(cd "$TEST_DIR" && PATH="$RACE_BIN:$PATH" complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "the other session committed once" "1" "$(cat "$RACE_BIN/count" 2>/dev/null)"
LOG=$(cd "$TEST_DIR" && git log --format=%s)
assert_eq "the story commit sits on top of the other commit" "feat: Login Form|other session 1|init" "$(echo "$LOG" | tr '\n' '|' | sed 's/|$//')"
assert_eq "the other session's file is still in HEAD" "other 1" "$(cd "$TEST_DIR" && git show HEAD:other-1.txt 2>/dev/null)"
assert_contains "the story's change is in HEAD" "story work" "$(cd "$TEST_DIR" && git show HEAD:f1.txt 2>/dev/null)"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "story is complete" "complete" "$STATUS"

rm -rf "$RACE_BIN"
cleanup_test_dir
echo ""

# Test 23: The branch keeps moving - refused, the other commits survive, nothing else changes
begin_test "The branch moves on every try - refused with exit 5, story still active, other commits kept"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "story work" >> "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
RACE_BIN="$(mktemp -d)"; make_race_git "$RACE_BIN" "$TEST_DIR"

set +e
OUT=$(cd "$TEST_DIR" && RACE_ALWAYS=1 PATH="$RACE_BIN:$PATH" complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e

assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "says the branch kept moving" "the branch moved while the story was being committed, twice" "$OUT"
LOG=$(cd "$TEST_DIR" && git log --format=%s)
assert_eq "only the other session's commits are on the branch" "other session 2|other session 1|init" "$(echo "$LOG" | tr '\n' '|' | sed 's/|$//')"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "story is still active" "active" "$STATUS"

rm -rf "$RACE_BIN"
cleanup_test_dir
echo ""

# Test 24: A rename whose source the commit adds on its own is checked against the full run too
begin_test "Manifest lists only a rename's new name - the old name is checked against the full run"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
echo "feature" > "$TEST_DIR/old-name.txt"
git_init_repo "$TEST_DIR"
(cd "$TEST_DIR" && git mv old-name.txt new-name.txt)
printf 'story: 1-login-form\nnew-name.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
echo "written after the run" > "$TEST_DIR/old-name.txt"

set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "old name recreated after the run: exits 4" "4" "$EXIT_CODE"
assert_contains "names the old name" "old-name.txt" "$OUT"
assert_still_active "recreated old name" "$TEST_DIR" "$STORY_FILE" "1"

rm "$TEST_DIR/old-name.txt"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "old name gone again: exits 0" "0" "$EXIT_CODE"
NAME_STATUS=$(cd "$TEST_DIR" && git show --name-status -M --format= HEAD)
assert_contains "the commit carries the rename" "old-name.txt" "$NAME_STATUS"
assert_contains "to the new name" "new-name.txt" "$NAME_STATUS"

cleanup_test_dir
echo ""

# Test 25: Another session took the story over - this session cannot complete it
begin_test "Gate taken over by another session - refused with exit 5, nothing committed, the other gate untouched"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
CANON_STORY="$(cd "$(dirname "$STORY_FILE")" && pwd -P)/1-login-form.md"
git_init_repo "$TEST_DIR"
GATE="$SCRIPTS_DIR/write-gate.sh"
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-a bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" >/dev/null)
echo "story work" >> "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" --take-over >/dev/null)
assert_eq "session B holds the story" "mine" "$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b bash "$GATE" --root "$TEST_DIR" check story "$STORY_FILE")"

set +e
OUT=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-a complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "session A: exits 5" "5" "$EXIT_CODE"
assert_contains "session A: says another session holds the story" "another session holds this story's write gate" "$OUT"
assert_still_active "taken over" "$TEST_DIR" "$STORY_FILE" "1"
assert_eq "session B's gate still names the story" "$CANON_STORY" "$(head -1 "$TEST_DIR/.craft/.gate/session-b")"

# The session that holds the story completes it
set +e
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "session B: exits 0" "0" "$EXIT_CODE"
assert_eq "session B: the story is committed" "2" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
assert_file_not_exists "session B: its gate is closed" "$TEST_DIR/.craft/.gate/session-b"

cleanup_test_dir
echo ""

# --- CodeRabbit review findings 1-7: each runs a stand-in git that acts at one moment ---

# shim_git <bin-dir> <first-arg> <shell to run once, before that git call>
shim_git() {
  local real; real=$(command -v git)
  mkdir -p "$1"
  cat > "$1/git" <<EOF
#!/bin/bash
if [ "\$1" = "$2" ] && [ ! -f "$1/fired" ]; then
  touch "$1/fired"
  ( unset GIT_INDEX_FILE; $3 ) >/dev/null 2>&1
fi
exec "$real" "\$@"
EOF
  chmod +x "$1/git"
}

real_git=$(command -v git)
new_commit_case() { # sets TEST_DIR and STORY_FILE: a repo with the story's change and its full run
  TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
  STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
  git_init_repo "$TEST_DIR"
  echo "story work" >> "$TEST_DIR/f1.txt"
  printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
  record_full_run "$TEST_DIR" "$STORY_FILE"
}

begin_test "Signing on - a signature that cannot be made refuses with exit 5, nothing committed"
new_commit_case
(cd "$TEST_DIR" && git config commit.gpgSign true && git config gpg.program "$TEST_DIR/no-such-gpg")
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "reports the failed commit" "refused: git commit failed" "$OUT"
assert_still_active "signing fails" "$TEST_DIR" "$STORY_FILE" "1"
cleanup_test_dir
echo ""

begin_test "Signing on with an SSH key - the story commit is signed"
if command -v ssh-keygen >/dev/null 2>&1; then
  new_commit_case
  ssh-keygen -q -t ed25519 -N '' -f "$TEST_DIR/.signing-key" >/dev/null 2>&1
  echo ".signing-key*" >> "$TEST_DIR/.git/info/exclude"
  (cd "$TEST_DIR" && git config gpg.format ssh && git config user.signingKey "$TEST_DIR/.signing-key.pub" \
     && git config commit.gpgSign true)
  set +e
  (cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1); EXIT_CODE=$?
  set -e
  assert_eq "exits 0" "0" "$EXIT_CODE"
  if (cd "$TEST_DIR" && git cat-file -p HEAD | grep -q '^gpgsig'); then
    echo "  PASS: the story commit carries a signature"; PASS=$((PASS + 1))
  else
    echo "  FAIL: the story commit is not signed"; FAIL=$((FAIL + 1))
  fi
  cleanup_test_dir
else
  echo "  (skipped: no ssh-keygen)"
fi
echo ""

# A takeover tried while the story is being committed: at the publish, and after
# it while the state is cleaned up. The completion holds the story's commit lock,
# so the takeover is refused and nothing ends half-done.
for WINDOW in update-ref reset; do
begin_test "Takeover tried at git $WINDOW during completion - refused; the completion finishes whole"
new_commit_case
GATE="$SCRIPTS_DIR/write-gate.sh"
(cd "$TEST_DIR" && bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" >/dev/null)
SHIM="$(mktemp -d)"
shim_git "$SHIM" "$WINDOW" "CLAUDE_CODE_SESSION_ID=session-b bash '$GATE' --root '$TEST_DIR' open story '$STORY_FILE' --take-over 2> '$SHIM/takeover.err'; echo \$? > '$SHIM/takeover.rc'"
set +e
OUT=$(cd "$TEST_DIR" && PATH="$SHIM:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "the takeover was tried" "1" "$( [ -f "$SHIM/takeover.rc" ] && echo 1 || echo 0)"
assert_eq "the takeover is refused" "1" "$(cat "$SHIM/takeover.rc" 2>/dev/null)"
assert_contains "and says the story is being committed" "the story is being committed right now by another session" "$(cat "$SHIM/takeover.err" 2>/dev/null)"
assert_eq "the completion exits 0" "0" "$EXIT_CODE"
assert_eq "the story is committed" "2" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "the story is complete" "complete" "$STATUS"
assert_file_not_exists "session B holds no gate" "$TEST_DIR/.craft/.gate/session-b"
assert_file_not_exists "the commit lock is released" "$TEST_DIR/.craft/.commit-lock.1-login-form"
assert_eq "B can take nothing over now: the story is free" "free" "$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b bash "$GATE" --root "$TEST_DIR" check story "$STORY_FILE")"
rm -rf "$SHIM"; cleanup_test_dir
echo ""
done

begin_test "A commit lock left by a crash blocks neither a takeover nor a completion"
new_commit_case
GATE="$SCRIPTS_DIR/write-gate.sh"
(cd "$TEST_DIR" && bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" >/dev/null)
DEAD_PID=$( (sh -c 'echo $$') )
echo "$DEAD_PID" > "$TEST_DIR/.craft/.commit-lock.1-login-form"
set +e
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" --take-over >/dev/null 2>&1); RC=$?
set -e
assert_eq "the takeover goes through" "0" "$RC"
assert_file_not_exists "and clears the crashed lock" "$TEST_DIR/.craft/.commit-lock.1-login-form"
echo "$DEAD_PID" > "$TEST_DIR/.craft/.commit-lock.1-login-form"
set +e
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b complete_story "$STORY_FILE" >/dev/null 2>&1); EXIT_CODE=$?
set -e
assert_eq "the completion goes through too" "0" "$EXIT_CODE"
assert_file_not_exists "and leaves no lock" "$TEST_DIR/.craft/.commit-lock.1-login-form"
cleanup_test_dir
echo ""

begin_test "A live commit lock - the completion waits, then refuses with exit 5, nothing changed"
new_commit_case
sleep 30 & HOLDER_PID=$!
echo "$HOLDER_PID" > "$TEST_DIR/.craft/.commit-lock.1-login-form"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
kill "$HOLDER_PID" 2>/dev/null || true; wait "$HOLDER_PID" 2>/dev/null || true
assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "says another session is at the story" "another session is committing or taking over this story right now" "$OUT"
assert_still_active "live lock" "$TEST_DIR" "$STORY_FILE" "1"
assert_eq "the other holder's lock is left alone" "$HOLDER_PID" "$(cat "$TEST_DIR/.craft/.commit-lock.1-login-form" 2>/dev/null)"
cleanup_test_dir
echo ""

# HEAD moves to another branch after the publish, and someone stages there.
# (a) before the index is synced: it is left as they have it. (b) while it is
# being synced: git's own index lock refuses their add, so nothing is lost silently.
for WHEN in before during; do
begin_test "HEAD moves and someone stages $WHEN the index sync - their staging is never silently overwritten"
TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
echo "base" > "$TEST_DIR/f1.txt"
git_init_repo "$TEST_DIR"
MAIN_BRANCH=$(cd "$TEST_DIR" && git symbolic-ref --short HEAD)
(cd "$TEST_DIR" && git checkout -q -b other && echo "OTHER BRANCH VERSION" > f1.txt && git commit -qam other --no-verify && git checkout -q "$MAIN_BRANCH")
echo "story work" >> "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
SHIM="$(mktemp -d)"
if [ "$WHEN" = before ]; then TRIGGER='rev-parse\ --git-path\ index'; else TRIGGER='reset*'; fi
cat > "$SHIM/git" <<EOF
#!/bin/bash
case "\$*" in
  $TRIGGER) if [ ! -f "$SHIM/fired" ]; then touch "$SHIM/fired"
      ( unset GIT_INDEX_FILE; cd "$TEST_DIR" && "$real_git" symbolic-ref HEAD refs/heads/other \
        && echo 'USER STAGED ON OTHER' > f1.txt && "$real_git" add f1.txt ) >/dev/null 2>&1
      echo \$? > "$SHIM/add-rc"; fi ;;
esac
exec "$real_git" "\$@"
EOF
chmod +x "$SHIM/git"
set +e
OUT=$(cd "$TEST_DIR" && PATH="$SHIM:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "the story is committed on its branch" "story work" "$(cd "$TEST_DIR" && git show "$MAIN_BRANCH":f1.txt)"
if [ "$WHEN" = before ]; then
  assert_eq "their add went through" "0" "$(cat "$SHIM/add-rc")"
  assert_contains "the script says it left the index alone" "HEAD moved, so the shared index was left as you have it" "$OUT"
  assert_eq "what they staged is still staged" "USER STAGED ON OTHER" "$(cd "$TEST_DIR" && git show :f1.txt)"
else
  assert_eq "their add was refused by git, not silently undone" "1" "$( [ "$(cat "$SHIM/add-rc")" != 0 ] && echo 1 || echo 0)"
fi
rm -rf "$SHIM"; cleanup_test_dir
echo ""
done

# --- Concurrent lock tests: stand-in commands hold each side at a chosen point
# until a signal file appears, so every interleaving below is forced, not timed.
wait_for() { local i=0; while [ ! -f "$1" ]; do sleep 0.05; i=$((i + 1)); [ "$i" -lt 400 ] || return 1; done; }
lock_shim() { # <bin-dir> <command> <args-glob> <reached-file> <go-file>: hold <command> once
  local real pat; real=$(command -v "$2"); pat="${3// /\\ }"
  mkdir -p "$1"
  cat > "$1/$2" <<EOF
#!/bin/bash
case "\$*" in
  $pat) if [ ! -f "$4" ]; then touch "$4"; i=0; while [ ! -f "$5" ]; do sleep 0.05; i=\$((i+1)); [ \$i -lt 400 ] || break; done; fi ;;
esac
exec "$real" "\$@"
EOF
  chmod +x "$1/$2"
}

begin_test "Race: a takeover while the completion has just taken the lock - refused, the completion finishes whole"
new_commit_case
GATE="$SCRIPTS_DIR/write-gate.sh"; SIG="$(mktemp -d)"; CB="$SIG/complete-bin"
LOCK="$TEST_DIR/.craft/.commit-lock.1-login-form"
(cd "$TEST_DIR" && bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" >/dev/null)
# The completion is held at its gate check, the step right after taking the lock.
lock_shim "$CB" git "*rev-parse --is-inside-work-tree*" "$SIG/c-held" "$SIG/c-go"
( rc=0; cd "$TEST_DIR" && PATH="$CB:$PATH" complete_story "$STORY_FILE" > "$SIG/c-out" 2>&1 || rc=$?; echo "$rc" > "$SIG/c-rc" ) &
wait_for "$SIG/c-held"
assert_eq "the completion holds the lock, with its holder in it from the start" "1" "$( [ -s "$LOCK" ] && echo 1 || echo 0)"
set +e
TOUT=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" --take-over 2>&1); TRC=$?
set -e
touch "$SIG/c-go"; wait_for "$SIG/c-rc"
assert_eq "the takeover is refused" "1" "$TRC"
assert_contains "and says the story is being committed" "the story is being committed right now by another session" "$TOUT"
assert_eq "the completion exits 0" "0" "$(cat "$SIG/c-rc")"
assert_eq "the story is committed" "2" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
assert_file_not_exists "session B holds no gate" "$TEST_DIR/.craft/.gate/session-b"
assert_file_not_exists "the lock is released" "$LOCK"
rm -rf "$SIG"; cleanup_test_dir
echo ""

begin_test "Race: the takeover takes the lock first, right before the completion's - the completion waits, then refuses"
new_commit_case
GATE="$SCRIPTS_DIR/write-gate.sh"; SIG="$(mktemp -d)"; CB="$SIG/complete-bin"; TB="$SIG/take-bin"
LOCK="$TEST_DIR/.craft/.commit-lock.1-login-form"
(cd "$TEST_DIR" && bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" >/dev/null)
# The completion is held with its lock file written but not yet linked into place;
# the takeover is held after taking the lock, while it edits the gate files.
lock_shim "$CB" ln "$LOCK.new.* $LOCK" "$SIG/c-link" "$SIG/c-go"
lock_shim "$TB" mktemp "*.gate/.tmp*" "$SIG/t-edit" "$SIG/t-go"
( rc=0; cd "$TEST_DIR" && PATH="$CB:$PATH" complete_story "$STORY_FILE" > "$SIG/c-out" 2>&1 || rc=$?; echo "$rc" > "$SIG/c-rc" ) &
wait_for "$SIG/c-link"
( rc=0; cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b PATH="$TB:$PATH" bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" --take-over > "$SIG/t-out" 2>&1 || rc=$?; echo "$rc" > "$SIG/t-rc" ) &
wait_for "$SIG/t-edit"
touch "$SIG/c-go"; sleep 1
assert_eq "the completion is still waiting while the takeover holds the lock" "0" "$( [ -f "$SIG/c-rc" ] && echo 1 || echo 0)"
touch "$SIG/t-go"; wait_for "$SIG/t-rc"; wait_for "$SIG/c-rc"
assert_eq "the takeover goes through" "0" "$(cat "$SIG/t-rc")"
assert_eq "the completion refuses with exit 5" "5" "$(cat "$SIG/c-rc")"
assert_contains "because another session holds the story now" "another session holds this story's write gate" "$(cat "$SIG/c-out")"
assert_still_active "takeover first" "$TEST_DIR" "$STORY_FILE" "1"
assert_eq "session B holds the story" "mine" "$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b bash "$GATE" --root "$TEST_DIR" check story "$STORY_FILE")"
assert_file_not_exists "no lock is left" "$LOCK"
rm -rf "$SIG"; cleanup_test_dir
echo ""

begin_test "Race: both sides find a crashed lock at once - one clears it, the other's late clear puts a live lock back"
new_commit_case
GATE="$SCRIPTS_DIR/write-gate.sh"; SIG="$(mktemp -d)"; CB="$SIG/complete-bin"; TB="$SIG/take-bin"
LOCK="$TEST_DIR/.craft/.commit-lock.1-login-form"
(cd "$TEST_DIR" && bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" >/dev/null)
DEAD_PID=$( (sh -c 'echo $$') )
echo "$DEAD_PID" > "$LOCK"
# Each side is held right before it claims the crashed lock; the completion is
# also held at its publish until the takeover has finished.
# write-gate.sh names the lock by the project's canonical path (/private/var on macOS)
LOCK_CANON="$(cd "$TEST_DIR/.craft" && pwd -P)/.commit-lock.1-login-form"
lock_shim "$TB" mv "$LOCK_CANON $LOCK_CANON.stale.*" "$SIG/t-claim" "$SIG/t-go"
lock_shim "$CB" mv "$LOCK $LOCK.stale.*" "$SIG/c-claim" "$SIG/c-go"
lock_shim "$CB" git "update-ref*" "$SIG/c-pub" "$SIG/c-pub-go"
( rc=0; cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=session-b PATH="$TB:$PATH" bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" --take-over > "$SIG/t-out" 2>&1 || rc=$?; echo "$rc" > "$SIG/t-rc" ) &
wait_for "$SIG/t-claim"
( rc=0; cd "$TEST_DIR" && PATH="$CB:$PATH" complete_story "$STORY_FILE" > "$SIG/c-out" 2>&1 || rc=$?; echo "$rc" > "$SIG/c-rc" ) &
wait_for "$SIG/c-claim"
touch "$SIG/c-go"; wait_for "$SIG/c-pub"
assert_eq "the completion cleared the crashed lock and holds its own" "1" "$( [ -f "$LOCK" ] && kill -0 "$(cat "$LOCK")" 2>/dev/null && echo 1 || echo 0)"
touch "$SIG/t-go"; wait_for "$SIG/t-rc"
assert_eq "the takeover's late clear found a live lock and is refused" "1" "$(cat "$SIG/t-rc")"
assert_contains "with the being-committed message" "the story is being committed right now by another session" "$(cat "$SIG/t-out")"
assert_eq "the completion's lock was put back" "1" "$( [ -f "$LOCK" ] && kill -0 "$(cat "$LOCK")" 2>/dev/null && echo 1 || echo 0)"
touch "$SIG/c-pub-go"; wait_for "$SIG/c-rc"
assert_eq "the completion exits 0" "0" "$(cat "$SIG/c-rc")"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "the story is complete" "complete" "$STATUS"
assert_file_not_exists "session B holds no gate" "$TEST_DIR/.craft/.gate/session-b"
assert_file_not_exists "the lock is released" "$LOCK"
rm -rf "$SIG"; cleanup_test_dir
echo ""

begin_test "A worktree whose git metadata is gone - refused with exit 5, not treated as a project outside git"
MAIN_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
git_init_repo "$MAIN_DIR"
TEST_DIR="$(mktemp -d)/wt"
git -C "$MAIN_DIR" worktree add -q "$TEST_DIR" -b wt >/dev/null 2>&1
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
echo "story work" >> "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
rm -rf "$MAIN_DIR/.git/worktrees/wt"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "says git cannot read the repository" "refused: git cannot read this repository" "$OUT"
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
assert_eq "story is still active" "active" "$STATUS"
rm -rf "$MAIN_DIR" "$(dirname "$TEST_DIR")"
echo ""

begin_test "A file saved after the freshness check - refused with exit 4, the commit never holds it"
new_commit_case
SHIM="$(mktemp -d)"
real_git=$(command -v git)
mkdir -p "$SHIM"
cat > "$SHIM/git" <<EOF
#!/bin/bash
if [ "\$1" = "add" ] && [ -n "\$GIT_INDEX_FILE" ] && [ ! -f "$SHIM/fired" ]; then
  touch "$SHIM/fired"; echo "UNSEEN EDIT" >> "$TEST_DIR/f1.txt"
fi
exec "$real_git" "\$@"
EOF
chmod +x "$SHIM/git"
set +e
OUT=$(cd "$TEST_DIR" && PATH="$SHIM:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 4" "4" "$EXIT_CODE"
assert_contains "names the file" "f1.txt" "$OUT"
assert_still_active "saved mid-commit" "$TEST_DIR" "$STORY_FILE" "1"
assert_not_contains "HEAD never holds the unseen edit" "UNSEEN EDIT" "$(cd "$TEST_DIR" && git show HEAD:f1.txt)"
rm -rf "$SHIM"; cleanup_test_dir
echo ""

begin_test "A file saved while the branch moves - the retry is checked too, refused with exit 4"
new_commit_case
SHIM="$(mktemp -d)"
shim_git "$SHIM" commit-tree "cd '$TEST_DIR' && echo o > other.txt && '$real_git' add other.txt && '$real_git' commit -qm other --no-verify && echo 'UNSEEN EDIT ON RETRY' >> f1.txt"
set +e
OUT=$(cd "$TEST_DIR" && PATH="$SHIM:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 4" "4" "$EXIT_CODE"
assert_not_contains "HEAD never holds the unseen edit" "UNSEEN EDIT" "$(cd "$TEST_DIR" && git show HEAD:f1.txt)"
assert_eq "only the other session's commit was added" "other|init" "$(cd "$TEST_DIR" && git log --format=%s | tr '\n' '|' | sed 's/|$//')"
rm -rf "$SHIM"; cleanup_test_dir
echo ""

begin_test "HEAD switched to another branch mid-commit - refused with exit 5, neither branch moves"
new_commit_case
(cd "$TEST_DIR" && git branch other)
START=$(cd "$TEST_DIR" && git rev-parse HEAD)
SHIM="$(mktemp -d)"
shim_git "$SHIM" commit-tree "'$real_git' -C '$TEST_DIR' symbolic-ref HEAD refs/heads/other"
set +e
OUT=$(cd "$TEST_DIR" && PATH="$SHIM:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "says HEAD moved to another branch" "HEAD moved to another branch" "$OUT"
assert_eq "the first branch did not move" "$START" "$(cd "$TEST_DIR" && git rev-parse refs/heads/$(git -C "$TEST_DIR" for-each-ref --format='%(refname:short)' refs/heads | grep -v '^other$' | head -1))"
assert_eq "the other branch did not move" "$START" "$(cd "$TEST_DIR" && git rev-parse refs/heads/other)"
rm -rf "$SHIM"; cleanup_test_dir
echo ""

begin_test "A failure after the commit - the rest of finalization still runs, exit 1 with a warning"
new_commit_case
GATE="$SCRIPTS_DIR/write-gate.sh"
(cd "$TEST_DIR" && bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" >/dev/null)
SHIM="$(mktemp -d)"
shim_git "$SHIM" reset "chmod a-w '$TEST_DIR/.craft'"
set +e
OUT=$(cd "$TEST_DIR" && PATH="$SHIM:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
chmod u+w "$TEST_DIR/.craft"
assert_eq "exits 1" "1" "$EXIT_CODE"
assert_contains "warns the full-run record could not be removed" ".full-run.1-login-form could not be removed" "$OUT"
assert_contains "names the commit lock left behind" "Error: the story's commit lock could not be removed: $TEST_DIR/.craft/.commit-lock.1-login-form" "$OUT"
assert_eq "the story commit was made" "2" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
assert_file_not_exists "the gate was still closed" "$TEST_DIR/.craft/.gate/craft-test-session"
rm -rf "$SHIM"; cleanup_test_dir
echo ""

# The shared index is rewritten under git's own index.lock. A stand-in git
# terminates the script at its git reset, which runs while that lock is held.
begin_test "Terminated while it holds git's index lock - the lock is removed, the user can stage again"
new_commit_case
SHIM="$(mktemp -d)"
shim_git "$SHIM" reset 'kill -TERM $PPID'
set +e
(cd "$TEST_DIR" && PATH="$SHIM:$PATH" complete_story "$STORY_FILE" >/dev/null 2>&1); EXIT_CODE=$?
set -e
assert_eq "the script was terminated mid-update" "143" "$EXIT_CODE"
assert_eq "the story commit was made" "2" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
assert_file_not_exists "git's index.lock is gone" "$TEST_DIR/.git/index.lock"
assert_file_not_exists "the story's commit lock is gone" "$TEST_DIR/.craft/.commit-lock.1-login-form"
echo "more" > "$TEST_DIR/new.txt"
set +e
STAGE_OUT=$(cd "$TEST_DIR" && git add new.txt 2>&1); STAGE_RC=$?
set -e
assert_eq "git add works afterwards" "0" "$STAGE_RC"
rm -rf "$SHIM"; cleanup_test_dir
echo ""

begin_test "Another process holds git's index.lock - the script leaves that lock alone"
new_commit_case
touch "$TEST_DIR/.git/index.lock"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_contains "says git's index is in use" "git's index is in use" "$OUT"
assert_file_exists "the other process's index.lock is still there" "$TEST_DIR/.git/index.lock"
cleanup_test_dir
echo ""

begin_test "Manifest lines in another form - ./a.txt is a.txt for the check and the commit; ../ is refused"
TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "validated" > "$TEST_DIR/a.txt"
printf 'story: 1-login-form\n./a.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
echo "CHANGED AFTER FULL RUN" >> "$TEST_DIR/a.txt"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "./a.txt changed after the run: exits 4" "4" "$EXIT_CODE"
assert_still_active "dot-slash" "$TEST_DIR" "$STORY_FILE" "1"
echo "validated" > "$TEST_DIR/a.txt"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1); EXIT_CODE=$?
set -e
assert_eq "./a.txt unchanged: exits 0" "0" "$EXIT_CODE"
assert_eq "the commit holds a.txt as checked" "validated" "$(cd "$TEST_DIR" && git show HEAD:a.txt)"
cleanup_test_dir

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
printf 'story: 1-login-form\nsub/../f1.txt\n' > "$(list_file)"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "a line with ../ is refused: exits 5" "5" "$EXIT_CODE"
assert_contains "and says it is not a plain path" "is not a plain project-relative path" "$OUT"
cleanup_test_dir
echo ""

# --- A temporary file that cannot be deleted never interrupts a refusal, a rollback
# or finalization. A stand-in rm fails on one temp file, picked by its first line:
# the freshness list ("story: ...") or the story file's backup ("---").
make_failing_rm() { # <bin-dir>
  local real; real=$(command -v rm)
  mkdir -p "$1"
  cat > "$1/rm" <<EOF
#!/bin/bash
if [ "\$1" = "-f" ] && [ \$# -eq 2 ] && [ -f "\$2" ]; then
  case "\${2##*/}" in tmp.*) h=\$(head -1 "\$2")
    if { [ "\$FAIL_RM" = fresh ] && [ "\$h" = "story: 1-login-form" ]; } || { [ "\$FAIL_RM" = backup ] && [ "\$h" = "---" ]; }; then
      echo "rm: \$2: Operation not permitted" >&2; exit 1
    fi ;;
  esac
fi
exec "$real" "\$@"
EOF
  chmod +x "$1/rm"
}

for CASE in "fresh commits" "backup commits" "fresh refused" "backup refused"; do
  WHICH=${CASE% *}; OUTCOME=${CASE#* }
if [ "$OUTCOME" = commits ]; then WHAT="the story commits"; else WHAT="the commit is refused"; fi
begin_test "The $WHICH temp file cannot be deleted and $WHAT - the script still ends right"
new_commit_case
GATE="$SCRIPTS_DIR/write-gate.sh"
(cd "$TEST_DIR" && bash "$GATE" --root "$TEST_DIR" open story "$STORY_FILE" >/dev/null)
[ "$OUTCOME" = commits ] || (cd "$TEST_DIR" && git config commit.gpgSign true && git config gpg.program "$TEST_DIR/no-such-gpg")
RMBIN="$(mktemp -d)"; make_failing_rm "$RMBIN"
set +e
OUT=$(cd "$TEST_DIR" && FAIL_RM="$WHICH" PATH="$RMBIN:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
STATUS=$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')
if [ "$OUTCOME" = commits ]; then
  assert_eq "exits 0" "0" "$EXIT_CODE"
  assert_eq "the story is committed" "2" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
  assert_eq "the story is complete" "complete" "$STATUS"
  assert_file_not_exists "the gate is closed" "$TEST_DIR/.craft/.gate/craft-test-session"
else
  assert_eq "exits 5" "5" "$EXIT_CODE"
  assert_contains "says why" "refused: git commit failed" "$OUT"
  assert_still_active "rm fails on the refusal" "$TEST_DIR" "$STORY_FILE" "1"
fi
rm -rf "$RMBIN"; cleanup_test_dir
echo ""
done

begin_test "The freshness list cannot be deleted when freshness refuses - still exit 4, story still active"
new_commit_case
echo "changed after the run" >> "$TEST_DIR/f1.txt"
RMBIN="$(mktemp -d)"; make_failing_rm "$RMBIN"
set +e
OUT=$(cd "$TEST_DIR" && FAIL_RM=fresh PATH="$RMBIN:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 4" "4" "$EXIT_CODE"
assert_contains "names the changed file" "f1.txt" "$OUT"
assert_still_active "rm fails before the commit" "$TEST_DIR" "$STORY_FILE" "1"
rm -rf "$RMBIN"; cleanup_test_dir
echo ""

begin_test "The story file cannot be put back after a refused commit - it says so instead of stopping silently"
new_commit_case
(cd "$TEST_DIR" && git config commit.gpgSign true && git config gpg.program "$TEST_DIR/no-such-gpg")
CPBIN="$(mktemp -d)"; real_cp=$(command -v cp)
cat > "$CPBIN/cp" <<EOF
#!/bin/bash
[ "\$2" = "$STORY_FILE" ] && { echo "cp: \$2: Operation not permitted" >&2; exit 1; }
exec "$real_cp" "\$@"
EOF
chmod +x "$CPBIN/cp"
set +e
OUT=$(cd "$TEST_DIR" && PATH="$CPBIN:$PATH" complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 5" "5" "$EXIT_CODE"
assert_contains "says the story file could not be put back" "the story file could not be put back" "$OUT"
assert_eq "nothing was committed" "1" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
rm -rf "$CPBIN"; cleanup_test_dir
echo ""

# Two stories of one cycle, built in two terminals: finishing one leaves the other's records
begin_test "Finishing one of two active stories leaves the other's checkpoints and full-run record; the other then commits"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
STORY_A="$CYCLE_DIR/stories/1-login-form.md"
STORY_B="$CYCLE_DIR/stories/2-signup.md"
sed -e 's/^name:.*/name: signup/' -e 's/^story_number:.*/story_number: 2/' "$STORY_A" > "$STORY_B"
git_init_repo "$TEST_DIR"
# TEMPORARY - REMOVE ON 2027-03-14: checkpoint files an older version left.
mkdir -p "$TEST_DIR/.craft/checkpoints"
for n in 1-login-form 2-signup; do
  printf 'story: "%s"\nchunk: 1\n' "$n" > "$TEST_DIR/.craft/checkpoints/$n-chunk-1.yaml"
done
echo "a" > "$TEST_DIR/a.txt"; echo "b" > "$TEST_DIR/b.txt"
record_full_run "$TEST_DIR" "$STORY_A"
record_full_run "$TEST_DIR" "$STORY_B"
assert_file_exists "each story has its own record: A" "$TEST_DIR/.craft/.full-run.1-login-form"
assert_file_exists "each story has its own record: B" "$TEST_DIR/.craft/.full-run.2-signup"

printf 'story: 1-login-form\na.txt\n' > "$(list_file)"
STATE_BEFORE=$(cksum < "$CYCLE_DIR/.state")
set +e
(cd "$TEST_DIR" && complete_story "$STORY_A" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "the first story commits on the first try" "0" "$EXIT_CODE"
assert_eq "finishing A leaves the cycle's state as it was, so B's terminal loses nothing" "$STATE_BEFORE" "$(cksum < "$CYCLE_DIR/.state")"
assert_eq "B is still active" "status: active" "$(grep -m1 '^status:' "$STORY_B")"
assert_file_not_exists "A's checkpoint is cleaned up" "$TEST_DIR/.craft/checkpoints/1-login-form-chunk-1.yaml"
assert_file_not_exists "A's record is cleaned up" "$TEST_DIR/.craft/.full-run.1-login-form"
assert_file_exists "B's checkpoint is left" "$TEST_DIR/.craft/checkpoints/2-signup-chunk-1.yaml"
assert_file_exists "B's record is left" "$TEST_DIR/.craft/.full-run.2-signup"

printf 'story: 2-signup\nb.txt\n' > "$(list_file)"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_B" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "the second story commits on the first try" "0" "$EXIT_CODE"
assert_eq "two story commits" "3" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
assert_contains "the second commit holds b.txt" "b.txt" "$(cd "$TEST_DIR" && git show --name-only --format= HEAD)"
assert_not_contains "and not a.txt" "a.txt" "$(cd "$TEST_DIR" && git show --name-only --format= HEAD)"

cleanup_test_dir
echo ""

# Files an older version of the build wrote: never committed, even when listed
begin_test "A leftover commit-manifest or chunk-not-done file named in the list is not committed"
new_commit_case
printf 'story: 1-login-form\nold.txt\n' > "$TEST_DIR/.craft/.commit-manifest"
printf 'story: 1-login-form\nchunk: 1\n' > "$TEST_DIR/.craft/.chunk-not-done.txt"
printf 'story: 1-login-form\nf1.txt\n.craft/.commit-manifest\n.craft/.chunk-not-done.txt\n' > "$(list_file)"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_contains "the commit holds the story's file" "f1.txt" "$COMMITTED"
assert_not_contains "and not the old commit list" ".commit-manifest" "$COMMITTED"
assert_not_contains "and not the old open-box list" ".chunk-not-done.txt" "$COMMITTED"
cleanup_test_dir
echo ""

# A hand-off note an older version left: never committed, like everything under .craft/
begin_test "A hand-off note an older Craft left, named in the list, is not committed"
new_commit_case
printf 'ACTION: Continue\nSKILL: craft:workflow-run\n' > "$TEST_DIR/.craft/.continuation"
printf 'story: 1-login-form\nf1.txt\n.craft/.continuation\n' > "$(list_file)"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_contains "the commit holds the story's file" "f1.txt" "$COMMITTED"
assert_not_contains "and not the hand-off note" ".continuation" "$COMMITTED"
cleanup_test_dir
echo ""

# Craft's runtime files are shared by every session, or belong to one session or
# one story's working state: none is this story's work, so none is committed,
# whatever the list says.
RUNTIME_PATHS=".craft/.global-state
.craft/.pinned-project
.craft/.commit-lock.1-login-form
.craft/.cycle-lock
.craft/.cycle-lock.new.Ab12Cd
.craft/.gate/some-session
.craft/.session/some-session/pinned-project
.craft/.intake/cycle-values.txt
.craft/.intake/issue-1/issue.md
.craft/cycles/1-test-cycle/.state
.craft/backlog/.state"

begin_test "Craft's files named in the list are not committed; the product's are"
new_commit_case
while IFS= read -r p; do
  mkdir -p "$TEST_DIR/$(dirname "$p")"; echo "before" > "$TEST_DIR/$p"
done <<< "$RUNTIME_PATHS"
(cd "$TEST_DIR" && git add -f -- $(tr '\n' ' ' <<< "$RUNTIME_PATHS") && git commit -q -m "runtime files tracked" --no-verify)
while IFS= read -r p; do echo "changed by another session" >> "$TEST_DIR/$p"; done <<< "$RUNTIME_PATHS"
mkdir -p "$TEST_DIR/.craft/cycles/1-test-cycle/stories"
echo "a story planned beside it" > "$TEST_DIR/.craft/cycles/1-test-cycle/stories/2-next.md"
printf 'story: 1-login-form\nf1.txt\n%s\n.craft/cycles/1-test-cycle/stories/2-next.md\n' "$RUNTIME_PATHS" > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_contains "the commit holds the product file" "f1.txt" "$COMMITTED"
assert_not_contains "the commit leaves out the story file" ".craft/cycles/1-test-cycle/stories/1-login-form.md" "$COMMITTED"
assert_not_contains "the commit leaves out a story file listed beside the runtime files" ".craft/cycles/1-test-cycle/stories/2-next.md" "$COMMITTED"
assert_file_exists "the listed story file stays on disk" "$TEST_DIR/.craft/cycles/1-test-cycle/stories/2-next.md"
while IFS= read -r p; do
  assert_not_contains "the commit leaves out $p" "$p" "$COMMITTED"
  assert_contains "$p is still changed in git status" "$p" "$(cd "$TEST_DIR" && git status --porcelain -- "$p")"
done <<< "$RUNTIME_PATHS"
assert_not_contains "the skip is silent" "skipping" "$OUT"
cleanup_test_dir
echo ""

# The build reads `git status` for the list's own paths to tell a committed story
# from one that was not. With nothing left to commit and a runtime file changed,
# a list that leaves the runtime file off still reads as committed.
begin_test "Nothing left to commit, a runtime file changed and left off the list - git status for the list's paths is empty"
TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
printf '.craft/cycles/\n' > "$TEST_DIR/.gitignore"
echo "# before" >> "$TEST_DIR/.craft/.global-state"
echo "story work" >> "$TEST_DIR/f1.txt"
git_init_repo "$TEST_DIR"
echo "LAST_ACTIVITY=\"by another session\"" >> "$TEST_DIR/.craft/.global-state"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
HEAD_BEFORE=$(cd "$TEST_DIR" && git rev-parse HEAD)
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "nothing was left to commit: HEAD did not move" "$HEAD_BEFORE" "$(cd "$TEST_DIR" && git rev-parse HEAD)"
assert_eq "git status for the list's paths prints nothing" "" "$(cd "$TEST_DIR" && git status --porcelain -- 'f1.txt')"
assert_contains "while the runtime file is still changed" ".craft/.global-state" "$(cd "$TEST_DIR" && git status --porcelain)"
assert_eq "the story is complete" "complete" "$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')"
cleanup_test_dir
echo ""

# Runs complete-story.sh <story> with a terminal as its standard input, and gives
# up after 60 seconds, so a completion that waits on the terminal fails here
# instead of hanging the suite.
cat > "$LIST_DIR/on-a-terminal.py" << 'EOF'
import os
import subprocess
import sys

script, story, folder = sys.argv[1:4]
master, slave = os.openpty()
try:
    done = subprocess.run(['bash', script, story], stdin=slave, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, cwd=folder, timeout=60)
except subprocess.TimeoutExpired:
    print('waited on the terminal')
    sys.exit(124)
sys.stdout.write(done.stdout.decode('utf-8', 'replace'))
sys.exit(done.returncode)
EOF

begin_test "No list given in a git repository - exit 5 with nothing changed; outside git and with --no-commit none is needed"
for HOW in empty terminal blank-lines; do
  new_commit_case
  rm -f "$(list_file)"
  set +e
  case "$HOW" in
    empty) OUT=$(cd "$TEST_DIR" && bash "$COMPLETE_STORY_SCRIPT" "$STORY_FILE" 2>&1 < /dev/null) ;;
    terminal) OUT=$(python3 "$LIST_DIR/on-a-terminal.py" "$COMPLETE_STORY_SCRIPT" "$STORY_FILE" "$TEST_DIR") ;;
    blank-lines) OUT=$(cd "$TEST_DIR" && printf '\n  \n' | bash "$COMPLETE_STORY_SCRIPT" "$STORY_FILE" 2>&1) ;;
  esac
  EXIT_CODE=$?
  set -e
  assert_eq "[$HOW] exits 5" "5" "$EXIT_CODE"
  assert_contains "[$HOW] says no list was given" "refused: no commit list was given for this story" "$OUT"
  assert_still_active "[$HOW]" "$TEST_DIR" "$STORY_FILE" "1"
  cleanup_test_dir
done
TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
set +e
OUT=$(cd "$TEST_DIR" && bash "$COMPLETE_STORY_SCRIPT" "$STORY_FILE" 2>&1 < /dev/null); EXIT_CODE=$?
set -e
assert_eq "outside git, no list: exits 0" "0" "$EXIT_CODE"
assert_contains "outside git, no list: says no commit" "not a git repository, no commit made" "$OUT"
assert_eq "outside git, no list: story complete" "complete" "$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')"
cleanup_test_dir
new_commit_case
rm -f "$(list_file)"
set +e
OUT=$(cd "$TEST_DIR" && { bash "$COMPLETE_STORY_SCRIPT" --no-commit "$STORY_FILE" 2>&1; echo "--- exit: $?"; echo "--- unread:"; cat; } < <(printf 'story: 1-login-form\nf1.txt\n'))
set -e
assert_contains_literal "--no-commit with a list on stdin: exits 0" "--- exit: 0" "$OUT"
assert_eq "--no-commit: the story is complete" "complete" "$(grep "^status:" "$STORY_FILE" | sed 's/status: *//')"
assert_eq "--no-commit: no commit" "1" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
assert_contains_literal "--no-commit leaves standard input unread" "--- unread:
story: 1-login-form" "$OUT"
cleanup_test_dir
echo ""

# A full run judged on the story's own files
begin_test "A full run that changed a file outside the commit list still commits; one that rewrote a listed file is refused"

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "feature" > "$TEST_DIR/f1.txt"; echo "other" > "$TEST_DIR/other.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
printf '\n**Run:**\n- `echo changed > other.txt`\n' >> "$STORY_FILE"
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
(cd "$TEST_DIR" && complete_story "$STORY_FILE" >/dev/null 2>&1)
EXIT_CODE=$?
set -e
assert_eq "a run that changed a file outside the list: commits on the first try" "0" "$EXIT_CODE"
assert_not_contains "and the commit does not hold it" "other.txt" "$(cd "$TEST_DIR" && git show --name-only --format= HEAD)"
cleanup_test_dir

TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "feature" > "$TEST_DIR/f1.txt"
printf 'story: 1-login-form\nf1.txt\n' > "$(list_file)"
printf '\n**Run:**\n- `echo rewritten > f1.txt`\n' >> "$STORY_FILE"
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1)
EXIT_CODE=$?
set -e
assert_eq "a run that rewrote a listed file: exit 4" "4" "$EXIT_CODE"
assert_contains "and the file is named" "f1.txt" "$OUT"
assert_eq "no story commit" "1" "$(cd "$TEST_DIR" && git log --oneline | wc -l | tr -d ' ')"
cleanup_test_dir
echo ""

begin_test "A .craft linked from another checkout: Craft's own files are left out, the work is committed"
TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
MAIN=$(make_tmp)
mv "$TEST_DIR/.craft" "$MAIN/.craft" && ln -s "$MAIN/.craft" "$TEST_DIR/.craft"
STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
git_init_repo "$TEST_DIR"
echo "story work" >> "$TEST_DIR/f1.txt"
mkdir -p "$TEST_DIR/.craft/cycles/1-test-cycle/.events"
printf '{"type":"x"}\n' > "$TEST_DIR/.craft/cycles/1-test-cycle/.events/1-login-form.jsonl"
printf 'story: 1-login-form\nf1.txt\n.craft/cycles/1-test-cycle/stories/1-login-form.md\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
COMMITTED=$(cd "$TEST_DIR" && git show --name-only --format= HEAD)
assert_eq "the commit holds the work only" "f1.txt" "$COMMITTED"
assert_eq "the story is complete, where it lives" "status: complete" "$(grep '^status:' "$MAIN/.craft/cycles/1-test-cycle/stories/1-login-form.md")"
assert_file_exists "its event log is left for the repository the link points to" "$MAIN/.craft/cycles/1-test-cycle/.events/1-login-form.jsonl"
rm_tmp "$MAIN"
cleanup_test_dir
echo ""

begin_test "A product file behind a link is still refused, with nothing committed"
new_commit_case
ELSEWHERE=$(make_tmp)
mkdir -p "$ELSEWHERE/lib" && echo "v1" > "$ELSEWHERE/lib/x.txt"
ln -s "$ELSEWHERE/lib" "$TEST_DIR/lib"
printf 'story: 1-login-form\nf1.txt\nlib/x.txt\n' > "$(list_file)"
record_full_run "$TEST_DIR" "$STORY_FILE"
set +e
OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 5" "5" "$EXIT_CODE"
assert_not_contains "no link warning for product work" "behind a link" "$OUT"
assert_still_active "product behind a link" "$TEST_DIR" "$STORY_FILE" "1"
rm_tmp "$ELSEWHERE"
cleanup_test_dir
echo ""

begin_test "With GIT_LITERAL_PATHSPECS=1 in the shell, the work is still committed"
new_commit_case
set +e
OUT=$(cd "$TEST_DIR" && GIT_LITERAL_PATHSPECS=1 complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_contains "f1.txt is committed" "f1.txt" "$(cd "$TEST_DIR" && git show --name-only --format= HEAD)"
assert_not_contains "nothing is skipped as behind a link" "behind a link" "$OUT"
cleanup_test_dir
echo ""

# A failed full run whose only failure was a wrong test: proving the corrected
# test finishes the run, and both of the commit's checks judge what it left.
wrong_test_case() { # sets TEST_DIR and STORY_FILE: the story's change, a wrong test, the failed full run
  TEST_DIR=$(create_craft_with_story "test-cycle" "login-form" "Login Form" "3" "active")
  STORY_FILE="$TEST_DIR/.craft/cycles/1-test-cycle/stories/1-login-form.md"
  git_init_repo "$TEST_DIR"
  echo "story work" >> "$TEST_DIR/f1.txt"
  mkdir -p "$TEST_DIR/tests"
  echo "grep -qx 'no such line' f1.txt" > "$TEST_DIR/tests/feature_test.sh"
  printf 'story: 1-login-form\nf1.txt\ntests/feature_test.sh\n' > "$(list_file)"
  printf '\n**Run:**\n- `sh tests/feature_test.sh`\n' >> "$STORY_FILE"
  record_full_run "$TEST_DIR" "$STORY_FILE"
}
CORRECTED="grep -qx 'story work' f1.txt"
correct_test() { echo "$CORRECTED" > "$TEST_DIR/tests/feature_test.sh"; }
prove_test() {
  set +e
  PROVED_OUT=$(bash "$CHECK_PACKET_SCRIPT" proved "$STORY_FILE" "$TEST_DIR" 'sh tests/feature_test.sh' tests/feature_test.sh 2>&1); PROVED_RC=$?
  set -e
}
try_complete() {
  set +e
  OUT=$(cd "$TEST_DIR" && complete_story "$STORY_FILE" 2>&1); EXIT_CODE=$?
  set -e
}

begin_test "a wrong test, corrected and proved, is committed with no second full run"
wrong_test_case; correct_test; prove_test
assert_eq "the proof exits 0" "0" "$PROVED_RC"
try_complete
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "the commit holds the corrected test" "$CORRECTED" "$(cd "$TEST_DIR" && git show HEAD:tests/feature_test.sh 2>/dev/null)"
cleanup_test_dir
echo ""

begin_test "the same story with no proof is refused"
wrong_test_case; correct_test
try_complete
assert_eq "exits 4" "4" "$EXIT_CODE"
assert_contains_literal "because the run failed" "refused: the last full run failed" "$OUT"
assert_still_active "no proof" "$TEST_DIR" "$STORY_FILE" "1"
cleanup_test_dir
echo ""

begin_test "a product file edited after the proof is refused"
wrong_test_case; correct_test; prove_test
assert_eq "the proof exits 0" "0" "$PROVED_RC"
cp "$TEST_DIR/f1.txt" "$LIST_DIR/f1.proved"
echo "edited after the proof" >> "$TEST_DIR/f1.txt"
try_complete
assert_eq "a product edit: exits 4" "4" "$EXIT_CODE"
assert_contains_literal "and names the file" "  f1.txt" "$OUT"
assert_still_active "product edit after the proof" "$TEST_DIR" "$STORY_FILE" "1"
cp "$LIST_DIR/f1.proved" "$TEST_DIR/f1.txt"
echo "# a second edit" >> "$TEST_DIR/tests/feature_test.sh"
try_complete
assert_eq "a second edit to the corrected test: exits 4" "4" "$EXIT_CODE"
assert_contains_literal "and names the test" "  tests/feature_test.sh" "$OUT"
assert_still_active "test edited again" "$TEST_DIR" "$STORY_FILE" "1"
cleanup_test_dir
echo ""

# --- Summary ---
finish_tests

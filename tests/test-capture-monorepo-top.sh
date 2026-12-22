#!/bin/bash
# test-capture-monorepo-top.sh - A capture from a monorepo's top level writes nothing.
#
# A bug or notebook entry filed at a monorepo's top level, with no project
# picked, would sit where no project's session lists it. Both capture scripts
# refuse there: non-zero exit, one line naming the projects found and pointing
# to /craft:project or CRAFT_PROJECT_ROOT, nothing on disk. Every other
# landing spot behaves as before: an explicit CRAFT_PROJECT_ROOT, a folder
# inside a project, this terminal's own pick, a top level that is itself a project,
# and a repo with no workshop at all (the cold anchor).
# Usage: bash tests/test-capture-monorepo-top.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

BUGS="$SCRIPTS_DIR/bugs-capture.sh"
NOTE="$SCRIPTS_DIR/notebook-capture.sh"
LIST="$SCRIPTS_DIR/bugs-list.sh"
TODAY=$(date +%Y-%m-%d)
TMP_ROOTS=()

cleanup_roots() {
  local r
  for r in "${TMP_ROOTS[@]:-}"; do [ -n "$r" ] && rm -rf "$r"; done
  return 0
}
trap cleanup_roots EXIT

# new_repo - a fresh git repo (physical path, so it matches git's toplevel); sets M
new_repo() {
  M=$(cd "$(mktemp -d)" && pwd -P)
  TMP_ROOTS+=("$M")
  git -C "$M" init -q
}

# workshop <dir> - an initialized project workshop at <dir>
workshop() {
  mkdir -p "$1/.craft"
  printf 'ACTIVE_CYCLE=""\nCURRENT_STORY=""\n' > "$1/.craft/.global-state"
}

body_with() {
  printf '%s\n' "$1" '' '## What happened' '' \
    '**Expected.** x' '**Actual.** y' '' \
    '## Consequences' '' 'z' '' \
    '## Blocks my next step' '' 'no' '' \
    '## Reproduce' '' 'Starting state: s' '' '1. r'
}

# file_bug <dir> <symptom> [VAR=value ...] - runs bugs-capture from <dir> with no
# project or session variables set but the ones given; sets OUT, ERR, RC
file_bug() {
  local errf dir="$1" symptom="$2"
  shift 2
  errf=$(mktemp)
  OUT=$(cd "$dir" && body_with "$symptom" | env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_PROJECT_NAME -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID "$@" bash "$BUGS" --found-during=probe --stdin 2>"$errf")
  RC=$?
  ERR=$(cat "$errf")
  rm -f "$errf"
}

# capture_todo <dir> <text> - runs notebook-capture the same way; sets OUT, ERR, RC
capture_todo() {
  local errf
  errf=$(mktemp)
  OUT=$(cd "$1" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_PROJECT_NAME -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID bash "$NOTE" todo "$2" 2>"$errf")
  RC=$?
  ERR=$(cat "$errf")
  rm -f "$errf"
}

records_under() {
  find "$1" -path '*/.craft/*' -name '*.md' -not -path '*/.craft/projects/*' | wc -l | tr -d ' '
}

set +e

begin_test "CRAFT_PROJECT_ROOT set at the top level files into that project, as before"
new_repo; workshop "$M/app"; workshop "$M/api"
OUT=$(cd "$M" && body_with "Pinned by env" | CRAFT_PROJECT_ROOT="$M/app" bash "$BUGS" --found-during=probe --stdin 2>/dev/null); RC=$?
assert_eq "rc" "0" "$RC"
assert_eq "lands in the app project" "$M/app/.craft/bugs/$TODAY-pinned-by-env.md" "$(printf '%s\n' "$OUT" | tail -1)"
assert_contains "the app session lists it" "^Bugs: 1 open" "$(CRAFT_PROJECT_ROOT="$M/app" bash "$LIST" --summary)"
OUT=$(cd "$M" && CRAFT_PROJECT_ROOT="$M/api" bash "$NOTE" todo "pinned todo" 2>/dev/null); RC=$?
assert_eq "todo rc" "0" "$RC"
assert_eq "todo lands in the api project" "$M/api/.craft/notebook/todos/$TODAY-pinned-todo.md" "$OUT"
assert_eq "no top-level .craft" "no" "$([ -e "$M/.craft" ] && echo yes || echo no)"

begin_test "from inside a project folder, the capture lands in that project, as before"
mkdir -p "$M/app/src"
file_bug "$M/app/src" "Inside app"
assert_eq "rc" "0" "$RC"
assert_eq "lands in the app project" "$M/app/.craft/bugs/$TODAY-inside-app.md" "$(printf '%s\n' "$OUT" | tail -1)"
capture_todo "$M/app/src" "inside app todo"
assert_eq "todo rc" "0" "$RC"
assert_eq "todo lands in the app project" "$M/app/.craft/notebook/todos/$TODAY-inside-app-todo.md" "$OUT"

begin_test "a top level that is itself a project is never refused, even with workshops below it"
new_repo; workshop "$M"; workshop "$M/scripts/map"
file_bug "$M" "Top project"
assert_eq "rc" "0" "$RC"
assert_eq "no refusal" "" "$ERR"
assert_eq "lands in the top-level project" "$M/.craft/bugs/$TODAY-top-project.md" "$(printf '%s\n' "$OUT" | tail -1)"
capture_todo "$M" "top project todo"
assert_eq "todo rc" "0" "$RC"
assert_eq "todo lands in the top-level project" "$M/.craft/notebook/todos/$TODAY-top-project-todo.md" "$OUT"

begin_test "a top level that is a project by project.md alone is never refused"
new_repo; mkdir -p "$M/.craft"; echo "# project" > "$M/.craft/project.md"; workshop "$M/sub"
file_bug "$M" "Project md top"
assert_eq "rc" "0" "$RC"
assert_eq "lands in the top-level project" "$M/.craft/bugs/$TODAY-project-md-top.md" "$(printf '%s\n' "$OUT" | tail -1)"

begin_test "a repo with no workshop anywhere keeps the cold anchor at the git toplevel"
new_repo; mkdir -p "$M/a/b"
file_bug "$M/a/b" "Cold probe"
assert_eq "rc" "0" "$RC"
assert_eq "lands at the toplevel" "$M/.craft/bugs/$TODAY-cold-probe.md" "$(printf '%s\n' "$OUT" | tail -1)"
capture_todo "$M/a/b" "cold probe todo"
assert_eq "todo rc" "0" "$RC"
assert_eq "todo lands at the toplevel" "$M/.craft/notebook/todos/$TODAY-cold-probe-todo.md" "$OUT"

finish_tests test-capture-monorepo-top

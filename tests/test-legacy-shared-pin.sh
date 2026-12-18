#!/bin/bash
# test-legacy-shared-pin.sh - TEMPORARY, REMOVE ON 2027-03-18 with the
# "TEMPORARY legacy shared pin" block in session-start.sh.
# The old shared .craft/.pinned-project at the git top is copied to the last-pick
# note when there is none yet. The old file stays where it is: a terminal still
# running an older Craft in the same repository reads it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-legacy-shared-pin.sh ==="
echo ""

# start <dir>: a session start from <dir>, with no project or session variables
start() {
  (cd "$1" && env -u PROJECT_ROOT -u CRAFT_PROJECT_ROOT -u CRAFT_PROJECT_NAME -u CRAFT_MULTI_PROJECT \
    -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID -u CLAUDE_ENV_FILE \
    bash -c 'printf "{\"session_id\":\"sessL\"}" | bash "$1" >/dev/null 2>&1' _ "$SESSION_SCRIPT")
}

# repo: a git repository whose top is a set-up project; sets TOP
repo() {
  TOP=$(make_tmp)
  TOP=$(cd "$TOP" && pwd -P)
  git -C "$TOP" init -q
  mkdir -p "$TOP/.craft"
  printf '# Craft Global State\n' > "$TOP/.craft/.global-state"
}

begin_test "the old shared pin is copied to the last-pick note, with its ignore file, and stays"
repo
printf '%s\n%s\n' "$TOP" "" > "$TOP/.craft/.pinned-project"
start "$TOP"
assert_eq "the old file stays as it was" "$TOP" "$(head -1 "$TOP/.craft/.pinned-project")"
assert_eq "the note's first line is the old pick" "$TOP" "$(head -1 "$TOP/.craft/.session/last-picked-project")"
assert_eq "the note keeps both lines" "2" "$(wc -l < "$TOP/.craft/.session/last-picked-project" | tr -d ' ')"
assert_eq "the folder's ignore file" "*" "$(cat "$TOP/.craft/.session/.gitignore")"
rm_tmp "$TOP"
echo ""

begin_test "with a note already there, nothing changes"
repo
mkdir -p "$TOP/.craft/.session"
printf '%s\nweb\n' "$TOP/apps/web" > "$TOP/.craft/.session/last-picked-project"
printf '%s\napi\n' "$TOP/apps/api" > "$TOP/.craft/.pinned-project"
start "$TOP"
assert_eq "the old file stays" "$TOP/apps/api" "$(head -1 "$TOP/.craft/.pinned-project")"
assert_eq "the note is unchanged" "$TOP/apps/web" "$(head -1 "$TOP/.craft/.session/last-picked-project")"
rm_tmp "$TOP"
echo ""

begin_test "a start from a sub-project still copies the git top's old file"
repo
mkdir -p "$TOP/.craft/projects" "$TOP/apps/api/.craft"
printf '# Craft Global State\n' > "$TOP/apps/api/.craft/.global-state"
printf -- '---\nname: api\npath: apps/api\n---\n' > "$TOP/.craft/projects/api.md"
printf '%s\napi\n' "$TOP/apps/api" > "$TOP/.craft/.pinned-project"
start "$TOP/apps/api"
assert_eq "it is the last pick" "$TOP/apps/api" "$(head -1 "$TOP/.craft/.session/last-picked-project")"
rm_tmp "$TOP"
echo ""

begin_test "with no old file, a start makes no note and no folder"
repo
start "$TOP"
assert_dir_not_exists "no .session folder" "$TOP/.craft/.session"
rm_tmp "$TOP"
echo ""

finish_tests "test-legacy-shared-pin"

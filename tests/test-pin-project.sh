#!/bin/bash
# test-pin-project.sh - /craft:project's switch records the pick for this terminal
# only, at the git top, and as the last pick; it refuses and writes nothing when
# it cannot.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

PIN="$SCRIPTS_DIR/pin-project.sh"

echo "=== test-pin-project.sh ==="
echo ""

# mono - a git top with two set-up sub-projects; sets TOP
mono() {
  TOP=$(make_tmp)
  TOP=$(cd "$TOP" && pwd -P)
  git -C "$TOP" init -q
  mkdir -p "$TOP/.craft/projects" "$TOP/apps/api/.craft" "$TOP/apps/web/.craft"
  printf 'PLANNING_CYCLE=""\n' > "$TOP/.craft/.global-state"
}

# pin <dir> <session id|-> <root> <name>: run the script from <dir>, with
# CRAFT_PROJECT_ROOT set to $STARTED_IN when that is set, else unset; sets OUT and RC
pin() {
  local dir="$1" sid="$2"; shift 2
  local -a vars=(-u CLAUDE_CODE_SESSION_ID -u CRAFT_PROJECT_ROOT)
  [ "$sid" = "-" ] || vars+=(CLAUDE_CODE_SESSION_ID="$sid")
  [ -z "${STARTED_IN:-}" ] || vars+=(CRAFT_PROJECT_ROOT="$STARTED_IN")
  RC=0
  OUT=$(cd "$dir" && env "${vars[@]}" bash "$PIN" "$@" 2>&1) || RC=$?
}

begin_test "a pick is written for this terminal and as the last pick, at the git top"
mono
pin "$TOP" sess-1 "$TOP/apps/api/" api
assert_eq "exit 0" "0" "$RC"
assert_eq "prints the pick" "pinned api | $TOP/apps/api" "$OUT"
assert_eq "this terminal's pick" "$TOP/apps/api
api" "$(cat "$TOP/.craft/.session/sess-1/pinned-project")"
assert_eq "the last pick" "$TOP/apps/api
api" "$(cat "$TOP/.craft/.session/last-picked-project")"
assert_eq "the folder's ignore file" "*" "$(cat "$TOP/.craft/.session/.gitignore")"
rm_tmp "$TOP"
echo ""

begin_test "from a subfolder, the pick still goes to the git top"
mono
pin "$TOP/apps/web" sess-1 "$TOP/apps/web" web
assert_eq "exit 0" "0" "$RC"
assert_file_exists "this terminal's pick at the top" "$TOP/.craft/.session/sess-1/pinned-project"
assert_dir_not_exists "nothing in the sub-project" "$TOP/apps/web/.craft/.session"
rm_tmp "$TOP"
echo ""

begin_test "a second terminal's pick leaves the first one's alone, and becomes the last pick"
mono
pin "$TOP" sess-1 "$TOP/apps/api" api
pin "$TOP" sess-2 "$TOP/apps/web" web
assert_eq "the first terminal keeps its pick" "$TOP/apps/api" "$(head -1 "$TOP/.craft/.session/sess-1/pinned-project")"
assert_eq "the second has its own" "$TOP/apps/web" "$(head -1 "$TOP/.craft/.session/sess-2/pinned-project")"
assert_eq "the last pick is the newest" "$TOP/apps/web" "$(head -1 "$TOP/.craft/.session/last-picked-project")"
rm_tmp "$TOP"
echo ""

begin_test "refusals write nothing"
mono
pin "$TOP" - "$TOP/apps/api" api
assert_eq "no session id: exit 1" "1" "$RC"
assert_contains "no session id: one refusal line" "^pin-project: " "$OUT"
pin "$TOP" '../x' "$TOP/apps/api" api
assert_eq "an id with a path: exit 1" "1" "$RC"
pin "$TOP" sess-1 "$TOP/apps/none" none
assert_eq "a folder with no .craft: exit 1" "1" "$RC"
assert_contains "names the folder" "apps/none has no .craft folder" "$OUT"
assert_dir_not_exists "nothing was written" "$TOP/.craft/.session"
rm_tmp "$TOP"
NOGIT=$(make_tmp)
mkdir -p "$NOGIT/p/.craft"
pin "$NOGIT" sess-1 "$NOGIT/p" p
assert_eq "outside a git repository: exit 1" "1" "$RC"
assert_dir_not_exists "nothing was written" "$NOGIT/.craft/.session"
rm_tmp "$NOGIT"
echo ""

begin_test "a terminal started inside one project cannot pick another, and writes nothing"
mono
STARTED_IN="$TOP/apps/api"
pin "$TOP/apps/api" sess-1 "$TOP/apps/web" web
assert_eq "exit 1" "1" "$RC"
assert_eq "says where it stays and what to do" "pin-project: This terminal started inside $TOP/apps/api and stays there. Open a terminal at $TOP/apps/web, or at the monorepo top, to work in $TOP/apps/web." "$OUT"
assert_dir_not_exists "nothing was written" "$TOP/.craft/.session"
pin "$TOP/apps/api" sess-1 "$TOP/apps/api" api
assert_eq "picking the project it started in is fine" "0" "$RC"
STARTED_IN=""
rm_tmp "$TOP"
echo ""

begin_test "a project outside this repository is refused"
mono
OTHER=$(make_tmp)
mkdir -p "$OTHER/.craft"
pin "$TOP" sess-1 "$OTHER" other
assert_eq "exit 1" "1" "$RC"
assert_contains "names the repository" "is not inside $TOP" "$OUT"
assert_dir_not_exists "nothing was written" "$TOP/.craft/.session"
pin "$TOP" sess-1 "$TOP" top
assert_eq "the top itself can be picked" "0" "$RC"
rm_tmp "$TOP" "$OTHER"
echo ""

begin_test "a project folder with spaces is written whole"
mono
mkdir -p "$TOP/My Apps/site/.craft"
pin "$TOP" sess-1 "$TOP/My Apps/site" site
assert_eq "exit 0" "0" "$RC"
assert_eq "the whole path" "$TOP/My Apps/site" "$(head -1 "$TOP/.craft/.session/sess-1/pinned-project")"
rm_tmp "$TOP"
echo ""

finish_tests "test-pin-project"

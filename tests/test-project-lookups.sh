#!/bin/bash
# test-project-lookups.sh - the shell and Python project lookups agree, and the
# write gate arms exactly where write-gate.sh opens a gate. Each layout below is
# run the way a session meets it: find-workshop.sh and check-write-permission.py
# resolve the same project from the same folder for the same terminal; a session
# that opens its gate there (write-gate.sh open, as a build does) may write in the
# project; a session without a gate may write only when the project was never set
# up (write-gate.sh answers `skipped` there). The band's lookup (mod/take.ts) runs
# the same layouts in plugins/craft/tests/take.test.ts.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

FW="$SCRIPTS_DIR/find-workshop.sh"
GATE="$SCRIPTS_DIR/write-gate.sh"
HOOK="$SCRIPTS_DIR/check-write-permission.py"

echo "=== test-project-lookups.sh ==="
echo ""

# shell_root <start> <sid>: find-workshop.sh's PROJECT_ROOT from <start>
shell_root() {
  (cd "$1" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID \
    CLAUDE_CODE_SESSION_ID="$2" bash -c 'source "$1" >/dev/null 2>&1; printf "%s" "${PROJECT_ROOT:-}"' _ "$FW")
}
# py_root <start> <sid>: check-write-permission.py's find_workshop from <start>
py_root() {
  (cd "$1" && env -u CRAFT_PROJECT_ROOT python3 -c '
import importlib.util, sys
spec = importlib.util.spec_from_file_location("cwp", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
sys.stdout.write(m.find_workshop(sys.argv[2]) or "")' "$HOOK" "$2")
}
# open_gate <start> <sid>: what write-gate.sh open prints, as a build opens it
open_gate() {
  (cd "$1" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_SESSION_ID \
    CLAUDE_CODE_SESSION_ID="$2" bash "$GATE" open adhoc 2>&1)
}
# verdict <start> <sid> <file>: allow or deny for a Write of <file> from <start>
verdict() {
  local out
  out=$(cd "$1" && printf '{"session_id":"%s","tool_name":"Write","cwd":"%s","tool_input":{"file_path":"%s","content":"x"}}' "$2" "$1" "$3" \
    | env -u CRAFT_PROJECT_ROOT python3 "$HOOK" 2>/dev/null)
  case "$out" in *'"deny"'*) echo deny ;; *) echo allow ;; esac
}

# check <label> <start> <expected root|none> <armed|free> <file to write>
check() {
  local label="$1" start="$2" want="$3" arm="$4" file="$5" sr pr opened
  sr=$(shell_root "$start" sX); pr=$(py_root "$start" sX)
  [ "$want" = none ] && want=""
  assert_eq "$label: find-workshop.sh" "$want" "$sr"
  assert_eq "$label: check-write-permission.py" "$want" "$pr"
  opened=$(open_gate "$start" sX)
  if [ "$arm" = armed ]; then
    assert_not_contains "$label: write-gate.sh opens a gate" "skipped" "$opened"
    assert_eq "$label: a session without a gate may not write" "deny" "$(verdict "$start" sY "$file")"
  else
    [ -z "$want" ] || assert_eq "$label: write-gate.sh opens no gate" "skipped" "$opened"
    assert_eq "$label: a session without a gate may write" "allow" "$(verdict "$start" sY "$file")"
  fi
  assert_eq "$label: the session that opened its gate may write" "allow" "$(verdict "$start" sX "$file")"
}

begin_test "a sub-folder whose .craft holds stories, inside a set-up repository: the set-up project wins, gated"
T=$(make_tmp); git -C "$T" init -q
mkdir -p "$T/.craft" "$T/src" "$T/pkg/.craft/cycles/1-x/stories"
printf '# Craft Global State\n' > "$T/.craft/.global-state"; printf -- '---\nname: r\n---\n' > "$T/.craft/project.md"
check "stories sub-folder" "$T/pkg" "$T/" armed "$T/pkg/lib.js"
assert_eq "stories sub-folder: the repository's own code is gated too" "deny" "$(verdict "$T/pkg" sY "$T/src/app.js")"
rm_tmp "$T"
echo ""

begin_test "a never-set-up project on its own is found from its own folder"
T=$(make_tmp); git -C "$T" init -q
mkdir -p "$T/.craft/cycles/1-c/stories"
check "never set up, alone" "$T" "$T/" free "$T/a.txt"
rm_tmp "$T"
echo ""

begin_test "a set-up project, entered from a sub-folder"
T=$(make_tmp); git -C "$T" init -q
mkdir -p "$T/.craft" "$T/src"; printf '# Craft Global State\n' > "$T/.craft/.global-state"
check "set up" "$T/src" "$T/" armed "$T/src/a.txt"
rm_tmp "$T"
echo ""

begin_test "a project described by project.md only"
T=$(make_tmp); git -C "$T" init -q
mkdir -p "$T/.craft"; printf -- '---\nname: p\n---\n' > "$T/.craft/project.md"
check "project.md only" "$T" "$T/" armed "$T/a.txt"
rm_tmp "$T"
echo ""

begin_test "a repository whose .craft holds stories but was never set up"
T=$(make_tmp); git -C "$T" init -q
mkdir -p "$T/.craft/backlog"
check "never set up" "$T" "$T/" free "$T/a.txt"
rm_tmp "$T"
echo ""

begin_test "a stray .craft in the home folder is no project"
T=$(make_tmp)
mkdir -p "$T/home/.craft/cycles" "$T/home/work"
printf '# Craft Global State\n' > "$T/home/.craft/.global-state"
OLD_HOME="$HOME"; export HOME="$T/home"
check "home stray" "$T/home/work" none free "$T/home/work/a.txt"
export HOME="$OLD_HOME"
rm_tmp "$T"
echo ""

begin_test "no .craft at all"
T=$(make_tmp); git -C "$T" init -q
check "no craft" "$T" none free "$T/a.txt"
rm_tmp "$T"
echo ""

begin_test "a monorepo top: the terminal's own pick, and a terminal with none"
T=$(make_tmp); git -C "$T" init -q
mkdir -p "$T/.craft/projects" "$T/a/.craft" "$T/.craft/.session/sX"
printf '# Craft Global State\n' > "$T/.craft/.global-state"
printf '# Craft Global State\n' > "$T/a/.craft/.global-state"
printf -- '---\nname: a\npath: a\n---\n' > "$T/.craft/projects/a.md"
printf '%s\n%s\n' "$T/a" "a" > "$T/.craft/.session/sX/pinned-project"
check "picked" "$T" "$T/a/" armed "$T/a/src.txt"
assert_eq "no pick: find-workshop.sh gives the top" "$T/" "$(shell_root "$T" sY)"
assert_eq "no pick: check-write-permission.py gives the top" "$T/" "$(py_root "$T" sY)"
rm_tmp "$T"
echo ""

begin_test "a registered sub-project with stories but no markers: the top with no pick, the sub-project once picked"
T=$(make_tmp); git -C "$T" init -q
mkdir -p "$T/.craft/projects" "$T/w/.craft/cycles/1-c/stories" "$T/.craft/.session/sX"
printf '# Craft Global State\n' > "$T/.craft/.global-state"
printf -- '---\nname: w\npath: w\n---\n' > "$T/.craft/projects/w.md"
assert_eq "no pick: find-workshop.sh gives the top" "$T/" "$(shell_root "$T/w" sY)"
assert_eq "no pick: check-write-permission.py gives the top" "$T/" "$(py_root "$T/w" sY)"
assert_eq "no pick: the line says to pick" "[Craft: No project selected — use /craft:project to choose]" \
  "$(cd "$T/w" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT bash "$SCRIPTS_DIR/inject-craft-context.sh" <<< '{"session_id":"sY"}' 2>/dev/null | head -1)"
printf '%s\n%s\n' "$T/w" "w" > "$T/.craft/.session/sX/pinned-project"
assert_eq "picked: find-workshop.sh gives the sub-project" "$T/w/" "$(shell_root "$T/w" sX)"
assert_eq "picked: check-write-permission.py gives the sub-project" "$T/w/" "$(py_root "$T/w" sX)"
assert_eq "picked: write-gate.sh opens no gate in a project never set up" "skipped" "$(open_gate "$T/w" sX)"
assert_eq "picked: the picking terminal may write there" "allow" "$(verdict "$T/w" sX "$T/w/a.txt")"
rm_tmp "$T"
echo ""

finish_tests

#!/bin/bash
# test-session-story.sh - session-story.sh, the one shell lookup of this session's
# story: the story file line 1 of this session's write gate names, with its own
# cycle (from its path) and its own chunk numbers (from its file).

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

LOOKUP="$SCRIPTS_DIR/session-story.sh"
GATE="$SCRIPTS_DIR/write-gate.sh"

echo "=== test-session-story.sh ==="
echo ""

# A project with cycle 2-c ("Cee") holding stories 3-s (4 chunks, 1 done) and 4-t.
new_project() {
  TEST_DIR=$(make_tmp) || exit 1
  TEST_DIR=$(cd "$TEST_DIR" && pwd -P)
  mkdir -p "$TEST_DIR/.craft/cycles/2-c/stories"
  printf 'ACTIVE_CYCLE="other"\n' > "$TEST_DIR/.craft/.global-state"
  printf 'title: "Cee"\n' > "$TEST_DIR/.craft/cycles/2-c/cycle.yaml"
  S="$TEST_DIR/.craft/cycles/2-c/stories/3-s.md"
  printf -- '---\ntitle: S\nstatus: active\nchunks_total: 4\nchunks_complete: 1\n---\n' > "$S"
  printf -- '---\ntitle: T\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > "$TEST_DIR/.craft/cycles/2-c/stories/4-t.md"
}
# as <session> <args...>: run the lookup in the project as that session.
as() {
  local who="$1"; shift
  (cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_CODE_SESSION_ID="$who" bash "$LOOKUP" "$@")
}
open_story() { # <session> <story file>
  (cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_CODE_SESSION_ID="$1" bash "$GATE" open story "$2" >/dev/null)
}

begin_test "the session whose gate names a story gets that story, with its own cycle and numbers"
new_project
open_story sessA "$S"
assert_eq "the path" "$S" "$(as sessA)"
assert_eq "the description" "file=$S
name=3-s
cycle=2-c
cycle_dir=$TEST_DIR/.craft/cycles/2-c
cycle_title=Cee
build_dir=$TEST_DIR/.craft/cycles/2-c
done=1
total=4" "$(as sessA --describe)"
echo ""

begin_test "two sessions each get their own story; a session with no gate gets nothing"
open_story sessB "$TEST_DIR/.craft/cycles/2-c/stories/4-t.md"
assert_eq "A still gets 3-s" "$S" "$(as sessA)"
assert_eq "B gets 4-t" "$TEST_DIR/.craft/cycles/2-c/stories/4-t.md" "$(as sessB)"
assert_eq "C gets nothing" "" "$(as sessC)"
assert_eq "no session id gets nothing" "" "$(cd "$TEST_DIR" && env -u CLAUDE_CODE_SESSION_ID -u CRAFT_PROJECT_ROOT bash "$LOOKUP")"
echo ""

begin_test "a gate that holds something other than a story, or a story deleted since, is no story"
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_CODE_SESSION_ID=sessD bash "$GATE" open docs >/dev/null)
assert_eq "a docs gate: nothing" "" "$(as sessD)"
rm -f "$TEST_DIR/.craft/cycles/2-c/stories/4-t.md"
assert_eq "B's story deleted: nothing" "" "$(as sessB)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "line 1 is read as write-gate.sh holder reads it, and an id that is not a session id reaches no path"
new_project
mkdir -p "$TEST_DIR/.craft/.gate"
printf '   \n%s\n' "$S" > "$TEST_DIR/.craft/.gate/sessBlank"
LINE=$(cd "$TEST_DIR" && bash -c 'PROJECT_ROOT="$1/"; source "$2"; session_gate sessBlank && printf "[%s]" "$SS_GATE_LINE"' _ "$TEST_DIR" "$LOOKUP")
HOLDER=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessBlank bash "$GATE" --root "$TEST_DIR" holder)
assert_eq "a blank line 1 is nothing, as holder prints nothing" "[]|" "$LINE|$HOLDER"
assert_eq "and names no story" "" "$(as sessBlank)"
open_story sessA "$S"
assert_eq "an id with a slash finds nothing" "" "$(as '../.gate/sessA')"
assert_eq "--root finds the story without looking the project up" "$S" "$(cd / && CLAUDE_CODE_SESSION_ID=sessA bash "$LOOKUP" --root "$TEST_DIR")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "session_workflow: the workflow on line 1, on line 2 under a story, and none for a story-only gate or no gate"
new_project
WF="$TEST_DIR/.craft/workflows/wf/sessions/s1"
mkdir -p "$WF"
WFOF() { (cd "$TEST_DIR" && bash -c 'PROJECT_ROOT="$1/"; source "$2"; session_workflow "$3" && printf "%s" "$SS_WORKFLOW_DIR"' _ "$TEST_DIR" "$LOOKUP" "$1"); }
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_CODE_SESSION_ID=sessW bash "$GATE" open workflow "$WF" >/dev/null)
assert_eq "line 1" "$WF" "$(WFOF sessW)"
open_story sessS "$S"
(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_CODE_SESSION_ID=sessS bash "$GATE" open workflow "$WF" >/dev/null)
assert_eq "the gate keeps the story on line 1" "$S" "$(as sessS)"
assert_eq "line 2, under a story" "$WF" "$(WFOF sessS)"
open_story sessO "$S"
assert_eq "a story-only gate: none" "" "$(WFOF sessO)"
assert_eq "no gate: none" "" "$(WFOF sessNone)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a gate line 1 ending in CRLF still names its story or its workflow"
new_project
WF="$TEST_DIR/.craft/workflows/wf/sessions/s1"
mkdir -p "$WF" "$TEST_DIR/.craft/.gate"
printf '%s\r\n' "$S" > "$TEST_DIR/.craft/.gate/sessCRS"
printf 'workflow %s\r\n' "$WF" > "$TEST_DIR/.craft/.gate/sessCRW"
assert_eq "the story" "$S" "$(as sessCRS)"
assert_eq "the workflow" "$WF" "$(cd "$TEST_DIR" && bash -c 'PROJECT_ROOT="$1/"; source "$2"; session_workflow sessCRW && printf "%s" "$SS_WORKFLOW_DIR"' _ "$TEST_DIR" "$LOOKUP")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "the position: the chunk in progress, then every chunk built at Story Final"
new_project
open_story sessA "$S"
POS() { (cd "$TEST_DIR" && bash -c 'PROJECT_ROOT="$1/"; source "$2"; session_story "$3" && ss_position "chunk %s of %s" "$SS_DONE" "$SS_TOTAL"' _ "$TEST_DIR" "$LOOKUP" sessA); }
assert_eq "1 of 4 done" "chunk 2 of 4" "$(POS)"
sed -i.bak 's/^chunks_complete: 1$/chunks_complete: 4/' "$S"; rm -f "$S.bak"
assert_eq "4 of 4 done" "all 4 chunks built" "$(POS)"
assert_eq "sourcing leaves the caller running" "after" "$(bash -c 'PROJECT_ROOT="$1/"; source "$2"; echo after' _ "$TEST_DIR" "$LOOKUP")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "monorepo: a story gate opened under a sub-project is found from the top level"
TOP=$(make_tmp)
TOP=$(cd "$TOP" && pwd -P)
(
  cd "$TOP"
  git init -q
  git config user.name "Test"
  git config user.email "test@example.com"
  mkdir -p .craft/projects A/.craft/cycles/1-c/stories
  printf 'ACTIVE_CYCLE=""\n' > .craft/.global-state
  printf 'ACTIVE_CYCLE="1-c"\n' > A/.craft/.global-state
  printf -- '---\nname: a\npath: A\n---\n' > .craft/projects/a.md
  printf -- '---\nstatus: active\nchunks_total: 2\nchunks_complete: 0\n---\n' > A/.craft/cycles/1-c/stories/1-x.md
)
(unset CRAFT_PROJECT_ROOT; CLAUDE_CODE_SESSION_ID=sessM "$GATE" --root "$TOP/A" open story "$TOP/A/.craft/cycles/1-c/stories/1-x.md" >/dev/null)
FOUND=$(cd "$TOP" && bash -c 'PROJECT_ROOT="$1/"; source "$2"; session_story sessM && printf "%s|%s" "$SS_NAME" "$(ss_position "chunk %s of %s" "$SS_DONE" "$SS_TOTAL")"' _ "$TOP" "$LOOKUP")
assert_eq "found from the top level" "1-x|chunk 1 of 2" "$FOUND"
rm_tmp "$TOP"
echo ""

begin_test "monorepo: a session holding no gate costs the same however many projects the top level registers"
# Counts the programs the lookup starts (sed, head, tr, awk, cut, git) through
# logging stand-ins first on PATH.
count_lookup_programs() { # <number of registered projects>
  local n="$1" top bin i count tool real
  top=$(make_tmp); top=$(cd "$top" && pwd -P)
  bin="$top/.shim"; mkdir -p "$bin"
  for tool in sed head tr awk cut git; do
    real=$(command -v "$tool")
    printf '#!/bin/bash\necho %s >> "%s/.calls"\nexec "%s" "$@"\n' "$tool" "$top" "$real" > "$bin/$tool"
    chmod +x "$bin/$tool"
  done
  (
    cd "$top"
    git init -q
    mkdir -p .craft/projects
    for i in $(seq 1 "$n"); do
      mkdir -p "p$i/.craft"
      printf -- '---\nname: p%s\npath: p%s\n---\n' "$i" "$i" > ".craft/projects/p$i.md"
    done
  )
  : > "$top/.calls"
  (cd "$top" && PATH="$bin:$PATH" bash -c 'PROJECT_ROOT="$1/p1/"; source "$2"; session_story sessNone; session_workflow sessNone; true' _ "$top" "$LOOKUP") || true
  count=$(wc -l < "$top/.calls" | tr -d ' ')
  rm_tmp "$top"
  printf '%s' "$count"
}
SMALL=$(count_lookup_programs 2)
LARGE=$(count_lookup_programs 12)
assert_eq "12 registered projects start no more programs than 2" "$SMALL" "$LARGE"
echo ""

begin_test "the prompts that ask for this session's story name the lookup that exists"
for F in skills/adhoc/SKILL.md commands/references/mockup-inline.md commands/references/mockup-into-story.md commands/references/dial-inline.md commands/craft-ask.md; do
  assert_contains_literal "$F names it" 'hooks/scripts/session-story.sh' "$(cat "$PLUGIN_ROOT/$F")"
done
assert_file_exists "and it exists" "$PLUGIN_ROOT/hooks/scripts/session-story.sh"
echo ""

finish_tests

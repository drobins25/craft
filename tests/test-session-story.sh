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

# --- --for-mockup: which story a finished mockup can go into ----------------

# A project init never set up: no .global-state, no project.md.
mockup_project() {
  TEST_DIR=$(make_tmp) || exit 1
  TEST_DIR=$(cd "$TEST_DIR" && pwd -P)
  mkdir -p "$TEST_DIR/.craft/backlog" "$TEST_DIR/.craft/mockups"
}
set_up() { printf 'ACTIVE_CYCLE=""\n' > "$TEST_DIR/.craft/.global-state"; }
# story <path under .craft> <header lines> [body]
story() {
  mkdir -p "$(dirname "$TEST_DIR/.craft/$1")"
  printf -- '---\n%s\n---\n\n%s\n' "$2" "${3:-}" > "$TEST_DIR/.craft/$1"
}
# record <mockup folder> <header lines> [body]; sets R.
record() {
  mkdir -p "$TEST_DIR/.craft/mockups/$1"
  R="$TEST_DIR/.craft/mockups/$1/record.md"
  printf -- '---\n%s\n---\n\n%s\n' "$2" "${3:-}" > "$R"
}
# ask [record]: from /, with no session id, so nothing but the record's path can
# say which project this is.
ask() { (cd / && env -u CLAUDE_CODE_SESSION_ID -u CRAFT_PROJECT_ROOT bash "$LOOKUP" --for-mockup "${1:-$R}"); }
# ask_as <session> [record]
ask_as() { (cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && CLAUDE_CODE_SESSION_ID="$1" bash "$LOOKUP" --for-mockup "${2:-$R}"); }
# A story that names no look at all.
BARE=$'## Spark\nA thing.'

begin_test "a mockup that names a backlog story gets that story, with no gate and no session id"
mockup_project
story backlog/hero.md $'name: hero\ntitle: "Hero"\nstatus: backlog' "$BARE"
record 2026-01-01-m $'status: converged\nstory: hero'
assert_eq "the path, alone" "$TEST_DIR/.craft/backlog/hero.md" "$(ask)"
RC=0; ask >/dev/null || RC=$?
assert_eq "exit 0" "0" "$RC"
assert_eq "--root changes nothing" "$TEST_DIR/.craft/backlog/hero.md" "$(cd / && bash "$LOOKUP" --root /nowhere --for-mockup "$R")"
assert_eq "a relative record path" "$TEST_DIR/.craft/backlog/hero.md" "$(cd "$TEST_DIR" && unset CRAFT_PROJECT_ROOT && bash "$LOOKUP" --for-mockup .craft/mockups/2026-01-01-m/record.md)"
RC=0; OUT=$(bash "$LOOKUP" --for-mockup 2>&1 >/dev/null) || RC=$?
assert_eq "no path after the option: the message" "session-story: --for-mockup needs the mockup's record.md" "$OUT"
assert_eq "no path after the option: exit 1" "1" "$RC"
assert_eq "and nothing on stdout" "" "$(bash "$LOOKUP" --for-mockup 2>/dev/null || true)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "the story moved into a cycle and renumbered is still found"
mockup_project
story cycles/3-c/stories/7-renamed-file.md $'name: hero\nstatus: active' "$BARE"
record 2026-01-01-m $'status: converged\nstory: hero'
assert_eq "by its name:" "$TEST_DIR/.craft/cycles/3-c/stories/7-renamed-file.md" "$(ask)"
story cycles/3-c/stories/8-plain.md $'title: Plain\nstatus: active' "$BARE"
record 2026-01-01-m $'status: converged\nstory: plain'
assert_eq "by its file name without the number, when no story has that name:" "$TEST_DIR/.craft/cycles/3-c/stories/8-plain.md" "$(ask)"
record 2026-01-01-m $'status: converged\nstory: 8-plain'
assert_eq "by its file name with the number" "$TEST_DIR/.craft/cycles/3-c/stories/8-plain.md" "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a name no story has"
mockup_project
set_up
story backlog/built.md $'name: built\nstatus: active' "$BARE"
open_story sessA "$TEST_DIR/.craft/backlog/built.md"
record 2026-01-01-m $'status: converged\nstory: gone'
assert_eq "the note, and no path while this session builds another" \
  "note: The story this mockup was made for, \"gone\", wasn't found. It may have been renamed or deleted." "$(ask_as sessA)"
record 2026-01-01-m $'status: converged\nstory: 1.0'
story backlog/other.md $'name: 1.00\nstatus: active' "$BARE"
assert_eq "names that only look like the same number differ" \
  "note: The story this mockup was made for, \"1.0\", wasn't found. It may have been renamed or deleted." "$(ask)"
printf -- '---\nstatus: converged\nstory: a\001b\033[31m\n---\n' > "$R"
assert_eq "control characters are removed from the name" \
  "note: The story this mockup was made for, \"ab[31m\", wasn't found. It may have been renamed or deleted." "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "two stories with one name"
mockup_project
story cycles/1-a/stories/3-x.md $'name: twin\nstatus: complete' "$BARE"
story cycles/2-b/stories/twin.md $'name: twin\nstatus: active' "$BARE"
record 2026-01-01-m $'status: converged\nstory: twin'
assert_eq "the note" "note: 2 stories are named \"twin\", so Craft can't tell which one this mockup is for." "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a finished story"
mockup_project
story backlog/done.md $'name: done-one\ntitle: "Done \001One"\nstatus: complete' "$BARE"
record 2026-01-01-m $'status: converged\nstory: done-one'
assert_eq "the note, by title, control characters removed" \
  "note: The story this mockup was made for, \"Done One\", is already finished." "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a story another session is building"
mockup_project
set_up
story cycles/2-c/stories/3-s.md $'name: s\ntitle: S\nstatus: active' "$BARE"
story backlog/loose.md $'name: loose\ntitle: "Loose End"\nstatus: active' "$BARE"
open_story sessB "$TEST_DIR/.craft/cycles/2-c/stories/3-s.md"
record 2026-01-01-m $'status: converged\nstory: s'
assert_eq "the note names it and how to take it over" \
  "note: Story 3, \"S\", is held by another session. To take it over, run /craft:story-implement S." "$(ask_as sessA)"
assert_eq "the session building it gets the path" "$TEST_DIR/.craft/cycles/2-c/stories/3-s.md" "$(ask_as sessB)"
open_story sessC "$TEST_DIR/.craft/backlog/loose.md"
record 2026-01-01-n $'status: converged\nstory: loose'
assert_eq "a story with no number" \
  "note: \"Loose End\" is held by another session. To take it over, run /craft:story-implement Loose End." "$(ask_as sessA)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a story this same session is planning"
mockup_project
set_up
story backlog/hero.md $'name: hero\nstatus: planning\nplanning_stage: research' "$BARE"
record 2026-01-01-m $'status: converged\nstory: hero'
assert_eq "the path" "$TEST_DIR/.craft/backlog/hero.md" "$(ask_as sessA)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a record with no story line, an empty one, and the template's bracketed words"
mockup_project
set_up
story backlog/built.md $'name: built\nstatus: active' "$BARE"
B="$TEST_DIR/.craft/backlog/built.md"
open_story sessA "$B"
# The line exactly as the mockup flow's record template has it.
TEMPLATE_LINE='story: [the story this mockup is for, by its name - empty otherwise]'
i=0
for LINE in 'origin: x' 'story:' 'story: ""' "$TEMPLATE_LINE" 'story: none'; do
  i=$((i + 1))
  record "m$i" "status: converged"$'\n'"$LINE"
  assert_eq "[$LINE]: this session's active story" "$B" "$(ask_as sessA)"
  assert_eq "[$LINE]: no gate, nothing and no note" "" "$(ask_as sessNone)"
  record "m$i" "status: parked"$'\n'"$LINE"
  assert_eq "[$LINE] parked: nothing" "" "$(ask_as sessA)"
done
sed -i.bak 's/^status: active$/status: planning/' "$B"; rm -f "$B.bak"
record m9 'status: converged'
assert_eq "a story that isn't active: nothing" "" "$(ask_as sessA)"
RC=0; ask_as sessA >/dev/null || RC=$?
assert_eq "nothing to offer exits 0" "0" "$RC"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a parked record that names a story"
mockup_project
story backlog/hero.md $'name: hero\nstatus: backlog' "$BARE"
record 2026-01-01-m $'status: parked\nstory: hero'
assert_eq "the path" "$TEST_DIR/.craft/backlog/hero.md" "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a story with another mockup in its header"
mockup_project
H="$TEST_DIR/.craft/backlog/hero.md"
record 2026-02-02-new $'status: converged\nstory: hero'
story backlog/hero.md $'name: hero\nstatus: backlog\nmockup: 2026-01-01-old' "$BARE"
assert_eq "linked: with that name" "$H"$'\nlinked: 2026-01-01-old' "$(ask)"
story backlog/hero.md $'name: hero\nstatus: backlog\nmockup: 2026-01-01-old 2026-02-02-new' "$BARE"
assert_eq "this mockup there too: only the other" "$H"$'\nlinked: 2026-01-01-old' "$(ask)"
story backlog/hero.md $'name: hero\nstatus: backlog\nmockup: ".craft/mockups/2026-01-01-old/mockup.html", 2026-01-03-b  # two' "$BARE"
assert_eq "a path, a comma and a comment" "$H"$'\nlinked: 2026-01-01-old\nlinked: 2026-01-03-b' "$(ask)"
story backlog/hero.md $'name: hero\nstatus: backlog\nmockup: none' $'## Visual Direction\n**Vibe:** Calm'
assert_eq "none names no mockup" "$H"$'\nlinked: a direction picked earlier (Vibe)' "$(ask)"
story backlog/hero.md $'name: hero\nstatus: backlog\nmockup: 2026-02-02-new' \
  $'## Visual Direction\n**Source mockup:** .craft/mockups/2026-02-02-new/mockup.html - NORMATIVE.\n**Motion:** `rise` 200ms'
assert_eq "only this mockup, a second pass: asks nothing" "$H" "$(ask)"
story backlog/hero.md $'name: hero\nstatus: backlog\nmockup: 2026-02-02-new' $'## Visual Direction\n**Vibe:** Calm'
assert_eq "only this mockup in the header, no source line yet: asks nothing" "$H" "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a story whose header was swapped but whose old Source mockup line is still there"
mockup_project
H="$TEST_DIR/.craft/backlog/hero.md"
record 2026-02-02-new $'status: converged\nstory: hero'
story backlog/hero.md $'name: hero\nstatus: active\nmockup: 2026-02-02-new' \
  $'## Visual Direction\nA line quoting `**Source mockup:** .craft/mockups/quoted/mockup.html` is not one.\n```\n**Source mockup:** .craft/mockups/fenced/mockup.html\n```\n**Source mockup:** `.craft/mockups/2026-01-01-old/mockup.html`, option A - **NORMATIVE.**\n\n## Chunks\n### Chunk 1: x\n**Source mockup:** .craft/mockups/in-a-chunk/mockup.html'
assert_eq "linked: with the old name" "$H"$'\nlinked: 2026-01-01-old' "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a story with a vibe and a wireframe and no mockup"
mockup_project
H="$TEST_DIR/.craft/backlog/hero.md"
record 2026-02-02-new $'status: converged\nstory: hero'
HDR=$'name: hero\nstatus: backlog'
story backlog/hero.md "$HDR" $'## Visual Direction\n**Vibe:** Quiet Paper\n**Motion:**\n\n## Wireframe\n```\n+------+\n| [Go] |\n+------+\n```\n\n## Acceptance'
assert_eq "both named" "$H"$'\nlinked: a direction picked earlier (Vibe, Wireframe)' "$(ask)"
story backlog/hero.md "$HDR" $'## Visual Direction\n**Vibe:** Quiet\n- **Motion (GPU-safe):** none\n\n| Part | Role/State | Token | Value/Source |\n|---|---|---|---|\n| Card | resting | `--ink` | mockup |'
assert_eq "a vibe and a table; a motion of none is not one" "$H"$'\nlinked: a direction picked earlier (Vibe, table)' "$(ask)"
story backlog/hero.md "$HDR" $'## Visual Direction\n**Motion:**\n- the card rises 200ms\n\n### Wireframe\n```\n[Save]  [Cancel]\n```'
assert_eq "a motion written under its label, a wireframe under a smaller heading" "$H"$'\nlinked: a direction picked earlier (Motion, Wireframe)' "$(ask)"
story backlog/hero.md "$HDR" $'## Visual Direction\n**Vibe:** Quiet\n\n## Chunks\n### Chunk 1: x'
assert_eq "a planned story never gets that line" "$H" "$(ask)"
for T in story-backlog.md story-full.md; do
  sed 's/{{STORY_NAME}}/hero/g' "$PLUGIN_ROOT/templates/$T" > "$H"
  assert_eq "the untouched $T gives no linked: line" "$H" "$(ask)"
done
for F in commands/craft-story-new.md commands/references/cycle-design/default-mode.md; do
  BLOCK=$(awk '/^## Visual Direction$/ { on = 1 } /^## Acceptance$/ && on { exit } on' "$PLUGIN_ROOT/$F")
  assert_contains_literal "$F has a template to read" '| [element] |' "$BLOCK"
  story backlog/hero.md "$HDR" "$BLOCK"
  assert_eq "the untouched template in $F gives no linked: line" "$H" "$(ask)"
done
rm_tmp "$TEST_DIR"
echo ""

begin_test "a story being built, with a filled table, and a record that names none"
mockup_project
set_up
story backlog/built.md $'name: built\nstatus: active' $'## Visual Direction\n**Vibe:** Loud\n\n| Part | Role/State | Token | Value/Source |\n|---|---|---|---|\n| Card | resting | - | mockup |\n\n## Chunks\n### Chunk 1: x'
open_story sessA "$TEST_DIR/.craft/backlog/built.md"
record 2026-01-01-m 'status: converged'
assert_eq "the path alone, as today" "$TEST_DIR/.craft/backlog/built.md" "$(ask_as sessA)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a name that is one story's name: and another's file name"
mockup_project
story backlog/alpha.md $'name: beta\nstatus: active' "$BARE"
story cycles/1-a/stories/2-beta.md $'name: gamma\nstatus: active' "$BARE"
story backlog/beta.md $'name: delta\nstatus: active' "$BARE"
record 2026-01-01-m $'status: converged\nstory: beta'
assert_eq "the first story only" "$TEST_DIR/.craft/backlog/alpha.md" "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a record whose body quotes story: other"
mockup_project
story backlog/mine.md $'name: mine\nstatus: active' "$BARE"
story backlog/other.md $'name: other\nstatus: active' "$BARE"
record 2026-01-01-m $'status: converged\nstory: "mine"  # the one' $'## Brief\nstory: other'
assert_eq "the header's value wins" "$TEST_DIR/.craft/backlog/mine.md" "$(ask)"
record 2026-01-01-m 'status: converged' 'story: other'
assert_eq "a body line alone names nothing" "" "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a record cut off before its header closes, and one that isn't there"
mockup_project
story backlog/hero.md $'name: hero\nstatus: active' "$BARE"
UNREAD="note: This mockup's record can't be read, so Craft can't tell which story it's for."
record 2026-01-01-m 'status: converged'
printf -- '---\nstatus: converged\nstory: hero\n' > "$R"
assert_eq "cut off" "$UNREAD" "$(ask)"
: > "$R"
assert_eq "empty" "$UNREAD" "$(ask)"
assert_eq "not there" "$UNREAD" "$(ask "$TEST_DIR/.craft/mockups/nope/record.md")"
assert_eq "in no folder at all" "$UNREAD" "$(ask "$TEST_DIR/nope/deeper/record.md")"
RC=0; ask >/dev/null || RC=$?
assert_eq "exit 0" "0" "$RC"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a story name with quotes, a * and a Windows line ending"
mockup_project
NAME='the "big" *one* \n [x]?'
printf -- '---\r\nname: %s\r\nstatus: active\r\n---\r\n' "$NAME" > "$TEST_DIR/.craft/backlog/odd.md"
story backlog/decoy.md $'name: the "big" XXoneXX \\n x?\nstatus: active' "$BARE"
record 2026-01-01-m 'status: converged'
printf -- '---\r\nstatus: converged\r\nstory: %s\r\n---\r\n' "$NAME" > "$R"
assert_eq "matched as written" "$TEST_DIR/.craft/backlog/odd.md" "$(ask)"
story backlog/quoted.md $'name: \'it\'\'s *\'\nstatus: active' "$BARE"
record 2026-01-01-m $'status: converged\nstory: "it\'s *"'
assert_eq "quotes around it on either side" "$TEST_DIR/.craft/backlog/quoted.md" "$(ask)"
rm_tmp "$TEST_DIR"
echo ""

begin_test ".craft reached through a link"
mockup_project
set_up
# The link points at a folder with another name, so a resolved path has no .craft in it.
mv "$TEST_DIR/.craft" "$TEST_DIR/store"
ln -s "$TEST_DIR/store" "$TEST_DIR/.craft"
story backlog/hero.md $'name: hero\ntitle: Hero\nstatus: active' "$BARE"
H="$TEST_DIR/.craft/backlog/hero.md"
record 2026-01-01-m $'status: converged\nstory: hero'
assert_eq "the named story" "$H" "$(ask)"
open_story sessB "$H"
assert_eq "held by another session is still seen" \
  "note: \"Hero\" is held by another session. To take it over, run /craft:story-implement Hero." "$(ask_as sessA)"
assert_eq "its own session gets the path" "$H" "$(ask_as sessB)"
record 2026-01-01-n 'status: converged'
assert_eq "a record that names none gets the gate's story" "$TEST_DIR/store/backlog/hero.md" "$(ask_as sessB)"
rm_tmp "$TEST_DIR"
echo ""

finish_tests

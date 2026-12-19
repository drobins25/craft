#!/bin/bash
# test-picked-top-build.sh - A terminal at a monorepo top picks a sub-project. The
# build's own commands, read out of the build skill and the coordinator skill, are
# then run from the top, where an agent's shell starts every call. Each must act
# on the picked project: its story, its files, its repository.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

PLUGIN="$(cd "$SCRIPT_DIR/../plugins/craft" && pwd)"
H="$PLUGIN/hooks/scripts"
BUILD="$PLUGIN/skills/story-build/SKILL.md"
FINAL="$PLUGIN/skills/story-build/references/story-final.md"
COORD="$PLUGIN/skills/story-implement/SKILL.md"
SID="picked-top-build-1"
H3='###'; H2='##'

# Runs a command the way a session at the top would: no project in the
# environment, this test's own session id.
at() { # <folder> <command...>
  local d="$1"; shift
  ( cd "$d" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_PROJECT_NAME -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID \
      CLAUDE_CODE_SESSION_ID="$SID" CLAUDE_PLUGIN_ROOT="$PLUGIN" "$@" )
}

project() { # <.craft folder> <word>
  mkdir -p "$1/cycles/1-x/stories" "$1/backlog"
  printf 'x\n' > "$1/project.md"; printf '# Craft Global State\n' > "$1/.global-state"
  printf 'name: x\ntitle: X %s\nstatus: ready\ncreated: 2026-12-18\nupdated: 2026-12-18\n' "$2" > "$1/cycles/1-x/cycle.yaml"
  cat > "$1/cycles/1-x/stories/1-s.md" <<EOF
---
name: s
title: "Story of $2"
status: ready
cycle: 1-x
story_number: 1
decisions: []
chunks_total: 1
chunks_complete: 0
current_chunk: 1
---

$H2 Acceptance
- [ ] src/a.txt holds two

$H2 Chunks

$H3 Chunk 1: Put two in src/a.txt

**Run:**
- \`grep -q two src/a.txt\`

**Done When:**
- [ ] src/a.txt holds two
EOF
}

# One command out of a prompt file: the backticked text that holds <marker>, or
# the whole line when it is a code line, with the skill's placeholders filled.
skill_cmd() { # <file> <marker> <story> <project root>
  local line
  line=$(grep -F -- "$2" "$1" | head -1)
  case "$line" in
    *'`'*) line=$(printf '%s\n' "$line" | awk -v m="$2" -F'`' '{ for (i = 2; i <= NF; i += 2) if (index($i, m)) { print $i; exit } }') ;;
    *) line="${line#"${line%%[![:space:]]*}"}" ;;
  esac
  line="${line//<story file>/$3}"
  line="${line//<the story\'s file>/$3}"
  line="${line//<the story\'s full path>/$3}"
  line="${line//<project root>/$4}"
  line="${line//<its project root>/$4}"
  line="${line//<build dir>/$4/.craft/cycles/1-x}"
  line="${line//<story name>/1-s}"
  line="${line//<the list\'s paths>/src/a.txt}"
  printf '%s\n' "$line"
}

REL=.craft/cycles/1-x/stories/1-s.md

# ---------------------------------------------------------------------------
# One repository, .craft ignored, the top and the sub-project each with a story
# at the same path.
T="$(make_tmp)"; M="$T/mono"; A="$M/apps/a"; ST="$A/$REL"
mkdir -p "$A/src" "$M/.craft/projects"
( cd "$M" && git init -q -b main . && printf '.craft/\n' > .gitignore && echo one > apps/a/src/a.txt \
  && git add .gitignore apps && git -c user.email=t@t -c user.name=t commit -qm init )
project "$A/.craft" a
project "$M/.craft" top
printf -- '---\nname: a\npath: apps/a\n---\n' > "$M/.craft/projects/a.md"

begin_test "the pick is made, and the top resolves to the picked project"
assert_eq "pin-project.sh says so" "pinned a | $A" "$(at "$M" bash "$H/pin-project.sh" "$A" a 2>&1)"
FOUND="$(at "$M" bash -c "source '$H/find-workshop.sh' 2>/dev/null; printf '%s' \"\${PROJECT_ROOT%/}\"")" || true
assert_eq "find-workshop.sh gives the pick" "$A" "$FOUND"

begin_test "story-root.sh gives the story's full path and its project root, from the path on its line"
if [ -f "$H/story-root.sh" ]; then OUT="$(at "$M" bash "$H/story-root.sh" "$REL" 2>&1)" || true; else OUT="no story-root.sh"; fi
assert_eq "line 1 is the picked project's story" "$ST" "$(printf '%s\n' "$OUT" | sed -n 1p)"
assert_eq "line 2 is the project find-workshop.sh gives" "$FOUND" "$(printf '%s\n' "$OUT" | sed -n 2p)"

begin_test "story_project_dir reads the project root off a story's path"
pd() { bash -c "source '$H/story-cycle.sh'; if declare -F story_project_dir >/dev/null; then story_project_dir \"\$1\"; else echo 'no story_project_dir'; fi" _ "$1"; }
assert_eq "a story in a folder of stories" "/p" "$(pd /p/.craft/cycles/1-x/stories/1-s.md)"
assert_eq "a backlog story" "/p" "$(pd /p/.craft/backlog/login.md)"
assert_eq "any other path has none" "" "$(pd /p/src/1-s.md)"

begin_test "starting a story by the path on its line starts the picked project's story"
at "$M" bash "$H/start-story.sh" "$REL" >/dev/null 2>&1 || true
assert_eq "the picked project's story is active" "status: active" "$(grep -m1 '^status:' "$ST")"
assert_eq "the top's own story at the same path is untouched" "status: ready" "$(grep -m1 '^status:' "$M/$REL")"
[ "$(grep -m1 '^status:' "$ST")" = "status: active" ] || at "$M" bash "$H/start-story.sh" "$ST" >/dev/null 2>&1
echo two >> "$A/src/a.txt"
at "$M" bash "$H/complete-chunk.sh" "$ST" 1 >/dev/null 2>&1 || true
echo three >> "$A/src/a.txt"   # a change after the last close, as a finish makes

begin_test "the build skill's changed-files call, run from the top"
CHANGED="$(at "$M" bash -c "$(skill_cmd "$BUILD" '--exclude-standard -- .craft' "$ST" "$A")" 2>&1)" || true
assert_eq "it lists the story's file as the project names it" "src/a.txt" "$(printf '%s\n' "$CHANGED" | head -1)"

begin_test "the coordinator's look before the commit, run from the top"
LOOK="$(at "$M" bash -c "$(skill_cmd "$COORD" 'story-snapshot.sh" changes' "$ST" "$A")" 2>&1)" || true
assert_eq "it sees the one file changed since the last close, as the project names it" "1" "$(printf '%s\n' "$LOOK" | grep -c '^ *src/a\.txt ')"

begin_test "the full run, run from the top"
RUN="$(at "$M" bash -c "$(skill_cmd "$FINAL" 'check-packet.sh" build' "$ST" "$A")" 2>&1 | sed -n 2p)" || true
assert_eq "its command passes" "commands: 1 run, all passed" "$RUN"

begin_test "a script handed a folder that is not the story's project root says so"
RC=0; OUT="$(at "$M" bash "$H/story-snapshot.sh" changes "$ST" "$M" 2>&1)" || RC=$?
assert_eq "story-snapshot.sh exits 2" "2" "$RC"
assert_contains_literal "and names the cause" "the story's own project root" "$OUT"
RC=0; OUT="$(at "$M" bash "$H/check-packet.sh" build "$ST" "$M" "$(make_tmp)" 2>&1)" || RC=$?
assert_eq "check-packet.sh build exits 2" "2" "$RC"
assert_contains_literal "and names the cause" "the story's own project root" "$OUT"
LIST="$T/list"; printf 'story: 1-s\nsrc/a.txt\n' > "$LIST"
RC=0; OUT="$(at "$M" bash "$H/check-packet.sh" fresh "$ST" "$M" "$LIST" 2>&1)" || RC=$?
assert_eq "check-packet.sh fresh exits 2" "2" "$RC"
assert_contains_literal "and names the cause" "the story's own project root" "$OUT"

begin_test "the commit takes the list the changed-files call printed"
at "$M" bash "$H/check-packet.sh" build "$ST" "$A" "$(make_tmp)" >/dev/null 2>&1 || true
printf 'story: 1-s\n%s\n' "$(printf '%s\n' "$CHANGED" | grep -v '^\.craft' | head -1)" | at "$M" bash "$H/complete-story.sh" "$ST" >/dev/null 2>&1 || true
assert_eq "the story's file is the commit" "apps/a/src/a.txt" "$(git -C "$M" show --name-only --format= HEAD | tr '\n' ' ' | sed 's/ $//')"

# ---------------------------------------------------------------------------
# One repository that tracks .craft.
T2="$(make_tmp)"; M2="$T2/mono"; A2="$M2/apps/a"; ST2="$A2/$REL"
mkdir -p "$A2/src" "$M2/.craft/projects"
project "$A2/.craft" a
printf 'x\n' > "$M2/.craft/project.md"; printf '# Craft Global State\n' > "$M2/.craft/.global-state"
printf -- '---\nname: a\npath: apps/a\n---\n' > "$M2/.craft/projects/a.md"
echo one > "$A2/src/a.txt"
( cd "$M2" && git init -q -b main . && git add -A && git -c user.email=t@t -c user.name=t commit -qm init )
at "$M2" bash "$H/pin-project.sh" "$A2" a >/dev/null 2>&1 || true
at "$M2" bash "$H/start-story.sh" "$ST2" >/dev/null 2>&1 || true
echo two >> "$A2/src/a.txt"
at "$M2" bash "$H/complete-chunk.sh" "$ST2" 1 >/dev/null 2>&1 || true

begin_test "with .craft tracked, the changed-files call names every path from the project root"
CHANGED2="$(at "$M2" bash -c "$(skill_cmd "$BUILD" '--exclude-standard -- .craft' "$ST2" "$A2")" 2>&1)" || true
assert_eq "no path is given from the top" "0" "$(printf '%s\n' "$CHANGED2" | grep -c '^apps/')"
assert_contains_literal "the story file is listed as the project names it" "$REL" "$CHANGED2"

# ---------------------------------------------------------------------------
# A registered sub-project that is its own repository.
T3="$(make_tmp)"; M3="$T3/mono"; C3="$M3/apps/c"; ST3="$C3/$REL"
mkdir -p "$C3/src" "$M3/.craft/projects"
( cd "$M3" && git init -q -b main . && printf '.craft/\napps/c/\n' > .gitignore && git add .gitignore && git -c user.email=t@t -c user.name=t commit -qm top )
printf 'x\n' > "$M3/.craft/project.md"; printf '# Craft Global State\n' > "$M3/.craft/.global-state"
printf -- '---\nname: c\npath: apps/c\n---\n' > "$M3/.craft/projects/c.md"
( cd "$C3" && git init -q -b main . && printf '.craft/\n' > .gitignore && echo one > src/a.txt && git add .gitignore src && git -c user.email=t@t -c user.name=t commit -qm init )
project "$C3/.craft" c
at "$M3" bash "$H/pin-project.sh" "$C3" c >/dev/null 2>&1 || true
at "$M3" bash "$H/start-story.sh" "$ST3" >/dev/null 2>&1 || true
echo two >> "$C3/src/a.txt"
at "$M3" bash "$H/complete-chunk.sh" "$ST3" 1 >/dev/null 2>&1 || true
at "$M3" bash "$H/check-packet.sh" build "$ST3" "$C3" "$(make_tmp)" >/dev/null 2>&1 || true

begin_test "the skill's commit call, run from the top, reads the picked project's own repository"
COMMIT_CMD="$(skill_cmd "$BUILD" 'complete-story.sh" "<story file>" <<' "$ST3" "$C3")"
OUT="$(at "$M3" bash -c "$COMMIT_CMD || true
story: 1-s
src/a.txt
LIST" 2>&1)"
HEADS="$(printf '%s\n' "$OUT" | grep -E '^[0-9a-f]{40}$')"
assert_eq "it prints HEAD before and after" "2" "$(printf '%s\n' "$HEADS" | grep -c .)"
assert_not_eq "and the commit moved it" "$(printf '%s\n' "$HEADS" | sed -n 1p)" "$(printf '%s\n' "$HEADS" | sed -n 2p)"

# ---------------------------------------------------------------------------
# A stray story at the same relative path, in the home folder's .craft and in a
# folder three levels above the project. A relative path is this terminal's
# project's only: the stray is never used, and the three scripts refuse alike.
T4="$(make_tmp)"; FH="$T4/home"; P4="$FH/work/proj"; UP="$T4/up"; P5="$UP/l1/l2/proj"
mkdir -p "$P4/.craft" "$P5/.craft"
project "$FH/.craft" stray-home
project "$UP/.craft" stray-above
for p in "$P4" "$P5"; do
  printf '# Craft Global State\n' > "$p/.craft/.global-state"; printf 'x\n' > "$p/.craft/project.md"
  ( cd "$p" && git init -q -b main . )
done
at_home() { local d="$1"; shift; at "$d" env HOME="$FH" "$@"; }

for case in "home:$P4:$FH" "above:$P5:$UP"; do
  name="${case%%:*}"; rest="${case#*:}"; proj="${rest%%:*}"; stray="${rest#*:}"
  begin_test "a stray story in the $name folder's .craft is never taken for the project's"
  RC=0; ROOT_OUT="$(at_home "$proj" bash "$H/story-root.sh" "$REL" 2>&1)" || RC=$?
  assert_eq "story-root.sh refuses" "1" "$RC"
  assert_eq "with the approved line" "story-root: no story file at $REL (looked in $proj)" "$ROOT_OUT"
  RC=0; OUT="$(at_home "$proj" bash "$H/start-story.sh" "$REL" 2>&1)" || RC=$?
  assert_eq "start-story.sh refuses" "1" "$RC"
  assert_eq "the same way" "$ROOT_OUT" "$OUT"
  RC=0; OUT="$(at_home "$proj" bash "$H/complete-story.sh" --no-commit "$REL" </dev/null 2>&1)" || RC=$?
  assert_eq "complete-story.sh refuses" "1" "$RC"
  assert_eq "the same way" "$ROOT_OUT" "$OUT"
  assert_eq "the stray story is untouched" "status: ready" "$(grep -m1 '^status:' "$stray/$REL")"
done

begin_test "an absolute path still works, wherever it is"
OUT="$(at_home "$P4" bash "$H/story-root.sh" "$FH/$REL" 2>&1)" || true
assert_eq "story-root.sh takes the path given" "$FH/$REL
$FH" "$OUT"

rm_tmp "$T" "$T2" "$T3" "$T4"
echo ""

finish_tests "test-picked-top-build"

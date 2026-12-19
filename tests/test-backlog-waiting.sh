#!/bin/bash
# test-backlog-waiting.sh - backlog-waiting.sh counts and lists the backlog's
# waiting stories: a finished backlog story stays in .craft/backlog/, built where
# it is, and is never counted or listed as waiting work.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

BW="$SCRIPTS_DIR/backlog-waiting.sh"

echo "=== test-backlog-waiting.sh ==="
echo ""

P=$(make_tmp)
trap 'rm_tmp "$P"' EXIT
mkdir -p "$P/.craft/backlog/.events" "$P/.craft/cycles"
printf '' > "$P/.craft/.global-state"
story() { printf -- '---\ntitle: "%s"\nstatus: %s\n---\nbody\nstatus: complete\n' "$2" "$3" > "$P/.craft/backlog/$1.md"; }
story a-ready "A" ready
story b-planning "B" planning
story c-done "C" complete
story d-gone "D" superseded
story e-building "E" active
story f-backlog "F" backlog
printf '# notes, no front matter\nstatus: ready\n' > "$P/.craft/backlog/g-notes.md"
printf -- '---\nstatus: complete\n---\n' > "$P/.craft/backlog/.events/x.md"

begin_test "count: every backlog story but complete and superseded ones, and no file without front matter"
assert_eq "count" "4" "$(cd "$P" && CRAFT_PROJECT_ROOT="$P" bash "$BW" count)"
echo ""

begin_test "list: the same stories, one project-relative path a line, by file name"
assert_eq "list" ".craft/backlog/a-ready.md
.craft/backlog/b-planning.md
.craft/backlog/e-building.md
.craft/backlog/f-backlog.md" "$(cd "$P" && CRAFT_PROJECT_ROOT="$P" bash "$BW" list)"
echo ""

begin_test "a status line in the body never counts; quoted and CRLF statuses read as written"
printf -- '---\r\nstatus: "complete"\r\n---\r\n' > "$P/.craft/backlog/h-crlf.md"
assert_eq "still four" "4" "$(cd "$P" && CRAFT_PROJECT_ROOT="$P" bash "$BW" count)"
rm -f "$P/.craft/backlog/h-crlf.md"
echo ""

begin_test "found from the folder it runs in; outside a project, or with no backlog, 0 and nothing listed"
assert_eq "from a sub-folder" "4" "$(cd "$P/.craft/cycles" && env -u CRAFT_PROJECT_ROOT bash "$BW" count)"
NP=$(make_tmp)
assert_eq "outside a project" "0" "$(cd "$NP" && env -u CRAFT_PROJECT_ROOT HOME="$NP" bash "$BW" count)"
assert_eq "nothing listed" "" "$(cd "$NP" && env -u CRAFT_PROJECT_ROOT HOME="$NP" bash "$BW" list)"
mkdir -p "$NP/.craft/cycles"; printf '' > "$NP/.craft/.global-state"
assert_eq "no backlog folder" "0" "$(cd "$NP" && CRAFT_PROJECT_ROOT="$NP" bash "$BW" count)"
rm_tmp "$NP"
echo ""

begin_test "a root given on the command line wins"
assert_eq "count" "4" "$(cd / && env -u CRAFT_PROJECT_ROOT bash "$BW" count "$P")"
echo ""

begin_test "the session start line counts only waiting backlog stories; the prompt line counts none"
SS_OUT=$(cd "$P" && env -u CRAFT_PROJECT_ROOT CLAUDE_ENV_FILE="$P/env" bash "$SCRIPTS_DIR/session-start.sh" </dev/null 2>/dev/null)
assert_contains "session start says 4" "Backlog: 4 stories" "$SS_OUT"
IN_OUT=$(cd "$P" && env -u CRAFT_PROJECT_ROOT bash "$SCRIPTS_DIR/inject-craft-context.sh" </dev/null 2>/dev/null | head -1)
assert_eq "the prompt line says no story is in progress" "[Craft:No story in progress]" "$IN_OUT"
echo ""

begin_test "the commands that count or list waiting backlog work run the script"
for f in commands/craft-status.md commands/craft.md commands/craft-cycle-assign.md commands/craft-planning.md; do
  assert_contains_literal "$f runs it" 'hooks/scripts/backlog-waiting.sh' "$(cat "$PLUGIN_ROOT/$f")"
done
echo ""

finish_tests

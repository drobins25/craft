#!/bin/bash
# test-resume-routing.sh - A story in progress is picked back up by
# /craft:story-implement. There is no separate resume command: a bare
# story-implement call takes the active story as given, and its Resume holds the
# write gate and checks the story's snapshots before anything is built. (/craft's
# own route into a build is pinned in test-coordinator-routes.sh.)

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

ROOT="$SCRIPT_DIR/.."
REPO="$ROOT/plugins/craft"
IMPL="$REPO/commands/craft-story-implement.md"

echo "=== test-resume-routing.sh ==="
echo ""

begin_test "a bare story-implement call takes the active story as given, and an active story resumes"
WHICH="$(grep -F '1. **Which story.**' "$IMPL")"
assert_contains_literal "on a call with no arguments, the active CURRENT_STORY is taken as given" \
  'On a call with no arguments at all, the story `CURRENT_STORY` names in `.craft/.global-state` is taken as given when its file in the active cycle'"'"'s `stories` folder has `status: active`' "$WHICH"
P_ACTIVE="$(awk '{ i = index($0, "is taken as given when its file"); print (i ? i : 0); exit }' <<< "$WHICH")"
P_READY="$(awk '{ i = index($0, "Otherwise, and for arguments that name no story such as `pick a story`, list the stories with `status: ready`"); print (i ? i : 0); exit }' <<< "$WHICH")"
assert_eq "the active story is checked before ready stories are listed" "yes" \
  "$([ "$P_ACTIVE" -gt 0 ] && [ "$P_READY" -gt "$P_ACTIVE" ] && echo yes || echo no)"
assert_contains_literal "an active story goes to Resume" '   - `active`: Resume (below).' "$(cat "$IMPL")"
echo ""

begin_test "the builder's picker lists ready stories for a call that names none"
assert_contains_literal "story-implement lists ready stories for pick a story" \
  'for arguments that name no story such as `pick a story`, list the stories with `status: ready`' "$WHICH"
echo ""

begin_test "Resume holds the write gate first, with the takeover question"
RESUME="$(sed -n '/^\*\*Resume\*\* an active story/,/^## Each chunk/p' "$IMPL")"
assert_contains_literal "step a runs Hold This Session's Gate before anything else" \
  "a. Run Hold This Session's Gate (below) before anything else" "$RESUME"
assert_contains_literal "the takeover question is asked when another session holds the story" \
  "Another session's gate names [story]. It may be building now. Take it over, or stop?" "$(cat "$IMPL")"
echo ""

begin_test "Resume checks the start snapshot and stops when it is missing, offering no rollback"
# The stop itself runs in test-snapshot-fail-closed.sh, on the command's own text.
STEP_B="$(grep -F '   b. The chunk to build, N' "$IMPL")"
assert_contains_literal "Resume checks the start snapshot" 'fix-checks.sh" changed' "$STEP_B"
assert_contains_literal "a failed check stops" 'A `fix-checks:` line stops (When something is off) with that line.' "$STEP_B"
assert_not_contains "Resume never remakes a chunk's snapshot" 'story-snapshot.sh" take' "$STEP_B"
assert_not_contains "no rollback is offered in Resume" '[Rr]oll back\|[Rr]ollback' "$RESUME"
echo ""

begin_test "no stale story-continue reference is left"
assert_file_not_exists "the command file is gone" "$REPO/commands/craft-story-continue.md"
STALE="$(grep -rlF 'story-continue' "$REPO" "$ROOT/README.md" "$ROOT/DESIGN.md" "$ROOT/CONTRIBUTING.md" 2>/dev/null || true)"
assert_eq "no file in the plugin or the docs names story-continue" "" "$STALE"
assert_eq "the set-down status line names story-implement" "2" \
  "$(grep -cF '/craft:story-implement${GATE_SUFFIX}' "$REPO/hooks/scripts/stop-hook-guard.sh" || true)"
echo ""

finish_tests "test-resume-routing"

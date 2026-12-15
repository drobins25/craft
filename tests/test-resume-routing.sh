#!/bin/bash
# test-resume-routing.sh - A story in progress is picked back up by
# /craft:story-implement. There is no separate resume command: the coordinator
# hands the active story's path to the builder, whose Resume holds the write gate
# and checks the story's snapshots before anything is built. (/craft's own route
# into a build is pinned in test-coordinator-routes.sh.)

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

ROOT="$SCRIPT_DIR/.."
REPO="$ROOT/plugins/craft"
IMPL="$REPO/skills/story-build/SKILL.md"

echo "=== test-resume-routing.sh ==="
echo ""

begin_test "an active story resumes, and a call with no story named ends with one line"
assert_contains_literal "an active story goes to Resume" '   - `active`: Resume (below).' "$(cat "$IMPL")"
echo ""

begin_test "Resume holds the write gate first, with the takeover question sent up"
RESUME="$(sed -n '/^\*\*Resume\*\* an active story/,/^## Each chunk/p' "$IMPL")"
assert_contains_literal "step a runs Hold This Session's Gate before anything else" \
  "a. Run Hold This Session's Gate (below) before anything else" "$RESUME"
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
assert_contains_literal "the set-down status line names story-implement" 'set down · [${CYCLE_TITLE}] · ${POSITION} · /craft:story-implement${GATE_SUFFIX}' \
  "$(cat "$REPO/hooks/scripts/stop-hook-guard.sh")"
echo ""

finish_tests "test-resume-routing"

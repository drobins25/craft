#!/bin/bash
# test-whats-next.sh - whats-next.sh says when a planned cycle (the newest whose
# cycle.yaml says planning or ready) and planned backlog stories compete, and gives the card's facts: the newest stories first,
# dates as labels, and the recommendation for whichever was touched most recently
# (a tie goes to the build).

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

NEXT="$SCRIPTS_DIR/whats-next.sh"
TODAY=2026-12-16

TMPS=()
cleanup_all() { rm_tmp "${TMPS[@]}"; }
trap cleanup_all EXIT

# mkproj [<cycle status>]: a project whose cycle 18-plan (status planning unless
# named) has one story still planning, dated 2026-12-14, and an active cycle
# 16-now that is no planned cycle.
mkproj() {
  local d
  d=$(make_tmp) || exit 1
  mkdir -p "$d/.craft/backlog" "$d/.craft/cycles/18-plan/stories" "$d/.craft/cycles/16-now/stories"
  printf '# Craft Global State\n' > "$d/.craft/.global-state"
  printf "title: 'Cycle 18: Plan'\nstatus: %s\ncreated: 2026-12-01\nupdated: 2026-12-01\n" "${1:-planning}" > "$d/.craft/cycles/18-plan/cycle.yaml"
  printf -- '---\ntitle: "P"\nstatus: planning\nupdated: 2026-12-14\n---\n' > "$d/.craft/cycles/18-plan/stories/1-p.md"
  printf "title: 'Cycle 16: Now'\nstatus: active\nupdated: 2026-12-16\n" > "$d/.craft/cycles/16-now/cycle.yaml"
  echo "$d"
}

# story <proj> <file> <title> <status> <chunks> [updated] [created]
story() {
  {
    printf -- '---\ntitle: "%s"\nstatus: %s\nchunks_total: %s\n' "$3" "$4" "$5"
    [ -z "${6:-}" ] || printf 'updated: %s\n' "$6"
    [ -z "${7:-}" ] || printf 'created: %s\n' "$7"
    printf -- '---\nbody\n'
  } > "$1/.craft/backlog/$2"
}

run() { (cd "$1" && env -u CRAFT_PROJECT_ROOT CRAFT_TODAY="$TODAY" bash "$NEXT"); }

echo "=== test-whats-next.sh ==="
echo ""

begin_test "no choice to make prints none"
P=$(mkproj active); TMPS+=("$P")
story "$P" a.md "A" ready 2 2026-04-25
assert_eq "no cycle says planning or ready" "none" "$(run "$P")"
P=$(mkproj proposal); TMPS+=("$P")
story "$P" a.md "A" ready 2 2026-04-25
assert_eq "a proposal cycle is left out" "none" "$(run "$P")"
P=$(mkproj complete); TMPS+=("$P")
story "$P" a.md "A" ready 2 2026-04-25
assert_eq "a complete cycle" "none" "$(run "$P")"
P=$(mkproj); TMPS+=("$P")
printf 'PLANNING_CYCLE="9-gone"\n' > "$P/.craft/.global-state"
sed -i.bak 's/^status: planning$/status: active/' "$P/.craft/cycles/18-plan/cycle.yaml"
story "$P" a.md "A" ready 2 2026-04-25
assert_eq "an old shared PLANNING_CYCLE line is not read" "none" "$(run "$P")"
P=$(mkproj); TMPS+=("$P")
story "$P" a.md "A" planning 0 2026-04-25
story "$P" b.md "B" ready 0 2026-04-25
assert_eq "no backlog story ready with chunks" "none" "$(run "$P")"
D=$(make_tmp); TMPS+=("$D")
assert_eq "outside a project" "none" "$(run "$D")"
echo ""

begin_test "Darin's case: planning touched Dec 14, three April stories: each named, planning recommended"
P=$(mkproj); TMPS+=("$P")
story "$P" a.md "Oldest" ready 2 2026-04-13
story "$P" b.md "Middle" ready 2 2026-04-16
story "$P" c.md "Newest" ready 2 2026-04-25
assert_eq "the card" "choose
plan 18-plan | Cycle 18: Plan | planning | Dec 14
build .craft/backlog/c.md | Newest | Apr 25
build .craft/backlog/b.md | Middle | Apr 16
build .craft/backlog/a.md | Oldest | Apr 13
recommend plan" "$(run "$P")"
echo ""

begin_test "87 stories: two named, the rest counted with their date range"
P=$(mkproj); TMPS+=("$P")
for i in $(seq 1 87); do story "$P" "s$(printf '%02d' "$i").md" "S$i" ready 1 "2026-$(printf '%02d' $(( (i % 11) + 1 )))-$(printf '%02d' $(( (i % 27) + 1 )))"; done
story "$P" zz-new.md "Brand new" ready 1 2026-12-10
OUT=$(run "$P")
assert_eq "first build line is the newest" "build .craft/backlog/zz-new.md | Brand new | Dec 10" "$(printf '%s\n' "$OUT" | sed -n 3p)"
assert_eq "two build lines" "2" "$(printf '%s\n' "$OUT" | grep -c '^build ')"
assert_contains_literal "the rest counted" "more 86 | " "$OUT"
assert_eq "planning is newer" "recommend plan" "$(printf '%s\n' "$OUT" | tail -1)"
echo ""

begin_test "recency picks the recommendation; a same-day tie goes to the build; today and yesterday read as words"
P=$(mkproj); TMPS+=("$P")
story "$P" a.md "Fresh" ready 2 2026-12-15
assert_eq "a story newer than planning" "build .craft/backlog/a.md | Fresh | yesterday
recommend build" "$(run "$P" | tail -2)"
P=$(mkproj); TMPS+=("$P")
story "$P" a.md "Same day" ready 2 2026-12-14
assert_eq "a tie" "recommend build" "$(run "$P" | tail -1)"
sed -i.bak 's/^updated: 2026-12-14/updated: 2026-12-16/' "$P/.craft/cycles/18-plan/stories/1-p.md"
assert_eq "planning touched today wins over Dec 14" "plan 18-plan | Cycle 18: Plan | planning | today" "$(run "$P" | sed -n 2p)"
assert_eq "and is recommended" "recommend plan" "$(run "$P" | tail -1)"
echo ""

begin_test "dates fall back to created:, an undated story sorts last, and an earlier year shows its year"
P=$(mkproj); TMPS+=("$P")
story "$P" a.md "No date" ready 1
story "$P" b.md "Created only" ready 1 "" 2025-03-02
story "$P" c.md "Updated" ready 1 2026-02-01
assert_eq "the order and labels" "build .craft/backlog/c.md | Updated | Feb 1
build .craft/backlog/b.md | Created only | Mar 2, 2025
build .craft/backlog/a.md | No date | " "$(run "$P" | grep '^build ')"
echo ""

begin_test "kind: a ready cycle with every story ready reads ready; with a story still planning, or a planning cycle, it reads planning"
P=$(mkproj ready); TMPS+=("$P")
sed -i.bak 's/^status: planning/status: ready/' "$P/.craft/cycles/18-plan/stories/1-p.md"
story "$P" a.md "A" ready 1 2026-04-25
assert_eq "every story ready: ready, its date a story's" "plan 18-plan | Cycle 18: Plan | ready | Dec 14" "$(run "$P" | sed -n 2p)"
P=$(mkproj ready); TMPS+=("$P")
story "$P" a.md "A" ready 1 2026-04-25
assert_eq "a story still planning: planning" "plan 18-plan | Cycle 18: Plan | planning | Dec 14" "$(run "$P" | sed -n 2p)"
P=$(mkproj); TMPS+=("$P")
sed -i.bak 's/^status: planning/status: ready/' "$P/.craft/cycles/18-plan/stories/1-p.md"
story "$P" a.md "A" ready 1 2026-04-25
assert_eq "a planning cycle whose stories are all ready: planning" "plan 18-plan | Cycle 18: Plan | planning | Dec 14" "$(run "$P" | sed -n 2p)"
echo ""

begin_test "the most recently touched planning or ready cycle wins; a newer proposal cycle is skipped"
P=$(mkproj); TMPS+=("$P")
mkdir -p "$P/.craft/cycles/19-newer" "$P/.craft/cycles/20-idea"
printf "title: 'Cycle 19: Newer'\nstatus: ready\nupdated: 2026-12-15\n" > "$P/.craft/cycles/19-newer/cycle.yaml"
printf "title: 'Cycle 20: Idea'\nstatus: proposal\nupdated: 2026-12-16\n" > "$P/.craft/cycles/20-idea/cycle.yaml"
story "$P" a.md "A" ready 1 2026-04-25
assert_eq "the newer ready cycle" "plan 19-newer | Cycle 19: Newer | ready | yesterday" "$(run "$P" | sed -n 2p)"
sed -i.bak 's/^updated: 2026-12-15/updated: 2026-12-10/' "$P/.craft/cycles/19-newer/cycle.yaml"
assert_eq "touched earlier, the planning cycle wins" "plan 18-plan | Cycle 18: Plan | planning | Dec 14" "$(run "$P" | sed -n 2p)"
echo ""

begin_test "an undated planning cycle counts as older than a dated story"
P=$(mkproj); TMPS+=("$P")
printf "title: 'Cycle 18: Plan'\nstatus: planning\n" > "$P/.craft/cycles/18-plan/cycle.yaml"
printf -- '---\ntitle: "P"\nstatus: planning\n---\n' > "$P/.craft/cycles/18-plan/stories/1-p.md"
story "$P" a.md "A" ready 1 2026-04-25
assert_eq "build recommended" "recommend build" "$(run "$P" | tail -1)"
echo ""

begin_test "a story with no chunks_total is skipped, and a single-quoted title is decoded"
P=$(mkproj); TMPS+=("$P")
printf -- '---\ntitle: "No chunks"\nstatus: ready\nupdated: 2026-12-15\n---\n' > "$P/.craft/backlog/a.md"
printf -- "---\ntitle: 'It''s here'\nstatus: ready\nchunks_total: 1\nupdated: 2026-04-01\n---\n" > "$P/.craft/backlog/b.md"
assert_eq "only the planned one" "build .craft/backlog/b.md | It's here | Apr 1" "$(run "$P" | grep '^build ')"
echo ""

finish_tests

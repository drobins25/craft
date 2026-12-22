#!/bin/bash
# test-open-cycles.sh - open-cycles.sh: every cycle that is not complete, in three
# groups, with its counts and the date it was last touched; the list a card shows
# and the row lines under it. Every case runs twice: as it is, and with no
# python3 on PATH, and the two outputs must match.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

OC="$SCRIPTS_DIR/open-cycles.sh"
export CRAFT_TODAY=2026-12-18

# A PATH with the tools the script may use and no python3.
STUB=$(make_tmp)
for tool in bash sh dirname basename mkdir printf date find cat grep sed ls awk head tail sort cut uniq wc tr env git pwd readlink; do
  src=$(command -v "$tool" 2>/dev/null) || continue
  ln -s "$src" "$STUB/$tool" 2>/dev/null || true
done

new_project() {
  local d
  d=$(make_tmp) || exit 1
  mkdir -p "$d/.craft/cycles"
  printf '%s' "$d"
}

# mkcycle <project> <folder> <status> <title line value> [date]
mkcycle() {
  mkdir -p "$1/.craft/cycles/$2/stories"
  {
    printf 'title: %s\n' "$4"
    printf 'status: %s\n' "$3"
    [ -z "${5:-}" ] || printf 'created: %s\n' "$5"
  } > "$1/.craft/cycles/$2/cycle.yaml"
}

# mkstories <project> <folder> <status> <count> [date] [prefix]: count stories at that status
mkstories() {
  local i
  for i in $(seq 1 "$4"); do
    {
      printf -- '---\nname: s\nstatus: %s\n' "$3"
      [ -z "${5:-}" ] || printf 'updated: %s\n' "$5"
      printf -- '---\n'
    } > "$1/.craft/cycles/$2/stories/${6:-$3}-$i.md"
  done
}

# run_oc <project> [args...]: the output, run from inside the project, after
# checking that a run with no python3 prints the same.
run_oc() {
  local p="$1" a b
  shift
  a=$(cd "$p" && unset CRAFT_PROJECT_ROOT && bash "$OC" "$@")
  b=$(cd "$p" && unset CRAFT_PROJECT_ROOT && PATH="$STUB" bash "$OC" "$@")
  if [ "$a" != "$b" ]; then
    echo "  FAIL: the output differs with no python3"
    FAIL=$((FAIL + 1))
  fi
  printf '%s\n' "$a"
}

echo "=== test-open-cycles.sh ==="
echo ""

begin_test "Three groups in order; newest first, ties by folder number, an undated cycle last"
P=$(new_project)
mkcycle "$P" 1-old-open active "Old open" 2026-01-05;   mkstories "$P" 1-old-open ready 2
mkcycle "$P" 2-new-open active "New open" 2026-12-01;   mkstories "$P" 2-new-open complete 1; mkstories "$P" 2-new-open ready 1
mkcycle "$P" 3-tie-open active "Tie open" 2026-01-05;   mkstories "$P" 3-tie-open ready 1
mkcycle "$P" 4-undated active "Undated open";           mkstories "$P" 4-undated ready 1
mkcycle "$P" 5-done active "All done" 2026-03-01;       mkstories "$P" 5-done complete 2; mkstories "$P" 5-done superseded 1
mkcycle "$P" 6-plan planning "Planned one" 2026-02-01;  mkstories "$P" 6-plan planning 1
mkcycle "$P" 7-ready ready "Ready one" 2026-02-02;      mkstories "$P" 7-ready ready 3
mkcycle "$P" 8-prop proposal "Proposal" 2026-02-03
mkcycle "$P" 9-closed complete "Closed" 2026-12-17;     mkstories "$P" 9-closed complete 1
mkcycle "$P" 10-odd paused "Paused" 2026-12-17
OUT=$(run_oc "$P")
WANT='Open cycles, newest first:
• New open      1 of 2 done · Dec 1
• Tie open      0 of 1 done · Jan 5
• Old open      0 of 2 done · Jan 5
• Undated open  0 of 1 done
Every story done, never closed:
• All done      3 stories · Mar 1
Planned, not started:
• Proposal      no stories yet · Feb 3
• Ready one     3 stories · Feb 2
• Planned one   1 story · Feb 1
row open 2-new-open | New open | 1 | 2
row open 3-tie-open | Tie open | 0 | 1
row open 1-old-open | Old open | 0 | 2
row open 4-undated | Undated open | 0 | 1
row finished 5-done | All done | 2 | 3
row planned 8-prop | Proposal | 0 | 0
row planned 7-ready | Ready one | 0 | 3
row planned 6-plan | Planned one | 0 | 1'
assert_eq "the whole output" "$WANT" "$OUT"
assert_not_contains "a complete cycle is left out" "Closed" "$OUT"
assert_not_contains "an unknown status is left out" "Paused" "$OUT"
rm_tmp "$P"
echo ""

begin_test "The rows: superseded counts toward total, never done; planning counted; empty touched kept as an empty field"
P=$(new_project)
mkcycle "$P" 1-a active "A" 2026-05-01; mkstories "$P" 1-a complete 2; mkstories "$P" 1-a superseded 1; mkstories "$P" 1-a planning 2; mkstories "$P" 1-a ready 1
mkcycle "$P" 2-b active "B"
ROWS=$(source "$OC"; craft_cycle_rows "$P/.craft")
T=$'\t'
assert_eq "open, touched, folder, done, total, planning, status, title" "open${T}2026-05-01${T}1-a${T}2${T}6${T}2${T}active${T}A
open${T}${T}2-b${T}0${T}0${T}0${T}active${T}B" "$ROWS"
rm_tmp "$P"
echo ""

begin_test "An empty cycle.yaml is no cycle, and its stories never count toward the cycle before it"
P=$(new_project)
mkcycle "$P" 1-a active "A"; mkstories "$P" 1-a ready 1
mkdir -p "$P/.craft/cycles/2-b/stories"; : > "$P/.craft/cycles/2-b/cycle.yaml"; mkstories "$P" 2-b complete 3
OUT=$(run_oc "$P")
assert_eq "the row lines" "row open 1-a | A | 0 | 1" "$(printf '%s\n' "$OUT" | grep '^row ')"
rm_tmp "$P"
echo ""

begin_test "Touched is the newest date across cycle.yaml and every story's first front-matter block"
P=$(new_project)
mkcycle "$P" 1-a active "A" 2026-01-01
mkstories "$P" 1-a ready 1 2026-06-30 older
mkstories "$P" 1-a ready 1 2026-07-04 newer
printf -- '---\nstatus: ready\n---\nupdated: 2026-12-01\n' > "$P/.craft/cycles/1-a/stories/body-date.md"
OUT=$(run_oc "$P")
assert_contains "the newest story date wins" "0 of 3 done · Jul 4" "$OUT"
printf 'title: A\nstatus: active\ncreated: 2026-01-01\nupdated: 2026-12-17\n' > "$P/.craft/cycles/1-a/cycle.yaml"
OUT=$(run_oc "$P")
assert_contains "cycle.yaml's updated: beats its created:" "· yesterday" "$OUT"
rm_tmp "$P"
echo ""

begin_test "A cycle with no stories says so, with its cycle.yaml date, and keeps its group"
P=$(new_project)
mkcycle "$P" 1-empty-open active "Empty open" 2026-04-10
mkcycle "$P" 2-empty-plan planning "Empty planned" 2026-04-11
OUT=$(run_oc "$P")
assert_contains "open, no stories" "• Empty open     no stories yet · Apr 10" "$OUT"
assert_contains "planned, no stories" "• Empty planned  no stories yet · Apr 11" "$OUT"
assert_contains "open row" "row open 1-empty-open | Empty open | 0 | 0" "$OUT"
assert_contains "planned row" "row planned 2-empty-plan | Empty planned | 0 | 0" "$OUT"
rm_tmp "$P"
echo ""

begin_test "A long title is cut to 40 characters plus …, whole on its row line; a year shows only outside this year"
P=$(new_project)
LONG="Sixty characters of title text, which is far too long to fit"
mkcycle "$P" 1-long ready "$LONG" 2025-11-30; mkstories "$P" 1-long ready 1
mkcycle "$P" 2-short ready "Short" 2026-11-30; mkstories "$P" 2-short ready 2
OUT=$(run_oc "$P")
assert_contains "the cut title, two spaces, then the count with the year" "• ${LONG:0:40}…  1 story · Nov 30, 2025" "$OUT"
assert_contains "a short title lines up two past the cut text, the … hanging over" "• Short$(printf '%37s' '')2 stories · Nov 30" "$OUT"
assert_contains "the row carries the whole title" "row planned 1-long | $LONG | 0 | 1" "$OUT"
rm_tmp "$P"
echo ""

begin_test "A title with non-ASCII characters is cut by characters, never inside one, under any locale"
P=$(new_project)
ACC="Café crème brûlée résumé naïve façade über alles"
mkcycle "$P" 1-acc ready "$ACC" 2026-11-30
mkcycle "$P" 2-x ready "Short" 2026-11-29
for L in C en_US.UTF-8 C.UTF-8; do
  OUT=$(cd "$P" && unset CRAFT_PROJECT_ROOT && LC_ALL=$L LANG=$L bash "$OC" 2>/dev/null)
  assert_eq "$L: 40 characters, …, two spaces" "• Café crème brûlée résumé naïve façade üb…  no stories yet · Nov 30" "$(printf '%s\n' "$OUT" | sed -n 2p)"
  assert_eq "$L: a short title lines up by characters" "• Short$(printf '%37s' '')no stories yet · Nov 29" "$(printf '%s\n' "$OUT" | sed -n 3p)"
  assert_eq "$L: valid UTF-8" "ok" "$(printf '%s' "$OUT" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1 && echo ok || echo bad)"
done
rm_tmp "$P"
echo ""

begin_test "Quotes, \$( and a tab in a title: decoded the way read_field decodes, the tab removed, nothing run"
P=$(new_project)
mkcycle "$P" 1-q active "'It''s \"the\" \$(touch $P/ran) one'" 2026-12-18
printf 'title: "Tab\there"\nstatus: ready\n' > "$P/.craft/cycles/2-t.yaml.tmp"
mkdir -p "$P/.craft/cycles/2-t/stories"; mv "$P/.craft/cycles/2-t.yaml.tmp" "$P/.craft/cycles/2-t/cycle.yaml"
OUT=$(run_oc "$P")
assert_contains "single quotes decoded" "It's \"the\" \$(touch $P/ran) one" "$OUT"
assert_contains "a dated today cycle says today" "· today" "$OUT"
assert_contains "the tab is removed" "row planned 2-t | Tabhere | 0 | 0" "$OUT"
assert_file_not_exists "nothing in a title runs" "$P/ran"
rm_tmp "$P"
echo ""

begin_test "A title holding \" | \" reads \" / \" on its row line only; the list keeps it"
P=$(new_project)
mkcycle "$P" 2-pipe active "A | B title" 2026-12-01; mkstories "$P" 2-pipe ready 1
OUT=$(run_oc "$P")
assert_contains "the list keeps the real title" "• A | B title  0 of 1 done · Dec 1" "$OUT"
assert_contains "the row line splits on | alone" "row open 2-pipe | A / B title | 0 | 1" "$OUT"
rm_tmp "$P"
echo ""

begin_test "Sourced on its own into a bare shell, the print function still prints the list, and none with nothing open"
P=$(new_project)
mkcycle "$P" 1-a active "Alpha" 2026-12-01
OUT=$(env -i PATH="$PATH" CRAFT_TODAY=2026-12-18 bash -c 'source "$1"; craft_open_cycles_print "$2/.craft"' _ "$OC" "$P")
assert_eq "the list" "Open cycles, newest first:
• Alpha  no stories yet · Dec 1
row open 1-a | Alpha | 0 | 0" "$OUT"
Q=$(new_project)
assert_eq "none" "none" "$(env -i PATH="$PATH" bash -c 'source "$1"; craft_open_cycles_print "$2/.craft"' _ "$OC" "$Q")"
rm_tmp "$P" "$Q"
echo ""

begin_test "A cycle with no title shows its folder"
P=$(new_project)
mkdir -p "$P/.craft/cycles/4-untitled"; printf 'status: active\n' > "$P/.craft/cycles/4-untitled/cycle.yaml"
OUT=$(run_oc "$P")
assert_contains "the folder stands in" "row open 4-untitled | 4-untitled | 0 | 0" "$OUT"
rm_tmp "$P"
echo ""

begin_test "Only complete cycles, no cycles, or no project: none"
P=$(new_project)
mkcycle "$P" 1-c complete "Closed" 2026-12-01; mkstories "$P" 1-c complete 1
assert_eq "only complete cycles" "none" "$(run_oc "$P")"
rm -rf "$P/.craft/cycles"
assert_eq "no cycles folder" "none" "$(run_oc "$P")"
Q=$(make_tmp)
assert_eq "no project" "none" "$(cd "$Q" && unset CRAFT_PROJECT_ROOT && bash "$OC" --root "$Q")"
rm_tmp "$P" "$Q"
echo ""

begin_test "--root reads the project it names, wherever it runs"
P=$(new_project)
mkcycle "$P" 1-a active "Named" 2026-12-01
Q=$(make_tmp)
OUT=$(run_oc "$Q" --root "$P")
assert_contains "the named project's cycle" "row open 1-a | Named | 0 | 0" "$OUT"
rm_tmp "$P" "$Q"
echo ""

begin_test "Sourced, it defines the function and runs nothing"
OUT=$(bash -c 'set -e; source "$1"; type craft_cycle_rows >/dev/null && echo defined' _ "$OC")
assert_eq "only defines" "defined" "$OUT"
echo ""

begin_test "A project shaped like a real one: 14 open cycles print the approved 17 lines byte for byte"
P=$(new_project)
# folder status title date done other [superseded]
while IFS='|' read -r folder status title date done other sup; do
  mkcycle "$P" "$folder" "$status" "$title" "$date"
  [ "$done" -eq 0 ] || mkstories "$P" "$folder" complete "$done"
  [ "$other" -eq 0 ] || { if [ "$status" = active ]; then mkstories "$P" "$folder" ready "$other"; else mkstories "$P" "$folder" planning "$other"; fi; }
  [ -z "$sup" ] || mkstories "$P" "$folder" superseded "$sup"
done <<'EOF'
16-craft-v3-readiness|active|Cycle 16: Craft v3 Readiness|2026-12-11|29|7|1
11-cold-start-mockup|active|Cycle 11: Cold-Start Mockup|2026-08-07|23|2|
9-oss-readiness|active|Cycle 09: OSS Readiness|2026-07-08|39|4|
12-craft-browser|active|Cycle 12: Craft Browser|2026-08-29|13|0|
8-token-lifecycle-v3|active|Cycle 08: Token Lifecycle v3|2026-04-22|11|0|
2-learnings-pipeline|active|Learnings Pipeline|2026-02-12|14|0|
18-annotate-without-devtools|planning|Cycle 18: CRAFT: Annotate works in any browser, phones included, without Chrome DevTools|2026-12-14|0|2|
17-implementer-reuse|ready|Cycle 17: Wright reuses implementers across sequential chunks when context permits|2026-12-12|0|2|
14-craftwright|planning|Cycle 14: Craftwright|2026-10-02|0|7|
13-browser-write-path|planning|Cycle 13: Browser Write Path|2026-08-21|0|1|
10-living-project-map|planning|Cycle 10: Living Project Map|2026-07-02|3|1|
5-risk-tag-enforcement|ready|Cycle 05: Risk Tag Enforcement|2026-06-12|3|2|
6-landscape-evolution|planning|Cycle 06: Landscape Evolution|2026-04-10|0|0|
3-plugin-professional-grade|ready|Plugin Professional Grade|2026-02-15|11|1|
1-first|complete|First|2026-01-01|3|0|
EOF
WANT='Open cycles, newest first:
• Cycle 16: Craft v3 Readiness              29 of 37 done · Dec 11
• Cycle 11: Cold-Start Mockup               23 of 25 done · Aug 7
• Cycle 09: OSS Readiness                   39 of 43 done · Jul 8
Every story done, never closed:
• Cycle 12: Craft Browser                   13 stories · Aug 29
• Cycle 08: Token Lifecycle v3              11 stories · Apr 22
• Learnings Pipeline                        14 stories · Feb 12
Planned, not started:
• Cycle 18: CRAFT: Annotate works in any b…  2 stories · Dec 14
• Cycle 17: Wright reuses implementers acr…  2 stories · Dec 12
• Cycle 14: Craftwright                     7 stories · Oct 2
• Cycle 13: Browser Write Path              1 story · Aug 21
• Cycle 10: Living Project Map              4 stories · Jul 2
• Cycle 05: Risk Tag Enforcement            5 stories · Jun 12
• Cycle 06: Landscape Evolution             no stories yet · Apr 10
• Plugin Professional Grade                 12 stories · Feb 15'
OUT=$(run_oc "$P")
assert_eq "the 17 list lines" "$WANT" "$(printf '%s\n' "$OUT" | head -17)"
assert_eq "14 row lines" "14" "$(printf '%s\n' "$OUT" | grep -c '^row ')"
rm_tmp "$P"
echo ""

rm_tmp "$STUB"
finish_tests

#!/bin/bash
# whats-next.sh - Whether two kinds of next work compete, and the facts for the
# one card that asks which: a planned cycle (the most recently touched cycle whose
# cycle.yaml says planning or ready, from open-cycles.sh's rows) and planned
# stories waiting in the backlog. Claude Code runs it as /craft loads, so it exits
# 0 in every case, prints only to stdout, writes nothing and needs no python3.
#
# Prints `none` when there is no choice to make: no cycle says planning or ready
# (a proposal cycle is left out), or no backlog story is ready with chunks.
# Otherwise:
#   choose
#   plan <folder> | <cycle title> | <planning|ready> | <date>
#   build <path> | <story title> | <date>          one to three of these
#   more <N> | <oldest date> | <newest date>       with four or more stories
#   recommend plan|build
# `planning` on the plan line means the cycle says planning or one of its stories
# does: cycle-design takes it. `ready` means it says ready and none of its stories
# needs a plan: cycle-start takes it. The cycle's date is its touched date from
# open-cycles.sh: the newest across its cycle.yaml and its stories. Stories come
# newest first. With three or fewer, each has its own build line; with more, the
# two newest do and the rest are counted. `recommend build` means the first build
# line. The recommendation goes to whichever was touched most recently; a tie goes
# to the build. Dates are labels from story-dates.sh ("today", "Dec 14"), empty
# when a file carries none; an undated story sorts last and an undated cycle
# counts as older than any dated story.

exec 2>/dev/null

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
unset PROJECT_ROOT
# shellcheck disable=SC1091
if ! source "$DIR/find-workshop.sh" >/dev/null 2>&1 || [ -z "${PROJECT_ROOT:-}" ] || [ ! -d "${PROJECT_ROOT}.craft" ]; then
  echo "none"
  exit 0
fi
# shellcheck source=read-key.sh
source "$DIR/read-key.sh"
# shellcheck source=story-dates.sh
source "$DIR/story-dates.sh"

CRAFT="${PROJECT_ROOT%/}/.craft"
TAB=$'\t'
US=$'\037'   # field separator for read: never collapsed, unlike a tab
clean() { printf '%s' "${1//[[:cntrl:]]/}"; }

# The planned cycle: the first planned row whose status is planning or ready.
# Rows come newest first within a group.
# shellcheck source=open-cycles.sh
source "$DIR/open-cycles.sh"
plan=""; pdate=""; ptitle=""; pplanning=0; pstatus=""
while IFS="$US" read -r g t folder _done _total planning status title; do
  [ "$g" = "planned" ] || continue
  case "$status" in planning|ready) ;; *) continue ;; esac
  plan="$folder"; pdate="$t"; ptitle="$title"; pplanning="$planning"; pstatus="$status"
  break
done < <(craft_cycle_rows "$CRAFT" | tr '\t' "$US")
if [ -z "$plan" ]; then
  echo "none"
  exit 0
fi

# One line per story file whose first front-matter block closes: path, status,
# chunks_total and date (updated:, else created:), separated by the unit
# separator. One awk pass over all the files; titles come from read_field, the
# one shared decoder.
fronts() { # <file>...
  [ "$#" -gt 0 ] || return 0
  awk '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function day(v) { gsub(/["\047]/, "", v); return (v ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) ? v : "" }
    FNR == 1 { inb = 0; st = ch = up = cr = ""; hs = hc = hu = hr = 0
      t = $0; sub(/[ \t\r]+$/, "", t); if (t == "---") inb = 1; next }
    !inb { next }
    { l = $0; sub(/\r$/, "", l); t = l; sub(/[ \t]+$/, "", t)
      if (t == "---") { d = day(up); if (d == "") d = day(cr)
        print FILENAME "\037" st "\037" ch "\037" d; inb = 0; next }
      if (!hs && l ~ /^status:/) { hs = 1; st = trim(substr(l, 8)) }
      else if (!hc && l ~ /^chunks_total:/) { hc = 1; ch = trim(substr(l, 14)) }
      else if (!hu && l ~ /^updated:/) { hu = 1; up = trim(substr(l, 9)) }
      else if (!hr && l ~ /^created:/) { hr = 1; cr = trim(substr(l, 9)) } }
  ' "$@" 2>/dev/null
}

# The ready backlog stories: date, file name, path, title.
stories=""
while IFS="$US" read -r f st ch d; do
  [ "$st" = "ready" ] && [[ "$ch" =~ ^[0-9]+$ ]] && [[ ! "$ch" =~ ^0+$ ]] || continue
  base="${f##*/}"
  stories="${stories}${d}${US}${base}${US}${f}"$'\n'
done < <(fronts "$CRAFT"/backlog/*.md)
if [ -z "$stories" ]; then
  echo "none"
  exit 0
fi

kind=ready
{ [ "$pstatus" = "planning" ] || [ "$pplanning" -gt 0 ]; } && kind=planning

# Newest first (an empty date sorts last), then by file name. Only the stories the
# card names need a title, so only those are read.
count=$(printf '%s' "$stories" | grep -c .)
named=2; [ "$count" -le 3 ] && named="$count"
i=0; rows=""
while IFS="$US" read -r d base f; do
  i=$((i + 1)); title=""
  if [ "$i" -le "$named" ]; then
    title=$(clean "$(read_field "$f" title)")
    title="${title:-${base%.md}}"
  fi
  rows="${rows}${d}${TAB}${base}${TAB}.craft/backlog/${base}${TAB}${title}"$'\n'
done < <(printf '%s' "$stories" | LC_ALL=C sort -t "$US" -k1,1r -k2,2)

echo "choose"
printf '%s' "$rows" | LC_ALL=C awk -F "$TAB" \
  -v today="$(craft_today)" -v folder="$plan" -v ptitle="${ptitle:-$plan}" -v kind="$kind" -v pdate="$pdate" \
  "$CRAFT_DATE_AWK"'
  { n++; date[n] = $1; path[n] = $3; title[n] = $4 }
  END {
    print "plan " folder " | " ptitle " | " kind " | " date_label(pdate, today)
    named = (n <= 3) ? n : 2
    for (i = 1; i <= named; i++) print "build " path[i] " | " title[i] " | " date_label(date[i], today)
    if (n > 3) {
      newest = ""; oldest = ""
      for (i = 3; i <= n; i++) if (date[i] != "") { if (newest == "") newest = date[i]; oldest = date[i] }
      print "more " (n - 2) " | " date_label(oldest, today) " | " date_label(newest, today)
    }
    s = date[1]
    if (s == "" && pdate == "") r = "build"
    else if (s == "") r = "plan"
    else if (pdate == "") r = "build"
    else r = (s >= pdate) ? "build" : "plan"
    print "recommend " r
  }'
exit 0

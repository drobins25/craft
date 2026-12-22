#!/bin/bash
# open-cycles.sh - every cycle that is not complete: its group, its counts and
# when it was last touched. Sourced or run. Pure bash and one awk pass over the
# files, no python3, no writes; run, it exits 0 on every path.
#
# Sourced, it defines craft_cycle_rows <.craft folder>, which prints one row per
# cycle folder whose cycle.yaml status is not complete, tab-separated:
#   <group> <touched> <folder> <done> <total> <planning> <status> <title>
#   group     open: status active, with a story neither complete nor superseded,
#                   or with no stories
#             finished: status active, every story complete or superseded
#             planned: status planning, ready or proposal
#             (any other status is left out)
#   touched   the newest updated:, else created:, across cycle.yaml and each
#             story's first front-matter block, as YYYY-MM-DD; empty when none
#             (story-dates.sh's rule). An empty field: read rows with a
#             separator that is not whitespace, never IFS=$'\t'.
#   done      stories with status complete; total every story file; planning
#             stories with status planning. A superseded story counts toward the
#             total and never toward done.
#   title     read through read_field, control characters removed; the folder
#             name when the cycle has no title.
# Rows come by group (open, finished, planned), then touched newest first (an
# undated cycle last), then folder number highest first.
#
# Run (open-cycles.sh [--root <project folder>]; without --root the project is
# found the way story-readiness.sh finds it), it prints the list a card shows
# above itself, then one line per cycle with its whole title, or `none`:
#   Open cycles, newest first:
#   • Cycle 16: Craft v3 Readiness              29 of 37 done · Dec 11
#   Every story done, never closed:
#   • Cycle 12: Craft Browser                   13 stories · Aug 29
#   Planned, not started:
#   • Cycle 18: CRAFT: Annotate works in any b…  2 stories · Dec 14
#   row open 16-craft-v3-readiness | Cycle 16: Craft v3 Readiness | 29 | 37
#   row finished 12-craft-browser | Cycle 12: Craft Browser | 13 | 13
#   row planned 18-annotate-without-devtools | Cycle 18: CRAFT: Annotate ... | 0 | 2
# A row line's title has " / " in place of any " | ", so its fields split on
# " | " alone; the list keeps the real title. A title is cut to 40 characters
# plus …, and the counts line up two spaces past the longest title (a cut
# title's … hangs one column over). Dates come from
# story-dates.sh ("today", "Dec 11", a year outside this one; CRAFT_TODAY
# overrides today). A group with no cycles is left out.

# The date helpers the list uses and read_field, the one title decoder, from this
# file's own folder; sourcing them runs nothing.
# shellcheck source=story-dates.sh
OC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$OC_DIR/story-dates.sh"
# shellcheck source=read-key.sh
OC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$OC_DIR/read-key.sh"

craft_cycle_rows() { # <.craft folder>
  local craft="${1%/}" d f files=() row title
  [ -d "$craft/cycles" ] || return 0
  # Only readable files reach awk: awk stops at the first file it cannot open.
  # An empty cycle.yaml gives awk no first line, so the cycle would never start
  # and its stories would count toward the cycle before it; with no status it is
  # listed nowhere, so it and its stories are left out here.
  for d in "$craft"/cycles/*/; do
    [ -f "$d/cycle.yaml" ] && [ -r "$d/cycle.yaml" ] && [ -s "$d/cycle.yaml" ] || continue
    files+=("${d}cycle.yaml")
    for f in "$d"stories/*.md; do
      [ -f "$f" ] && [ -r "$f" ] && files+=("$f")
    done
  done
  [ "${#files[@]}" -gt 0 ] || return 0
  # LC_ALL=C: bytes, so a control-character class never matches part of a
  # multibyte character.
  LC_ALL=C awk '
    function trim(s) { sub(/^[ \t\r]+/, "", s); sub(/[ \t\r]+$/, "", s); return s }
    # A status value, the way read_field reads one: one pair of surrounding
    # quotes comes off; within single quotes, two single quotes read as one.
    function decode(v,   q) {
      v = trim(v); q = "\047"
      if (length(v) >= 2) {
        if (substr(v, 1, 1) == q && substr(v, length(v), 1) == q) { v = substr(v, 2, length(v) - 2); gsub(q q, q, v) }
        else if (substr(v, 1, 1) == "\"" && substr(v, length(v), 1) == "\"") v = substr(v, 2, length(v) - 2)
      }
      gsub(/[[:cntrl:]]/, "", v)
      return v
    }
    # story-dates.sh craft_file_date: quotes off, the first word, a YYYY-MM-DD date.
    function day(l) { sub(/^[a-z]+:[ \t]*/, "", l); gsub(/["\047\r]/, "", l); sub(/[ \t].*$/, "", l)
      return (l ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) ? l : "" }
    function finish_file(   dt) {
      if (kind == "") return
      dt = (fu != "") ? fu : fc
      if (dt > touched[cur]) touched[cur] = dt
      if (kind == "story") {
        total[cur]++
        if (fs == "complete") { done[cur]++; closed[cur]++ }
        else if (fs == "superseded") closed[cur]++
        else if (fs == "planning") planning[cur]++
      }
      kind = ""
    }
    FNR == 1 {
      finish_file()
      n = split(FILENAME, p, "/")
      fs = fu = fc = ""; hs = hu = hc = 0; inb = 0
      if (p[n] == "cycle.yaml") {
        kind = "cycle"; cur = p[n - 1]; order[++cycles] = cur
        touched[cur] = ""; total[cur] = done[cur] = closed[cur] = planning[cur] = 0
        cstatus[cur] = ""
      } else {
        kind = "story"
        t = $0; sub(/[ \t\r]+$/, "", t)
        if (t == "---") inb = 1
        next
      }
    }
    kind == "story" {
      if (!inb) next
      t = $0; sub(/[ \t\r]+$/, "", t)
      if (t == "---") { inb = 0; next }
      if (!hs && /^status:/) { hs = 1; fs = decode(substr($0, 8)) }
      else if (!hu && /^updated:/) { hu = 1; fu = day($0) }
      else if (!hc && /^created:/) { hc = 1; fc = day($0) }
      next
    }
    kind == "cycle" {
      if (!hs && /^status:/) { hs = 1; cstatus[cur] = decode(substr($0, 8)) }
      else if (!hu && /^updated:/) { hu = 1; fu = day($0) }
      else if (!hc && /^created:/) { hc = 1; fc = day($0) }
    }
    END {
      finish_file()
      for (i = 1; i <= cycles; i++) {
        c = order[i]; s = cstatus[c]
        if (s == "active") { g = (total[c] > 0 && closed[c] == total[c]) ? "finished" : "open"; r = (g == "open") ? 1 : 2 }
        else if (s == "planning" || s == "ready" || s == "proposal") { g = "planned"; r = 3 }
        else continue
        num = -1; if (match(c, /^[0-9]+/)) num = substr(c, 1, RLENGTH) + 0
        name = c; gsub(/[[:cntrl:]]/, "?", name)
        printf "%d\t%s\t%d\t%s\t%s\t%s\t%s\t%d\t%d\t%d\t%s\n", r, (touched[c] != "" ? touched[c] : "0000-00-00"), num, name, g, touched[c], name, done[c], total[c], planning[c], s
      }
    }
  ' "${files[@]}" 2>/dev/null | LC_ALL=C sort -t "$(printf '\t')" -k1,1n -k2,2r -k3,3nr -k4,4 | cut -f5- \
    | while IFS= read -r row; do
        # The title, from the one decoder; the row's folder is its third field.
        f="${row#*$'\t'}"; f="${f#*$'\t'}"; f="${f%%$'\t'*}"
        title=$(read_field "$craft/cycles/$f/cycle.yaml" title)
        title="${title//[[:cntrl:]]/}"
        printf '%s\t%s\n' "$row" "${title:-$f}"
      done
  return 0
}

# The approved list and the row lines, from one call so they never disagree.
# Characters are counted as UTF-8 lead bytes under LC_ALL=C, so a title is cut
# between characters and lined up the same under any locale.
craft_open_cycles_print() { # <.craft folder>
  local rows
  rows=$(craft_cycle_rows "$1")
  if [ -z "$rows" ]; then
    echo "none"
    return 0
  fi
  printf '%s\n' "$rows" | LC_ALL=C awk -F '\t' -v today="$(craft_today)" "$CRAFT_DATE_AWK"'
    # cut(s, k): the first k characters of s; chars(s): how many it has.
    function cut(s, k,   b, n, i, c, out) {
      n = split(s, b, ""); c = 0; out = ""
      for (i = 1; i <= n; i++) {
        if (b[i] !~ /[\200-\277]/) { c++; if (c > k) break }
        out = out b[i]
      }
      return out
    }
    function chars(s,   b, n, i, c) {
      n = split(s, b, ""); c = 0
      for (i = 1; i <= n; i++) if (b[i] !~ /[\200-\277]/) c++
      return c
    }
    {
      n++; g[n] = $1; folder[n] = $3; done[n] = $4; total[n] = $5; title[n] = $8
      label[n] = date_label($2, today)
      len[n] = chars($8); shown[n] = $8
      if (len[n] > 40) { shown[n] = cut($8, 40) "\342\200\246"; len[n] = 40 }
      if (len[n] > width) width = len[n]
    }
    END {
      head["open"] = "Open cycles, newest first:"
      head["finished"] = "Every story done, never closed:"
      head["planned"] = "Planned, not started:"
      for (i = 1; i <= n; i++) {
        if (g[i] != last) { print head[g[i]]; last = g[i] }
        if (total[i] == 0) count = "no stories yet"
        else if (g[i] == "open") count = done[i] " of " total[i] " done"
        else if (total[i] == 1) count = "1 story"
        else count = total[i] " stories"
        line = "\342\200\242 " shown[i] sprintf("%" (width + 2 - len[i]) "s", "") count
        if (label[i] != "") line = line " \302\267 " label[i]
        print line
      }
      # " | " separates a row line'"'"'s fields, so inside a title it reads " / ".
      for (i = 1; i <= n; i++) { t = title[i]; gsub(/ \| /, " / ", t); print "row " g[i] " " folder[i] " | " t " | " done[i] " | " total[i] }
    }'
  return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  exec 2>/dev/null
  OC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  root=""
  if [ "${1:-}" = "--root" ]; then
    root="${2:-}"
  else
    # find-workshop.sh skips resolution when PROJECT_ROOT is already set, so an
    # inherited value would point this at the wrong project.
    unset PROJECT_ROOT
    # shellcheck source=find-workshop.sh
    if source "$OC_DIR/find-workshop.sh" >/dev/null 2>&1; then root="${PROJECT_ROOT:-}"; fi
  fi
  root="${root%/}"
  if [ -z "$root" ] || [ ! -d "$root/.craft" ]; then
    echo "none"
    exit 0
  fi
  craft_open_cycles_print "$root/.craft"
  exit 0
fi

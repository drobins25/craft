#!/bin/bash
# story-dates.sh - The date a story or cycle file carries, and how Craft shows it.
# Sourced by story-readiness.sh and whats-next.sh; defines functions and one awk
# program fragment, runs nothing, needs no python3.
#
#   craft_file_date <file>   the file's `updated:`, else its `created:`, as
#                            YYYY-MM-DD; nothing when it has neither. A story's
#                            are read from its first front-matter block only; a
#                            cycle.yaml, which has no block, from its own keys.
#   craft_today              today as YYYY-MM-DD; CRAFT_TODAY overrides it so
#                            tests never depend on the day they run.
#   CRAFT_DATE_AWK           awk functions to prepend to a program:
#                            date_label(d, today) gives "today", "yesterday",
#                            "Dec 14", or "Apr 25, 2025" outside today's year,
#                            and "" for anything that is not a date.
#
# Only dates the files already carry are used: file modification times are all
# the same after a clone.

craft_file_date() { # <file>
  [ -f "$1" ] || return 0
  awk '
    function val(l) { sub(/^[a-z]+:[ \t]*/, "", l); gsub(/["'"'"'\r]/, "", l); sub(/[ \t].*$/, "", l)
      return (l ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) ? l : "" }
    NR == 1 { t = $0; sub(/[ \t\r]+$/, "", t); if (t == "---") { block = 1; next } }
    block { t = $0; sub(/[ \t\r]+$/, "", t); if (t == "---") exit }
    !u && /^updated:/ { u = val($0) }
    !c && /^created:/ { c = val($0) }
    END { if (u != "") print u; else if (c != "") print c }
  ' "$1" 2>/dev/null
}

craft_today() {
  if [ -n "${CRAFT_TODAY:-}" ]; then printf '%s\n' "$CRAFT_TODAY"; else date +%Y-%m-%d; fi
}

CRAFT_DATE_AWK='
function craft_days(y, m, d,   era, yoe, doy) {
  y -= (m <= 2)
  era = int((y >= 0 ? y : y - 399) / 400)
  yoe = y - era * 400
  doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
  return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
}
function date_label(d, t,   a, b, diff, mon, s) {
  if (d !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) return ""
  split(d, a, "-"); split(t, b, "-")
  diff = craft_days(b[1] + 0, b[2] + 0, b[3] + 0) - craft_days(a[1] + 0, a[2] + 0, a[3] + 0)
  if (diff == 0) return "today"
  if (diff == 1) return "yesterday"
  split("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec", mon, " ")
  s = mon[a[2] + 0] " " (a[3] + 0)
  if (a[1] != b[1]) s = s ", " a[1]
  return s
}
'

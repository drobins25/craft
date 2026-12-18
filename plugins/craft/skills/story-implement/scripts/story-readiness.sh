#!/bin/bash
# story-readiness.sh - which waiting stories can be built right now.
#
# Claude Code runs this while it loads the coordinator skill, and aborts the
# whole skill on any non-zero exit. So it exits 0 in every case, prints only to
# stdout, writes no file and needs no python3. It reads story files only.
#
# Output: line 1 names the active cycle, then one line per waiting story:
#   resume <path> | <title>
#   resume <path> | <title> | this terminal's story
#   resume <path> | <title> | being built in another terminal
#   build <path> | <title>
#   build <path> | <title> | <date>      a planned story in the backlog
#   not ready <path> | <title> | <need>
# A backlog story is built where it is, never moved into a cycle first. A
# planned one's build line ends with its date: the story's updated: (else its
# created:) as story-dates.sh shows it ("today", "Dec 14"), empty when it has
# neither. These lines follow the cycles' build lines, newest first, at most 20,
# then `build: N more in the backlog`. A backlog story being built is a resume
# line like any other. Resume lines come first: the one this session's own write gate holds, then the
# ones no session holds, then the ones another session's gate holds (marked, never
# hidden: that gate may be live or left by a crash). write-gate.sh check answers
# mine, other or free; with no session id it fails, and that counts as free.
# Within that, by cycle: the active cycle, then the other open cycles newest
# (highest number) first, so the cycles being worked in are never the ones the
# not-ready cap cuts; then by each story's last event in its own log, newest
# first, so the story worked on most recently comes first; stories with no log
# follow, by number.
# Arguments are ignored: user text never reaches a pre-approved shell command.

exec 2>/dev/null

READY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# find-workshop.sh skips resolution when PROJECT_ROOT is already set, so an
# inherited value would point this script at the wrong project.
unset PROJECT_ROOT
# shellcheck disable=SC1091
if ! source "$READY_DIR/../../../hooks/scripts/find-workshop.sh" >/dev/null 2>&1 \
  || [ -z "${PROJECT_ROOT:-}" ] || [ ! -d "${PROJECT_ROOT}.craft" ]; then
  echo "readiness: no Craft project found"
  exit 0
fi
# shellcheck disable=SC1091
source "$READY_DIR/../../../hooks/scripts/read-key.sh" >/dev/null 2>&1
# shellcheck disable=SC1091
source "$READY_DIR/../../../hooks/scripts/story-dates.sh" >/dev/null 2>&1
# shellcheck disable=SC1091
source "$READY_DIR/../../../hooks/scripts/story-cycle.sh" >/dev/null 2>&1

ROOT="${PROJECT_ROOT%/}"
CYCLES="$ROOT/.craft/cycles"
NL=$'\n'
TAB=$'\t'
BIG=99999999999999

# Strip control characters from text that is printed.
clean() { printf '%s' "${1//[[:cntrl:]]/}"; }

# A file name is shown with each control character as ? so it can never split a line.
safe_name() { printf '%s' "${1//[[:cntrl:]]/?}"; }

# Leading digits of a name as a number for sorting; BIG when there are none.
lead_num() {
  local n
  if [[ "$1" =~ ^([0-9]+) ]]; then
    n="${BASH_REMATCH[1]}"
    n="${n#"${n%%[!0]*}"}"
    [ -z "$n" ] && n=0
    if [ "${#n}" -gt 14 ]; then n=$BIG; fi
    printf '%s' "$n"
  else
    printf '%s' "$BIG"
  fi
}

# Decode a frontmatter title the way read_field does: one pair of surrounding
# quotes comes off, and '' inside single quotes reads as '.
decode_title() {
  local v="$1" q="'" inner
  if [ "${#v}" -ge 2 ]; then
    case "$v" in
      "$q"*"$q")
        inner="${v#?}"
        inner="${inner%?}"
        v="${inner//"$q$q"/$q}"
        ;;
      \"*\")
        inner="${v#?}"
        v="${inner%?}"
        ;;
    esac
  fi
  clean "$v"
}

# The frontmatter block only: line 1 is ---, closed by the next --- line within
# the first 200 lines. Prints status, chunks_total, title and date (updated:,
# else created:, as YYYY-MM-DD or empty), one per line, or nothing when the file
# has no such block. First occurrence of each key wins.
read_front() {
  awk '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    NR == 1 {
      l = $0; sub(/[ \t\r]+$/, "", l)
      if (l != "---") exit
      next
    }
    NR > 200 { exit }
    {
      l = $0; sub(/\r$/, "", l)
      t = l; sub(/[ \t]+$/, "", t)
      if (t == "---") { closed = 1; exit }
      if (!hs && l ~ /^status:/) { hs = 1; st = trim(substr(l, 8)) }
      else if (!hc && l ~ /^chunks_total:/) { hc = 1; ch = trim(substr(l, 14)) }
      else if (!ht && l ~ /^title:/) { ht = 1; ti = trim(substr(l, 7)) }
      else if (!hu && l ~ /^updated:/) { hu = 1; up = trim(substr(l, 9)) }
      else if (!hr && l ~ /^created:/) { hr = 1; cr = trim(substr(l, 9)) }
    }
    END {
      if (!closed) exit
      gsub(/["\047]/, "", up); gsub(/["\047]/, "", cr)
      d = (up ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) ? up : ((cr ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) ? cr : "")
      print st; print ch; print ti; print d; print "."
    }
  ' "$1"
}

has_chunks() { [[ "$1" =~ ^[0-9]+$ ]] && [[ ! "$1" =~ ^0+$ ]]; }

# The timestamp of a story's last event, from its build folder's
# .events/<story>.jsonl (its cycle's, or the backlog's), or 0 when it has none.
# The timestamps are UTC, so they sort as text.
last_event() {
  local log t cyc
  cyc=$(story_build_dir "$1")
  [ -n "$cyc" ] || { printf '0'; return; }
  log="$cyc/.events/$(basename "$1" .md).jsonl"
  [ -f "$log" ] || { printf '0'; return; }
  t=$(tail -n 1 "$log" | sed -n 's/^{"timestamp":"\([0-9TZ:-]*\)".*/\1/p')
  printf '%s' "${t:-0}"
}

# --- active cycle ---
ACTIVE=""
if [ -f "$ROOT/.craft/.global-state" ]; then
  ACTIVE=$(grep -m1 '^ACTIVE_CYCLE=' "$ROOT/.craft/.global-state" 2>/dev/null)
  ACTIVE="${ACTIVE#ACTIVE_CYCLE=}"
  ACTIVE="${ACTIVE%$'\r'}"
  case "$ACTIVE" in
    \"*\") ACTIVE="${ACTIVE#\"}"; ACTIVE="${ACTIVE%\"}" ;;
    "'"*"'") ACTIVE="${ACTIVE#\'}"; ACTIVE="${ACTIVE%\'}" ;;
  esac
fi

ACTIVE_OK=0
if [ -z "$ACTIVE" ]; then
  echo "active cycle: none"
elif [[ "$ACTIVE" == */* ]] || [ ! -d "$CYCLES/$ACTIVE" ]; then
  echo "active cycle: none ($(safe_name "$ACTIVE") has no folder)"
else
  ACTIVE_OK=1
  _title=$(read_field "$CYCLES/$ACTIVE/cycle.yaml" title)
  _title=$(clean "$_title")
  [ -z "$_title" ] && _title="$ACTIVE"
  echo "active cycle: $(safe_name "$ACTIVE") | $_title"
fi

RECORDS=""

# add_story <file> <group-of-origin: cycle|backlog> <cycle sort rank> <is-active 1|0>
add_story() {
  local file="$1" kind="$2" cyc="$3" act="$4"
  local front st ch raw date base rel title verdict need group name num line holder last
  [ -f "$file" ] || return 0
  front=$(read_front "$file") || return 0
  [ -n "$front" ] || return 0
  { IFS= read -r st; IFS= read -r ch; IFS= read -r raw; IFS= read -r date; } <<< "$front"

  base="${file##*/}"
  name=$(safe_name "${base%.md}")
  rel="${file#"$ROOT"/}"
  rel=$(safe_name "$rel")
  title=$(decode_title "$raw")
  [ -z "$title" ] && title="$name"
  num=$(lead_num "$base")

  if has_chunks "$ch"; then _c=1; else _c=0; fi

  verdict=""
  need=""
  if [ "$kind" = "cycle" ]; then
    case "$st" in
      active) if [ "$_c" = 1 ]; then verdict=resume; else verdict="not ready"; need="needs its chunks planned"; fi ;;
      ready)  if [ "$_c" = 1 ]; then verdict=build;  else verdict="not ready"; need="needs its chunks planned"; fi ;;
      planning) verdict="not ready"; need="needs its chunks planned" ;;
    esac
  else
    case "$st" in
      complete|superseded) ;;
      active) if [ "$_c" = 1 ]; then verdict=resume; else verdict="not ready"; need="needs its chunks planned"; fi ;;
      ready) if [ "$_c" = 1 ]; then verdict=backlog-build; else verdict="not ready"; need="needs its chunks planned"; fi ;;
      *) verdict="not ready"; need="needs its chunks planned" ;;
    esac
  fi

  if [[ "$base" == *[[:cntrl:]]* ]]; then
    verdict="not ready"
    need="needs its file renamed"
  fi
  [ -n "$verdict" ] || return 0

  holder=1; last="0"
  case "$verdict" in
    resume)
      group=0; line="resume $rel | $title"
      case "$("$READY_DIR/../../../hooks/scripts/write-gate.sh" --root "$ROOT" check story "$file" 2>/dev/null)" in
        mine) holder=0; line="$line | this terminal's story" ;;
        other) holder=2; line="$line | being built in another terminal" ;;
      esac
      last=$(last_event "$file")
      ;;
    build) group=1; line="build $rel | $title" ;;
    backlog-build) group=2; line="build $rel | $title"; last="${date:-0}" ;;
    *) group=3; line="not ready $rel | $title | $need" ;;
  esac
  RECORDS="${RECORDS}${group}${TAB}${holder}${TAB}${cyc}${TAB}${last}${TAB}${num}${TAB}${name}${TAB}${act}${TAB}${line}${NL}"
}

# --- the active cycle, then every other open cycle ---
if [ "$ACTIVE_OK" = 1 ]; then
  for f in "$CYCLES/$ACTIVE"/stories/*.md; do
    add_story "$f" cycle 0 1
  done
fi

for d in "$CYCLES"/*/; do
  [ -d "$d" ] || continue
  folder="${d%/}"
  folder="${folder##*/}"
  [ "$ACTIVE_OK" = 1 ] && [ "$folder" = "$ACTIVE" ] && continue
  cstatus=$(read_field "$d/cycle.yaml" status)
  [ "$cstatus" = "complete" ] && continue
  # Newest first: ranks 1 to BIG + 1 by falling number, then BIG + 2 for a
  # cycle with no number; the backlog is BIG + 3.
  rank=$(lead_num "$folder")
  if [ "$rank" = "$BIG" ]; then rank=$((BIG + 2)); else rank=$((BIG - rank + 1)); fi
  for f in "$d"stories/*.md; do
    add_story "$f" cycle "$rank" 0
  done
done

for f in "$ROOT"/.craft/backlog/*.md; do
  add_story "$f" backlog "$((BIG + 3))" 0
done

if [ -z "$RECORDS" ]; then
  echo "nothing waiting"
  exit 0
fi

# Resume lines (this session's first, another session's last), then the cycles'
# build lines, then the backlog's, then not ready; within that the active cycle,
# the other open cycles newest first, then the backlog; then a resume line's last
# event or a backlog build line's date, newest first; stories by number, then name.
printf '%s' "$RECORDS" | LC_ALL=C sort -t "$TAB" -k1,1n -k2,2n -k3,3n -k4,4r -k5,5n -k6,6 | LC_ALL=C awk -F "\t" -v today="$(craft_today)" "$CRAFT_DATE_AWK"'
  $1 == 2 { if (pshown >= 20) { pmore++; next } pshown++; print $8 " | " date_label($4, today); next }
  pmore > 0 && !pdone { print "build: " pmore " more in the backlog"; pdone = 1 }
  $1 == 3 && $7 == 0 { if (shown >= 20) { more++; next } shown++ }
  { print $8 }
  END {
    if (pmore > 0 && !pdone) print "build: " pmore " more in the backlog"
    if (more > 0) print "not ready: " more " more outside the active cycle"
  }
'
exit 0

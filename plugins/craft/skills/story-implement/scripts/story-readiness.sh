#!/bin/bash
# story-readiness.sh - which waiting stories can be built right now.
#
# Claude Code runs this while it loads the coordinator skill, and aborts the
# whole skill on any non-zero exit. So it exits 0 in every case, prints only to
# stdout, writes no file and needs no python3. It reads story files only.
#
# Output: one `active cycle: <folder> | <title>` line per cycle whose cycle.yaml
# says active (open-cycles.sh's open rows, then its finished rows, each touched
# most recently first), or `active cycle: none`; then one line per waiting story:
#   resume <path> | <title>
#   resume <path> | <title> | this terminal's story
#   resume <path> | <title> | being built in another terminal
#   resume <path> | <title> | being built in another terminal | Claude process <number>
#   build <path> | <title>
#   build <path> | <title> | <date>      a planned story in the backlog
#   not ready <path> | <title> | <need>
# A backlog story is built where it is, never moved into a cycle first. A
# planned one's build line ends with its date: the story's updated: (else its
# created:) as story-dates.sh shows it ("today", "Dec 14"), empty when it has
# neither. These lines follow the cycles' build lines, newest first, at most 20,
# then `build: N more in the backlog`. A backlog story being built is a resume
# line like any other. Resume lines come first: the one this session's own write gate holds, then the
# ones no session holds, then the ones another terminal holds (marked, never
# hidden), with that terminal's Claude process number when Craft has just
# confirmed it is running. A story whose holders' terminals are all gone is a
# plain resume line. write-gate.sh check --alive answers mine, running <pid>,
# other, gone or free; with no session id it fails, and that counts as free.
# Within that, by cycle: the active cycles in the order their lines print, then
# the other cycles that are not complete, newest (highest number) first, so the
# cycles being worked in are never the ones the not-ready cap cuts; then by each
# story's last event in its own log, newest first, so the story worked on most
# recently comes first; stories with no log follow, by number.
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
# shellcheck disable=SC1091
source "$READY_DIR/../../../hooks/scripts/open-cycles.sh" >/dev/null 2>&1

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

# --- the active cycles: every cycle whose cycle.yaml says active ---
# Rows are read with a separator that is not whitespace: a row's touched field
# can be empty.
US=$'\037'
ACTIVE_LIST=()
while IFS="$US" read -r _g _t _folder _rest; do
  case "$_g" in open|finished) ;; *) continue ;; esac
  _title="${_rest##*"$US"}"
  echo "active cycle: $(safe_name "$_folder") | $(clean "$_title")"
  ACTIVE_LIST+=("$_folder")
done < <(craft_cycle_rows "$ROOT/.craft" | tr '\t' "$US")
ACTIVE_COUNT=${#ACTIVE_LIST[@]}
[ "$ACTIVE_COUNT" -gt 0 ] || echo "active cycle: none"

# active_rank <folder>: its place among the active cycles (0 first), or nothing.
active_rank() {
  local i=0
  while [ "$i" -lt "$ACTIVE_COUNT" ]; do
    if [ "${ACTIVE_LIST[$i]}" = "$1" ]; then printf '%s' "$i"; return 0; fi
    i=$((i + 1))
  done
  return 0
}

RECORDS=""

# add_story <file> <group-of-origin: cycle|backlog> <cycle sort rank> <is-active 1|0>
add_story() {
  local file="$1" kind="$2" cyc="$3" act="$4"
  local front st ch raw date base rel title verdict need group name num line holder last ans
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
      ans=$("$READY_DIR/../../../hooks/scripts/write-gate.sh" --root "$ROOT" check story "$file" --alive 2>/dev/null)
      case "$ans" in
        mine) holder=0; line="$line | this terminal's story" ;;
        other) holder=2; line="$line | being built in another terminal" ;;
        running\ *) holder=2; line="$line | being built in another terminal | Claude process ${ans#running }" ;;
      esac
      last=$(last_event "$file")
      ;;
    build) group=1; line="build $rel | $title" ;;
    backlog-build) group=2; line="build $rel | $title"; last="${date:-0}" ;;
    *) group=3; line="not ready $rel | $title | $need" ;;
  esac
  RECORDS="${RECORDS}${group}${TAB}${holder}${TAB}${cyc}${TAB}${last}${TAB}${num}${TAB}${name}${TAB}${act}${TAB}${line}${NL}"
}

# --- the active cycles, then every other cycle that is not complete ---
# Ranks: the active cycles 0 to k-1 in printed order; the others from k by falling
# number, then k + BIG + 1 for a cycle with no number; the backlog is k + BIG + 2.
for d in "$CYCLES"/*/; do
  [ -d "$d" ] || continue
  folder="${d%/}"
  folder="${folder##*/}"
  rank=$(active_rank "$folder")
  if [ -n "$rank" ]; then
    act=1
  else
    act=0
    cstatus=$(read_field "$d/cycle.yaml" status)
    [ "$cstatus" = "complete" ] && continue
    rank=$(lead_num "$folder")
    if [ "$rank" = "$BIG" ]; then rank=$((ACTIVE_COUNT + BIG + 1)); else rank=$((ACTIVE_COUNT + BIG - rank)); fi
  fi
  for f in "$d"stories/*.md; do
    add_story "$f" cycle "$rank" "$act"
  done
done

for f in "$ROOT"/.craft/backlog/*.md; do
  add_story "$f" backlog "$((ACTIVE_COUNT + BIG + 2))" 0
done

if [ -z "$RECORDS" ]; then
  echo "nothing waiting"
  exit 0
fi

# Resume lines (this session's first, another session's last), then the cycles'
# build lines, then the backlog's, then not ready; within that the active cycles,
# the other cycles newest first, then the backlog; then a resume line's last
# event or a backlog build line's date, newest first; stories by number, then name.
printf '%s' "$RECORDS" | LC_ALL=C sort -t "$TAB" -k1,1n -k2,2n -k3,3n -k4,4r -k5,5n -k6,6 | LC_ALL=C awk -F "\t" -v today="$(craft_today)" "$CRAFT_DATE_AWK"'
  $1 == 2 { if (pshown >= 20) { pmore++; next } pshown++; print $8 " | " date_label($4, today); next }
  pmore > 0 && !pdone { print "build: " pmore " more in the backlog"; pdone = 1 }
  $1 == 3 && $7 == 0 { if (shown >= 20) { more++; next } shown++ }
  { print $8 }
  END {
    if (pmore > 0 && !pdone) print "build: " pmore " more in the backlog"
    if (more > 0) print "not ready: " more " more outside the active cycles"
  }
'
exit 0

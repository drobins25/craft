#!/bin/bash
# backlog-waiting.sh - The backlog's waiting stories: what every count or list
# of backlog work shows.
#
# A backlog story is built where it is, and a finished one stays in
# .craft/backlog/ with its records beside it. So a story whose status is
# complete or superseded is not waiting work, and neither is a file with no
# closed front matter (notes, transcripts). The status is read from the first
# front-matter block only, so a body line never counts.
#
# Usage:
#   backlog-waiting.sh count [project-root]   the number of waiting stories
#   backlog-waiting.sh list [project-root]    one project-relative path a line,
#                                             .craft/backlog/<file>.md, by name
# The project is the root given, else CRAFT_PROJECT_ROOT, else the one
# find-workshop.sh finds. Outside a project: 0, or nothing listed. Exits 0.
# Pure bash and one awk pass, no python3: session-start.sh and the prompt hook
# run it.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE="${1:-count}"

ROOT=""
if [ -n "${2:-}" ] && [ -d "${2%/}/.craft" ]; then
  ROOT="${2%/}"
elif [ -n "${CRAFT_PROJECT_ROOT:-}" ] && [ -d "${CRAFT_PROJECT_ROOT%/}/.craft" ]; then
  ROOT="${CRAFT_PROJECT_ROOT%/}"
else
  unset PROJECT_ROOT
  # shellcheck source=find-workshop.sh
  if source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1 && [ -n "${PROJECT_ROOT:-}" ] && [ -d "${PROJECT_ROOT}.craft" ]; then
    ROOT="${PROJECT_ROOT%/}"
  fi
fi

waiting() {
  local files=()
  [ -n "$ROOT" ] || return 0
  for f in "$ROOT"/.craft/backlog/*.md; do
    [ -f "$f" ] && files+=("$f")
  done
  [ "${#files[@]}" -gt 0 ] || return 0
  awk '
    FNR == 1 { inb = 0; done = 0; st = ""
      t = $0; sub(/[ \t\r]+$/, "", t); if (t == "---") inb = 1; else done = 1; next }
    !inb || done { next }
    { t = $0; sub(/[ \t\r]+$/, "", t)
      if (t == "---") { out(); done = 1; next }
      if (st == "" && t ~ /^status:/) { st = t; sub(/^status:[ \t]*/, "", st); gsub(/["\047]/, "", st); if (st == "") st = "-" } }
    function out() { if (st != "complete" && st != "superseded") { n = FILENAME; sub(/.*\//, "", n); print n } }
  ' "${files[@]}" 2>/dev/null | LC_ALL=C sort
}

case "$MODE" in
  count) n=$(waiting | grep -c . || true); echo "${n:-0}" ;;
  list) waiting | sed 's|^|.craft/backlog/|' ;;
  *) echo "Usage: backlog-waiting.sh count|list [project-root]" >&2; exit 2 ;;
esac
exit 0

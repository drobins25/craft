#!/bin/bash
# also-waiting.sh - the one "Also waiting" line /craft prints before it hands a
# build off: a cycle still being planned, requests, an unfinished inspiration
# session. Each item names the command that reaches it; plain /craft goes to the
# build while a story is in progress or ready, so a request is reached through
# /craft only once nothing is waiting to build.
#
# Claude Code runs this while /craft loads and aborts the command on any non-zero
# exit, so it exits 0 in every case, prints one line to stdout and writes no file.
# Arguments are ignored: user text never reaches a pre-approved shell command.
#
# Output: "Also waiting: <item>, <item>" or "Also waiting: nothing".

exec 2>/dev/null

HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# find-workshop.sh skips resolution when PROJECT_ROOT is already set, so an
# inherited value would point this script at the wrong project.
unset PROJECT_ROOT
# shellcheck disable=SC1091
if ! source "$HOOKS/find-workshop.sh" >/dev/null 2>&1 \
  || [ -z "${PROJECT_ROOT:-}" ] || [ ! -f "${PROJECT_ROOT}.craft/.global-state" ]; then
  echo "Also waiting: nothing"
  exit 0
fi

CRAFT="${PROJECT_ROOT%/}/.craft"
items=""
add() { items="${items:+$items, }$1"; }

# A cycle still being planned: the most recently touched cycle whose cycle.yaml
# says planning or ready (open-cycles.sh's rows, newest first), named only when
# cycle-design would take it: it says planning, or one of its stories does.
# shellcheck disable=SC1091
source "$HOOKS/open-cycles.sh" >/dev/null 2>&1
US=$'\037'
while IFS="$US" read -r g _t _folder _done _total planning status title; do
  [ "$g" = "planned" ] || continue
  case "$status" in planning|ready) ;; *) continue ;; esac
  if [ "$status" = "planning" ] || [ "$planning" -gt 0 ]; then
    add "$title is still being planned (/craft:cycle-design)"
  fi
  break
done < <(craft_cycle_rows "$CRAFT" | tr '\t' "$US")

# Requests waiting, counted in bash: a pattern with no match is skipped, never an error.
n=0
for f in "$CRAFT"/requests/*.md; do
  [ -f "$f" ] && n=$((n + 1))
done
if [ "$n" -eq 1 ]; then
  add "1 request (/craft, once nothing is waiting to build)"
elif [ "$n" -gt 1 ]; then
  add "$n requests (/craft, once nothing is waiting to build)"
fi

if [ -f "$CRAFT/design/.inspiration-session" ]; then
  add "an unfinished inspiration session (/craft:init RESUME_INSPIRATION=true)"
fi

echo "Also waiting: ${items:-nothing}"
exit 0

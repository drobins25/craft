#!/bin/bash
# session-story.sh - The one shell lookup of this session's story: the story file
# line 1 of this session's write gate names, read through write-gate.sh.
#
# Run it:
#   session-story.sh              prints the story file's path, or nothing
#   session-story.sh --describe   prints file=, name=, cycle=, cycle_dir=,
#                                 cycle_title=, done=, total= lines, or nothing
# The session id is CLAUDE_CODE_SESSION_ID, which Claude Code sets for a Bash call
# and for a skill's or command's load-time ! line. A hook gets the id on stdin
# instead (https://code.claude.com/docs/en/hooks, "Common input fields":
# session_id), so a hook sources this file and passes the id it read.
#
# Source it (with PROJECT_ROOT already resolved by find-workshop.sh):
#   session_gate_roots            the roots a gate file can sit under, one a line
#   session_gate <sid>            sets SS_GATE_FILE and SS_GATE_LINE (line 1),
#                                 or returns 1 when this session holds no gate
#   session_story <sid>           sets SS_FILE, SS_NAME, SS_CYCLE, SS_CYCLE_DIR,
#                                 SS_CYCLE_TITLE, SS_DONE and SS_TOTAL, or returns 1
#                                 when the gate names no story file
#   ss_position                   "chunk N of M", or "all M chunks built" once
#                                 every chunk is closed (Story Final)
#
# The story's numbers come from its own file (chunks_complete, chunks_total) and
# its cycle from its own path, so every terminal reads its own story.

SS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=read-key.sh
source "$SS_DIR/read-key.sh"

# The gate file sits under the root the opener resolved, which in a monorepo can
# differ from the caller's: this root, the git top level, then each sub-project
# the top level registers.
session_gate_roots() {
  local top reg sub
  [ -n "${PROJECT_ROOT:-}" ] && printf '%s\n' "${PROJECT_ROOT%/}"
  top=$(git rev-parse --show-toplevel 2>/dev/null) || top=""
  [ -n "$top" ] || return 0
  printf '%s\n' "$top"
  for reg in "$top"/.craft/projects/*.md; do
    [ -f "$reg" ] || continue
    sub=$(sed -n '/^---$/,/^---$/{s/^path:[[:space:]]*//p;}' "$reg" | head -1 | tr -d "\"'\r")
    [ -n "$sub" ] && printf '%s\n' "$top/$sub"
  done
}

session_gate() { # <sid>
  local sid="$1" root
  SS_GATE_FILE=""
  SS_GATE_LINE=""
  [ -n "$sid" ] || return 1
  # This project's own gate first: the usual case, with no git call. The wider
  # monorepo search runs only when it is not there.
  if [ -n "${PROJECT_ROOT:-}" ] && [ -f "${PROJECT_ROOT%/}/.craft/.gate/$sid" ]; then
    root="${PROJECT_ROOT%/}"
  else
    while IFS= read -r root; do
      [ -f "$root/.craft/.gate/$sid" ] && break
      root=""
    done < <(session_gate_roots)
    [ -n "$root" ] || return 1
  fi
  SS_GATE_FILE="$root/.craft/.gate/$sid"
  SS_GATE_LINE=$(CLAUDE_CODE_SESSION_ID="$sid" "$SS_DIR/write-gate.sh" --root "$root" holder 2>/dev/null) || SS_GATE_LINE=""
  return 0
}

session_story() { # <sid>
  SS_FILE=""; SS_NAME=""; SS_CYCLE=""; SS_CYCLE_DIR=""; SS_CYCLE_TITLE=""; SS_DONE=0; SS_TOTAL=0
  session_gate "$1" || return 1
  case "$SS_GATE_LINE" in
    /*) ;;
    *) return 1 ;;
  esac
  # A story deleted while a session still names it is no story.
  [ -f "$SS_GATE_LINE" ] || return 1
  SS_FILE="$SS_GATE_LINE"
  SS_NAME=$(basename "$SS_FILE" .md)
  SS_CYCLE_DIR=$(dirname "$(dirname "$SS_FILE")")
  SS_CYCLE=$(basename "$SS_CYCLE_DIR")
  SS_CYCLE_TITLE=$(read_field "$SS_CYCLE_DIR/cycle.yaml" title)
  [ -n "$SS_CYCLE_TITLE" ] || SS_CYCLE_TITLE="$SS_CYCLE"
  SS_DONE=$(read_field "$SS_FILE" chunks_complete)
  SS_TOTAL=$(read_field "$SS_FILE" chunks_total)
  [[ "$SS_DONE" =~ ^[0-9]+$ ]] || SS_DONE=0
  [[ "$SS_TOTAL" =~ ^[0-9]+$ ]] || SS_TOTAL=0
  return 0
}

ss_position() {
  if [ "$SS_TOTAL" -gt 0 ] && [ "$SS_DONE" -ge "$SS_TOTAL" ]; then
    printf 'all %s chunks built' "$SS_TOTAL"
  else
    printf 'chunk %s of %s' "$((SS_DONE + 1))" "$SS_TOTAL"
  fi
}

# Run, not sourced: this session's story, from CLAUDE_CODE_SESSION_ID.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  unset PROJECT_ROOT
  # shellcheck source=find-workshop.sh
  source "$SS_DIR/find-workshop.sh" >/dev/null 2>&1 || exit 0
  session_story "${CLAUDE_CODE_SESSION_ID:-}" || exit 0
  if [ "${1:-}" = "--describe" ]; then
    printf 'file=%s\nname=%s\ncycle=%s\ncycle_dir=%s\ncycle_title=%s\ndone=%s\ntotal=%s\n' \
      "$SS_FILE" "$SS_NAME" "$SS_CYCLE" "$SS_CYCLE_DIR" "$SS_CYCLE_TITLE" "$SS_DONE" "$SS_TOTAL"
  else
    printf '%s\n' "$SS_FILE"
  fi
  exit 0
fi

#!/bin/bash
# session-story.sh - The one shell lookup of this session's story: the story file
# line 1 of this session's write gate names, read through write-gate.sh.
#
# Run it:
#   session-story.sh [--root <dir>]              the story file's path, or nothing
#   session-story.sh [--root <dir>] --describe   file=, name=, cycle=, cycle_dir=,
#                                 cycle_title=, build_dir=, done=, total= lines,
#                                 or nothing
# --root names the project when the caller already found it.
# The session id is CLAUDE_CODE_SESSION_ID, which Claude Code sets for a Bash call
# and for a skill's or command's load-time ! line. A hook gets the id on stdin
# instead (https://code.claude.com/docs/en/hooks, "Common input fields":
# session_id), so a hook sources this file and passes the id it read.
#
# Source it (with PROJECT_ROOT already resolved by find-workshop.sh):
#   session_gate_roots            the roots a gate file can sit under, one a line
#   session_gate <sid>            sets SS_GATE_FILE, SS_GATE_LINE (line 1) and
#                                 SS_ROOT (the project root the gate sits under),
#                                 or returns 1 when this session holds no gate
#   session_gate_all_roots <sid>  every root that holds this session's gate file,
#                                 one a line, each once (session_gate's search,
#                                 without stopping at the first)
#   ss_registry <top>             the top level's .craft/projects registry, one
#                                 "<root><tab><name>" line per sub-project
#   ss_project_name <root>        the registry's name for that root, or nothing
#   session_story <sid>           sets SS_FILE, SS_NAME, SS_CYCLE, SS_CYCLE_DIR,
#                                 SS_CYCLE_TITLE, SS_BUILD_DIR, SS_DONE and
#                                 SS_TOTAL, or returns 1 when the gate names no
#                                 story file; the three cycle values are empty
#                                 for a story in no cycle, and SS_BUILD_DIR is
#                                 the folder its build records live in: its
#                                 cycle's, or the backlog's (story-cycle.sh)
#   session_workflow <sid>        sets SS_WORKFLOW_DIR, the workflow session
#                                 folder this session's gate names (line 1, or
#                                 line 2 when the workflow opened under a story),
#                                 or returns 1 when the gate names no workflow
#   story_counts <story file>     sets SC_DONE and SC_TOTAL from any story file
#   ss_position <format> <done> <total>
#                                 the chunk in progress through the caller's
#                                 format ("chunk %s of %s"), or "all M chunks
#                                 built" once every chunk is closed (Story Final)
#
# The story's numbers come from its own file (chunks_complete, chunks_total) and
# its cycle from its own path, so every terminal reads its own story.

SS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=read-key.sh
source "$SS_DIR/read-key.sh"
# shellcheck source=story-cycle.sh
source "$SS_DIR/story-cycle.sh"

# The gate file sits under the root the opener resolved, which in a monorepo can
# differ from the caller's: this root, the git top level, then each sub-project
# the top level registers.
session_gate_roots() {
  local top
  [ -n "${PROJECT_ROOT:-}" ] && printf '%s\n' "${PROJECT_ROOT%/}"
  top=$(git rev-parse --show-toplevel 2>/dev/null) || top=""
  [ -n "$top" ] || return 0
  printf '%s\n' "$top"
  ss_registry "$top" | cut -f1
}

# A session can hold a gate in more than one root (a build stopped in one
# sub-project, another started in a second); session start refreshes the owner
# record beside each.
session_gate_all_roots() { # <sid>
  local sid="$1" root seen=$'\n'
  case "$sid" in ''|*[!A-Za-z0-9_-]*) return 0 ;; esac
  [ "${#sid}" -le 128 ] || return 0
  while IFS= read -r root; do
    [ -n "$root" ] && [ -f "$root/.craft/.gate/$sid" ] || continue
    case "$seen" in *$'\n'"$root"$'\n'*) continue ;; esac
    seen="$seen$root"$'\n'
    printf '%s\n' "$root"
  done < <(session_gate_roots)
  return 0
}

ss_registry() { # <top>
  local reg sub name
  for reg in "$1"/.craft/projects/*.md; do
    [ -f "$reg" ] || continue
    sub=$(sed -n '/^---$/,/^---$/{s/^path:[[:space:]]*//p;}' "$reg" | head -1 | tr -d "\"'\r")
    name=$(sed -n '/^---$/,/^---$/{s/^name:[[:space:]]*//p;}' "$reg" | head -1 | tr -d "\"'\r")
    [ -n "$sub" ] && printf '%s\t%s\n' "$1/$sub" "$name"
  done
}

ss_project_name() { # <root>
  local top
  top=$(git rev-parse --show-toplevel 2>/dev/null) || return 0
  ss_registry "$top" | awk -F '\t' -v r="$1" '$1 == r { print $2; exit }'
}

session_gate() { # <sid>
  local sid="$1" root
  SS_GATE_FILE=""
  SS_GATE_LINE=""
  SS_ROOT=""
  # The id names a file, so it is held to write-gate.sh's rule before any path.
  case "$sid" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
  [ "${#sid}" -le 128 ] || return 1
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
  SS_ROOT="$root"
  SS_GATE_FILE="$root/.craft/.gate/$sid"
  # Line 1, as write-gate.sh holder reads it: nothing when blank or unreadable.
  { IFS= read -r SS_GATE_LINE < "$SS_GATE_FILE"; } 2>/dev/null || [ -n "$SS_GATE_LINE" ] || SS_GATE_LINE=""
  # A hand-edited file can end its lines with CRLF; the path never holds the \r.
  SS_GATE_LINE="${SS_GATE_LINE%$'\r'}"
  case "$SS_GATE_LINE" in *[![:space:]]*) ;; *) SS_GATE_LINE="" ;; esac
  return 0
}

session_workflow() { # <sid>
  local first="" second=""
  SS_WORKFLOW_DIR=""
  session_gate "$1" || return 1
  case "$SS_GATE_LINE" in
    "workflow "*) SS_WORKFLOW_DIR="${SS_GATE_LINE#workflow }" ;;
    *)
      # A workflow opened while a story held the gate waits on line 2 (write-gate.sh).
      { IFS= read -r first; IFS= read -r second || [ -n "$second" ]; } < "$SS_GATE_FILE" 2>/dev/null || true
      second="${second%$'\r'}"
      case "$second" in "workflow "*) SS_WORKFLOW_DIR="${second#workflow }" ;; esac
      ;;
  esac
  [ -n "$SS_WORKFLOW_DIR" ]
}

# A story's own counts, the first chunks_complete and chunks_total lines as
# read_field finds them, in one pass; 0 when missing or not a number.
story_counts() { # <story file>
  local out
  out=$(awk -v q="'" '
    function val(l) {
      sub(/^[^:]*:[[:space:]]*/, "", l); sub(/[[:space:]]+$/, "", l)
      if (length(l) >= 2 && (substr(l, 1, 1) == "\"" || substr(l, 1, 1) == q)) l = substr(l, 2, length(l) - 2)
      return l
    }
    !d && /^chunks_complete:/ { done = val($0); d = 1 }
    !t && /^chunks_total:/ { total = val($0); t = 1 }
    d && t { exit }
    END { print done "|" total }' "$1" 2>/dev/null)
  SC_DONE="${out%%|*}"
  SC_TOTAL="${out#*|}"
  [[ "$SC_DONE" =~ ^[0-9]+$ ]] || SC_DONE=0
  [[ "$SC_TOTAL" =~ ^[0-9]+$ ]] || SC_TOTAL=0
}

session_story() { # <sid>
  SS_FILE=""; SS_NAME=""; SS_CYCLE=""; SS_CYCLE_DIR=""; SS_CYCLE_TITLE=""; SS_BUILD_DIR=""; SS_DONE=0; SS_TOTAL=0
  session_gate "$1" || return 1
  case "$SS_GATE_LINE" in
    /*) ;;
    *) return 1 ;;
  esac
  # A story deleted while a session still names it is no story.
  [ -f "$SS_GATE_LINE" ] || return 1
  SS_FILE="$SS_GATE_LINE"
  SS_NAME=$(basename "$SS_FILE" .md)
  # A story in no cycle (a backlog story) keeps its cycle fields empty; its
  # build folder is the backlog.
  SS_CYCLE_DIR=$(story_cycle_dir "$SS_FILE")
  SS_BUILD_DIR=$(story_build_dir "$SS_FILE")
  if [ -n "$SS_CYCLE_DIR" ]; then
    SS_CYCLE=$(basename "$SS_CYCLE_DIR")
    SS_CYCLE_TITLE=$(read_field "$SS_CYCLE_DIR/cycle.yaml" title)
    [ -n "$SS_CYCLE_TITLE" ] || SS_CYCLE_TITLE="$SS_CYCLE"
  fi
  story_counts "$SS_FILE"
  SS_DONE="$SC_DONE"
  SS_TOTAL="$SC_TOTAL"
  return 0
}

ss_position() { # <format with the chunk, then the total> <done> <total>
  if [ "$3" -gt 0 ] && [ "$2" -ge "$3" ]; then
    printf 'all %s chunks built' "$3"
  else
    # shellcheck disable=SC2059
    printf "$1" "$(($2 + 1))" "$3"
  fi
}

# Run, not sourced: this session's story, from CLAUDE_CODE_SESSION_ID.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  unset PROJECT_ROOT
  if [ "${1:-}" = "--root" ] && [ -n "${2:-}" ]; then
    PROJECT_ROOT="${2%/}/"
    shift 2
  else
    # shellcheck source=find-workshop.sh
    source "$SS_DIR/find-workshop.sh" >/dev/null 2>&1 || exit 0
  fi
  session_story "${CLAUDE_CODE_SESSION_ID:-}" || exit 0
  if [ "${1:-}" = "--describe" ]; then
    printf 'file=%s\nname=%s\ncycle=%s\ncycle_dir=%s\ncycle_title=%s\nbuild_dir=%s\ndone=%s\ntotal=%s\n' \
      "$SS_FILE" "$SS_NAME" "$SS_CYCLE" "$SS_CYCLE_DIR" "$SS_CYCLE_TITLE" "$SS_BUILD_DIR" "$SS_DONE" "$SS_TOTAL"
  else
    printf '%s\n' "$SS_FILE"
  fi
  exit 0
fi

#!/bin/bash
# Stop hook: say when this session's write gate is open - every stop for anything
# but a story; for a story only once its build has stopped (build_stopped: true).
# While a story is being built, a stop prints nothing.

set -e

# Read stdin for hook input
INPUT=$(cat)

# Check stop_hook_active to prevent infinite loops
STOP_HOOK_ACTIVE=$(echo "$INPUT" | grep -o '"stop_hook_active":\s*true' 2>/dev/null || true)
if [ -n "$STOP_HOOK_ACTIVE" ]; then
  exit 0
fi

# Resolve project root for state checks
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/find-workshop.sh" 2>/dev/null || exit 0

if [ -z "$PROJECT_ROOT" ] || [ ! -d "${PROJECT_ROOT}.craft" ]; then
  exit 0
fi

# Write gate: this session's own file, .craft/.gate/<session id>. The id comes
# from the stdin JSON through a parser - the input can quote hook text, so a
# pattern match on the raw text could pick up a quoted id. At a monorepo top the
# project this terminal picked is found by its id, so the lookup runs again with it.
CC_SESSION_ID=$(printf '%s' "$INPUT" | python3 "$SCRIPT_DIR/read-valid-session-id.py" 2>/dev/null) || CC_SESSION_ID=""
if [ "$CRAFT_MULTI_PROJECT" = "true" ] && [ -n "$CC_SESSION_ID" ]; then
  unset PROJECT_ROOT CRAFT_MULTI_PROJECT
  CRAFT_SESSION_ID="$CC_SESSION_ID" source "$SCRIPT_DIR/find-workshop.sh" 2>/dev/null || true
fi

# Text that goes inside the hand-built JSON below is escaped once: a quote, a
# backslash or a control character would otherwise break the message a hook
# must print as valid JSON.
json_text() { # stdin, less one trailing newline -> escaped for the inside of a JSON string
  python3 "$SCRIPT_DIR/json-escape-stdin.py"
}

# This session's gate and the story it names, through the one lookup: the gate
# file, and the story file when the gate names one (no story when the gate holds
# anything else). The story's name is escaped for the JSON below.
source "$SCRIPT_DIR/session-story.sh"
STORY=""
if session_story "$CC_SESSION_ID"; then
  STORY=$(printf '%s' "$SS_NAME" | json_text)
fi
GATE_FILE="$SS_GATE_FILE"
gate_open() { [ -n "$GATE_FILE" ]; }

# What holds the gate, from line 1 of the file only (at most 4096 bytes). Prints
# the rail line, or nothing for a blank, unreadable or unrecognized file.
gate_rail() {
  local line label name
  line=$(head -c 4096 "$GATE_FILE" 2>/dev/null | head -n 1 | tr -d '\r') || line=""
  case "$line" in
    /*)
      name=$(basename "$line" .md | json_text)
      printf '◔ %s in flight · ⚠ write gate open' "$name"
      return
      ;;
    adhoc) label="Adhoc" ;;
    "adhoc "*)
      case "$line" in
        */.craft/fixes/*) label="Fix" ;;
        */.craft/tweaks/*) label="Tweak" ;;
        *) label="Adhoc" ;;
      esac
      ;;
    "workflow "*) label="Workflow" ;;
    reflect) label="Reflect" ;;
    rule-pass) label="Rule pass" ;;
    become) label="Become" ;;
    research) label="Research" ;;
    docs) label="Docs" ;;
    approve) label="Approval" ;;
    *) return ;;
  esac
  printf '◔ %s in flight · ⚠ write gate open' "$label"
}

# Gate rail: a gate this session holds for anything but a story stamps every
# stop - the rail must never be suppressed.
if gate_open && [ -z "$STORY" ]; then
  RAIL=$(gate_rail)
  [ -n "$RAIL" ] || RAIL="⚠ write gate open · unclaimed"
  echo "{\"systemMessage\": \"$RAIL\"}"
  exit 0
fi

# A story gate: nothing while the story is being built. A stopped build keeps its
# gate, so once the story's own front matter says build_stopped: true (a resume
# clears it), every stop says the gate is still open.
if [ -n "$STORY" ]; then
  STOPPED=$(awk '
    NR == 1 { if ($0 !~ /^---[[:space:]]*$/) exit; next }
    /^---[[:space:]]*$/ { exit }
    /^build_stopped:/ { v = $0; sub(/^build_stopped:[[:space:]]*/, "", v); gsub(/["\047[:space:]]/, "", v); print v; exit }
  ' "$SS_FILE" 2>/dev/null) || STOPPED=""
  if [ "$STOPPED" = "true" ]; then
    echo "{\"systemMessage\": \"⚠ write gate open · ${STORY} stopped\"}"
  fi
fi

exit 0

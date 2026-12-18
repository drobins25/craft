#!/bin/bash
# Guard script for Stop hook
# Layer 0: Block stops when a skill breadcrumb (.craft/.continuation) is active (30-min TTL)
# Then: say when this session's write gate is open - every stop for anything but
# a story; for a story only once its build has stopped (build_stopped: true).
# While a story is being built, a stop prints nothing.

set -e

# Read stdin for hook input
INPUT=$(cat)

# Check stop_hook_active to prevent infinite loops
STOP_HOOK_ACTIVE=$(echo "$INPUT" | grep -o '"stop_hook_active":\s*true' 2>/dev/null || true)
if [ -n "$STOP_HOOK_ACTIVE" ]; then
  exit 0
fi

# File mtime, portable. Linux-tool-first with an empty-check fallback: GNU's
# `stat -f %m FILE` is NOT a clean failure - it dumps a filesystem report to
# stdout before the || fallback fires, so a mac-first || chain captures garbage
# on Linux. BSD stat -c fails with empty stdout, so this order is safe both ways.
mtime_of() {
  local t
  t=$(stat -c %Y "$1" 2>/dev/null)
  [ -n "$t" ] || t=$(stat -f %m "$1" 2>/dev/null)
  printf '%s' "$t"
}

# Resolve project root for state checks
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/find-workshop.sh" 2>/dev/null || exit 0

if [ -z "$PROJECT_ROOT" ] || [ ! -d "${PROJECT_ROOT}.craft" ]; then
  exit 0
fi

# Text that goes inside the hand-built JSON below is escaped once: a quote, a
# backslash or a control character would otherwise break the message a hook
# must print as valid JSON.
json_text() { # stdin, less one trailing newline -> escaped for the inside of a JSON string
  python3 "$SCRIPT_DIR/json-escape-stdin.py"
}

# Progress dial: quarter-rounded closed chunks of this session's story. ◔ floor
# while work is in motion - the dial never shows empty on an active story.
dial_glyph() {
  local done=$SS_DONE total=$SS_TOTAL q
  if ! [ "$total" -gt 0 ] 2>/dev/null; then printf '◔'; return; fi
  q=$(( done * 4 / total ))
  case $q in
    0|1) printf '◔' ;;
    2)   printf '◑' ;;
    3)   printf '◕' ;;
    *)   printf '●' ;;
  esac
}

# The "Crafting" lead: brand verb + story + its cycle + position, only while in motion
crafting_prefix() {
  if [ -n "$STORY" ]; then
    printf '%s Crafting: %s · [%s] · %s' "$(dial_glyph)" "$STORY" "$CYCLE_TITLE" "$POSITION"
  else
    printf '◔ Crafting'
  fi
}

# Write gate: this session's own file, .craft/.gate/<session id>. The id comes
# from the stdin JSON through a parser - the input can quote hook text, so a
# pattern match on the raw text could pick up a quoted id.
CC_SESSION_ID=$(printf '%s' "$INPUT" | python3 "$SCRIPT_DIR/read-valid-session-id.py" 2>/dev/null) || CC_SESSION_ID=""

# This session's gate and the story it names, through the one lookup.
# One lookup gives both: the gate file, and the story it names with its own
# cycle and position (no story when the gate holds anything else). A backlog
# story, built where it is, shows "backlog" where its cycle would be.
source "$SCRIPT_DIR/session-story.sh"
STORY=""; CYCLE_TITLE=""; POSITION=""
if session_story "$CC_SESSION_ID"; then
  # Both escaped for the JSON in one python3 call; an escaped value holds no
  # raw line break, so one line each.
  { IFS= read -r STORY; IFS= read -r CYCLE_TITLE; } < <(python3 -c '
import json, sys
for value in sys.argv[1:]:
    print(json.dumps(value, ensure_ascii=False)[1:-1])' "$SS_NAME" "${SS_CYCLE_TITLE:-backlog}")
  POSITION=$(ss_position 'chunk %s of %s' "$SS_DONE" "$SS_TOTAL")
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

# --- Layer 0: Breadcrumb continuation ---
# If a skill left a breadcrumb before invoking a nested skill,
# block the stop and inject the continuation instruction.
# Breadcrumbs are one-shot (deleted after reading) with a 30-min TTL.
BREADCRUMB="${PROJECT_ROOT}.craft/.continuation"
if [ -f "$BREADCRUMB" ]; then
  CRUMB_AGE=$(($(date +%s) - $(mtime_of "$BREADCRUMB")))
  if [ "$CRUMB_AGE" -lt 1800 ]; then
    ACTION=$(grep '^ACTION:' "$BREADCRUMB" | sed 's/^ACTION: //' | tr -d '"' | json_text)
    SKILL=$(grep '^SKILL:' "$BREADCRUMB" | sed 's/^SKILL: //' | json_text)
    ARGS=$(grep '^ARGS:' "$BREADCRUMB" | sed 's/^ARGS: //')
    rm -f "$BREADCRUMB"
    if [ -n "$SKILL" ]; then
      echo "{\"systemMessage\": \"$(crafting_prefix) · handing off → ${SKILL} · ${ACTION}\"}"
    else
      echo "{\"systemMessage\": \"$(crafting_prefix) · mid-handoff · ${ACTION}\"}"
    fi
    exit 0
  else
    # Stale breadcrumb (>30min) — clean up and fall through
    rm -f "$BREADCRUMB"
  fi
fi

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

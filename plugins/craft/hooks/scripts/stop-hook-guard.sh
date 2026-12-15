#!/bin/bash
# Guard script for Stop hook
# Layer 0: Block stops when a skill breadcrumb (.craft/.continuation) is active (30-min TTL)
# Layer 1: Status stamp while this session's story is being built (2-min retry window)

set -e

# Read stdin for hook input
INPUT=$(cat)

# Check stop_hook_active to prevent infinite loops
STOP_HOOK_ACTIVE=$(echo "$INPUT" | grep -o '"stop_hook_active":\s*true' 2>/dev/null || true)
if [ -n "$STOP_HOOK_ACTIVE" ]; then
  exit 0
fi

# Use working directory hash as session identifier.
# Linux-tool-first with an empty-check fallback: a piped fallback after || can
# never fire (a pipeline's exit status is its last command's), so md5-less
# machines would silently get an empty SESSION_ID.
SESSION_ID=$(echo "$(pwd)" | md5sum 2>/dev/null | cut -c1-8)
if [ -z "$SESSION_ID" ]; then
  SESSION_ID=$(echo "$(pwd)" | md5 2>/dev/null | cut -c1-8)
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
# while work is in motion - the dial never shows empty on an active story; ○ is
# reserved for set-down.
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
# cycle and position (no story when the gate holds anything else).
source "$SCRIPT_DIR/session-story.sh"
STORY=""; CYCLE_TITLE=""; POSITION=""
if session_story "$CC_SESSION_ID"; then
  # Both escaped for the JSON in one python3 call; an escaped value holds no
  # raw line break, so one line each.
  { IFS= read -r STORY; IFS= read -r CYCLE_TITLE; } < <(python3 -c '
import json, sys
for value in sys.argv[1:]:
    print(json.dumps(value, ensure_ascii=False)[1:-1])' "$SS_NAME" "$SS_CYCLE_TITLE")
  POSITION=$(ss_position 'chunk %s of %s' "$SS_DONE" "$SS_TOTAL")
fi
GATE_FILE="$SS_GATE_FILE"
gate_open() { [ -n "$GATE_FILE" ]; }

# Set-down lines carry the forgotten-gate warning only while this session holds
# the gate
GATE_SUFFIX=""
gate_open && GATE_SUFFIX=" · ⚠ write gate open"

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
# stop - the rail must never be suppressed. A gate that names a story falls
# through to the story lines below.
if gate_open && [ -z "$STORY" ]; then
  RAIL=$(gate_rail)
  [ -n "$RAIL" ] || RAIL="⚠ write gate open · unclaimed"
  echo "{\"systemMessage\": \"$RAIL\"}"
  exit 0
fi

# --- Layer 1: this session's story is being built ---
# Every chunk until the story is committed, Story Final included: the first stop
# stamps the status line; a second stop within 2 minutes is the set-down.
if [ -n "$STORY" ]; then
  CHUNK_MARKER="/tmp/craft-chunk-continue-${SESSION_ID}"
  if [ -f "$CHUNK_MARKER" ]; then
    MARKER_AGE=$(($(date +%s) - $(mtime_of "$CHUNK_MARKER")))
    if [ "$MARKER_AGE" -lt 120 ]; then
      rm -f "$CHUNK_MARKER"
      echo "{\"systemMessage\": \"○ ${STORY} set down · [${CYCLE_TITLE}] · ${POSITION} · /craft:story-implement${GATE_SUFFIX}\"}"
      exit 0
    fi
  fi
  touch "$CHUNK_MARKER"
  echo "{\"systemMessage\": \"$(crafting_prefix)\"}"
  exit 0
fi

exit 0

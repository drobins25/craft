#!/bin/bash
# update-cycle-state.sh — Low-level cycle state setter
# Usage: update-cycle-state.sh <cycle-dir> <key> <value>
#
# Valid keys: CYCLE_STATUS, LAST_VALIDATION, LAST_CHECKPOINT
# Note: STORIES_TOTAL/COMPLETE removed - derived from directory scan

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CYCLE_DIR="$1"
STATE_NAME="$2"
VALUE="$3"

if [ -z "$CYCLE_DIR" ] || [ -z "$STATE_NAME" ]; then
  echo "Usage: update-cycle-state.sh <cycle-dir> <key> <value>"
  echo "       update-cycle-state.sh .craft/cycles/1-auth CYCLE_STATUS active"
  exit 1
fi

# Only the cycle's own keys. Which story a session builds is its own write gate's,
# and a story's chunks and stop are its own file's, so no key here names either.
case "$STATE_NAME" in
  CYCLE_STATUS|LAST_VALIDATION|LAST_CHECKPOINT) ;;
  *)
    echo "Error: $STATE_NAME is not a cycle state key (CYCLE_STATUS, LAST_VALIDATION, LAST_CHECKPOINT) - each session's story is the one its write gate names, and a story's chunks and stop are in its own file"
    exit 1
    ;;
esac

# Convert relative paths to absolute
if [[ "$CYCLE_DIR" != /* ]]; then
  # Walk up from PWD to find the cycle directory
  _dir="$(pwd)"
  _found=""
  while [ "$_dir" != "/" ]; do
    if [ -d "$_dir/$CYCLE_DIR" ]; then
      _found="$_dir/$CYCLE_DIR"
      break
    fi
    _dir=$(dirname "$_dir")
  done
  CYCLE_DIR="${_found:-$(pwd)/$CYCLE_DIR}"
fi

# Find cycle directory if name provided instead of path
if [ ! -d "$CYCLE_DIR" ]; then
  # Resolve project root for lookup
  source "$SCRIPT_DIR/find-workshop.sh" 2>/dev/null || {
    echo "Error: Cycle directory not found: $CYCLE_DIR"
    exit 1
  }
  found_dir=$(find "${PROJECT_ROOT}.craft/cycles" -maxdepth 1 -type d -name "*${CYCLE_DIR##*/}*" 2>/dev/null | head -1)
  if [ -n "$found_dir" ] && [ -d "$found_dir" ]; then
    CYCLE_DIR="$found_dir"
  else
    echo "Error: Cycle directory not found: $CYCLE_DIR"
    exit 1
  fi
fi

STATE_FILE="$CYCLE_DIR/.state"

# Create state file if missing
if [ ! -f "$STATE_FILE" ]; then
  cycle_name=$(basename "$CYCLE_DIR" | sed 's/^[0-9]*-//')
  cat > "$STATE_FILE" << EOF
# Cycle State
# Runtime state for active implementation session
CYCLE_NAME="$cycle_name"
CYCLE_STATUS="planning"
LAST_VALIDATION=""
LAST_CHECKPOINT=""
EOF
fi

# TEMPORARY - REMOVE ON 2027-03-14 (delete this whole block, and delete
# tests/test-legacy-current-story-cleanup.sh with it; nothing else depends on either).
# Craft 3.0.0 and earlier kept the story being built and its chunk numbers as
# CURRENT_STORY, CURRENT_CHUNK and TOTAL_CHUNKS lines in a cycle's .state. Nothing
# reads them now, so drop those lines the next time any key of the cycle is set.
if grep -qE '^(CURRENT_STORY|CURRENT_CHUNK|TOTAL_CHUNKS)=' "$STATE_FILE"; then
  sed -i.bak -E '/^(CURRENT_STORY|CURRENT_CHUNK|TOTAL_CHUNKS)=/d' "$STATE_FILE"
  rm -f "$STATE_FILE.bak"
fi
# END TEMPORARY legacy current story cleanup

# Resolve NOW keyword to current UTC timestamp
if [ "$VALUE" = "NOW" ]; then
  VALUE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
fi

# Update or add the key
if grep -q "^${STATE_NAME}=" "$STATE_FILE"; then
  # Key exists — update in place
  sed -i.bak "s|^${STATE_NAME}=.*|${STATE_NAME}=\"${VALUE}\"|" "$STATE_FILE"
  rm -f "$STATE_FILE.bak"
else
  # Key doesn't exist — append
  echo "${STATE_NAME}=\"${VALUE}\"" >> "$STATE_FILE"
fi

#!/bin/bash
# update-global-state.sh — Low-level global state setter
# Usage: update-global-state.sh <key> <value> [project-root]
#
# Valid keys: ACTIVE_CYCLE, PLANNING_CYCLE,
#             BACKLOG_COUNT, DEFAULT_MODE, VOCAB_GATE

set -e

STATE_NAME="$1"
VALUE="$2"
PROJECT_ROOT="${3:-.}"  # Default to current directory if not provided

# Normalize PROJECT_ROOT (remove trailing slash if present, handle empty)
PROJECT_ROOT="${PROJECT_ROOT%/}"
if [ -z "$PROJECT_ROOT" ]; then
  PROJECT_ROOT="."
fi

STATE_FILE="${PROJECT_ROOT}/.craft/.global-state"

if [ -z "$STATE_NAME" ]; then
  echo "Usage: update-global-state.sh <key> <value> [project-root]"
  echo "       update-global-state.sh <key> \"\"  # to clear"
  exit 1
fi

# The write gate is a per-session file now; a copied old call must fail loudly
# rather than set a key nothing reads.
if [ "$STATE_NAME" = "CRAFT_WRITE_ENABLED" ]; then
  echo "Error: CRAFT_WRITE_ENABLED is no longer a state key - open or close this session's write gate with write-gate.sh"
  exit 1
fi
# Which story a session builds is its own write gate's, and a story's chunks are
# its own file's, so no shared key names either.
if [ "$STATE_NAME" = "CURRENT_STORY" ]; then
  echo "Error: CURRENT_STORY is no longer a state key - each session's story is the one its write gate names (session-story.sh)"
  exit 1
fi

# Ensure .craft exists
if [ ! -d "${PROJECT_ROOT}/.craft" ]; then
  echo "Error: .craft directory not found. Run /craft:init first."
  exit 1
fi


# Create state file if missing
if [ ! -f "$STATE_FILE" ]; then
  cat > "$STATE_FILE" << 'EOF'
# Craft Global State
ACTIVE_CYCLE=""
PLANNING_CYCLE=""
DEFAULT_MODE="creative"
BACKLOG_COUNT=0
EOF
fi

# TEMPORARY - REMOVE ON 2027-01-01 (delete this whole block, and delete
# tests/test-legacy-write-gate-cleanup.sh with it; nothing else depends on either).
# Craft 2.20.3 and earlier kept the write gate as a CRAFT_WRITE_ENABLED line in
# .global-state. Nothing reads it now, so drop that one line from an older
# project the next time any state key is set.
if grep -q '^CRAFT_WRITE_ENABLED=' "$STATE_FILE"; then
  sed -i.bak '/^CRAFT_WRITE_ENABLED=/d' "$STATE_FILE"
  rm -f "$STATE_FILE.bak"
fi
# END TEMPORARY legacy write gate cleanup

# TEMPORARY - REMOVE ON 2027-03-11 (delete this whole block, and delete
# tests/test-legacy-run-mode-cleanup.sh with it; nothing else depends on either).
# Older craft kept an unattended-run flag as a RUN_MODE line in .global-state.
# Nothing reads it now, so drop that one line from an older project the next
# time any state key is set.
if grep -q '^RUN_MODE=' "$STATE_FILE"; then
  sed -i.bak '/^RUN_MODE=/d' "$STATE_FILE"
  rm -f "$STATE_FILE.bak"
fi
# END TEMPORARY legacy run mode cleanup

# TEMPORARY - REMOVE ON 2027-03-14 (delete this whole block, and delete
# tests/test-legacy-current-story-cleanup.sh with it; nothing else depends on either).
# Craft 3.0.0 and earlier kept the story being built as a CURRENT_STORY line in
# .global-state. Nothing reads it now, so drop that one line from an older
# project the next time any state key is set.
if grep -q '^CURRENT_STORY=' "$STATE_FILE"; then
  sed -i.bak '/^CURRENT_STORY=/d' "$STATE_FILE"
  rm -f "$STATE_FILE.bak"
fi
# END TEMPORARY legacy current story cleanup

# TEMPORARY - REMOVE ON 2027-03-17 (delete this whole block, and delete the
# .global-state half of tests/test-legacy-dead-stamps-cleanup.sh with it; nothing
# else depends on either).
# Craft 3.1.0 and earlier stamped LAST_ACTIVITY and HARNESS_CHECKED into
# .global-state, and kept the running workflow as CURRENT_WORKFLOW_SESSION; each
# session's workflow is now the one its own write gate names. Nothing reads any
# of them, so drop those lines from an older project the next time any state
# key is set.
if grep -qE '^(LAST_ACTIVITY|HARNESS_CHECKED|CURRENT_WORKFLOW_SESSION)=' "$STATE_FILE"; then
  sed -i.bak -E '/^(LAST_ACTIVITY|HARNESS_CHECKED|CURRENT_WORKFLOW_SESSION)=/d' "$STATE_FILE"
  rm -f "$STATE_FILE.bak"
fi
# END TEMPORARY legacy dead stamps cleanup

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

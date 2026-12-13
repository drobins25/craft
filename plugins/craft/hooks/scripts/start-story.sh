#!/bin/bash
# start-story.sh — Transition: Begin implementing a story
# Usage: start-story.sh <story-file>
#
# Updates:
# - Global: CURRENT_STORY set
# - Cycle: CURRENT_STORY, CURRENT_CHUNK=1, TOTAL_CHUNKS from story
# - Story: status = active
# - Event log: the start snapshot (a story_snapshot event), then story_started
#
# In this order, and any failure exits 1 before the status moves, with nothing
# changed: take the start snapshot (fix-checks.sh snapshot; needs git), refuse a
# story whose status is already active ("already active": resume it instead),
# refuse while a different story of the project is being built, check the gate
# can open, append the start snapshot to the story's event log and read it
# back. Only then does the story become active.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=read-key.sh
source "$SCRIPT_DIR/read-key.sh"

# Prints the file of a story other than $2 that is being built in one of the
# cycles under $1, or nothing. Being built means the story's status is active,
# its cycle's .state names it as CURRENT_STORY, and that cycle's BUILD_STOPPED
# does not. A pointer to a story that is gone or not active never counts.
building_elsewhere() {
  local cycles_dir="$1" this_story="$2"
  local numbered_re='^[0-9]+[a-z]?-(.*)$'
  local state cycle_dir current stopped file name bare

  for state in "$cycles_dir"/*/.state; do
    if [ ! -f "$state" ]; then
      continue
    fi
    cycle_dir=$(dirname "$state")
    # A cycle's .state is a file of NAME="value" lines that scripts source;
    # each is read in a subshell so this script's own variables stay as they are.
    current=$(CURRENT_STORY=""; source "$state" >/dev/null 2>&1; printf '%s' "$CURRENT_STORY")
    stopped=$(BUILD_STOPPED=""; source "$state" >/dev/null 2>&1; printf '%s' "$BUILD_STOPPED")
    if [ -z "$current" ] || [ "$stopped" = "$current" ]; then
      continue
    fi
    # The cycle names a story by its file name, or without the number in front
    # of it (a story moved in from the backlog).
    for file in "$cycle_dir"/stories/*.md; do
      name=$(basename "$file" .md)
      bare="$name"
      if [[ "$name" =~ $numbered_re ]]; then
        bare="${BASH_REMATCH[1]}"
      fi
      if [ "$name" != "$current" ] && [ "$bare" != "$current" ]; then
        continue
      fi
      if [ -f "$file" ] && [ ! "$file" -ef "$this_story" ] && grep -q '^status: *active' "$file"; then
        echo "$file"
        return 0
      fi
    done
  done
}

STORY_FILE="$1"

if [ -z "$STORY_FILE" ]; then
  echo "Usage: start-story.sh <story-file>"
  echo "       start-story.sh .craft/cycles/1-auth/stories/1-login-form.md"
  exit 1
fi

# Convert relative paths to absolute — walk up to find actual file
if [[ "$STORY_FILE" != /* ]]; then
  _dir="$(pwd)"
  _found=""
  while [ "$_dir" != "/" ]; do
    if [ -f "$_dir/$STORY_FILE" ]; then
      _found="$_dir/"
      break
    fi
    _dir=$(dirname "$_dir")
  done
  STORY_FILE="${_found:-$(pwd)/}${STORY_FILE}"
fi

if [ ! -f "$STORY_FILE" ]; then
  echo "Error: Story file not found: $STORY_FILE"
  exit 1
fi

# Derive project root from story file path
PROJECT_ROOT=$(echo "$STORY_FILE" | sed 's|/.craft/.*||')
if [ -d "${PROJECT_ROOT}/.craft" ]; then
  PROJECT_ROOT="${PROJECT_ROOT}/"
else
  PROJECT_ROOT=""
fi

# Get story name from filename
STORY_NAME=$(basename "$STORY_FILE" .md)

# Get cycle from story path or frontmatter
CYCLE_DIR=$(dirname "$(dirname "$STORY_FILE")")
if [ ! -d "$CYCLE_DIR" ] || [ "$(basename "$CYCLE_DIR")" = "backlog" ]; then
  # Story might be in backlog, check frontmatter
  cycle_name=$(grep "^cycle:" "$STORY_FILE" 2>/dev/null | sed 's/cycle: *//' | tr -d '\r')
  if [ -n "$cycle_name" ]; then
    CYCLE_DIR=$(find "${PROJECT_ROOT}.craft/cycles" -maxdepth 1 -type d -name "*${cycle_name}*" 2>/dev/null | head -1)
  fi
fi

if [ -z "$CYCLE_DIR" ] || [ ! -d "$CYCLE_DIR" ]; then
  echo "Error: Story must be in a cycle to start implementation"
  exit 1
fi

# Get chunks_total from story frontmatter
TOTAL_CHUNKS=$(grep "^chunks_total:" "$STORY_FILE" 2>/dev/null | sed 's/chunks_total: *//' | tr -d '\r')
TOTAL_CHUNKS="${TOTAL_CHUNKS:-0}"

# Validate required frontmatter fields before starting
# Stories in cycles must have cycle:, story_number:, and current_chunk:
MISSING=""
if ! grep -q "^cycle:" "$STORY_FILE"; then
  MISSING="${MISSING} cycle:"
fi
if ! grep -q "^story_number:" "$STORY_FILE"; then
  MISSING="${MISSING} story_number:"
fi
if ! grep -q "^current_chunk:" "$STORY_FILE"; then
  MISSING="${MISSING} current_chunk:"
fi
if [ -n "$MISSING" ]; then
  echo "Error: Story is missing required frontmatter fields:$MISSING"
  echo "  File: $STORY_FILE"
  echo "  This usually means move-story.sh failed to insert fields."
  echo "  Fix the story file manually or re-run move-story.sh."
  exit 1
fi

# The start snapshot: the working tree as it is before the story's work, so the
# build can tell the story's changes from what was already in the folder. It is
# taken BEFORE the active check below: a session that passes the check can then
# only record a snapshot from before any session started building, even when
# another session starts the story while this one is taking its snapshot.
# fix-checks.sh says why on stderr when it cannot take one.
if ! SNAP="$("$SCRIPT_DIR/fix-checks.sh" snapshot "${PROJECT_ROOT:-.}")" || [ -z "$SNAP" ]; then
  echo "Error: could not take the start snapshot of the project; the story was not started"
  exit 1
fi

# A story already active was started by a session that may still be building
# it. Starting it again would reset its chunk and replace its start snapshot,
# so the caller resumes it instead, where the write gate asks before taking it
# over. Nothing has moved yet.
if grep -q '^status: *active' "$STORY_FILE"; then
  echo "Error: story $STORY_NAME is already active: another session may be building it. Resume it instead of starting it."
  exit 1
fi

# One story builds at a time in a project: a second start would move the
# project's current-story pointer and the session's write gate off the build in
# progress, and its changes would be read as part of the other story's. A build
# that stopped (BUILD_STOPPED) has given up its place. Nothing has moved yet.
BUSY_FILE="$(building_elsewhere "${PROJECT_ROOT}.craft/cycles" "$STORY_FILE")"
if [ -n "$BUSY_FILE" ]; then
  BUSY_TITLE="$(read_field "$BUSY_FILE" title)"
  echo "Error: story $STORY_NAME was not started: \"${BUSY_TITLE:-$(basename "$BUSY_FILE" .md)}\" is being built, and one story builds at a time. Start it when that build finishes or stops."
  exit 1
fi

# A session id the gate cannot use stops the start here, before any state moves.
"$SCRIPT_DIR/write-gate.sh" --root "${PROJECT_ROOT:-.}" preflight >/dev/null

# Record the start snapshot in the story's event log, then read it back: the
# story starts only once its start snapshot is there. append-event.sh never
# fails its caller, so the read-back is the check.
EVENTS_DIR="$CYCLE_DIR/.events"
"$SCRIPT_DIR/append-event.sh" "$EVENTS_DIR" story_snapshot "$STORY_NAME" snapshot="$SNAP" || true
if ! tail -n 1 "$EVENTS_DIR/$STORY_NAME.jsonl" 2>/dev/null | grep -qF "\"snapshot\":\"$SNAP\""; then
  echo "Error: the start snapshot did not reach $EVENTS_DIR/$STORY_NAME.jsonl; the story was not started"
  exit 1
fi

# Update story status to active
"$SCRIPT_DIR/update-story-status.sh" "$STORY_FILE" active

# Update global state
"$SCRIPT_DIR/update-global-state.sh" CURRENT_STORY "$STORY_NAME" "$PROJECT_ROOT"
"$SCRIPT_DIR/update-global-state.sh" LAST_ACTIVITY "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PROJECT_ROOT"

# Update cycle state
"$SCRIPT_DIR/update-cycle-state.sh" "$CYCLE_DIR" CURRENT_STORY "$STORY_NAME"
"$SCRIPT_DIR/update-cycle-state.sh" "$CYCLE_DIR" CURRENT_CHUNK "1"
"$SCRIPT_DIR/update-cycle-state.sh" "$CYCLE_DIR" TOTAL_CHUNKS "$TOTAL_CHUNKS"

# Last state change: an earlier failure exits under set -e before this, so a
# failed start leaves no gate file and a gate the session held stays as it was.
"$SCRIPT_DIR/write-gate.sh" --root "${PROJECT_ROOT:-.}" open story "$STORY_FILE" >/dev/null

# Emit event
"$SCRIPT_DIR/append-event.sh" "$EVENTS_DIR" "story_started" "$STORY_NAME" chunk_total="$TOTAL_CHUNKS" || true

# Refresh the dashboard graph data. Silenced so callers still read this
# script's own final line; guarded so a missing wrapper never fails a flow.
bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

echo "Story started: $STORY_NAME (chunks: $TOTAL_CHUNKS)"

#!/bin/bash
# start-story.sh — Transition: Begin implementing a story
# Usage: start-story.sh <story-file>
#
# Updates:
# - Story: status = active (its own chunks_complete says where the build is)
# - Global: LAST_ACTIVITY
# - This session's write gate names the story: that is how this session, and
#   only this one, knows which story it builds
# - Event log: the start snapshot (a story_snapshot event), then story_started
#
# In this order, and any failure exits 1 before the status moves, with nothing
# changed: take the start snapshot (fix-checks.sh snapshot; needs git), take the
# story lock, refuse a story whose status is already active ("already active":
# resume it instead), check the gate can open, append the start snapshot to the
# story's event log and read it back. Only then does the story become active.
# The lock is held until the gate is open and story_started is written, so of
# two sessions starting one story at once, one starts it and the other finds it
# active, with no snapshot, event or gate of its own.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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
CHUNKS_TOTAL=$(grep "^chunks_total:" "$STORY_FILE" 2>/dev/null | sed 's/chunks_total: *//' | tr -d '\r')
CHUNKS_TOTAL="${CHUNKS_TOTAL:-0}"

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

# The story lock (story-lock.sh), shared with complete-story.sh and a takeover,
# makes the active check and the start below one step. A session that finds it
# held waits a few seconds for the start in progress, then checks the story as
# that start left it. A lock left by a crashed start does not count.
# shellcheck source=story-lock.sh
source "$SCRIPT_DIR/story-lock.sh"
START_LOCK=""
if [ -n "$PROJECT_ROOT" ]; then
  _lock="${PROJECT_ROOT}.craft/.commit-lock.${STORY_NAME}"
  _tries=0
  while :; do
    _rc=0; lock_try "$_lock" || _rc=$?
    case "$_rc" in
      0) START_LOCK="$_lock"; trap 'lock_release "$START_LOCK"' EXIT; break ;;
      2) echo "Error: could not take the story's lock ($_lock); the story was not started"; exit 1 ;;
      1) sleep 0.5 ;;
    esac
    _tries=$((_tries + 1))
    if [ "$_tries" -ge 10 ]; then
      echo "Error: another session is starting, committing or taking over story $STORY_NAME right now; the story was not started. Try again in a moment."
      exit 1
    fi
  done
fi

# A story already active was started by a session that may still be building
# it. Starting it again would reset its chunk and replace its start snapshot,
# so the caller resumes it instead, where the write gate asks before taking it
# over. Nothing has moved yet.
if grep -q '^status: *active' "$STORY_FILE"; then
  echo "Error: story $STORY_NAME is already active: another session may be building it. Resume it instead of starting it."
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

# Update story status to active. The dashboard refresh waits until the lock is
# released (below), so a second start never waits on it.
"$SCRIPT_DIR/update-story-status.sh" --no-dashboard "$STORY_FILE" active

"$SCRIPT_DIR/update-global-state.sh" LAST_ACTIVITY "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PROJECT_ROOT"

# Last state change: an earlier failure exits under set -e before this, so a
# failed start leaves no gate file and a gate the session held stays as it was.
"$SCRIPT_DIR/write-gate.sh" --root "${PROJECT_ROOT:-.}" open story "$STORY_FILE" >/dev/null

# Emit event
"$SCRIPT_DIR/append-event.sh" "$EVENTS_DIR" "story_started" "$STORY_NAME" chunk_total="$CHUNKS_TOTAL" || true

# The start is whole: the next session to look finds the story active.
lock_release "$START_LOCK"

# Refresh the dashboard graph data. Silenced so callers still read this
# script's own final line; guarded so a missing wrapper never fails a flow.
bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

echo "Story started: $STORY_NAME (chunks: $CHUNKS_TOTAL)"

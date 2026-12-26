#!/bin/bash
# start-story.sh — Transition: Begin implementing a story
# Usage: start-story.sh <story-file>
#
# Updates:
# - Story: status = active (its own chunks_complete says where the build is)
# - Story: worktree = <git's name for the worktree>, when its project is in a
#   linked worktree and its .craft is a link; story-root.sh reads it back, so
#   every later build runs there
# - This session's write gate names the story: that is how this session, and
#   only this one, knows which story it builds. The gate opens in the project the
#   terminal is in (the story's, when the terminal is in none), and a project
#   never set up gets the .global-state file that turns its gate on
# - Event log: the start snapshot (a story_snapshot event), then story_started,
#   in the story's build folder (story-cycle.sh): its cycle's, or the backlog's
#   for a backlog story, which is built where it is
# - Cycle: a story in a cycle that is not active yet marks it active
#   (start-cycle.sh --for-story), after the lock is released
#
# In this order, and any failure exits 1 before the status moves, with nothing
# changed: take the start snapshot (fix-checks.sh snapshot; needs git), take the
# story lock, refuse a story whose status is already active ("already active":
# resume it instead), check the gate can open, append the start snapshot to the
# story's event log and read it back, and write the worktree line when one is
# due. Only then does the story become active.
# The lock is held until the gate is open and story_started is written, so of
# two sessions starting one story at once, one starts it and the other finds it
# active, with no snapshot, event or gate of its own.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

STORY_FILE="$1"

if [ -z "$STORY_FILE" ]; then
  echo "Usage: start-story.sh <story-file>"
  echo "       start-story.sh .craft/cycles/1-auth/stories/1-login-form.md"
  echo "       start-story.sh .craft/backlog/login-form.md"
  exit 1
fi

# A relative path is this terminal's project's story (story-root.sh, the one rule
# for that): never a story found by climbing past the project.
if [[ "$STORY_FILE" != /* ]]; then
  _where=$(bash "$SCRIPT_DIR/story-root.sh" "$STORY_FILE") || { printf '%s\n' "$_where"; exit 1; }
  STORY_FILE="${_where%%$'\n'*}"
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

# The story's own cycle and build folder, from its path. A backlog story is in
# no cycle and is built where it is, its records in the backlog folder. A story
# in neither is refused here, before anything moves.
# shellcheck source=story-cycle.sh
source "$SCRIPT_DIR/story-cycle.sh"
# shellcheck source=read-key.sh
source "$SCRIPT_DIR/read-key.sh"
CYCLE_DIR=$(story_cycle_dir "$STORY_FILE")
BUILD_DIR=$(story_build_dir "$STORY_FILE")

if [ -z "$BUILD_DIR" ] || [ ! -d "$BUILD_DIR" ]; then
  echo "Error: Story must be in a cycle or the backlog to start implementation"
  exit 1
fi

# Get chunks_total from story frontmatter
CHUNKS_TOTAL=$(grep "^chunks_total:" "$STORY_FILE" 2>/dev/null | sed 's/chunks_total: *//' | tr -d '\r')
CHUNKS_TOTAL="${CHUNKS_TOTAL:-0}"

# Validate required frontmatter fields before starting
# Every story needs current_chunk:; a story in a cycle also needs cycle: and
# story_number:, which a backlog story does not carry.
MISSING=""
if [ -n "$CYCLE_DIR" ] && ! grep -q "^cycle:" "$STORY_FILE"; then
  MISSING="${MISSING} cycle:"
fi
if [ -n "$CYCLE_DIR" ] && ! grep -q "^story_number:" "$STORY_FILE"; then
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
# so the caller resumes it instead, whose gate claim stops when another session
# holds it. Nothing has moved yet.
if grep -q '^status: *active' "$STORY_FILE"; then
  echo "Error: story $STORY_NAME is already active: another session may be building it. Resume it instead of starting it."
  exit 1
fi

# The gate opens in the terminal's project; with none found, in the story's.
GATE_ROOT=$( unset PROJECT_ROOT; source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1 && printf '%s' "${PROJECT_ROOT%/}" ) || GATE_ROOT=""
GATE_ROOT="${GATE_ROOT:-${PROJECT_ROOT%/}}"

# A project never set up gets the file that turns its write gate on, before the
# preflight so the preflight checks it like any other. A start that does not
# finish takes the file away again.
MADE_STATE=""
if [ -n "$GATE_ROOT" ] && [ -d "$GATE_ROOT/.craft" ] && [ ! -f "$GATE_ROOT/.craft/.global-state" ] && [ ! -f "$GATE_ROOT/.craft/project.md" ]; then
  MADE_STATE="$GATE_ROOT/.craft/.global-state"
  printf '# Craft Global State\n' > "$MADE_STATE"
  trap '[ -z "$MADE_STATE" ] || rm -f "$MADE_STATE"; [ -z "$START_LOCK" ] || lock_release "$START_LOCK"' EXIT
fi

# A session id the gate cannot use stops the start here, before any state moves.
"$SCRIPT_DIR/write-gate.sh" --root "${GATE_ROOT:-.}" preflight >/dev/null

# Record the start snapshot in the story's event log, then read it back: the
# story starts only once its start snapshot is there. append-event.sh never
# fails its caller, so the read-back is the check.
EVENTS_DIR="$BUILD_DIR/.events"
"$SCRIPT_DIR/append-event.sh" "$EVENTS_DIR" story_snapshot "$STORY_NAME" snapshot="$SNAP" || true
if ! tail -n 1 "$EVENTS_DIR/$STORY_NAME.jsonl" 2>/dev/null | grep -qF "\"snapshot\":\"$SNAP\""; then
  echo "Error: the start snapshot did not reach $EVENTS_DIR/$STORY_NAME.jsonl; the story was not started"
  exit 1
fi

# A story started in a linked worktree that shares another folder's .craft says
# which, so a resume from that folder builds here and not there. A worktree with
# its own real .craft holds its own story file, which no other folder reads.
# Written after the last refusal, and before the status moves: a story active
# without the line would resume in the wrong folder.
if [ -n "$PROJECT_ROOT" ] && [ -L "${PROJECT_ROOT}.craft" ]; then
  if ! _gitdir=$(git -C "$PROJECT_ROOT" rev-parse --absolute-git-dir) \
     || ! _common=$(git -C "$PROJECT_ROOT" rev-parse --git-common-dir); then
    echo "Error: git could not say whether the project is in a worktree; the story was not started"
    exit 1
  fi
  case "$_common" in /* | [A-Za-z]:/*) ;; *) _common="${PROJECT_ROOT}$_common" ;; esac
  # Only a linked worktree's git folder sits in <common git dir>/worktrees.
  if [ "${_gitdir%/*}" -ef "$_common/worktrees" ]; then
    # shellcheck source=story-field.sh
    source "$SCRIPT_DIR/story-field.sh"
    if ! story_field "$STORY_FILE" worktree "${_gitdir##*/}"; then
      echo "Error: the story's worktree could not be written in it; the story was not started"
      exit 1
    fi
  fi
fi

# Update story status to active. The dashboard refresh waits until the lock is
# released (below), so a second start never waits on it.
"$SCRIPT_DIR/update-story-status.sh" --no-dashboard "$STORY_FILE" active

# Last state change: an earlier failure exits under set -e before this, so a
# failed start leaves no gate file and a gate the session held stays as it was.
"$SCRIPT_DIR/write-gate.sh" --root "${GATE_ROOT:-.}" open story "$STORY_FILE" >/dev/null
MADE_STATE=""

# Emit event
"$SCRIPT_DIR/append-event.sh" "$EVENTS_DIR" "story_started" "$STORY_NAME" chunk_total="$CHUNKS_TOTAL" || true

# The start is whole: the next session to look finds the story active.
lock_release "$START_LOCK"

# A story built in a cycle that is not active yet makes it active: its own
# cycle.yaml says so. After the lock, so a second start never waits on it; its
# dashboard refresh is the one below.
if [ -n "$CYCLE_DIR" ] && [ -f "$CYCLE_DIR/cycle.yaml" ] \
  && [ "$(read_field "$CYCLE_DIR/cycle.yaml" status 2>/dev/null)" != "active" ]; then
  "$SCRIPT_DIR/start-cycle.sh" --for-story "$(cd "$CYCLE_DIR" && pwd)" >/dev/null 2>&1 || echo "Warning: the story started, but its cycle could not be marked active" >&2
fi

# Refresh the dashboard graph data. Silenced so callers still read this
# script's own final line; guarded so a missing wrapper never fails a flow.
bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

echo "Story started: $STORY_NAME (chunks: $CHUNKS_TOTAL)"

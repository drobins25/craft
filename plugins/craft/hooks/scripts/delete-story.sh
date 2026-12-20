#!/bin/bash
# Delete-story: Remove a story file and clean up state references
# Usage: delete-story.sh <story-file>
#
# This session's write gate gives the story up first. Story counts are derived
# from directory scan, so no shared state names the story.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

STORY_FILE="$1"

if [ -z "$STORY_FILE" ]; then
  echo "Error: Story file required"
  echo "Usage: delete-story.sh <story-file>"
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

# Get story name for confirmation message
story_name=$(basename "$STORY_FILE" .md)

# Derive project root from story file path
PROJECT_ROOT=$(echo "$STORY_FILE" | sed 's|/.craft/.*||')
if [ -d "${PROJECT_ROOT}/.craft" ]; then
  PROJECT_ROOT="${PROJECT_ROOT}/"
else
  PROJECT_ROOT=""
fi

# A story another session holds is being built there: deleting it cuts that build
# off at its next step. Say who holds it and delete nothing. This session's own
# story is not refused. This runs before the gate close below.
if ! "$SCRIPT_DIR/story-held.sh" "$STORY_FILE"; then
  exit 1
fi

# Give up this session's hold on the story before its file goes; a holder the
# story replaced gets the gate back.
"$SCRIPT_DIR/write-gate.sh" --root "${PROJECT_ROOT:-.}" close story "$STORY_FILE" >/dev/null || true

# Delete the file
rm "$STORY_FILE"

# Refresh the dashboard graph data so the removed record leaves the graph.
# Silenced so callers still read this script's own final line; guarded so a
# missing wrapper never fails a flow.
bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

echo "Story deleted: $story_name"

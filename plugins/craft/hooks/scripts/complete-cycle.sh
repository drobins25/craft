#!/bin/bash
# complete-cycle.sh — Transition: Mark a cycle as complete
# Usage: complete-cycle.sh <cycle-dir>
#
# Updates the cycle: its cycle.yaml says complete.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/read-key.sh"

CYCLE_DIR="${1:-}"

if [ -z "$CYCLE_DIR" ] || [ ! -d "$CYCLE_DIR" ]; then
  echo "Error: name the cycle to complete"
  exit 1
fi

# The project, from the cycle's path
PROJECT_ROOT=$(echo "$CYCLE_DIR" | sed 's|/.craft/.*||')
if [ -d "${PROJECT_ROOT}/.craft" ]; then
  PROJECT_ROOT="${PROJECT_ROOT}/"
else
  PROJECT_ROOT=""
fi

CYCLE_NAME=$(basename "$CYCLE_DIR")
DATE=$(date +%Y-%m-%d)

# The dashboard's project, from the cycle's absolute path: a relative dir has
# no leading /.craft/ to strip, yet still belongs to the project it sits in.
# A cycle that sits in no project gives an empty root, which builds nothing.
_DASH_ABS="$CYCLE_DIR"
if [[ "$_DASH_ABS" != /* ]]; then
  _DASH_ABS="$(pwd)/$_DASH_ABS"
fi
DASHBOARD_ROOT=$(echo "$_DASH_ABS" | sed 's|/.craft/.*||')
if [ ! -d "$DASHBOARD_ROOT/.craft" ]; then
  DASHBOARD_ROOT=""
fi

# A story another session holds is being built there, and completing its cycle
# sends it back to the backlog under that build. Say who holds it and change nothing.
for story_file in "$CYCLE_DIR/stories/"*.md; do
  [ -f "$story_file" ] || continue
  "$SCRIPT_DIR/story-held.sh" "$story_file" || exit 1
done

# Update cycle.yaml
if [ -f "$CYCLE_DIR/cycle.yaml" ]; then
  sed -i.bak "s/^status:.*/status: complete/" "$CYCLE_DIR/cycle.yaml"
  sed -i.bak "s/^updated:.*/updated: $DATE/" "$CYCLE_DIR/cycle.yaml"
  rm -f "$CYCLE_DIR/cycle.yaml.bak"
fi

# Emit event
stories_complete=$(ls "$CYCLE_DIR/stories/"*.md 2>/dev/null | xargs grep -l "^status: complete" 2>/dev/null | wc -l | tr -d ' ')
EVENTS_DIR="$CYCLE_DIR/.events"
"$SCRIPT_DIR/append-event.sh" "$EVENTS_DIR" "cycle_completed" "_cycle" name="$CYCLE_NAME" stories_complete="$stories_complete" || true

# TEMPORARY - REMOVE ON 2027-03-14 (with the "TEMPORARY legacy checkpoint files"
# lines in complete-story.sh). Craft 3.1.0 and earlier wrote these per-chunk YAML
# checkpoints; a completed cycle clears any its stories left.
CHECKPOINT_DIR="${PROJECT_ROOT}.craft/checkpoints"
if [ -d "$CHECKPOINT_DIR" ]; then
  # Get story names from this cycle
  for story_file in "$CYCLE_DIR/stories/"*.md; do
    story_name=$(basename "$story_file" .md)
    # Remove checkpoint YAMLs matching this story (pattern: story-name-chunk-N.yaml)
    rm -f "$CHECKPOINT_DIR/${story_name}-chunk-"*.yaml 2>/dev/null
  done
  # Remove dir if now empty
  rmdir "$CHECKPOINT_DIR" 2>/dev/null || true
fi
# END TEMPORARY legacy checkpoint files

# Refresh the dashboard graph data. Silenced so callers still read this
# script's own final line; guarded so a missing wrapper never fails a flow.
bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$DASHBOARD_ROOT" >/dev/null 2>&1 || true

# Display human-readable title
cycle_title=""
if [ -f "$CYCLE_DIR/cycle.yaml" ]; then
  cycle_title=$(read_field "$CYCLE_DIR/cycle.yaml" title)
fi
echo "Cycle completed: ${cycle_title:-$CYCLE_NAME}"

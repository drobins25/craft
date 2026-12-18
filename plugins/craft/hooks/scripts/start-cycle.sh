#!/bin/bash
# start-cycle.sh — Transition: Activate a cycle for implementation
# Usage: start-cycle.sh [--for-story] <cycle-dir-or-name>
#
# Updates:
# - Global: ACTIVE_CYCLE set; PLANNING_CYCLE cleared when it names this cycle
#   (starting another cycle leaves the cycle being planned alone)
# - Cycle: CYCLE_STATUS = active, and cycle.yaml status: active
#
# --for-story: start-story.sh starting a story in a cycle that is not active
# yet. The cycle is marked active (its .state and cycle.yaml, PLANNING_CYCLE
# cleared when it names this cycle, the cycle_started event), but it does not
# become the shared active cycle, because a build never changes which cycle the
# user is working in, and the dashboard is not refreshed: start-story refreshes
# it once, after its own changes.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/read-key.sh"

FOR_STORY=0
if [ "${1:-}" = "--for-story" ]; then
  FOR_STORY=1
  shift
fi

CYCLE_INPUT="${1:-}"
PROJECT_ROOT=""

if [ -z "$CYCLE_INPUT" ]; then
  echo "Usage: start-cycle.sh <cycle-dir-or-name>"
  echo "       start-cycle.sh .craft/cycles/1-auth"
  echo "       start-cycle.sh 1-auth"
  exit 1
fi

# Find cycle directory and derive PROJECT_ROOT
if [ -d "$CYCLE_INPUT" ]; then
  CYCLE_DIR="$CYCLE_INPUT"
  # Derive PROJECT_ROOT from cycle dir
  PROJECT_ROOT=$(echo "$CYCLE_DIR" | sed 's|/.craft/.*||')
  if [ -d "${PROJECT_ROOT}/.craft" ]; then
    PROJECT_ROOT="${PROJECT_ROOT}/"
  else
    PROJECT_ROOT=""
  fi
else
  # Name-based lookup uses cwd
  CYCLE_DIR=$(find "${PROJECT_ROOT}.craft/cycles" -maxdepth 1 -type d -name "*${CYCLE_INPUT}*" 2>/dev/null | head -1)
fi

if [ -z "$CYCLE_DIR" ] || [ ! -d "$CYCLE_DIR" ]; then
  echo "Error: Cycle not found: $CYCLE_INPUT"
  exit 1
fi

CYCLE_NAME=$(basename "$CYCLE_DIR")

# The dashboard's project, from the cycle's absolute path: a relative dir or a
# by-name lookup (both resolve against the current folder) has no leading
# /.craft/ to strip, yet still belongs to the project it sits in. A cycle that
# sits in no project gives an empty root, which builds nothing.
_DASH_ABS="$CYCLE_DIR"
if [[ "$_DASH_ABS" != /* ]]; then
  _DASH_ABS="$(pwd)/$_DASH_ABS"
fi
DASHBOARD_ROOT=$(echo "$_DASH_ABS" | sed 's|/.craft/.*||')
if [ ! -d "$DASHBOARD_ROOT/.craft" ]; then
  DASHBOARD_ROOT=""
fi

# Update global state
[ "$FOR_STORY" = 1 ] || "$SCRIPT_DIR/update-global-state.sh" ACTIVE_CYCLE "$CYCLE_NAME" "$PROJECT_ROOT"
_planning=$(grep -m1 '^PLANNING_CYCLE=' "${PROJECT_ROOT}.craft/.global-state" 2>/dev/null || true)
_planning="${_planning#PLANNING_CYCLE=}"
_planning="${_planning%$'\r'}"
_planning="${_planning//\"/}"
if [ "$_planning" = "$CYCLE_NAME" ]; then
  "$SCRIPT_DIR/update-global-state.sh" PLANNING_CYCLE "" "$PROJECT_ROOT"
fi
"$SCRIPT_DIR/update-global-state.sh" LAST_ACTIVITY "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PROJECT_ROOT"

# Update cycle state
"$SCRIPT_DIR/update-cycle-state.sh" "$CYCLE_DIR" CYCLE_STATUS "active"

# Also update cycle.yaml status if it exists
if [ -f "$CYCLE_DIR/cycle.yaml" ]; then
  sed -i.bak "s/^status:.*/status: active/" "$CYCLE_DIR/cycle.yaml"
  sed -i.bak "s/^updated:.*/updated: $(date +%Y-%m-%d)/" "$CYCLE_DIR/cycle.yaml"
  rm -f "$CYCLE_DIR/cycle.yaml.bak"
fi

# Emit event
EVENTS_DIR="$CYCLE_DIR/.events"
"$SCRIPT_DIR/append-event.sh" "$EVENTS_DIR" "cycle_started" "_cycle" name="$CYCLE_NAME" || true

# Refresh the dashboard graph data. Silenced so callers still read this
# script's own final line; guarded so a missing wrapper never fails a flow.
[ "$FOR_STORY" = 1 ] || bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$DASHBOARD_ROOT" >/dev/null 2>&1 || true

# Display human-readable title
cycle_title=""
if [ -f "$CYCLE_DIR/cycle.yaml" ]; then
  cycle_title=$(read_field "$CYCLE_DIR/cycle.yaml" title)
fi
echo "Cycle started: ${cycle_title:-$CYCLE_NAME}"

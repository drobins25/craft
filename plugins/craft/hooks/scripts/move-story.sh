#!/bin/bash
# Move-story: Move a story between backlog and cycle
# Usage: move-story.sh <story-file> <destination> [project-root]
# destination: "backlog", a cycle name like "auth" or "1-auth", or the path of a
#              cycle folder under .craft/cycles/ (taken exactly)
#
# Updates story frontmatter only. No cycle.yaml manipulation.
# Stories are discovered by directory scan, not stored in cycle.yaml.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

STORY_FILE="$1"
DESTINATION="$2"

if [ -z "$STORY_FILE" ] || [ -z "$DESTINATION" ]; then
  echo "Error: Story file and destination required"
  echo "Usage: move-story.sh <story-file> <destination>"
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
# Story file is in .craft/backlog/ or .craft/cycles/*/stories/
PROJECT_ROOT=$(echo "$STORY_FILE" | sed 's|/.craft/.*||')
if [ -d "${PROJECT_ROOT}/.craft" ]; then
  PROJECT_ROOT="${PROJECT_ROOT}/"
else
  # Fallback: assume current directory
  PROJECT_ROOT=""
fi

# Get story name from filename — strip ONLY the numeric prefix (e.g., "1-" or "10a-")
# The old regex [0-9]*[a-z]*- was too greedy: it ate "login-" from "login-form"
# because [a-z]* matched "login" then - matched "-". Now we only strip digits
# optionally followed by a single letter, then a hyphen.
story_name=$(basename "$STORY_FILE" .md | sed 's/^[0-9][0-9]*[a-z]\{0,1\}-//')
DATE=$(date +%Y-%m-%d)

# A story another session holds is being built there, and a build names its story
# by path: a move renames it and cuts that build off at its next step. Only the
# user's yes hands it over, so say who holds it and move nothing.
if ! "$SCRIPT_DIR/story-held.sh" "$STORY_FILE"; then
  exit 1
fi

if [ "$DESTINATION" = "backlog" ]; then
  # === MOVE TO BACKLOG ===

  new_file="${PROJECT_ROOT}.craft/backlog/${story_name}.md"

  # Remove cycle and story_number fields from frontmatter
  sed -i.bak '/^cycle:/d' "$STORY_FILE"
  sed -i.bak '/^story_number:/d' "$STORY_FILE"
  sed -i.bak "s/^updated:.*/updated: $DATE/" "$STORY_FILE"
  rm -f "$STORY_FILE.bak"

  # Move file
  mv "$STORY_FILE" "$new_file"

  # Set status to backlog
  "$SCRIPT_DIR/update-story-status.sh" "$new_file" backlog

  # Refresh the dashboard graph data. Silenced so callers still read this
  # script's own final line; guarded so a missing wrapper never fails a flow.
  bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

  echo "$new_file"

else
  # === MOVE TO CYCLE ===

  # A backlog story is built where it is: its write gate and its event log in
  # .craft/backlog/.events name this file. A move renames it, so a backlog story
  # being built stays put until its build finishes or stops.
  if [ "$(basename "$(dirname "$STORY_FILE")")" = "backlog" ] \
     && [ "$(grep -m1 '^status:' "$STORY_FILE" | sed 's/^status: *//' | tr -d '\r')" = "active" ]; then
    echo "Error: $(basename "$STORY_FILE" .md) is being built in the backlog: finish or stop building it first"
    exit 1
  fi

  # A cycle folder given as a path is taken exactly; a name is matched as before.
  if [ -d "$DESTINATION" ] && [ "$(dirname "${DESTINATION%/}")" -ef "${PROJECT_ROOT}.craft/cycles" ]; then
    cycle_dir="${DESTINATION%/}"
  else
    cycle_dir=$(find "${PROJECT_ROOT}.craft/cycles" -maxdepth 1 -type d -name "*$DESTINATION*" 2>/dev/null | head -1)
  fi

  if [ -z "$cycle_dir" ] || [ ! -d "$cycle_dir" ]; then
    echo "Error: Cycle not found: $DESTINATION"
    exit 1
  fi

  # Ensure stories directory exists
  mkdir -p "$cycle_dir/stories"

  # Next number = highest existing filename prefix + 1
  # (a file count breaks after any archived story leaves a gap: count < max, so count+1 collides)
  max=$(ls "$cycle_dir/stories/" 2>/dev/null | grep -o '^[0-9]*' | sed 's/^0*//' | sort -n | tail -1)
  story_num=$(( ${max:-0} + 1 ))
  new_file="$cycle_dir/stories/${story_num}-${story_name}.md"

  # Get cycle name from directory
  cycle_name=$(basename "$cycle_dir" | sed 's/^[0-9]*-//')

  # Insert cycle field — use closing --- as reliable anchor if status: not found
  if ! grep -q "^cycle:" "$STORY_FILE"; then
    if grep -q "^status:" "$STORY_FILE"; then
      awk -v val="$cycle_name" '/^status:/{print; print "cycle: " val; next}1' "$STORY_FILE" > "$STORY_FILE.tmp" && mv "$STORY_FILE.tmp" "$STORY_FILE"
    else
      # Fallback: insert before closing --- of frontmatter
      awk -v val="$cycle_name" 'NR>1 && /^---$/{print "cycle: " val} {print}' "$STORY_FILE" > "$STORY_FILE.tmp" && mv "$STORY_FILE.tmp" "$STORY_FILE"
    fi
  else
    sed -i.bak "s/^cycle:.*/cycle: $cycle_name/" "$STORY_FILE"
    rm -f "$STORY_FILE.bak"
  fi

  # Insert story_number field — use closing --- as reliable anchor if cycle: not found
  if ! grep -q "^story_number:" "$STORY_FILE"; then
    if grep -q "^cycle:" "$STORY_FILE"; then
      awk -v val="$story_num" '/^cycle:/{print; print "story_number: " val; next}1' "$STORY_FILE" > "$STORY_FILE.tmp" && mv "$STORY_FILE.tmp" "$STORY_FILE"
    else
      # Fallback: insert before closing --- of frontmatter
      awk -v val="$story_num" 'NR>1 && /^---$/{print "story_number: " val} {print}' "$STORY_FILE" > "$STORY_FILE.tmp" && mv "$STORY_FILE.tmp" "$STORY_FILE"
    fi
  else
    sed -i.bak "s/^story_number:.*/story_number: $story_num/" "$STORY_FILE"
    rm -f "$STORY_FILE.bak"
  fi

  # A story whose chunks were approved (status ready, chunks_total 1 or more) keeps
  # ready, so assigning it to a cycle and building it needs no second planning pass.
  # Anything else, status: backlog included, needs planning in the cycle. Read from
  # the frontmatter block only, so a body line cannot decide it.
  NEW_STATUS=planning
  _front=$(awk '
    NR == 1 { l = $0; sub(/[ \t\r]+$/, "", l); if (l != "---") exit; next }
    { l = $0; sub(/\r$/, "", l); t = l; sub(/[ \t]+$/, "", t)
      if (t == "---") exit
      if (!hs && l ~ /^status:/) { hs = 1; s = l; sub(/^status:[ \t]*/, "", s); sub(/[ \t]+$/, "", s); print "S " s }
      else if (!hc && l ~ /^chunks_total:/) { hc = 1; c = l; sub(/^chunks_total:[ \t]*/, "", c); sub(/[ \t]+$/, "", c); print "C " c } }
  ' "$STORY_FILE" 2>/dev/null) || true
  if printf '%s\n' "$_front" | grep -qx 'S ready' \
     && printf '%s\n' "$_front" | grep -qE '^C [0-9]+$' \
     && ! printf '%s\n' "$_front" | grep -qE '^C 0+$'; then
    NEW_STATUS=ready
  fi

  # Update status and date BEFORE moving — ensures status is correct regardless of post-move script
  sed -i.bak "s/^status:.*/status: $NEW_STATUS/" "$STORY_FILE"
  sed -i.bak "s/^updated:.*/updated: $DATE/" "$STORY_FILE"
  rm -f "$STORY_FILE.bak"

  # Post-insertion validation — verify fields exist before moving
  if ! grep -q "^cycle:" "$STORY_FILE"; then
    echo "Error: Failed to insert cycle field into $STORY_FILE"
    exit 1
  fi
  if ! grep -q "^story_number:" "$STORY_FILE"; then
    echo "Error: Failed to insert story_number field into $STORY_FILE"
    exit 1
  fi

  # Move file
  mv "$STORY_FILE" "$new_file"

  # Set the status (planning needs plan-chunks before ready)
  "$SCRIPT_DIR/update-story-status.sh" "$new_file" "$NEW_STATUS"

  # Refresh the dashboard graph data. Silenced so callers still read this
  # script's own final line; guarded so a missing wrapper never fails a flow.
  bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

  echo "$new_file"
fi

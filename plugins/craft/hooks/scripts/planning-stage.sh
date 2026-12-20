#!/bin/bash
# Planning-stage: Write, rewrite or clear a story's planning_stage frontmatter field
# Usage: planning-stage.sh <story-file> <stage|clear>
# Stages: content-check, alignment-check, direction, planner, plan-check, triage
#
# The write is story-field.sh's: one line of the story's first frontmatter block,
# atomic, and no write at all when nothing changes. A file with no closed
# frontmatter block is refused with nothing changed.
#
# The last stdout line is parsed by the progress band:
#   Planning stage set to <stage>: <absolute-path>
#   Planning stage cleared: <absolute-path>

set -e

STORY_FILE="$1"
STAGE="$2"
USAGE="Usage: planning-stage.sh <story-file> <stage|clear>"

if [ -z "$STORY_FILE" ] || [ -z "$STAGE" ]; then
  echo "Error: Story file and stage required"
  echo "$USAGE"
  exit 1
fi

case "$STAGE" in
  content-check|alignment-check|direction|planner|plan-check|triage|clear) ;;
  *)
    echo "Error: Invalid stage '$STAGE'"
    echo "Valid stages: content-check, alignment-check, direction, planner, plan-check, triage, clear"
    exit 1
    ;;
esac

# Convert relative paths to absolute using PWD
if [[ "$STORY_FILE" != /* ]]; then
  STORY_FILE="$(pwd)/$STORY_FILE"
fi

# shellcheck source=story-field.sh
PS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$PS_DIR/story-field.sh"
if [ "$STAGE" = "clear" ]; then
  story_field "$STORY_FILE" planning_stage || exit 1
  echo "Planning stage cleared: $STORY_FILE"
else
  story_field "$STORY_FILE" planning_stage "$STAGE" || exit 1
  echo "Planning stage set to $STAGE: $STORY_FILE"
fi

#!/bin/bash
# Build-stopped: Set or clear a story's build_stopped frontmatter field
# Usage: build-stopped.sh <story-file> <set|clear>
#
# A build that stops while its session holds the story's gate sets the field
# (build_stopped: true); a resume clears it. Each story carries its own, so two
# stories stopped in one cycle each keep theirs.
#
# The write is story-field.sh's: one line of the story's first frontmatter block,
# atomic, and no write at all when nothing changes. A file with no closed
# frontmatter block is refused with nothing changed.
#
# The last stdout line:
#   Build stopped set: <absolute-path>
#   Build stopped cleared: <absolute-path>

set -e

STORY_FILE="$1"
ACTION="$2"
USAGE="Usage: build-stopped.sh <story-file> <set|clear>"

if [ -z "$STORY_FILE" ] || [ -z "$ACTION" ]; then
  echo "Error: Story file and set or clear required"
  echo "$USAGE"
  exit 1
fi

case "$ACTION" in
  set|clear) ;;
  *)
    echo "Error: Invalid action '$ACTION'"
    echo "$USAGE"
    exit 1
    ;;
esac

# Convert relative paths to absolute using PWD
if [[ "$STORY_FILE" != /* ]]; then
  STORY_FILE="$(pwd)/$STORY_FILE"
fi

# shellcheck source=story-field.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/story-field.sh"
if [ "$ACTION" = "clear" ]; then
  story_field "$STORY_FILE" build_stopped || exit 1
  echo "Build stopped cleared: $STORY_FILE"
else
  story_field "$STORY_FILE" build_stopped true || exit 1
  echo "Build stopped set: $STORY_FILE"
fi

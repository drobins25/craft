#!/bin/bash
# Build-stopped: Set or clear a story's build_stopped frontmatter field
# Usage: build-stopped.sh <story-file> <set|clear>
#
# A build that stops while its session holds the story's gate sets the field
# (build_stopped: true); a resume clears it. Each story carries its own, so two
# stories stopped in one cycle each keep theirs.
#
# Edits that one line in the story's first frontmatter block and nothing else: no
# updated: date, no state files, no dashboard refresh. The progress band in every
# terminal reads this field, so the write is atomic (temp file, then mv).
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

if [ ! -f "$STORY_FILE" ]; then
  echo "Error: Story file not found: $STORY_FILE"
  exit 1
fi

# A clear with no field in the first block has nothing to remove: leave the file as it is
if [ "$ACTION" = "clear" ] && ! awk 'NR == 1 { next } /^---[[:space:]]*$/ { exit } /^build_stopped:/ { f = 1; exit } END { exit !f }' "$STORY_FILE"; then
  echo "Build stopped cleared: $STORY_FILE"
  exit 0
fi

TMP_FILE="$(mktemp "$(dirname "$STORY_FILE")/.build-stopped.XXXXXX")"
trap 'rm -f "$TMP_FILE"' EXIT

# Two sweeps over the story: the first notes whether the field exists, the second
# rewrites. Both track the first frontmatter block only (line 1 opens it, the next
# --- closes it), so a build_stopped: line or a --- rule in the body is never touched.
# Set: replace an existing line, else insert after status:, else before the closing ---.
awk -v action="$ACTION" '
  BEGIN { hasfield = 0 }
  NR == FNR {
    if (FNR == 1) { inblock = 1; next }
    if (inblock && /^---[[:space:]]*$/) { inblock = 0; next }
    if (inblock && /^build_stopped:/) hasfield = 1
    next
  }
  FNR == 1 { inblock = 1; print; next }
  inblock && /^---[[:space:]]*$/ {
    if (action == "set" && !done) { print "build_stopped: true"; done = 1 }
    inblock = 0; print; next
  }
  inblock && /^build_stopped:/ {
    if (action == "set" && !done) { print "build_stopped: true"; done = 1 }
    next
  }
  { print }
  inblock && /^status:/ && !hasfield && action == "set" && !done { print "build_stopped: true"; done = 1 }
' "$STORY_FILE" "$STORY_FILE" > "$TMP_FILE"

# A set on a story that already carries the field must leave its bytes alone
if cmp -s "$TMP_FILE" "$STORY_FILE"; then
  rm -f "$TMP_FILE"
else
  chmod --reference="$STORY_FILE" "$TMP_FILE" 2>/dev/null || chmod "$(stat -c '%a' "$STORY_FILE" 2>/dev/null || stat -f '%Lp' "$STORY_FILE")" "$TMP_FILE"
  mv "$TMP_FILE" "$STORY_FILE"
fi

if [ "$ACTION" = "clear" ]; then
  echo "Build stopped cleared: $STORY_FILE"
else
  echo "Build stopped set: $STORY_FILE"
fi

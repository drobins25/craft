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
BS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$BS_DIR/story-field.sh"
# shellcheck source=story-cycle.sh
BS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$BS_DIR/story-cycle.sh"
if [ "$ACTION" = "clear" ]; then
  story_field "$STORY_FILE" build_stopped || exit 1
  # TEMPORARY - REMOVE ON 2027-03-14 (with session-start.sh's legacy build stopped
  # carry and tests/test-legacy-build-stopped-carry.sh).
  # Craft 3.0.0 and earlier kept the stop as a BUILD_STOPPED line in the cycle's
  # .state. A build resumed in a session moved to this version without a session
  # start still has that line, and the next session start would carry it back
  # onto the story mid-build. A clear drops the line when it names this story.
  # A story in no cycle has no cycle .state to carry from. A .state git tracks is
  # left as it is, as session-start.sh leaves it: complete-story.sh never commits
  # a .state, so a change would sit in the working tree for good.
  _cycle=$(story_cycle_dir "$STORY_FILE")
  if [ -n "$_cycle" ] && ! git -C "$_cycle" ls-files --error-unmatch -- .state >/dev/null 2>&1; then
    _state="$_cycle/.state"
    _stopped=$(sed -n 's/^BUILD_STOPPED="\{0,1\}\([^"]*\)"\{0,1\}[[:space:]]*$/\1/p' "$_state" 2>/dev/null | tail -1)
    if [ -n "$_stopped" ] && [ "$_stopped" = "$(basename "$STORY_FILE" .md)" ]; then
      _rc=0; grep -v '^BUILD_STOPPED=' "$_state" > "$_state.carry" || _rc=$?
      if [ "$_rc" -le 1 ]; then mv -f "$_state.carry" "$_state"; fi
      rm -f "$_state.carry"
    fi
  fi
  # END TEMPORARY legacy build stopped line
  echo "Build stopped cleared: $STORY_FILE"
else
  story_field "$STORY_FILE" build_stopped true || exit 1
  echo "Build stopped set: $STORY_FILE"
fi

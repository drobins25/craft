#!/bin/bash
# story-held.sh - Is a story held by another session? Read-only.
# Usage: story-held.sh <story-file>
#
# Asks the write gate (write-gate.sh check story) who holds the story. When another
# session does, prints the two lines every Craft flow says for a held story and
# exits 1:
#   Story [N], "[title]", is held by another session.
#   To take it over, run /craft:story-implement [title].
# [N] is the number the file name starts with; a file name with no number gives
# `"[title]" is held by another session.` instead. Any other answer (this session
# holds it, nobody does, the gate cannot answer) prints nothing and exits 0.
#
# Callers that rename or move a story call it first: a build names its story by
# path, so a move from another terminal cuts that build off at its next step.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=read-key.sh
source "$SCRIPT_DIR/read-key.sh"

STORY_FILE="${1:-}"
[ -n "$STORY_FILE" ] || exit 0

# A path given relative to the project (`.craft/cycles/...`) is found the way
# move-story.sh finds it: from this folder, then each folder above it.
if [[ "$STORY_FILE" != /* ]]; then
  _dir="$(pwd)"
  while [ "$_dir" != "/" ]; do
    if [ -f "$_dir/$STORY_FILE" ]; then
      STORY_FILE="$_dir/$STORY_FILE"
      break
    fi
    _dir=$(dirname "$_dir")
  done
fi
[ -f "$STORY_FILE" ] || exit 0

root=$(printf '%s' "$STORY_FILE" | sed 's|/.craft/.*||')
[ -d "$root/.craft" ] || exit 0

answer=$("$SCRIPT_DIR/write-gate.sh" --root "$root" check story "$STORY_FILE" 2>/dev/null) || exit 0
[ "$answer" = "other" ] || exit 0

title=$(read_field "$STORY_FILE" title)
base=$(basename "$STORY_FILE" .md)
num=$(printf '%s' "$base" | sed -n 's/^\([0-9][0-9]*\).*/\1/p')
if [ -n "$num" ]; then
  echo "Story $num, \"$title\", is held by another session."
else
  echo "\"$title\" is held by another session."
fi
echo "To take it over, run /craft:story-implement $title."
exit 1

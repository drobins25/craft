#!/bin/bash
# place-story.sh - Make a cycle named after a backlog story and move the story
# there, when the user picks "Create new cycle" (story-new's placement card,
# cycle-assign). It places nothing on its own: a backlog story is otherwise
# built where it is.
#
# Usage:
#   place-story.sh <story-file> --new
#
# The story must sit in the project's .craft/backlog/. The cycle is named after
# the story (its file name for the folder, its title for the cycle's title and
# goal) and is not started. A planned story stays ready through the
# move and any other becomes planning (move-story.sh). Prints
# `new <folder> | <title>`, then the story's new path as its last line.
# Any refusal, a missing --new included, prints one line starting "place-story:"
# and exits 1. A story being built (status: active) is refused before anything is
# made. When the move fails (move-story.sh refuses before it moves anything, or
# its move fails), the cycle just made is removed, while its stories/ is still
# empty.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=read-key.sh
source "$SCRIPT_DIR/read-key.sh"

refuse() { echo "place-story: $1"; exit 1; }

STORY_FILE="${1:-}"
TARGET="${2:-}"
[ -n "$STORY_FILE" ] && [ "$TARGET" = "--new" ] || refuse "usage: place-story.sh <story-file> --new"
[[ "$STORY_FILE" == /* ]] || STORY_FILE="$(pwd)/$STORY_FILE"
[ -f "$STORY_FILE" ] || refuse "no story file at $STORY_FILE"

ROOT=$(printf '%s' "$STORY_FILE" | sed 's|/\.craft/.*||')
[ -d "$ROOT/.craft" ] || refuse "$STORY_FILE is not in a Craft project"
CYCLES="$ROOT/.craft/cycles"

[ "$(cd "$(dirname "$STORY_FILE")" && pwd -P)" = "$(cd "$ROOT/.craft" && pwd -P)/backlog" ] \
  || refuse "$STORY_FILE is not in the backlog"

clean() { printf '%s' "${1//[[:cntrl:]]/}"; }

cycle_title() {
  local t
  t=$(read_field "$CYCLES/$1/cycle.yaml" title 2>/dev/null || true)
  clean "${t:-$1}"
}

story_name=$(basename "$STORY_FILE" .md)
# A backlog story being built stays where it is until its build finishes or stops
# (move-story.sh refuses it too, but only after a cycle would have been made).
[ "$(read_field "$STORY_FILE" status 2>/dev/null || true)" != "active" ] \
  || refuse "$story_name is being built in the backlog: finish or stop building it first"

# A cycle named after the story, then the move.
slug=$(basename "$STORY_FILE" .md | sed 's/^[0-9][0-9]*[a-z]\{0,1\}-//' | tr -c 'a-zA-Z0-9-\n' '-')
[ -n "$slug" ] || slug="story"
title=$(read_field "$STORY_FILE" title 2>/dev/null || true)
title=$(clean "${title:-$slug}")
values=$(mktemp) || refuse "could not write the new cycle's values"
printf 'title: %s\ngoal: %s\n' "$title" "$title" > "$values"
if ! cycle_dir=$("$SCRIPT_DIR/create-cycle.sh" --values "$values" "$slug" "" "" "$ROOT" 2>&1); then
  rm -f "$values"
  refuse "could not make a cycle: $(printf '%s' "$cycle_dir" | tail -1)"
fi
rm -f "$values"
cycle_dir=$(printf '%s\n' "$cycle_dir" | tail -1)
folder="${cycle_dir##*/}"
if ! moved=$("$SCRIPT_DIR/move-story.sh" "$STORY_FILE" "$CYCLES/$folder" 2>&1); then
  # The cycle was made for this story alone: while nothing moved into it, it goes.
  if [ -z "$(ls -A "$CYCLES/$folder/stories" 2>/dev/null)" ]; then
    case "$CYCLES/$folder" in */.craft/cycles/?*) rm -rf "$CYCLES/$folder" ;; esac
  fi
  refuse "could not move $story_name into $folder: $(printf '%s\n' "$moved" | tail -1)"
fi
printf 'new %s | %s\n' "$folder" "$(cycle_title "$folder")"
printf '%s\n' "$moved" | tail -1

#!/bin/bash
# place-story.sh - Put a planned backlog story into a cycle, so it can be built.
#
# Usage:
#   place-story.sh <story-file>                 which case applies (writes nothing)
#   place-story.sh <story-file> <cycle-folder>  move it into that open cycle
#   place-story.sh <story-file> --new           make a cycle for it and move it there
#
# The story must sit in the project's .craft/backlog/. A planned story stays
# ready through the move and any other becomes planning (move-story.sh); whether
# it can be built is the readiness script's call. A cycle is open when its
# cycle.yaml status is not complete; a closed cycle is never listed and never
# accepted, even when named.
#
# With no target, the first line says which case applies:
#   one <folder> | <title>      exactly one open cycle: use it
#   choose                      several: one line each follows,
#                               <folder> | <title> | <status> | <N> stories,
#                               the active cycle first, then the newest
#   none                        no open cycle: make one with --new
# A move prints the story's new path as its last line. --new names the cycle
# after the story (its file name for the folder, its title for the cycle's
# title and goal), prints `new <folder> | <title>` before the path, and does
# not make it the active cycle: the build does that.
# Any refusal prints one line starting "place-story:" and exits 1 with nothing
# changed.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=read-key.sh
source "$SCRIPT_DIR/read-key.sh"

refuse() { echo "place-story: $1"; exit 1; }

STORY_FILE="${1:-}"
TARGET="${2:-}"
[ -n "$STORY_FILE" ] || refuse "usage: place-story.sh <story-file> [<cycle-folder> | --new]"
[[ "$STORY_FILE" == /* ]] || STORY_FILE="$(pwd)/$STORY_FILE"
[ -f "$STORY_FILE" ] || refuse "no story file at $STORY_FILE"

ROOT=$(printf '%s' "$STORY_FILE" | sed 's|/\.craft/.*||')
[ -d "$ROOT/.craft" ] || refuse "$STORY_FILE is not in a Craft project"
CYCLES="$ROOT/.craft/cycles"

[ "$(cd "$(dirname "$STORY_FILE")" && pwd -P)" = "$(cd "$ROOT/.craft" && pwd -P)/backlog" ] \
  || refuse "$STORY_FILE is not in the backlog"

clean() { printf '%s' "${1//[[:cntrl:]]/}"; }

# open <folder>: the cycle folder exists and its cycle.yaml does not say complete.
is_open() {
  [ -d "$CYCLES/$1" ] || return 1
  [ "$(read_field "$CYCLES/$1/cycle.yaml" status)" != "complete" ]
}

# The open cycles, one folder name a line: the active one first, then the
# others newest (highest number) first, then those with no number.
open_cycles() {
  local active d name n
  active=$(grep -m1 '^ACTIVE_CYCLE=' "$ROOT/.craft/.global-state" 2>/dev/null || true)
  active="${active#ACTIVE_CYCLE=}"
  active="${active%$'\r'}"
  case "$active" in
    \"*\") active="${active#\"}"; active="${active%\"}" ;;
    "'"*"'") active="${active#\'}"; active="${active%\'}" ;;
  esac
  if [ -n "$active" ] && [[ "$active" != */* ]] && is_open "$active"; then
    printf '%s\n' "$active"
  fi
  for d in "$CYCLES"/*/; do
    [ -d "$d" ] || continue
    name="${d%/}"; name="${name##*/}"
    [ "$name" = "$active" ] && continue
    is_open "$name" || continue
    n="${name%%[!0-9]*}"
    printf '%s\t%s\n' "${n:-0}" "$name"
  done | LC_ALL=C sort -t "$(printf '\t')" -k1,1nr -k2,2 | cut -f2
}

cycle_title() {
  local t
  t=$(read_field "$CYCLES/$1/cycle.yaml" title 2>/dev/null || true)
  clean "${t:-$1}"
}

move_into() { # <cycle folder name>: move the story; the new path is the last line
  "$SCRIPT_DIR/move-story.sh" "$STORY_FILE" "$CYCLES/$1" | tail -1
}

case "$TARGET" in
  "")
    list=$(open_cycles)
    count=$(printf '%s' "$list" | grep -c . || true)
    if [ "$count" -eq 0 ]; then
      echo "none"
    elif [ "$count" -eq 1 ]; then
      printf 'one %s | %s\n' "$list" "$(cycle_title "$list")"
    else
      echo "choose"
      while IFS= read -r c; do
        status=$(read_field "$CYCLES/$c/cycle.yaml" status 2>/dev/null || true)
        stories=$(ls "$CYCLES/$c/stories/"*.md 2>/dev/null | wc -l | tr -d ' ')
        printf '%s | %s | %s | %s stories\n' "$c" "$(cycle_title "$c")" "$(clean "${status:-planning}")" "$stories"
      done <<< "$list"
    fi
    ;;
  --new)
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
    printf 'new %s | %s\n' "${cycle_dir##*/}" "$(cycle_title "${cycle_dir##*/}")"
    move_into "${cycle_dir##*/}"
    ;;
  *)
    case "$TARGET" in */*|.|..) refuse "$TARGET is not a cycle folder name" ;; esac
    [ -d "$CYCLES/$TARGET" ] || refuse "no cycle folder $TARGET"
    is_open "$TARGET" || refuse "$TARGET is complete; a story is never placed in a closed cycle"
    move_into "$TARGET"
    ;;
esac

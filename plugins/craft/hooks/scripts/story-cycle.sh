#!/bin/bash
# story-cycle.sh - The one shell answer to "which cycle is this story in, or none".
# Sourced; it defines story_cycle_dir and runs nothing on source.
#
# story_cycle_dir <story file>
#   Prints the folder of the cycle the story is in, or nothing when the story
#   is in no cycle (a backlog story, or any path outside the layout below).
#   Always exits 0, so `x=$(story_cycle_dir "$f")` is safe under `set -e`.
#
# A story is in a cycle when its own folder is named `stories` and the folder
# above its cycle folder is named `cycles`: the path ends
# cycles/<cycle>/stories/<file>. The answer is the folder two above the file,
# in the form the path was given: a relative path gives a relative answer, and
# nothing is resolved. A relative path's folder names are checked against the
# current folder.
#
# `.craft` is not part of the check: the write gate records a story by its
# resolved path, and a project whose .craft is a link to a folder with another
# name has no `.craft` in that path.
#
# Only dirname and basename are used, so it runs under start-story.sh's
# stripped PATH.

story_cycle_dir() { # <story file>
  local f="${1:-}" abs stories cycle
  [ -n "$f" ] || return 0
  case "$f" in
    /*) abs="$f" ;;
    *) abs="$PWD/$f" ;;
  esac
  stories=$(dirname "$abs")
  [ "$(basename "$stories")" = stories ] || return 0
  cycle=$(dirname "$stories")
  case "$(basename "$cycle")" in
    .|..|/) return 0 ;;
  esac
  [ "$(basename "$(dirname "$cycle")")" = cycles ] || return 0
  dirname "$(dirname "$f")"
}

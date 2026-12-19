#!/bin/bash
# story-cycle.sh - The one shell answer to "which cycle is this story in, or
# none", and to "where do this story's build records live".
# Sourced; it defines story_cycle_dir and story_build_dir (and the two path
# steps they use) and runs nothing on source.
#
# story_cycle_dir <story file>
#   Prints the folder of the cycle the story is in, or nothing when the story
#   is in no cycle (a backlog story, or any path outside the layout below).
#   Always exits 0, so `x=$(story_cycle_dir "$f")` is safe under `set -e`.
#
# story_build_dir <story file>
#   Prints the folder that holds the story's build records (.events, .failures,
#   .observations): its cycle folder, the same answer as
#   story_cycle_dir, for a story in a cycle; for a story whose own folder is
#   named `backlog`, that folder, because a backlog story is built where it is.
#   Nothing for any other path. Always exits 0.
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
# Pure bash string steps, no other program: it runs on every prompt through
# session-story.sh, and under start-story.sh's stripped PATH. The steps give
# what dirname and basename print, so the answer is the string the scripts
# computed with `dirname "$(dirname "$f")"` before they shared this file.

# _story_cycle_up <path>: sets _STORY_CYCLE_UP to the folder above <path> as
# dirname prints it: trailing slashes dropped first, "." for a path with no
# slash, "/" for the root, and the slashes before the last name dropped.
_story_cycle_up() {
  local p="$1"
  while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p="${p%/}"; done
  case "$p" in
    /) _STORY_CYCLE_UP=/; return 0 ;;
    */*) ;;
    *) _STORY_CYCLE_UP=.; return 0 ;;
  esac
  p="${p%/*}"
  while [ "${p%/}" != "$p" ]; do p="${p%/}"; done
  [ -n "$p" ] || p=/
  _STORY_CYCLE_UP="$p"
}

# _story_cycle_name <folder>: sets _STORY_CYCLE_NAME to its last name, as
# basename prints it for what _story_cycle_up gives (no trailing slash but "/").
_story_cycle_name() {
  case "$1" in
    /) _STORY_CYCLE_NAME=/ ;;
    *) _STORY_CYCLE_NAME="${1##*/}" ;;
  esac
}

# _story_cycle_set <story file>: sets _STORY_CYCLE_DIR to story_cycle_dir's
# answer, or to nothing, with no subshell.
_story_cycle_set() {
  local f="${1:-}" abs stories cycle
  _STORY_CYCLE_DIR=""
  [ -n "$f" ] || return 0
  case "$f" in
    /*) abs="$f" ;;
    *) abs="$PWD/$f" ;;
  esac
  _story_cycle_up "$abs"; stories="$_STORY_CYCLE_UP"
  _story_cycle_name "$stories"
  [ "$_STORY_CYCLE_NAME" = stories ] || return 0
  _story_cycle_up "$stories"; cycle="$_STORY_CYCLE_UP"
  _story_cycle_name "$cycle"
  case "$_STORY_CYCLE_NAME" in
    .|..|/) return 0 ;;
  esac
  _story_cycle_up "$cycle"
  _story_cycle_name "$_STORY_CYCLE_UP"
  [ "$_STORY_CYCLE_NAME" = cycles ] || return 0
  _story_cycle_up "$f"
  _story_cycle_up "$_STORY_CYCLE_UP"
  _STORY_CYCLE_DIR="$_STORY_CYCLE_UP"
}

story_cycle_dir() { # <story file>
  _story_cycle_set "${1:-}"
  [ -z "$_STORY_CYCLE_DIR" ] || printf '%s\n' "$_STORY_CYCLE_DIR"
  return 0
}

story_build_dir() { # <story file>
  local f="${1:-}" abs
  _story_cycle_set "$f"
  if [ -n "$_STORY_CYCLE_DIR" ]; then
    printf '%s\n' "$_STORY_CYCLE_DIR"
    return 0
  fi
  [ -n "$f" ] || return 0
  case "$f" in
    /*) abs="$f" ;;
    *) abs="$PWD/$f" ;;
  esac
  _story_cycle_up "$abs"
  _story_cycle_name "$_STORY_CYCLE_UP"
  [ "$_STORY_CYCLE_NAME" = backlog ] || return 0
  _story_cycle_up "$f"
  printf '%s\n' "$_STORY_CYCLE_UP"
}

# story_project_dir <story file>
#   Prints the project root of the story: the folder that holds the .craft the
#   story is in. In the form the path was given, nothing resolved. Nothing for a
#   path that is in no folder of stories and not in the backlog.
story_project_dir() { # <story file>
  local f="${1:-}" abs
  [ -n "$f" ] || return 0
  _story_cycle_set "$f"
  if [ -n "$_STORY_CYCLE_DIR" ]; then
    _story_cycle_up "$_STORY_CYCLE_DIR"
    _story_cycle_up "$_STORY_CYCLE_UP"
    _story_cycle_up "$_STORY_CYCLE_UP"
    printf '%s\n' "$_STORY_CYCLE_UP"
    return 0
  fi
  case "$f" in
    /*) abs="$f" ;;
    *) abs="$PWD/$f" ;;
  esac
  _story_cycle_up "$abs"
  _story_cycle_name "$_STORY_CYCLE_UP"
  [ "$_STORY_CYCLE_NAME" = backlog ] || return 0
  _story_cycle_up "$f"
  _story_cycle_up "$_STORY_CYCLE_UP"
  _story_cycle_up "$_STORY_CYCLE_UP"
  printf '%s\n' "$_STORY_CYCLE_UP"
}

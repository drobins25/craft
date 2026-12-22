#!/bin/bash
# find-workshop.sh — Find the workshop: resolve the active Craft project root.
# This is craft's "is there a workshop here?" oracle - resolution failing means
# the project is not onboarded, and callers may branch on that (cold paths).
# Usage: source this file, then use $PROJECT_ROOT
#
# Resolution order:
#   1. CRAFT_PROJECT_ROOT env var (set by session-start for a project its folder
#      resolved)
#   2. Walk up from PWD to a .craft/ with .global-state, else with project.md,
#      never past the top of the git repository PWD is in
#   3. With no set-up project found that way, the folder Claude is in, when its
#      .craft/ holds stories (a cycles/ or backlog/ folder): a project init never
#      set up. A .craft/ holding only what a capture before init writes
#      (notebook, annotations) is not a project yet. A set-up project above it in
#      the same repository wins, so a hand-made .craft/ in a sub-folder never
#      takes a folder out from under that project's write gate.
# The home folder, and every folder above it, is never a project: a .craft/
# there is a stray, whether or not the folder is in a git repository.
#
# Sets:
#   PROJECT_ROOT      — absolute path with trailing slash (e.g., /path/to/project/)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# A folder Craft may take as a project: anything but the home folder and the
# folders above it (compared resolved, so a symlinked path cannot slip past).
_fw_allowed() { # <folder>
  local p home
  p=$(cd "$1" 2>/dev/null && pwd -P) || return 1
  [ "$p" != "/" ] || return 1
  [ -n "${HOME:-}" ] && home=$(cd "$HOME" 2>/dev/null && pwd -P) || return 0
  [ "$p" != "$home" ] || return 1
  case "$home/" in "$p"/*) return 1 ;; esac
  return 0
}

# The project for the folder Claude is in: the nearest folder up with
# .craft/.global-state, else with .craft/project.md, climbing no further than the
# top of the git repository the folder is in; with none, that folder itself when
# its .craft/ holds stories. Prints it with a trailing slash, or returns 1.
_find_nearest_craft() {
  local start dir top="" marker
  start="$(pwd)"
  top=$(git rev-parse --show-toplevel 2>/dev/null) || top=""
  for marker in .global-state project.md; do
    dir="$start"
    while _fw_allowed "$dir"; do
      if [ -f "$dir/.craft/$marker" ]; then
        echo "$dir/"
        return 0
      fi
      [ -z "$top" ] || [ "$(cd "$dir" && pwd -P)" != "$top" ] || break
      dir=$(dirname "$dir")
    done
  done
  if { [ -d "$start/.craft/cycles" ] || [ -d "$start/.craft/backlog" ]; } && _fw_allowed "$start"; then
    echo "$start/"
    return 0
  fi
  return 1
}

# Which folder a project's craft files go in before /craft:init has set it up.
# Reads what the main resolution below leaves in PROJECT_ROOT, so call it after
# sourcing this file. Answer order: the set-up project when one resolved, else
# the git top level (never a subfolder), else the current folder.
#
# Callers that were handed a CRAFT_PROJECT_ROOT use that folder as given and do
# not call this: the main block drops a handed-in folder that has no .craft/
# yet, which would erase exactly the folder they were told to use.
#
# Prints the folder (no trailing slash) on stdout and sets, in the caller's
# shell, CRAFT_BEFORE_INIT_ROOT (the same folder) and CRAFT_BEFORE_INIT_FROM
# (project, git or folder) so a script can tell which step answered; a $(...)
# capture loses both. It assigns neither PROJECT_ROOT nor CRAFT_PROJECT_ROOT,
# and it never refuses, exits or creates anything. Always returns 0, with
# nothing on stderr.
# Usage: craft_before_init_root >/dev/null; folder="$CRAFT_BEFORE_INIT_ROOT"
craft_before_init_root() {
  local root="${PROJECT_ROOT:-}" from="project" top
  root="${root%/}"
  if [ -z "$root" ]; then
    if top=$(git rev-parse --show-toplevel 2>/dev/null) && [ -n "$top" ]; then
      root="$top"
      from="git"
    else
      root="$(pwd)"
      from="folder"
    fi
  fi
  CRAFT_BEFORE_INIT_ROOT="$root"
  CRAFT_BEFORE_INIT_FROM="$from"
  printf '%s\n' "$root"
  return 0
}

# Main resolution
if [ -z "${PROJECT_ROOT:-}" ]; then
  # 1. Check CRAFT_PROJECT_ROOT env var (set by session start)
  if [ -n "${CRAFT_PROJECT_ROOT:-}" ]; then
    local_root="${CRAFT_PROJECT_ROOT%/}/"
    if [ -d "${local_root}.craft" ]; then
      PROJECT_ROOT="$local_root"
    else
      # Env var points to invalid location — fall through
      unset CRAFT_PROJECT_ROOT
    fi
  fi

  # 2. Walk up from PWD
  if [ -z "${PROJECT_ROOT:-}" ]; then
    PROJECT_ROOT=$(_find_nearest_craft) || true
  fi

  # 3. Final fallback — error if nothing found
  if [ -z "${PROJECT_ROOT:-}" ]; then
    # Return silently instead of erroring — hooks should exit 0, not crash
    return 1 2>/dev/null || exit 1
  fi
fi

# Export for subshells
export PROJECT_ROOT

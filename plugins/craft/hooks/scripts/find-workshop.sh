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
#   4. If walk-up finds a monorepo top, this terminal's own pick
#      (.craft/.session/<id>/pinned-project)
#   5. With no pick, the top is reported as several projects (CRAFT_MULTI_PROJECT)
# The home folder, and every folder above it, is never a project: a .craft/
# there is a stray, whether or not the folder is in a git repository.
#
# Sets:
#   PROJECT_ROOT      — absolute path with trailing slash (e.g., /path/to/project/)
#   CRAFT_PROJECT_NAME — human-friendly name (empty if unknown)
#   CRAFT_MULTI_PROJECT — "true" if multiple projects detected and unresolved
#   CRAFT_PROJECT_PICKED — "true" when this terminal's own pick resolved it (not
#                          exported: a pick is read again on every call)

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

# Check if a directory is the git repo root (monorepo root)
_is_repo_root() {
  local dir="${1%/}"
  local repo_root
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  [ "$dir" = "$repo_root" ]
}

# Check if repo root has sub-projects with their own .craft/
_has_sub_projects() {
  local repo_root
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || return 1

  local count=0
  # Check registry first
  if [ -d "$repo_root/.craft/projects" ]; then
    for f in "$repo_root/.craft/projects"/*.md; do
      [ -f "$f" ] || continue
      local path
      path=$(sed -n '/^---$/,/^---$/p' "$f" 2>/dev/null | grep "^path:" | head -1 | sed 's/^path: *//' | tr -d '"' | tr -d "'")
      [ -z "$path" ] && continue
      [ -d "$repo_root/$path/.craft" ] && count=$((count + 1))
    done
  fi

  [ "$count" -gt 0 ]
}

# Capture scripts (bugs, notebook) call this after sourcing, only when no
# CRAFT_PROJECT_ROOT was given. A monorepo's top level is not a project: a
# record filed there - nothing resolved, or several projects and none picked -
# sits where no project's session ever lists it. In that case this prints one
# refusal line to stderr naming the projects found and returns 0, and the
# caller writes nothing. Returns 1 (go ahead) otherwise, including a top level
# that is itself a project.
#
# Cycle creation and planning (create-cycle.sh, planning-cycle.sh set) call it
# for every call, whatever project they were handed, and pass that folder as a
# second argument: the top itself goes ahead, and any other folder is refused
# with a line that names it.
# Usage: craft_refuse_monorepo_top "<what is being filed, e.g. a bug>" [<folder named>]
craft_refuse_monorepo_top() {
  local what="$1" named="${2:-}" top names why named_real top_real
  local fw_dir
  fw_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  top=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  if [ -n "${PROJECT_ROOT:-}" ]; then
    [ "${CRAFT_MULTI_PROJECT:-}" = "true" ] || return 1
    [ "$(cd "${PROJECT_ROOT%/}" 2>/dev/null && pwd -P)" = "$(cd "$top" && pwd -P)" ] || return 1
  fi
  names=$(bash "$fw_dir/discover-projects.sh" 2>/dev/null | cut -d'|' -f1 | paste -sd, - | sed 's/,/, /g')
  [ -n "$names" ] || return 1
  why=""
  case "$named" in
    ""|.) ;;
    *) named_real=$(cd "${named%/}" 2>/dev/null && pwd -P) || named_real="${named%/}"
       top_real=$(cd "$top" && pwd -P)
       # The top named outright is the caller's own choice of folder: go ahead.
       [ "$named_real" != "$top_real" ] || return 1
       why="this terminal has no project picked, so it changes nothing in ${named_real#"$top_real"/}" ;;
  esac
  if [ -n "$why" ]; then
    echo "nothing written: $top is a monorepo's top level, and $why. Projects found: $names. Pick one with /craft:project." >&2
    return 0
  fi
  echo "nothing written: $top is a monorepo's top level, and $what filed here would sit where no project's session lists it. Projects found: $names. Pick one with /craft:project, or set CRAFT_PROJECT_ROOT to the project's folder when a script or agent files it." >&2
  return 0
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
# capture loses both. It assigns none of PROJECT_ROOT, CRAFT_PROJECT_ROOT,
# CRAFT_PROJECT_NAME or CRAFT_MULTI_PROJECT, so callers still see the "several
# projects" flag, and it never refuses, exits or creates anything. Always
# returns 0, with nothing on stderr.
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
  CRAFT_PROJECT_PICKED=""

  # 1. Check CRAFT_PROJECT_ROOT env var (set by session start)
  if [ -n "${CRAFT_PROJECT_ROOT:-}" ]; then
    local_root="${CRAFT_PROJECT_ROOT%/}/"
    if [ -d "${local_root}.craft" ]; then
      PROJECT_ROOT="$local_root"
      CRAFT_PROJECT_NAME="${CRAFT_PROJECT_NAME:-}"
    else
      # Env var points to invalid location — fall through
      unset CRAFT_PROJECT_ROOT
    fi
  fi

  # 2. Walk up from PWD
  if [ -z "${PROJECT_ROOT:-}" ]; then
    nearest=$(_find_nearest_craft) || true

    if [ -n "$nearest" ]; then
      # Check: did we land on the monorepo root which has sub-projects?
      if _is_repo_root "${nearest%/}" && _has_sub_projects; then
        # This terminal's own pick: its session folder's pinned-project. A hook passes
        # the id it read on stdin as CRAFT_SESSION_ID; Claude's own calls have
        # CLAUDE_CODE_SESSION_ID. No pick: nothing is chosen for the user.
        _fw_sid="${CRAFT_SESSION_ID:-${CLAUDE_CODE_SESSION_ID:-}}"
        _pin_file=""
        case "$_fw_sid" in ''|*[!A-Za-z0-9_-]*) ;; *) [ "${#_fw_sid}" -le 128 ] && _pin_file="${nearest}.craft/.session/${_fw_sid}/pinned-project" ;; esac
        # Each line is trimmed at its ends only, so a folder with spaces in its
        # path still resolves.
        _pinned_root=""
        if [ -n "$_pin_file" ] && [ -f "$_pin_file" ]; then
          _pinned_root=$(head -1 "$_pin_file" 2>/dev/null)
          _pinned_root="${_pinned_root#"${_pinned_root%%[![:space:]]*}"}"
          _pinned_root="${_pinned_root%"${_pinned_root##*[![:space:]]}"}"
          _pinned_name=$(sed -n '2p' "$_pin_file" 2>/dev/null)
          _pinned_name="${_pinned_name#"${_pinned_name%%[![:space:]]*}"}"
          _pinned_name="${_pinned_name%"${_pinned_name##*[![:space:]]}"}"
        fi
        if [ -n "$_pinned_root" ] && [ -d "${_pinned_root%/}/.craft" ]; then
          PROJECT_ROOT="${_pinned_root%/}/"
          CRAFT_PROJECT_NAME="${_pinned_name:-}"
          CRAFT_PROJECT_PICKED="true"
        else
          PROJECT_ROOT="$nearest"
          CRAFT_MULTI_PROJECT="true"
        fi
      else
        # Found a non-root .craft/ — use it directly
        PROJECT_ROOT="$nearest"
      fi
    fi
  fi

  # 3. Final fallback — error if nothing found
  if [ -z "${PROJECT_ROOT:-}" ]; then
    # Return silently instead of erroring — hooks should exit 0, not crash
    return 1 2>/dev/null || exit 1
  fi
fi

# Export for subshells
export PROJECT_ROOT
export CRAFT_PROJECT_NAME
export CRAFT_MULTI_PROJECT

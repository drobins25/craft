#!/bin/bash
# find-workshop.sh — Find the workshop: resolve the active Craft project root.
# This is craft's "is there a workshop here?" oracle - resolution failing means
# the project is not onboarded, and callers may branch on that (cold paths).
# Usage: source this file, then use $PROJECT_ROOT
#
# Resolution order:
#   1. CRAFT_PROJECT_ROOT env var (set by session-start or /craft:project)
#   2. The folder Claude is in, when its .craft/ holds stories (a cycles/ or
#      backlog/ folder), set up by init or not. A .craft/ holding only what a
#      capture before init writes (notebook, annotations) is not a project yet.
#   3. Walk up from PWD to a .craft/ with .global-state, else with project.md,
#      never past the top of the git repository PWD is in
#   4. If walk-up finds monorepo root, check .craft/.pinned-project first
#   5. If no pin, check for sub-projects
# The home folder, and every folder above it, is never a project: a .craft/
# there is a stray, whether or not the folder is in a git repository.
#
# Sets:
#   PROJECT_ROOT      — absolute path with trailing slash (e.g., /path/to/project/)
#   CRAFT_PROJECT_NAME — human-friendly name (empty if unknown)
#   CRAFT_MULTI_PROJECT — "true" if multiple projects detected and unresolved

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

# The project for the folder Claude is in: that folder when its .craft/ holds
# stories; else the nearest folder up with .craft/.global-state, else with
# .craft/project.md, climbing no further than the top of the git repository the
# folder is in. Prints it with a trailing slash, or returns 1.
_find_nearest_craft() {
  local start dir top="" marker
  start="$(pwd)"
  if { [ -d "$start/.craft/cycles" ] || [ -d "$start/.craft/backlog" ]; } && _fw_allowed "$start"; then
    echo "$start/"
    return 0
  fi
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

# Find the single active sub-project (has ACTIVE_CYCLE set)
_find_active_sub_project() {
  local repo_root
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || return 1

  local active_path="" active_name="" active_count=0

  if [ -d "$repo_root/.craft/projects" ]; then
    for f in "$repo_root/.craft/projects"/*.md; do
      [ -f "$f" ] || continue
      local name path
      name=$(sed -n '/^---$/,/^---$/p' "$f" 2>/dev/null | grep "^name:" | head -1 | sed 's/^name: *//' | tr -d '"' | tr -d "'")
      path=$(sed -n '/^---$/,/^---$/p' "$f" 2>/dev/null | grep "^path:" | head -1 | sed 's/^path: *//' | tr -d '"' | tr -d "'")
      [ -z "$name" ] || [ -z "$path" ] && continue

      local abs_path="$repo_root/$path"
      if [ -f "$abs_path/.craft/.global-state" ]; then
        local cycle
        cycle=$(grep "^ACTIVE_CYCLE=" "$abs_path/.craft/.global-state" 2>/dev/null | sed 's/ACTIVE_CYCLE=//' | tr -d '"')
        if [ -n "$cycle" ]; then
          active_path="$abs_path/"
          active_name="$name"
          active_count=$((active_count + 1))
        fi
      fi
    done
  fi

  if [ "$active_count" -eq 1 ]; then
    echo "${active_name}|${active_path}"
    return 0
  fi
  return 1
}

# Capture scripts (bugs, notebook) call this after sourcing, only when no
# CRAFT_PROJECT_ROOT was given. A monorepo's top level is not a project: a
# record filed there - nothing resolved, or several projects and none picked -
# sits where no project's session ever lists it. In that case this prints one
# refusal line to stderr naming the projects found and returns 0, and the
# caller writes nothing. Returns 1 (go ahead) otherwise, including a top level
# that is itself a project.
# Usage: craft_refuse_monorepo_top "<what is being filed, e.g. a bug>"
craft_refuse_monorepo_top() {
  local what="$1" top names
  local fw_dir
  fw_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  top=$(git rev-parse --show-toplevel 2>/dev/null) || return 1
  if [ -n "${PROJECT_ROOT:-}" ]; then
    [ "${CRAFT_MULTI_PROJECT:-}" = "true" ] || return 1
    [ "$(cd "${PROJECT_ROOT%/}" 2>/dev/null && pwd -P)" = "$(cd "$top" && pwd -P)" ] || return 1
  fi
  names=$(bash "$fw_dir/discover-projects.sh" 2>/dev/null | cut -d'|' -f1 | paste -sd, - | sed 's/,/, /g')
  [ -n "$names" ] || return 1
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

  # 1. Check CRAFT_PROJECT_ROOT env var (session-pinned)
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
        # Check for persistent project pin first
        _pin_file="${nearest}.craft/.pinned-project"
        if [ -f "$_pin_file" ]; then
          _pinned_root=$(head -1 "$_pin_file" 2>/dev/null | tr -d '[:space:]')
          _pinned_name=$(sed -n '2p' "$_pin_file" 2>/dev/null | tr -d '[:space:]')
          if [ -n "$_pinned_root" ] && [ -d "${_pinned_root%/}/.craft" ]; then
            PROJECT_ROOT="${_pinned_root%/}/"
            CRAFT_PROJECT_NAME="${_pinned_name:-}"
          else
            # Pin file invalid — fall through to auto-detect
            PROJECT_ROOT="$nearest"
            CRAFT_MULTI_PROJECT="true"
          fi
        else
          # No pin — try to auto-select the single active sub-project
          active_info=$(_find_active_sub_project) || true
          if [ -n "$active_info" ]; then
            CRAFT_PROJECT_NAME="${active_info%%|*}"
            PROJECT_ROOT="${active_info#*|}"
          else
            # Multiple active or none — can't auto-resolve
            PROJECT_ROOT="$nearest"
            CRAFT_MULTI_PROJECT="true"
          fi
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

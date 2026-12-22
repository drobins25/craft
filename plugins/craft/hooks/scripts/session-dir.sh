#!/bin/bash
# session-dir.sh - one folder per terminal, for what belongs to that terminal only:
# <root>/.craft/.session/<session id>/. Sourced, never run; pure bash, and safe
# under set -e and set -euo pipefail (every function returns 0 unless it says
# otherwise).
#
#   session_dir_path <root> <sid>  prints the folder's path; returns 1 for an id
#                                  that is empty, over 128 characters, or holds
#                                  anything but A-Za-z0-9_- (write-gate.sh's rule)
#   session_dir_base <root>        makes <root>/.craft/.session/ (the call that
#                                  creates it seeds its .gitignore), prints its
#                                  path; returns 1 when it cannot
#   session_dir_make <root> <sid>  makes the folder, prints its path; returns 1
#                                  when it cannot
#
# The folder goes when its session ends (session-end.sh). A session that crashes
# leaves it behind, gitignored: only that session reads it, so a resume finds it
# again, and no other session reads or removes it.

session_dir_path() { # <root> <sid>
  local root="${1%/}" sid="${2:-}"
  case "$sid" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
  [ "${#sid}" -le 128 ] || return 1
  [ -n "$root" ] || return 1
  printf '%s\n' "$root/.craft/.session/$sid"
}

session_dir_base() { # <root>
  local root="${1%/}" base
  [ -n "$root" ] && [ -d "$root/.craft" ] || return 1
  base="$root/.craft/.session"
  if [ ! -d "$base" ]; then
    mkdir "$base" 2>/dev/null || [ -d "$base" ] || return 1
    # Only the call that creates the folder seeds the ignore file, so deleting it
    # later is a lasting choice.
    [ -e "$base/.gitignore" ] || printf '*\n' > "$base/.gitignore" 2>/dev/null || true
  fi
  printf '%s\n' "$base"
}

session_dir_make() { # <root> <sid>
  local dir
  dir=$(session_dir_path "$1" "$2") || return 1
  session_dir_base "$1" >/dev/null || return 1
  mkdir "$dir" 2>/dev/null || [ -d "$dir" ] || return 1
  printf '%s\n' "$dir"
}

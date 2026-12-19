#!/bin/bash
# session-dir.sh - one folder per terminal, for what belongs to that terminal only:
# <root>/.craft/.session/<session id>/. Sourced, never run; pure bash plus ps, and
# safe under set -e and set -euo pipefail (every function returns 0 unless it says
# otherwise).
#
#   craft_owner_pid                the nearest ancestor (this process included)
#                                  whose command's first word's basename contains
#                                  "claude"; prints nothing when there is none
#   session_dir_path <root> <sid>  prints the folder's path; returns 1 for an id
#                                  that is empty, over 128 characters, or holds
#                                  anything but A-Za-z0-9_- (write-gate.sh's rule)
#   session_dir_base <root>        makes <root>/.craft/.session/ (the call that
#                                  creates it seeds its .gitignore), prints its
#                                  path; returns 1 when it cannot
#   session_dir_make <root> <sid>  makes the folder, records its owner, prints its
#                                  path; returns 1 when it cannot
#   session_dir_own <root> <sid>   records the owner of an existing folder again
#                                  (a resumed or compacted session)
#   session_dir_sweep <root> <own sid>
#                                  removes the folders whose owner has ended
#
# The folder goes when its session ends (session-end.sh). After a crash it stays
# with a dead owner.pid, and the next session start in the project removes it.
# A folder with no owner.pid, or with a live one (whoever owns the process), is
# never removed by another session, and a plain file directly under
# .craft/.session/ is never touched.

craft_owner_pid() {
  local pid="$$" hops=0 cmd first base
  while [[ "$pid" =~ ^[0-9]+$ ]] && [ "$pid" -gt 1 ] && [ "$hops" -lt 40 ]; do
    cmd="$(ps -o command= -p "$pid" 2>/dev/null || true)"
    first="${cmd%% *}"
    base="${first##*/}"
    case "$base" in
      *claude*) echo "$pid"; return 0 ;;
    esac
    pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ' || true)"
    hops=$((hops + 1))
  done
  return 0
}

session_dir_path() { # <root> <sid>
  local root="${1%/}" sid="${2:-}"
  case "$sid" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
  [ "${#sid}" -le 128 ] || return 1
  [ -n "$root" ] || return 1
  printf '%s\n' "$root/.craft/.session/$sid"
}

# The owner is written fresh, or removed when no claude ancestor is found, so a
# folder never keeps a pid that is not its current owner's.
session_dir_own() { # <root> <sid>
  local dir owner
  dir=$(session_dir_path "$1" "$2") || return 0
  [ -d "$dir" ] || return 0
  owner=$(craft_owner_pid)
  if [ -n "$owner" ]; then
    printf '%s\n' "$owner" > "$dir/owner.pid" 2>/dev/null || true
  else
    rm -f "$dir/owner.pid" 2>/dev/null || true
  fi
  return 0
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
  session_dir_own "$1" "$2"
  printf '%s\n' "$dir"
}

session_dir_sweep() { # <root> <own sid>
  local root="${1%/}" own="${2:-}" d name pid
  [ -n "$root" ] || return 0
  for d in "$root"/.craft/.session/*/; do
    [ -d "$d" ] || continue
    d="${d%/}"
    name="${d##*/}"
    [ "$name" != "$own" ] || continue
    session_dir_path "$root" "$name" >/dev/null || continue
    pid=$(head -c 32 "$d/owner.pid" 2>/dev/null | tr -d '[:space:]') || pid=""
    [[ "$pid" =~ ^[0-9]+$ ]] || continue
    # ps, not kill -0: kill -0 fails on a live process another user owns (a
    # second account or sudo in the same folder), and that folder must stay.
    if ps -p "$pid" >/dev/null 2>&1; then continue; fi
    d="$root/.craft/.session/$name"
    case "$d" in */.craft/.session/?*) rm -rf "$d" 2>/dev/null || true ;; esac
  done
  return 0
}

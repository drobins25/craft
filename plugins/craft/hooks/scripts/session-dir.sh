#!/bin/bash
# session-dir.sh - one folder per terminal, for what belongs to that terminal only:
# <root>/.craft/.session/<session id>/. Sourced, never run; pure bash plus ps, and
# safe under set -e and set -euo pipefail (every function returns 0 unless it says
# otherwise).
#
#   craft_owner_pid                the nearest ancestor (this process included)
#                                  whose command's first word's basename contains
#                                  "claude"; prints nothing when there is none
#   craft_pid_state <pid>          alive (the number is still a claude process,
#                                  by craft_owner_pid's rule), gone (no such
#                                  process, or another program reuses the number,
#                                  judged by a caller that can see its own Claude)
#                                  or unknown (no number, or a caller that cannot
#                                  see its own Claude): unknown is never gone
#   session_dir_record <root> <sid>
#                                  makes the folder and records its owner, for a
#                                  call that may not see its own Claude (the write
#                                  gate, on every chunk): a lookup that finds
#                                  nothing leaves the record as it is; returns 1
#                                  when it cannot make the folder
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
#                                  removes the folders whose owner has ended,
#                                  except while that session still has a gate file
#
# The folder goes when its session ends (session-end.sh). After a crash it stays
# with a dead owner.pid, and the next session start in the project removes it,
# once that session has no gate file left: its owner.pid is what another
# session's write-gate.sh judges that gate's line by, so the two go together.
# A folder with no owner.pid, or with a live or unjudgeable one (whoever owns the
# process), is never removed by another session, a gate file is never touched,
# and a plain file directly under .craft/.session/ is never touched.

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

# Gone only when this judge can see its own Claude process (craft_owner_pid finds
# one): that proves ps sees the processes Claude runs among. A judge that cannot
# (no ps, a ps that takes other options, a sandbox that gives each call its own
# process namespace) can tell nothing ended, so it answers unknown. ps, not
# kill -0: kill -0 fails on a live process another user owns.
craft_pid_state() { # <pid>
  local pid="${1:-}" cmd first
  case "$pid" in ''|*[!0-9]*) echo unknown; return 0 ;; esac
  cmd="$(ps -o command= -p "$pid" 2>/dev/null || true)"
  first="${cmd%% *}"
  case "${first##*/}" in
    *claude*) echo alive; return 0 ;;
  esac
  if [ -n "$(craft_owner_pid)" ]; then echo gone; else echo unknown; fi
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

# Not session_dir_own: at a session start an empty lookup after a resume must
# drop the old number (the session has a new process), so that refresh never
# keeps one. Here a lookup comes back empty only for a call that cannot see its
# own Claude (no ps, a sandbox's own process namespace), which can judge no
# record (craft_pid_state answers unknown there), so the record stays as it is.
session_dir_record() { # <root> <sid>
  local dir owner
  dir=$(session_dir_path "$1" "$2") || return 1
  session_dir_base "$1" >/dev/null || return 1
  mkdir "$dir" 2>/dev/null || [ -d "$dir" ] || return 1
  owner=$(craft_owner_pid)
  [ -z "$owner" ] || printf '%s\n' "$owner" > "$dir/owner.pid" 2>/dev/null || true
  return 0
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
    # Only an owner judged gone: a live one (whoever owns the process, a second
    # account or sudo in the same folder) or one ps cannot judge stays.
    [ "$(craft_pid_state "$pid")" = gone ] || continue
    # The folder holds the record a gate line is judged by: while this session
    # still has a gate file, both stay. The gate itself is never touched here.
    [ -e "$root/.craft/.gate/$name" ] && continue
    d="$root/.craft/.session/$name"
    case "$d" in */.craft/.session/?*) rm -rf "$d" 2>/dev/null || true ;; esac
  done
  return 0
}

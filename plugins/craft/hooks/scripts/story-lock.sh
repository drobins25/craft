#!/bin/bash
# story-lock.sh - The story lock: the file <root>/.craft/.commit-lock.<story name>,
# holding its holder's process id from the moment it exists. Sourced by
# start-story.sh, complete-story.sh and write-gate.sh, which each hold it while
# a story changes hands: a start from its active check until the gate is open, a
# commit from its gate check until the gate is closed, a takeover while it edits
# the gate files. So of two sessions starting one story, one starts it and the
# other then finds it active; and a story is never taken over mid-commit.
# create-cycle.sh holds <root>/.craft/.cycle-lock the same way while it numbers
# and makes a new cycle's folder.
# A lock whose process is gone was left by a crash and does not count.
#
#   lock_is_live <lock file>   its holder process is still running
#   lock_try <lock file>       0 taken, 1 held by a live process, 2 cannot, 3 look again
#   lock_release <lock file>   remove it only while it still names this process

lock_is_live() { # <lock file>: its holder process is still running
  local pid=""
  [ -r "$1" ] && IFS= read -r pid < "$1"
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$pid" 2>/dev/null
}
lock_try() { # <lock file>: 0 taken, 1 held by a live process, 2 cannot, 3 look again
  local lock="$1" new claimed
  # The lock file holds its holder from the moment it exists: written under a
  # temporary name, then linked into place, which fails when the lock exists.
  new=$(mktemp "$lock.new.XXXXXX" 2>/dev/null) || return 2
  printf '%s\n' "$$" > "$new" 2>/dev/null || { rm -f "$new"; return 2; }
  if ln "$new" "$lock" 2>/dev/null; then rm -f "$new"; return 0; fi
  rm -f "$new"
  [ -e "$lock" ] || return 3
  lock_is_live "$lock" && return 1
  # Left by a crash: claim it under a name only this process uses (one renamer
  # wins), look at its holder again there, and only then remove it. A lock that
  # turns out live was taken in between: it goes straight back.
  claimed="$lock.stale.$$"
  mv "$lock" "$claimed" 2>/dev/null || return 3
  if lock_is_live "$claimed"; then
    ln "$claimed" "$lock" 2>/dev/null
    rm -f "$claimed"
    return 1
  fi
  rm -f "$claimed"
  return 3
}
lock_release() { # <lock file>: remove it only while it still names this process
  local pid=""
  [ -r "$1" ] && IFS= read -r pid < "$1"
  [ "$pid" != "$$" ] || rm -f "$1" 2>/dev/null
}

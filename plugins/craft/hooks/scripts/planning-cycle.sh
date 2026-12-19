#!/bin/bash
# planning-cycle.sh - the cycle this terminal is designing, kept in its own
# folder (session-dir.sh) so no other terminal sees it:
#   <project root>/.craft/.session/<session id>/planning-cycle
# holding the cycle's folder name. Only the every-prompt PLANNING line reads it
# (inject-craft-context.sh); the design flow itself keeps its own cycle folder.
#
# Usage:
#   planning-cycle.sh set <cycle dir>      record the cycle
#   planning-cycle.sh clear [<cycle dir>]  remove the record; with a cycle dir,
#                                          only when the record names that cycle
#
# Who calls it: cycle-design sets the record in Step 1, only once create-cycle.sh
# has made the cycle (the call is chained on its success), and when its dispatch
# sends a ready cycle with stories still planning to Step 8; detailing sets it in
# its pre-check. Each flow clears it with its own cycle dir when it ends (all
# stories ready, kept for later, a roadmap's cycle shell done, detailing done), and
# start-cycle.sh clears it when this terminal starts that cycle. No flow runs the
# form without a cycle dir; it is kept for a hand run. Session end removes the
# terminal's folder, and the record with it.
#
# The cycle dir may be relative: create-cycle.sh prints ./.craft/cycles/<N>-<slug>
# when its project argument . resolves to no project and the current folder holds
# .craft/.
# The record goes in the project that holds the cycle. The session id is
# CLAUDE_CODE_SESSION_ID, which Claude Code sets for a Bash call.
# `clear` with no record, or a record naming another cycle, exits 0 and prints
# nothing. With no valid id, or a dir that is not a cycle folder, it prints one
# `planning-cycle:` line, exits 1 and writes nothing. At a monorepo top with no
# pick, set prints the shared "nothing written:" line (find-workshop.sh), exits 1
# and writes nothing, for any cycle but one in the top's own .craft.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=session-dir.sh
source "$SCRIPT_DIR/session-dir.sh"

refuse() { printf 'planning-cycle: %s\n' "$1"; exit 1; }

ACTION="${1:-}"
DIR_IN="${2:-}"
SID="${CLAUDE_CODE_SESSION_ID:-}"

case "$ACTION" in
  set|clear) ;;
  *) refuse "usage: planning-cycle.sh set <cycle dir> | clear [<cycle dir>]" ;;
esac

# The id is checked by session-dir.sh's one rule; the folder named here is a stand-in.
session_dir_path . "$SID" >/dev/null || refuse "no session id (CLAUDE_CODE_SESSION_ID), so this terminal has no folder to keep the cycle in"

# <cycle dir> -> ROOT (the project holding it) and NAME (its folder name).
resolve_cycle() {
  local abs
  abs=$(cd "$1" 2>/dev/null && pwd -P) || refuse "$1 is not a folder"
  NAME="${abs##*/}"
  ROOT="${abs%/.craft/cycles/*}"
  [ "$ROOT/.craft/cycles/$NAME" = "$abs" ] && [ -f "$abs/cycle.yaml" ] \
    || refuse "$1 is not a cycle folder (.craft/cycles/<name> with a cycle.yaml)"
}

if [ "$ACTION" = "set" ]; then
  [ -n "$DIR_IN" ] || refuse "set needs the cycle folder"
  # A terminal at a monorepo top with no pick records no cycle in a sub-project,
  # whatever folder it names (create-cycle.sh's rule): the shared refusal's one
  # line, nothing written. Checked first, so a folder that is not a cycle is
  # refused the same way there.
  named=$(cd "$DIR_IN" 2>/dev/null && pwd -P) || named=""
  case "$named" in */.craft/cycles/*) named="${named%/.craft/cycles/*}" ;; *) named="" ;; esac
  if ( unset PROJECT_ROOT
       source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1 && [ -n "${PROJECT_ROOT:-}" ] \
         && craft_refuse_monorepo_top "a cycle" "$named" ); then
    exit 1
  fi
  resolve_cycle "$DIR_IN"
  OWN=$(session_dir_make "$ROOT" "$SID") || refuse "could not make this terminal's folder under $ROOT/.craft/.session"
  printf '%s\n' "$NAME" > "$OWN/planning-cycle" || refuse "could not write $OWN/planning-cycle"
  exit 0
fi

# clear
if [ -z "$DIR_IN" ]; then
  # No cycle named: this terminal's record, in the project the hooks resolve.
  unset PROJECT_ROOT
  # shellcheck source=find-workshop.sh
  source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1 || exit 0
  OWN=$(session_dir_path "${PROJECT_ROOT%/}" "$SID") || exit 0
  rm -f "$OWN/planning-cycle" 2>/dev/null
  exit 0
fi
resolve_cycle "$DIR_IN"
OWN=$(session_dir_path "$ROOT" "$SID") || exit 0
[ "$(head -n 1 "$OWN/planning-cycle" 2>/dev/null)" = "$NAME" ] || exit 0
rm -f "$OWN/planning-cycle" 2>/dev/null
exit 0

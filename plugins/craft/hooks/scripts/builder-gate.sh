#!/bin/bash
# builder-gate.sh - keeps the background builder behind /craft:story-implement.
#
# The builder skill (skills/story-build) runs only inside Wright, the background
# agent that /craft:story-implement launches. This PreToolUse hook (matcher
# "Skill|Read|Bash") refuses a Skill call for it, a Read of its installed file and
# a shell command that names its installed folder, from every caller that is not a
# Wright subagent. It stops accidental bypass in normal use; it is not a boundary
# against someone working around the refusal on purpose.
#
# It also refuses the coordinator (skills/story-implement) inside Wright, so a
# builder that names the wrong skill fails loudly instead of launching a second build.
#
# Cost: this runs on every Skill, Read and Bash call. The input is read once, and
# unless it mentions story-build or story-implement nothing else starts, python3
# included.
#
# Failure: when a call mentions story-build and python3 is missing, the program is
# missing, or it fails, the call is held (exit 2). A call that mentions only
# story-implement passes unchecked then, so the one thing lost is the refusal of the
# coordinator inside Wright. The hold covers only builder calls, so a broken gate
# never blocks every Read, Skill or Bash call.
#
# The decision logic is builder-gate.py beside this script. Only builtins run
# before it, so the cheap path works on any PATH.

IFS= read -r -d '' INPUT

# Case-insensitive, because the gate matches names and paths without regard to case
# and a case-insensitive file system lets a path be written in any case.
shopt -s nocasematch
case "$INPUT" in
  *story-build*|*story-implement*) ;;
  *) exit 0 ;;
esac
# Only a call that names the builder is held when the gate cannot run; a call that
# names just the coordinator passes unchecked, so a broken gate cannot stop the build.
case "$INPUT" in *story-build*) NAMES_BUILDER=1 ;; *) NAMES_BUILDER=0 ;; esac
shopt -u nocasematch

hold() {
  [ "$NAMES_BUILDER" = 1 ] || exit 0
  echo "The background builder's gate could not check this call, so it is held. Tell the user /craft:story-implement needs python3 to build a story." >&2
  exit 2
}

case "${BASH_SOURCE[0]}" in
  */*) SCRIPT_DIR="${BASH_SOURCE[0]%/*}" ;;
  *) SCRIPT_DIR="." ;;
esac

[ -f "$SCRIPT_DIR/builder-gate.py" ] || hold
command -v python3 >/dev/null 2>&1 || hold

OUT="$(printf '%s' "$INPUT" | python3 "$SCRIPT_DIR/builder-gate.py")" || hold
[ -n "$OUT" ] && printf '%s\n' "$OUT"
exit 0

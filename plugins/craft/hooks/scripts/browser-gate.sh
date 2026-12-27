#!/bin/bash
# browser-gate.sh - PreToolUse hook (matcher "Read|Bash") for craft's browser.
#
# The walkthrough agent is meant to see the app only as a user does, so it reads
# only its own run's pictures and page outlines, and runs only playwright-cli on
# its own browser. For every caller, a craft browser is never told to write a
# file outside its run's folder, which would land it in the user's project.
#
# Deny-only, like craft's other gates: approving a call stays the user's own
# permission flow. The decision logic is browser-gate.py beside this script.
#
# Cost: this runs on every Read and Bash call. The input is read once, and unless
# it mentions the walkthrough or playwright-cli, under its package name too,
# nothing else starts.
#
# Failure: when the check cannot run, a walkthrough call is held (exit 2) and
# every other call passes, so a broken gate never blocks ordinary work. Only
# builtins run before the program, so this works on any PATH.

IFS= read -r -d '' INPUT

case "$INPUT" in
  *walkthrough-analyzer*|*playwright-cli*|*@playwright/cli*) ;;
  *) exit 0 ;;
esac

# The caller's own field, not a mention: text inside a command is escaped there.
WALKTHROUGH_CALL='"agent_type"[[:space:]]*:[[:space:]]*"craft:walkthrough-analyzer"'

hold() {
  [[ "$INPUT" =~ $WALKTHROUGH_CALL ]] || exit 0
  echo "The browser gate could not check this call, so it is held. The walkthrough needs python3 to run." >&2
  exit 2
}

case "${BASH_SOURCE[0]}" in
  */*) SCRIPT_DIR="${BASH_SOURCE[0]%/*}" ;;
  *) SCRIPT_DIR="." ;;
esac

[ -f "$SCRIPT_DIR/browser-gate.py" ] || hold
command -v python3 >/dev/null 2>&1 || hold

OUT="$(printf '%s' "$INPUT" | python3 "$SCRIPT_DIR/browser-gate.py")" || hold
[ -n "$OUT" ] && printf '%s\n' "$OUT"
exit 0

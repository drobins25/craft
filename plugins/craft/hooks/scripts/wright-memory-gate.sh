#!/bin/bash
# wright-memory-gate.sh - keeps Wright's local memory out of git.
#
# Wright keeps notes between sessions in <project>/.claude/agent-memory-local/craft-wright/.
# Git does not ignore that folder, so a plain `git add .` would commit the notes. This hook
# puts a `.gitignore` holding `*` inside that one folder (never the project's own ignore
# files, the global git config or .git). Decision logic is wright-memory-gate.py.
#
#   wright-memory-gate.sh start   SubagentStart: protect the folder before Wright runs.
#   wright-memory-gate.sh tool    PreToolUse (Write|Edit|MultiEdit|NotebookEdit|Bash): protect
#                                 it before a write into it, and refuse that one call when
#                                 protection cannot be set up or git already tracks a file there.
#
# Cost: runs on every Write, Edit and Bash call. The input is read once, and unless it
# mentions craft-wright or craft:wright nothing else starts, python3 included.
#
# Failure: when a call does mention one of them and python3 is missing, the program is
# missing, or it fails, the call is held (exit 2). Calls that do not name Wright or its
# memory folder are never held by this hook.

IFS= read -r -d '' INPUT

MODE="${1:-tool}"

# A tool call matters only when it names the folder (craft-wright); the start event
# matters only for the agent type (craft:wright).
shopt -s nocasematch
case "$MODE:$INPUT" in
  start:*craft:wright*) ;;
  tool:*craft-wright*|tool:*agent-memory-local*) ;;
  *) exit 0 ;;
esac
shopt -u nocasematch

hold() {
  if [ "$MODE" = "start" ]; then
    exit 0
  fi
  echo "Wright's memory gate could not check this call, so it is held. Wright's memory needs python3 to be saved safely." >&2
  exit 2
}

case "${BASH_SOURCE[0]}" in
  */*) SCRIPT_DIR="${BASH_SOURCE[0]%/*}" ;;
  *) SCRIPT_DIR="." ;;
esac

[ -f "$SCRIPT_DIR/wright-memory-gate.py" ] || hold
command -v python3 >/dev/null 2>&1 || hold

OUT="$(printf '%s' "$INPUT" | python3 "$SCRIPT_DIR/wright-memory-gate.py" "$MODE")" || hold
[ -n "$OUT" ] && printf '%s\n' "$OUT"
exit 0

#!/bin/bash
# annotate-external-gate.sh - the deny-only hook behind the external-page pin boundary.
#
# While an annotate session sits on a page outside the project, pins and page text
# are content the site itself could have written. This hook holds every tool call
# outside the visual loop until the user types a message, and then only for that
# one turn. It never answers allow or ask: approving a call is the user's own
# permission flow's job.
#
# Usage (hooks.json runs both, reading the hook JSON on stdin):
#   annotate-external-gate.sh pre-tool   PreToolUse, matcher "*": a deny, a
#                                        systemMessage, or silence
#   annotate-external-gate.sh prompt     UserPromptSubmit: records or revokes the
#                                        typed-turn lift; prints nothing
#
# State lives in the boundary folder, written by annotate-run.sh:
#   <boundary-dir>/<owner-pid>.json   {"sessions": [...], "updated": <epoch>}
#   <boundary-dir>/<owner-pid>.lift   the one prompt_id a typed message covered
# The owner pid is the conversation's claude process; this hook finds it by
# walking its own ancestors. CRAFT_ANNOTATE_GATE_LOG=<file> appends one JSON
# line per call, for checking what a Claude Code version really sends.
#
# The decision logic is annotate-external-gate.py beside this script; this file
# only keeps the cheap path and hands over.
#
# Exit code is always 0. A missing script exits 127, which Claude Code shows as a
# non-blocking hook error; only exit 2 blocks, so this stays bash.

BOUNDARY_DIR="${CRAFT_ANNOTATE_BOUNDARY_DIR:-$HOME/.cache/craft/annotate-boundary}"

# Cheap path: this runs on every tool call of every session. With no pointer
# anywhere and no log requested, nothing else starts.
if [ -z "${CRAFT_ANNOTATE_GATE_LOG:-}" ] && ! compgen -G "$BOUNDARY_DIR/*.json" >/dev/null 2>&1; then
  exit 0
fi

# No dirname call: the program still has to start on a PATH that holds only
# python3 (the test for an unreadable process list runs it that way).
case "${BASH_SOURCE[0]}" in
  */*) SCRIPT_DIR="$(cd "${BASH_SOURCE[0]%/*}" 2>/dev/null && pwd)" ;;
  *) SCRIPT_DIR="$(pwd)" ;;
esac
export CRAFT_GATE_HOME="${SCRIPT_DIR%/hooks/scripts}"
export CRAFT_GATE_BOUNDARY_DIR="$BOUNDARY_DIR"

[ -f "$SCRIPT_DIR/annotate-external-gate.py" ] || exit 127
exec python3 "$SCRIPT_DIR/annotate-external-gate.py" "${1:-}"

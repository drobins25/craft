#!/bin/bash
# SessionEnd hook: remove the ending session's write gate file and its own .craft/.session folder.
#
# Claude Code gives a plugin's SessionEnd hook a 1.5 s budget that a hook's own
# timeout cannot raise, so this does the least it can: read the session id,
# find the places a gate file may sit, remove that one file name and that one
# .craft/.session/<id> folder in each. It never sources session-start.sh and
# never runs discover-projects.sh or the dashboard. It prints nothing and always
# exits 0 - a session ending must not fail on cleanup.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

INPUT=$(cat 2>/dev/null) || INPUT=""

# The id and the session's folder come from the stdin JSON through a parser,
# never a pattern match: the input can quote text that looks like an id. Line 1
# is the id when it is valid (1 to 128 of A-Za-z0-9_-, so it can never name a
# path), the rest is the folder.
PARSED=$(printf '%s' "$INPUT" | python3 "$SCRIPT_DIR/read-session-end-input.py" 2>/dev/null) || PARSED=""

SID="${PARSED%%$'\n'*}"
[ -n "$SID" ] || exit 0
SESSION_CWD="${PARSED#*$'\n'}"
[ "$SESSION_CWD" = "$PARSED" ] && SESSION_CWD=""

if [ -n "$SESSION_CWD" ] && [ -d "$SESSION_CWD" ]; then
  cd "$SESSION_CWD" 2>/dev/null || true
fi

# Every place a gate can sit, from the one lookup: the root the hooks resolve
# (at a monorepo top, the project this terminal picked, found by its id), the git
# top level, and each sub-project the top level registers.
PROJECT_ROOT=$(unset PROJECT_ROOT; CRAFT_SESSION_ID="$SID"; . "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1; printf '%s' "${PROJECT_ROOT:-}")
# shellcheck source=session-story.sh
source "$SCRIPT_DIR/session-story.sh"
# shellcheck source=session-dir.sh
source "$SCRIPT_DIR/session-dir.sh"
# A session that ends inside a git repository nested in the project resolves
# neither the project nor the git top level to it, so each folder above where
# it ended is looked in too. Each is only asked for this session's own gate
# file and folder, which sit nowhere else.
end_roots() {
  local d
  session_gate_roots
  d=$(pwd)
  while [ -n "$d" ] && [ "$d" != "/" ]; do
    printf '%s\n' "$d"
    d=$(dirname "$d")
  done
}
while IFS= read -r R; do
  GATE_FILE="$R/.craft/.gate/$SID"
  # Only a plain gate file goes; a folder or anything else of that name stays.
  if [ -f "$GATE_FILE" ] && [ ! -d "$GATE_FILE" ]; then
    rm -f "$GATE_FILE" 2>/dev/null || true
  fi
  # This session's own folder goes with it, its path from session-dir.sh's one
  # id rule.
  SESSION_DIR=$(session_dir_path "$R" "$SID") || SESSION_DIR=""
  case "$SESSION_DIR" in */.craft/.session/"$SID") [ -d "$SESSION_DIR" ] && rm -rf "$SESSION_DIR" 2>/dev/null || true ;; esac
done < <(end_roots)

exit 0

#!/bin/bash
# pin-project.sh <project root> <name> - /craft:project's switch: record the
# project this terminal picked at a monorepo top.
#
# Writes two files under the git top's .craft/.session/:
#   <session id>/pinned-project   this terminal's pick (line 1 the project root,
#                                 line 2 its name); find-workshop.sh,
#                                 check-write-permission.py and the progress band
#                                 read it at the top. The folder goes when the
#                                 session ends, so a new session picks again.
#   last-picked-project           the same two lines: the pick /craft:project
#                                 recommends to the next terminal
# The session id is CLAUDE_CODE_SESSION_ID, which Claude Code sets for a Bash call.
# Prints `pinned <name> | <root>`. Refuses with one `pin-project:` line, exit 1,
# and writes nothing, when:
#   - the id is not a session id;
#   - the root has no .craft/;
#   - the folder is not in a git repository, or the root is not inside it;
#   - this terminal started inside another project. Session start then exported
#     that project as CRAFT_PROJECT_ROOT, which every Craft script reads first, so
#     a pick could move the conversation but never the scripts.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=session-dir.sh
source "$SCRIPT_DIR/session-dir.sh"

refuse() { printf 'pin-project: %s\n' "$1"; exit 1; }

ROOT="${1:-}"
NAME="${2:-}"
ROOT="${ROOT%/}"
SID="${CLAUDE_CODE_SESSION_ID:-}"

# The id is checked by session-dir.sh's one rule; the folder named here is a stand-in.
session_dir_path . "$SID" >/dev/null || refuse "no session id (CLAUDE_CODE_SESSION_ID), so the pick has nowhere to go"
[ -n "$ROOT" ] && [ -d "$ROOT/.craft" ] || refuse "$ROOT has no .craft folder, so it is not a Craft project"
TOP=$(git rev-parse --show-toplevel 2>/dev/null) || refuse "this folder is not in a git repository, so there is no monorepo top to pick at"
ROOT_REAL=$(cd "$ROOT" && pwd -P)
case "$ROOT_REAL/" in
  "$TOP"/*) ;;
  *) refuse "$ROOT is not inside $TOP, the monorepo this terminal is in" ;;
esac
# The same test find-workshop.sh applies before it takes CRAFT_PROJECT_ROOT.
if [ -n "${CRAFT_PROJECT_ROOT:-}" ] && [ -d "${CRAFT_PROJECT_ROOT%/}/.craft" ]; then
  STARTED=$(cd "$CRAFT_PROJECT_ROOT" && pwd -P)
  [ "$STARTED" = "$ROOT_REAL" ] || refuse "This terminal started inside ${CRAFT_PROJECT_ROOT%/} and stays there. Open a terminal at $ROOT, or at the monorepo top, to work in $ROOT."
fi

DIR=$(session_dir_make "$TOP" "$SID") || refuse "could not make this terminal's folder under $TOP/.craft/.session"
printf '%s\n%s\n' "$ROOT" "$NAME" > "$DIR/pinned-project" || refuse "could not write $DIR/pinned-project"
printf '%s\n%s\n' "$ROOT" "$NAME" > "$TOP/.craft/.session/last-picked-project" 2>/dev/null || true
printf 'pinned %s | %s\n' "$NAME" "$ROOT"

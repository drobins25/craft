#!/bin/bash
# annotate-resolve.sh - Pin to source: where does the element a pin points at
# live in this project?
# Usage:
#   annotate-resolve.sh resolve [--root R] --session ID [--target TS=SELECTOR]...   (the page's probe items on stdin)
#   annotate-resolve.sh where   [--root R] --session ID --ts TS
#
# The probe itself runs in the page: the overlay's own walker
# (window.__craftAnnotateProbe) finds the rules the browser matched on a pin's
# element and the stylesheet each came from, and the page sends that with SEND
# and with its report after an apply. A pin on an external page (annotate-run.sh
# kind) is never resolved.
#
# resolve reads those probe items on stdin, maps each rule to a project
# file and each component name to a definition, caches the result in
# <session-dir>/resolutions.json, and prints {<ts>: resolution | null}.
#
# A location is recorded only when the winning rule's selector text is found
# literally in a project file. A built bundle, a minified component name, a
# missing definition and an element painted by no rule are each said as such;
# nothing is ever guessed.
#
# where prints exactly one line about a pin, from the cache. On a page outside
# the project it prints the one outside-the-project line and reads no cache.
#
# --target TS=SELECTOR aims a pin's resolution at a different element (an
# ancestor the comment was really about) instead of the pin's own selector.
#
# The work is annotate-resolve.py beside this script.
#
# Exit: 0 on success; 1 on a usage error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Where the program finds annotate_write.py, the one atomic write: this
# script's own folder, set here so an inherited value never counts.
export CRAFT_ANNOTATE_SCRIPTS_DIR="$SCRIPT_DIR"

die() {
  echo "annotate-resolve: $*" >&2
  exit 1
}

# Project folder: --root, then CRAFT_PROJECT_ROOT or the set-up project, then the
# nearest folder above this one that already holds the named session or record.
source "$SCRIPT_DIR/annotate-root.sh"

VERB="${1:-}"
case "$VERB" in
  resolve|where) shift ;;
  *) die "usage: annotate-resolve.sh resolve|where [options]" ;;
esac

ROOT_ARG=""
SESSION=""
TS=""
TARGETS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --root)    [ $# -ge 2 ] || die "--root needs a value"; ROOT_ARG="$2"; shift 2 ;;
    --session) [ $# -ge 2 ] || die "--session needs a value"; SESSION="$2"; shift 2 ;;
    --ts)      [ $# -ge 2 ] || die "--ts needs a value"; TS="$2"; shift 2 ;;
    --target)  [ $# -ge 2 ] || die "--target needs a value"; TARGETS+=("$2"); shift 2 ;;
    *)         die "unknown argument: $1" ;;
  esac
done

case "$SESSION" in
  ''|*[!A-Za-z0-9_-]*) die "--session <id> is required" ;;
esac
if [ "$VERB" = "where" ]; then
  case "$TS" in
    ''|*[!0-9]*) die "--ts <pin ts> is required" ;;
  esac
fi
for target in ${TARGETS[@]+"${TARGETS[@]}"}; do
  case "$target" in
    [0-9]*=?*) ;;
    *) die "--target must look like TS=SELECTOR" ;;
  esac
done

ROOT="$(annotate_root "$ROOT_ARG" "$SESSION")"
[ -n "$ROOT" ] || die "no session folder for $SESSION"
SESSION_DIR="$ROOT/.craft/annotations/$SESSION"
[ -d "$SESSION_DIR" ] || die "no session folder for $SESSION"

# The folder the app runs from, when begin or open was given one that still exists.
CODE="$(cat "$SESSION_DIR/code-folder" 2>/dev/null || true)"
[ -z "$CODE" ] || [ ! -d "$CODE" ] || ROOT="$CODE"

exec python3 "$SCRIPT_DIR/annotate-resolve.py" "$VERB" "$ROOT" "$SESSION_DIR" "$SCRIPT_DIR/annotate-run.sh" "$TS" ${TARGETS[@]+"${TARGETS[@]}"}

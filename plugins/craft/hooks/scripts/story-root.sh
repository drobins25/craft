#!/bin/bash
# story-root.sh <story file> - where a story is, for a build that may run from a
# folder that is not the story's project. Prints two lines: the story's full
# path, then its project (the folder that holds the .craft the story is in).
#
# A path that is not absolute is looked for only in this terminal's project, as
# find-workshop.sh resolves it (the environment, the folder, then this terminal's
# own pick at a monorepo top), never past the repository's top and never in the
# home folder or above: a stray .craft higher up is never taken for the story's.
# start-story.sh and complete-story.sh resolve a relative path through this script.
#
# Exit 1, with one line starting "story-root:", when no such file is found, or the
# file is in no folder of stories and not in the backlog. Writes nothing.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=story-cycle.sh
source "$SCRIPT_DIR/story-cycle.sh"

given="${1:-}"
[ -n "$given" ] || { echo "story-root: usage: story-root.sh <story file>"; exit 1; }
f="$given"
proj=""
if [[ "$f" != /* ]]; then
  proj=$( unset PROJECT_ROOT; source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1 && printf '%s' "${PROJECT_ROOT%/}" )
  f="${proj:+$proj/}$f"
fi
if [ -z "$f" ] || [[ "$f" != /* ]] || [ ! -f "$f" ]; then
  echo "story-root: no story file at $given (looked in ${proj:-no Craft project: none is found from $PWD})"
  exit 1
fi
project=$(story_project_dir "$f")
if [ -z "$project" ] || [ ! -d "$project/.craft" ]; then
  echo "story-root: $f is not in a folder of stories or the backlog, so it has no project"
  exit 1
fi
printf '%s\n%s\n' "$f" "$project"

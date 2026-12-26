#!/bin/bash
# story-root.sh <story file> - where a story is, for a build that may run from a
# folder that is not the story's project. Prints two lines: the story's full
# path, then its project (the folder that holds the .craft the story is in).
#
# A story whose front matter says `worktree: <name>` is built in that worktree of
# its repository: both lines name it there, whichever of its paths was given.
#
# An active story with no such line was started in the folder that holds the real
# .craft, because a start in a worktree writes one. Asked about from a worktree, it
# is answered with that folder, where its built chunks are.
#
# A path that is not absolute is looked for only in this terminal's project, as
# find-workshop.sh resolves it (the environment, then the folder), never past the repository's top and never in the
# home folder or above: a stray .craft higher up is never taken for the story's.
# start-story.sh and complete-story.sh resolve a relative path through this script.
#
# Exit 1, with one line starting "story-root:", when no such file is found, the
# file is in no folder of stories and not in the backlog, or the worktree it
# names is not there with this story's own .craft. Writes nothing.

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
# The worktree: line of the first front matter block, never one in the body.
# Shell builtins only: a start runs this under a PATH that holds very little.
named="" name="" line="" open="" active=""
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%$'\r'}"
  if [ -z "$open" ]; then
    [ "$line" = "---" ] || break
    open=1
  elif [[ "$line" =~ ^---[[:space:]]*$ ]]; then
    open=closed
    break
  elif [ -z "$named" ] && [[ "$line" =~ ^worktree:[[:space:]]*(.*)$ ]]; then
    named=1
    name="${BASH_REMATCH[1]}"
    name="${name%"${name##*[![:space:]]}"}"
  elif [[ "$line" =~ ^status:[[:space:]]*active[[:space:]]*$ ]]; then
    active=1
  fi
done < "$f"

# git's shared folder for a checkout, with a Windows drive path left as it is.
common_dir() { # <folder>
  local dir
  dir=$(git -C "$1" rev-parse --git-common-dir 2>/dev/null) || return 1
  case "$dir" in /* | [A-Za-z]:/*) ;; *) dir="$1/$dir" ;; esac
  printf '%s\n' "$dir"
}

if [ "$open" = closed ] && [ -z "$named" ] && [ -n "$active" ] && [ -L "$project/.craft" ] \
   && gitdir=$(git -C "$project" rev-parse --absolute-git-dir 2>/dev/null) \
   && common=$(common_dir "$project") && [ "${gitdir%/*}" -ef "$common/worktrees" ]; then
  # The main folder is git's first entry. In a repository kept as a bare folder
  # with only worktrees beside it, it is the one that holds the real .craft.
  prefix=$(git -C "$project" rev-parse --show-prefix 2>/dev/null)
  main=$(git -C "$project" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
  main="$main/$prefix"
  real=$(cd "$project/.craft" 2>/dev/null && pwd -P)
  for home in "${main%/}" "${real%/.craft}"; do
    [ "$home/.craft" -ef "$project/.craft" ] && theirs=$(common_dir "$home") && [ "$theirs" -ef "$common" ] \
      && home=$(cd "$home" && pwd -P) || continue
    # A folder of this same checkout is not where the story was started.
    [ "$(git -C "$home" rev-parse --show-toplevel 2>/dev/null)" != "$(git -C "$project" rev-parse --show-toplevel 2>/dev/null)" ] || continue
    f="$home/${f#"$project"/}"
    project="$home"
    break
  done
fi

if [ "$open" != closed ] || [ -z "$named" ]; then
  printf '%s\n%s\n' "$f" "$project"
  exit 0
fi

# Never falls back to the folder the story was found in: the build would land in
# whatever work that folder holds.
refuse() {
  printf "story-root: this story is built in the worktree %s, and no worktree by that name with this project's .craft was found. To build it in another worktree, put that worktree's name on the worktree: line in the story file. To build it in the main folder, take that line out\n" "${name//[[:cntrl:]]/?}"
  exit 1
}

# The name becomes a path below the git folder.
case "$name" in ""|.|..|*/*) refuse ;; esac
common=$(common_dir "$project") || refuse
prefix=$(git -C "$project" rev-parse --show-prefix 2>/dev/null) || refuse

# git's record of where that worktree is: the path of its .git file, which newer
# git can write relative to the folder the record sits in.
record="$common/worktrees/$name"
[ -f "$record/gitdir" ] || refuse
dotgit=""
IFS= read -r dotgit < "$record/gitdir" || [ -n "$dotgit" ] || refuse
dotgit="${dotgit%$'\r'}"
case "$dotgit" in /* | [A-Za-z]:/*) ;; *) dotgit="$record/$dotgit" ;; esac
top=$(cd "${dotgit%/*}" 2>/dev/null && pwd -P) || refuse

folder="$top/$prefix"
folder="${folder%/}"
story="$folder/${f#"$project"/}"
[ "$folder/.craft" -ef "$project/.craft" ] && [ -f "$story" ] || refuse
printf '%s\n%s\n' "$story" "$folder"

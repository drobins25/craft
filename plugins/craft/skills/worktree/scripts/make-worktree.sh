#!/bin/bash
# make-worktree.sh <name> <start branch> [<branch>] - a git worktree beside the
# project, on a new branch, with the project's real .craft linked into it.
# <name> is the folder and the worktree's name. The branch is <branch>, which may
# hold slashes, or <name> when it is not given.
#
# Exit 0 prints three lines on stdout (worktree:, folder:, branch:) and git's own
# output goes to stderr. Exit 1 prints nothing on stdout and ends stderr with a
# "make-worktree: " line, after taking back the branch and the worktree this call
# made. The script itself removes nothing but its own link and empty folders: git
# takes back the worktree git made, and a folder or branch that is still there
# after that is left, with that last line naming it. One git setting the worktree
# needs (extensions.worktreeConfig) stays in the repository either way.

set -u

# Git Bash on Windows copies where other systems link. This makes ln link or fail,
# so a copy of the project's .craft is never made. Nothing else reads it.
export MSYS="${MSYS:+$MSYS }winsymlinks:nativestrict"

# Only the three result lines reach stdout; everything git or a hook says does not.
exec 3>&1 1>&2 </dev/null

# Text from outside is shown with each control character as ?, so it can never
# split the line that says why.
shown() { printf '%s' "${1//[[:cntrl:]]/?}"; }

DONE="" WHY="" MAIN="" DEST="" NAME="" BRANCH="" LINK=""
MADE_BRANCH="" MADE_PARENT="" MADE_DEST="" MADE_WORKTREE=""

die() {
  WHY="$1"
  exit 1
}

# Takes back only what this call made, then says why as the last line. Nothing
# here can reach the real .craft: the link is taken away first and by itself,
# git removes the worktree git made, and a folder is removed only when it is empty.
finish() {
  [ -z "$DONE" ] || return 0
  local left=""
  if [ -n "$LINK" ] && [ -L "$LINK" ]; then
    rm -f -- "$LINK"
  fi
  if [ -n "$MADE_WORKTREE" ]; then
    git -C "$MAIN" worktree remove --force "$DEST"
  fi
  if [ -n "$MADE_DEST" ]; then
    rmdir "$DEST" 2>/dev/null
    [ ! -e "$DEST" ] || left=". A folder was left at $(shown "$DEST")"
  fi
  if [ -n "$MADE_BRANCH" ]; then
    git -C "$MAIN" branch -q -D "$BRANCH"
    # Still there when git could not take the worktree back: that worktree holds it.
    if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$BRANCH"; then
      if [ -n "$left" ]; then
        left="$left, and the branch '$(shown "$BRANCH")' with it"
      else
        left=". The branch '$(shown "$BRANCH")' was left"
      fi
    fi
  fi
  if [ -n "$MADE_PARENT" ]; then
    rmdir "${DEST%/*}" 2>/dev/null
  fi
  printf 'make-worktree: %s%s\n' "${WHY:-stopped before the worktree was ready}" "$left" >&2
  exit 1
}
trap finish EXIT
# A cancel is held until the step in hand is recorded, so the cleanup always
# knows what this call made.
STOP=""
trap 'STOP=1' HUP INT TERM
stop_here() { [ -z "$STOP" ] || exit 1; }

[ "$#" -ge 2 ] && [ "$#" -le 3 ] && [ -n "$1" ] && [ -n "$2" ] || die "needs a name and a start branch"
NAME="$1"
START="$2"
# A third argument that is there but empty is a mistake, not a request for <name>.
BRANCH="${3-$NAME}"
[ -n "$BRANCH" ] || die "the branch name is empty"

# The name becomes a folder, a front matter value and, on its own, the branch.
LC_ALL=C
[[ "$NAME" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] \
  || die "the name '$(shown "$NAME")' must be letters, digits, '.', '_' or '-', starting with a letter or digit"
unset LC_ALL
git check-ref-format --branch "$NAME" >/dev/null \
  || die "git does not accept '$NAME' as a branch name"
# git answers "@{-1}" with the branch it stands for, so the answer has to be the
# name as given.
ACCEPTED=$(git check-ref-format --branch "$BRANCH") && [ "$ACCEPTED" = "$BRANCH" ] \
  || die "git does not accept '$(shown "$BRANCH")' as a branch name"

WORKTREE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOKS_DIR="${WORKTREE_DIR%/skills/worktree/scripts}/hooks/scripts"
# find-workshop.sh skips resolution when PROJECT_ROOT is already set, so an
# inherited value would point this script at the wrong project.
unset PROJECT_ROOT
# shellcheck disable=SC1091
source "$HOOKS_DIR/find-workshop.sh" >/dev/null && [ -d "${PROJECT_ROOT:-}.craft" ] \
  || die "no Craft project found in this folder"

PROJECT=$(cd "$PROJECT_ROOT" && pwd -P) || die "the project folder cannot be opened"
# Resolved through every link, so a worktree made from a worktree names the original.
REAL_CRAFT=$(cd "$PROJECT/.craft" && pwd -P) || die "the project's .craft cannot be opened"
TOP=$(git -C "$PROJECT" rev-parse --show-toplevel) || die "the project is not in a git repository"
# The project's folder from the repository's top: empty, or ending in a slash.
PREFIX=$(git -C "$PROJECT" rev-parse --show-prefix) || die "the project is not in a git repository"
COMMON=$(cd "$PROJECT" && cd "$(git rev-parse --git-common-dir)" && pwd -P) \
  || die "the repository's git folder cannot be opened"

# git lists the repository's own folder first.
LISTING=$(git -C "$PROJECT" worktree list --porcelain) || die "git could not list the worktrees"
MAIN="${LISTING%%$'\n'*}"
MAIN="${MAIN#worktree }"
if [ "$(printf '%s\n' "$LISTING" | sed -n '2p')" != "bare" ]; then
  # For a submodule git names a folder inside another repository's git folder.
  [ "$(git -C "$MAIN" rev-parse --is-inside-work-tree)" = "true" ] \
    || die "git does not name a checkout as this repository's own folder (a submodule, or a separate git folder)"
fi
DEST="$MAIN-worktrees/$NAME"

case "$START" in -*) die "'$(shown "$START")' is not a branch" ;; esac
# git reads a shared name as the tag, so the local and remote branch are asked first.
START_COMMIT=$(git -C "$PROJECT" rev-parse --verify --quiet "refs/heads/$START^{commit}" \
  || git -C "$PROJECT" rev-parse --verify --quiet "refs/remotes/$START^{commit}" \
  || git -C "$PROJECT" rev-parse --verify --quiet "$START^{commit}") \
  || die "no branch or commit named '$(shown "$START")'"

[ ! -e "$DEST" ] && [ ! -L "$DEST" ] || die "$(shown "$DEST") is already there"
# git would quietly call a second worktree of this name <name>1.
[ ! -e "$COMMON/worktrees/$NAME" ] \
  || die "git already has a worktree named '$NAME' (git worktree list shows them, git worktree prune forgets deleted ones)"

CRAFT_PATH="${PREFIX}.craft"

# Of two runs for one branch only one can create it, and of two for one folder
# only one can make it. The other takes back what it made.
git -C "$MAIN" branch --no-track "$BRANCH" "$START_COMMIT" \
  || die "the branch '$(shown "$BRANCH")' could not be created (is there one already?)"
MADE_BRANCH=1
# A disk that ignores letter case files the branch under an existing folder's spelling.
git -C "$MAIN" for-each-ref --format='%(refname)' refs/heads | grep -xF "refs/heads/$BRANCH" >/dev/null \
  || die "git stored the branch '$(shown "$BRANCH")' under another spelling, because a branch folder that differs only in letter case is already there (use that folder's spelling in the branch name)"
stop_here
if [ ! -d "${DEST%/*}" ]; then
  mkdir -p "${DEST%/*}" || die "$(shown "${DEST%/*}") could not be made"
  MADE_PARENT=1
fi
stop_here
# Python, not mkdir: Ubuntu 26.04's mkdir also succeeds when another run made the
# folder a moment before. The hook keeps a failure to one line, as mkdir prints it.
python3 -c 'import os, sys; sys.excepthook = lambda t, e, tb: print("mkdir: %s: %s" % (sys.argv[1], getattr(e, "strerror", t.__name__)), file=sys.stderr); os.mkdir(sys.argv[1])' "$DEST" \
  || die "$(shown "$DEST") could not be made"
MADE_DEST=1
stop_here
git -C "$MAIN" worktree add -q --no-checkout "$DEST" "$BRANCH" \
  || die "git could not add the worktree"
MADE_WORKTREE=1
stop_here
GIT_DIR_NEW=$(git -C "$DEST" rev-parse --absolute-git-dir) || die "git could not add the worktree"

# A backslash before each character git reads as a pattern.
pattern_text() { printf '%s' "$1" | sed 's/[[\*?]/\\&/g'; }

# Git is told to leave .craft out of every worktree, so the link can take its
# place. That holds for a project that does not commit its .craft too: once some
# branch does, merging it would swap the link for a real folder, and putting the
# link back by hand makes the next commit delete the project's .craft files.
mkdir -p "$GIT_DIR_NEW/info" || die "the worktree's git folder cannot be written"
# A main folder that checks out only some folders hands its list to the worktree.
KEEP='/*'
if [ "$(git -C "$DEST" config --type=bool core.sparseCheckout)" = "true" ] \
  && [ -s "$GIT_DIR_NEW/info/sparse-checkout" ]; then
  KEEP=$(cat "$GIT_DIR_NEW/info/sparse-checkout") || die "the worktree's git folder cannot be read"
fi
# init can fail harmlessly when the repository has no files at its top.
git -C "$DEST" sparse-checkout init --no-cone
printf '%s\n' "$KEEP" "!/$(pattern_text "$CRAFT_PATH")/" \
  | git -C "$DEST" sparse-checkout set --no-cone --stdin \
  || die "git could not leave .craft out of the worktree (sparse-checkout failed)"
# Without this git brings the files back once something is at their path.
git -C "$DEST" config --worktree sparse.expectFilesOutsideOfPatterns true \
  || die "git could not leave .craft out of the worktree (the setting was refused)"

# Judged by what is on disk: a post-checkout hook that fails makes git exit 1
# with every file in place.
git -C "$DEST" checkout -q "$BRANCH"
git -C "$DEST" diff-index --cached --quiet "$START_COMMIT" \
  && MISSING=$(git -C "$DEST" ls-files --deleted) && [ -z "$MISSING" ] \
  || die "git did not put the files of '$(shown "$START")' in the worktree"

# Keep git from offering the link, through the exclude file every worktree shares.
# The lines name this project's .craft only, so another project in the repository
# reads as it did. Up to two lines are written:
#   /<project>.craft    hides the link. A line ending in a slash covers a folder only.
#   !/<project>.craft/  keeps a real .craft folder showing, so a project that commits
#                       its .craft, now or later, still sees its new stories in git.
# The "!" line would also un-hide a .craft that only this machine ignores, so it is
# left out there.
EXCLUDE="$COMMON/info/exclude"
OWN="/$(pattern_text "$CRAFT_PATH")"

# Says where the rule that ignores the real .craft is: "machine" for the global
# ignore file or the exclude file, "project" for a .gitignore in the repository,
# and nothing when no rule ignores it.
craft_ignored_by() {
  local source="" pattern=""
  # -v names the file the rule is in, and -z gives that name unquoted.
  { IFS= read -r -d '' source; IFS= read -r -d '' _; IFS= read -r -d '' pattern; } \
    < <(printf '%s\0' "${REAL_CRAFT##*/}" \
      | git -C "${REAL_CRAFT%/*}" check-ignore --no-index -v -z --stdin 2>/dev/null)
  # No rule, or a rule that brings .craft back: nothing ignores it.
  case "$pattern" in '' | '!'*) return 0 ;; esac
  case "$source" in
    # git names a global file by its full path, even one called .gitignore,
    /* | [A-Za-z]:/*) echo machine ;;
    # and a project's own from the repository's top. That file outranks the "!" line.
    .gitignore | */.gitignore) echo project ;;
    # What is left is the exclude file itself.
    *) echo machine ;;
  esac
}

# True when the exclude file already holds the lines wanted: the first one, and
# for two, the "!" line somewhere after it. A Windows line ending is not counted.
already_excluded() { # <how many lines are wanted>
  # Read through the environment: awk -v would take the backslashes out.
  own="$OWN" want="$1" awk '
    { sub(/\r$/, "") }
    $0 == ENVIRON["own"] { first = 1 }
    first && $0 == "!" ENVIRON["own"] "/" { second = 1 }
    END { exit !(ENVIRON["want"] == 1 ? first : second) }
  ' "$EXCLUDE" 2>/dev/null
}

# Adds whole lines at the end, after a line break when the file's last line has none.
add_exclude() { # <line>...
  if [ -s "$EXCLUDE" ] && [ -n "$(tail -c 1 "$EXCLUDE")" ]; then
    printf '\n' >> "$EXCLUDE" || return 1
  fi
  printf '%s\n' "$@" >> "$EXCLUDE"
}

WANTED=("$OWN" "!$OWN/")
[ "$(craft_ignored_by)" != machine ] || WANTED=("$OWN")
mkdir -p "$COMMON/info" || die "git's exclude file cannot be written"
already_excluded "${#WANTED[@]}" || add_exclude "${WANTED[@]}" \
  || die "git's exclude file cannot be written"

LINK_HOME="$DEST/$PREFIX"
LINK_HOME="${LINK_HOME%/}"
# A folder on the way there can be a link in the start branch, leading outside.
# The deepest one already there is asked, so nothing is made outside.
NEAR="$LINK_HOME"
while [ ! -e "$NEAR" ] && [ ! -L "$NEAR" ]; do NEAR="${NEAR%/*}"; done
FOLDER=$(cd "$NEAR" && pwd -P) || die "the project's folder could not be opened in the worktree"
case "$FOLDER/" in
  "$(cd "$DEST" && pwd -P)"/*) ;;
  *) die "the project's folder in '$(shown "$START")' leads outside the worktree" ;;
esac
mkdir -p "$LINK_HOME" || die "the project's folder could not be made in the worktree"
FOLDER=$(cd "$LINK_HOME" && pwd -P) || die "the project's folder could not be opened in the worktree"
# ln would put the link inside a .craft folder that is already there.
[ ! -e "$FOLDER/.craft" ] && [ ! -L "$FOLDER/.craft" ] \
  || die "git put a .craft of its own in the worktree, so the real one cannot be linked"
# Named only from here on, so the cleanup takes away this call's link and no other.
LINK="$FOLDER/.craft"
ln -s "$REAL_CRAFT" "$LINK" && [ "$(readlink "$LINK")" = "$REAL_CRAFT" ] \
  || die ".craft could not be linked into the worktree (on Windows, links need Developer Mode turned on)"
# A .gitignore line that brings .craft back, such as "!.craft", outranks the exclude
# file. "git add -A" would then commit the link in place of the project's .craft files.
SEEN=$(git -C "$FOLDER" ls-files --others --exclude-standard -- .craft) && [ -z "$SEEN" ] \
  || die "git would commit the link to .craft, because a .gitignore in '$(shown "$START")' has a line that brings .craft back, such as '!.craft'. Ending that line with a slash, '!.craft/', keeps the folder in git and leaves the link out"
stop_here

DONE=1
# Kept in this session's own folder, so session-start.sh can name the worktree again
# after a compaction. Nothing depends on it: the worktree is made either way.
# shellcheck disable=SC1091
source "$HOOKS_DIR/session-dir.sh"
SESSION_DIR=$(session_dir_make "$PROJECT" "${CLAUDE_CODE_SESSION_ID:-}") \
  && printf '%s %s\n' "$NAME" "$FOLDER" >> "$SESSION_DIR/worktrees"
printf 'worktree: %s\nfolder: %s\nbranch: %s from %s\n' "$NAME" "$FOLDER" "$BRANCH" "$START" >&3

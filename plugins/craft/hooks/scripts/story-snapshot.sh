#!/usr/bin/env bash
# story-snapshot.sh - name moments of a story's build, then show what changed
# between any two of them.
#
# A story is built by several hands: builders build chunks, then a finisher
# completes the story. A reviewer needs to see exactly what changed between two
# moments, without carrying snapshot ids around. The caller names the story; the
# script finds its snapshots in the story's event log.
#
# Every .craft/ under the project root, its own and any sub-project's, is left
# out on purpose (craft-out.sh, which fix-checks.sh reads too). Craft's state
# folder is per-machine, and no changed-files list reports it. Nothing under a
# .craft/ - the story file, rule files, state, anything - is listed or put in
# the diff, whether the project tracks .craft/ in git or ignores it.
#
# Paths. The story file is <project-root>/.craft/cycles/<cycle>/stories/<story>.md,
# or <project-root>/.craft/backlog/<story>.md for a backlog story built where it is.
# Its event log is <build folder>/.events/<story>.jsonl, the story's own cycle
# folder or the backlog (story_build_dir in story-cycle.sh); a story in neither
# is refused.
# start-story.sh writes the "start" snapshot there when the story starts, as the event
#   {"timestamp":"...","type":"story_snapshot","story":"<story>","data":{"snapshot":"<tree id>"}}
# "start" means the LAST line of the log that carries "snapshot":"<hex>" (the
# same last-one-wins rule the build uses to read it back). This script never
# writes that event and never writes a line that carries that pattern.
#
#   story-snapshot.sh take <story-file> <project-root> <name>
#       Records a snapshot of the working tree as <name> (lowercase letters,
#       digits and hyphens, starting with a letter or digit, for example
#       chunk-1). The names "start" (the build's own) and "now" (what "to"
#       prints for the working tree) are refused. The snapshot is taken by
#       "fix-checks.sh snapshot <project-root>" (same folder): tracked and
#       untracked files, ignored files and every .craft/ left out. One event is
#       appended to the story's log:
#         {"timestamp":"...","type":"story_snapshot_named","story":"<story>",
#          "data":{"name":"<name>","tree":"<tree id>"}}
#       Once per name per start: when the log already has a snapshot with this
#       name after the story's newest start line, nothing is taken. A story
#       started again begins a new set of names; a resume adds no start line,
#       so its names stay taken. When several lines carry a name, the last one
#       is used. After appending, the log is read back and the new
#       line must be there.
#       Prints one line: "taken: <name>", or "kept: <name>" when the name was
#       already taken.
#
#   story-snapshot.sh changes <story-file> <project-root> [<from>] [<to>]
#       Shows what changed between two moments of the story. <from> and <to>
#       are "start" or a name given to take. <from> omitted: the story's newest
#       recorded snapshot, named or start. <to> omitted: the working tree as it
#       is now (a fresh snapshot that is not recorded). Prints, in this order:
#         story: <story name>
#         from: <from name>
#         to: <to name, or "now">
#         changed: <N> files, +<added> -<deleted>
#           <path>  +<a> -<d>
#           <path>  +<a> -<d> (new)
#           <path>  +<a> -<d> (deleted)
#         diff: <absolute path to the diff file, or "none">
#       The list and the diff cover product files only: everything under the
#       project root outside every .craft/. A binary file says "binary" where the
#       counts go. Paths are relative to the project root, printed as they are
#       (a path with a space works). A project root below the git root works.
#       The diff file is a full unified diff of the same files, named
#       changes.diff, in a new folder made by mktemp -d outside the project.
#       When nothing changed the count line reads "changed: 0 files, +0 -0"
#       and the last line is "diff: none".
#
# What it writes: git objects (snapshot trees), one event line per take, and
# for "changes" the diff folder. It never changes or restores a project file,
# the index or the log's earlier lines. Git prunes unreachable objects on its
# own schedule; this script never prunes anything.
#
# Exit 0: it ran, including "nothing changed" and "kept".
# Exit 2: a bad call, a missing story file, a folder that is not in a git
#   repository, a tree git cannot read, or a record that did not reach the log.
#   One message on stderr starting "story-snapshot:". With no command or an
#   unknown one this header is printed and the exit is 2.
# Exit 3: the snapshot asked for is not in the story's log, or its tree is gone
#   from git. One line on stderr, nothing on stdout.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FIX_CHECKS="$SCRIPT_DIR/fix-checks.sh"
APPEND_EVENT="$SCRIPT_DIR/append-event.sh"
# shellcheck source=craft-out.sh
source "$SCRIPT_DIR/craft-out.sh"

usage() { # prints the header above
  awk 'NR > 1 { if ($0 !~ /^#/) exit; sub(/^# ?/, ""); print }' "$0"
}

fail() { echo "story-snapshot: $*" >&2; exit 2; }
missing() { echo "story-snapshot: $*" >&2; exit 3; }

CMD="${1:-}"
case "$CMD" in
  take)    [ "$#" -eq 4 ] || fail "usage: story-snapshot.sh take <story-file> <project-root> <name>" ;;
  changes) { [ "$#" -ge 3 ] && [ "$#" -le 5 ]; } || fail "usage: story-snapshot.sh changes <story-file> <project-root> [<from>] [<to>]" ;;
  *)       usage; exit 2 ;;
esac

STORY_ARG="$2"
ROOT_ARG="$3"
[ -d "$ROOT_ARG" ] || fail "not a folder: $ROOT_ARG"
# story-readiness.sh prints story paths from the project root. When one is not
# found from the current folder, look for it under the project root.
if [ ! -f "$STORY_ARG" ] && [ -f "$ROOT_ARG/$STORY_ARG" ]; then
  STORY_ARG="$ROOT_ARG/$STORY_ARG"
fi
[ -f "$STORY_ARG" ] || fail "no story file at: $STORY_ARG"

ROOT="$(cd "$ROOT_ARG" && pwd -P)"
STORY_DIR="$(cd "$(dirname "$STORY_ARG")" && pwd)"
STORY_FILE="$STORY_DIR/$(basename "$STORY_ARG")"
STORY_NAME="$(basename "$STORY_FILE" .md)"
# The story's project root is read from its path as given (story-cycle.sh), so a
# .craft linked in from another checkout leaves this checkout the project.
# shellcheck source=story-cycle.sh
source "$SCRIPT_DIR/story-cycle.sh"
_own="$(story_project_dir "$STORY_ARG")"
if [ -n "$_own" ] && [ -d "$_own" ] && [ "$(cd "$_own" && pwd -P)" != "$ROOT" ]; then
  fail "the story's project root is $_own, and this was run for $ROOT_ARG: run it for the story's own project root"
fi

cd "$ROOT"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
  || fail "not inside a git repository: $ROOT"

# shellcheck source=story-cycle.sh
source "$SCRIPT_DIR/story-cycle.sh"
BUILD_DIR="$(story_build_dir "$STORY_FILE")"
[ -n "$BUILD_DIR" ] || fail "the story file is not in a cycle's stories folder or the backlog: $STORY_FILE"
EVENTS_DIR="$BUILD_DIR/.events"
LOG="$EVENTS_DIR/$STORY_NAME.jsonl"

TREE_RX='^[0-9a-f]{40,64}$'
NAME_RX='^[a-z0-9][a-z0-9-]*$'
valid_name() { [[ "$1" =~ $NAME_RX ]]; }

# --- The listing, in python3: git's two -z outputs joined by path. ---
IFS= read -r -d '' PYCODE <<'PYEOF' || true
import os, subprocess, sys, tempfile

ROOT = os.environ["SS_ROOT"]
A, B = os.environ["SS_FROM_TREE"], os.environ["SS_TO_TREE"]
SPEC = ["."] + os.environ["SS_CRAFT_OUT"].split("\n")
BASE = ["-c", "core.quotePath=false", "diff", "--no-ext-diff", "--no-textconv", "--no-renames", "--relative"]


def git(args):
    p = subprocess.run(["git"] + BASE + args + [A, B, "--"] + SPEC, cwd=ROOT,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if p.returncode != 0:
        sys.stderr.write("story-snapshot: git diff failed: %s\n" % p.stderr.decode("utf-8", "replace").strip())
        sys.exit(2)
    return p.stdout


def split_z(raw):
    toks = raw.decode("utf-8", "surrogateescape").split("\0")
    if toks and toks[-1] == "":
        toks.pop()
    return toks


st = split_z(git(["-z", "--name-status"]))
status = {}
order = []
for i in range(0, len(st) - 1, 2):
    status[st[i + 1]] = st[i][:1]
    order.append(st[i + 1])
nums = {}
for tok in split_z(git(["-z", "--numstat"])):
    parts = tok.split("\t", 2)
    if len(parts) == 3:
        nums[parts[2]] = None if parts[0] == "-" else (int(parts[0]), int(parts[1]))

out = ["story: " + os.environ["SS_STORY_NAME"], "from: " + os.environ["SS_FROM_LABEL"],
       "to: " + os.environ["SS_TO_LABEL"]]
files = [(p, status[p], nums.get(p)) for p in order]
out.append("changed: %d files, +%d -%d" % (len(files), sum(c[0] for _, _, c in files if c),
                                          sum(c[1] for _, _, c in files if c)))
for p, s, c in files:
    out.append("  %s  %s%s" % (p, "binary" if c is None else "+%d -%d" % c, {"A": " (new)", "D": " (deleted)"}.get(s, "")))

body = git(["--no-color", "--src-prefix=a/", "--dst-prefix=b/"]) if files else b""
if body.strip():
    folder = os.path.abspath(tempfile.mkdtemp(prefix="story-snapshot-"))
    path = os.path.join(folder, "changes.diff")
    with open(path, "wb") as fh:
        fh.write(body)
    out.append("diff: " + path)
else:
    out.append("diff: none")
sys.stdout.buffer.write(("\n".join(out) + "\n").encode("utf-8", "surrogateescape"))
PYEOF

# craft-out.sh's patterns, one per line, for the listing's every git read.
SS_CRAFT_OUT="$(printf '%s\n' "${CRAFT_OUT[@]}")"
export SS_ROOT="$ROOT" SS_STORY_NAME="$STORY_NAME" SS_CRAFT_OUT

# --- Reading the log ---

# The line of the log for a named snapshot, or nothing. A name counts only when
# its line comes after the newest start line (each start of the story begins a
# new set of names), and the last such line is the one used.
named_line() {
  [ -f "$LOG" ] || return 0
  awk -v n="\"name\":\"$1\"" '
    match($0, /"snapshot":"[0-9a-f]*"/) { l = ""; next }
    index($0, "\"type\":\"story_snapshot_named\"") && index($0, n) { l = $0 }
    END { if (l != "") print l }' "$LOG"
}

# The last line carrying "snapshot":"<hex>" (the build's rule), or nothing.
start_line() {
  [ -f "$LOG" ] || return 0
  awk 'match($0, /"snapshot":"[0-9a-f]*"/) { l = $0 } END { if (l != "") print l }' "$LOG"
}

# The last line that records any snapshot, named or start, or nothing.
newest_line() {
  [ -f "$LOG" ] || return 0
  awk 'index($0, "\"type\":\"story_snapshot_named\"") || match($0, /"snapshot":"[0-9a-f]*"/) { l = $0 }
       END { if (l != "") print l }' "$LOG"
}

field() { # <line> <key>
  printf '%s\n' "$1" | sed -n "s/.*\"$2\":\"\\([^\"]*\\)\".*/\\1/p"
}

# Sets R_LABEL R_TREE for a snapshot label ("" = the newest).
# Exits 3 when the log does not hold it or git no longer has its tree.
resolve() {
  local want="$1" line=""
  R_LABEL="$want"; R_TREE=""
  case "$want" in
    start)
      line="$(start_line)"
      [ -n "$line" ] || missing "story $STORY_NAME has no start snapshot in its log"
      ;;
    "")
      line="$(newest_line)"
      [ -n "$line" ] || missing "story $STORY_NAME has no snapshot in its log"
      if [[ "$line" == *'"type":"story_snapshot_named"'* ]]; then
        R_LABEL="$(field "$line" name)"
      else
        R_LABEL="start"
      fi
      ;;
    *)
      line="$(named_line "$want")"
      [ -n "$line" ] || missing "no snapshot named $want in the log of story $STORY_NAME"
      ;;
  esac
  if [ "$R_LABEL" != "start" ]; then
    R_TREE="$(field "$line" tree)"
  else
    R_TREE="$(printf '%s\n' "$line" | sed -n 's/.*"snapshot":"\([0-9a-f]*\)".*/\1/p')"
  fi
  if [ -z "$R_TREE" ] || ! git cat-file -e "${R_TREE}^{tree}" 2>/dev/null; then
    missing "the tree of snapshot $R_LABEL is gone from git (${R_TREE:-no id recorded})"
  fi
}

take_snapshot() {
  local t
  t="$("$FIX_CHECKS" snapshot "$ROOT")" || fail "could not take a snapshot of $ROOT"
  [[ "$t" =~ $TREE_RX ]] || fail "fix-checks.sh gave no tree id for $ROOT"
  printf '%s\n' "$t"
}

# --- take ---
if [ "$CMD" = "take" ]; then
  NAME="$4"
  valid_name "$NAME" || fail "a snapshot name is lowercase letters, digits and hyphens: $NAME"
  [ "$NAME" != "start" ] || fail "the name start is the build's own snapshot; choose another"
  [ "$NAME" != "now" ] || fail "the name now is what changes prints for the working tree; choose another"

  if [ -n "$(named_line "$NAME")" ]; then
    echo "kept: $NAME"
    exit 0
  fi

  TREE="$(take_snapshot)"

  "$APPEND_EVENT" "$EVENTS_DIR" story_snapshot_named "$STORY_NAME" \
    name="$NAME" tree="$TREE" || true

  LINE="$(named_line "$NAME")"
  if [ -z "$LINE" ] || [[ "$LINE" != *"\"tree\":\"$TREE\""* ]]; then
    fail "the snapshot $NAME was not written to $LOG"
  fi
  echo "taken: $NAME"
  exit 0
fi

# --- changes ---
FROM="${4:-}"
TO="${5:-}"
for n in "$FROM" "$TO"; do
  [ "$n" != "now" ] || fail "leave <to> out to compare with the working tree as it is now"
  [ -z "$n" ] || [ "$n" = "start" ] || valid_name "$n" || fail "not a snapshot name: $n"
done

resolve "$FROM"
SS_FROM_LABEL="$R_LABEL"; SS_FROM_TREE="$R_TREE"
if [ -n "$TO" ]; then
  resolve "$TO"
  SS_TO_LABEL="$R_LABEL"; SS_TO_TREE="$R_TREE"
else
  SS_TO_LABEL="now"; SS_TO_TREE="$(take_snapshot)"
fi

export SS_FROM_LABEL SS_FROM_TREE SS_TO_LABEL SS_TO_TREE

python3 -I -c "$PYCODE"

#!/bin/bash
# Create-cycle: Create a new cycle directory and files
# Usage: create-cycle.sh [--values <file>|-] <cycle-name> [cycle-title] [cycle-target] [project-root] [source-concepts]
#                        [source-issue] [authorized-stage] [go-author] [go-date]
#   project-root:    the project folder. "." or empty means the project this
#                    terminal is in, found the way the hooks find it: at a
#                    monorepo top, this terminal's own /craft:project pick (read
#                    through CLAUDE_CODE_SESSION_ID). A terminal at a top with
#                    no pick is refused with nothing made, for "." and for any
#                    sub-project it names; the top named outright is used. With
#                    no project found, "." is the current folder.
#   source-concepts: optional comma-separated planning doc paths (e.g.,
#                    "planning/04-company-onboarding.md" or
#                    "planning/a.md,planning/b.md"). Written to cycle.yaml
#                    as source_concept field. Empty -> source_concept: [].
#   source-issue:    optional tracker issue key. When set with a stage, four
#                    one-line single-quoted keys follow source_concept in
#                    cycle.yaml: source_issue, authorized_stage, go_author,
#                    go_date. With no stage (the issue had no Go) only
#                    source_issue follows. Empty or absent -> cycle.yaml is
#                    exactly as without them.
#   authorized-stage: plan | build | build and open the PR (needs an issue; a
#                    hold Go creates no cycle).
#   go-author, go-date: the tracker's record of the Go that granted the stage;
#                    need a stage; required for both build stages, optional
#                    for plan.
#   --values <file>: the first two arguments; the title (and optionally the
#                    target) come from a values file (see cycle_values.py), so
#                    ticket text is never typed into a shell command. Then
#                    cycle-title and cycle-target must be empty. The title keeps
#                    its "Cycle NN: " label.
#   --values -:      the same values, read once from standard input. A prompt
#                    passes them as a here-document whose quoted end marker is
#                    made fresh for each call, so the text is never typed into
#                    the shell command line (the here-document carries it), and
#                    no file is shared between terminals.
#
# title and target are written as one-line single-quoted values, each ' doubled.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Templates sit in the plugin's templates folder, named from this script's own
# folder (hooks/scripts), because the Bash tool does not export the plugin root variable.
TEMPLATES_DIR="${SCRIPT_DIR%/hooks/scripts}/templates"

# Arguments
VALUES_FILE=""
if [ "$1" = "--values" ]; then
  if [ -z "$2" ]; then
    echo "Error: --values needs a file"
    exit 1
  fi
  VALUES_FILE="$2"
  shift 2
  if [ -n "$2" ] || [ -n "$3" ]; then
    echo "Error: with --values, the title and target come from the file; pass them empty"
    exit 1
  fi
fi

# Values on standard input are read once, here, before any other command can
# read from it; the text stays in a variable and only ever reaches cycle_values.py
# through printf '%s', so the shell never interprets it. The x keeps trailing
# newlines.
VALUES_TEXT=""
if [ "$VALUES_FILE" = "-" ]; then
  VALUES_TEXT=$(cat; printf x); VALUES_TEXT="${VALUES_TEXT%x}"
fi
# cycle_values.py <args>, with the values on its standard input when they came
# on this script's.
cycle_values() {
  if [ "$VALUES_FILE" = "-" ]; then
    printf '%s' "$VALUES_TEXT" | python3 "$SCRIPT_DIR/cycle_values.py" "$@"
  else
    python3 "$SCRIPT_DIR/cycle_values.py" "$@"
  fi
}

CYCLE_NAME="$1"
CYCLE_TITLE="${2:-$CYCLE_NAME}"
CYCLE_TARGET="${3:-TBD}"
PROJECT_ROOT="${4:-.}"
SOURCE_CONCEPTS="${5:-}"
SOURCE_ISSUE="${6:-}"
GRANTED_STAGE="${7:-}"
GO_BY="${8:-}"
GO_DATE="${9:-}"

# Normalize PROJECT_ROOT
PROJECT_ROOT="${PROJECT_ROOT%/}"
if [ -z "$PROJECT_ROOT" ]; then
  PROJECT_ROOT="."
fi

# This terminal's project, found the way the hooks find it. A terminal at a
# monorepo top with no pick makes no cycle in a sub-project, whatever the call
# names, nor for "." (the refusal captures use): it changes nothing until the
# user picks one. The top named outright is used as given. From any other
# terminal a named project is used as given (place-story.sh names the story's
# own), and "." is this terminal's project: at a monorepo top, the pick. With no
# project found, "." is the current folder.
NAMED_ROOT="$PROJECT_ROOT"
unset PROJECT_ROOT
if source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1 && [ -n "${PROJECT_ROOT:-}" ]; then
  if craft_refuse_monorepo_top "a cycle" "$NAMED_ROOT"; then exit 1; fi
  HERE_ROOT="${PROJECT_ROOT%/}"
else
  HERE_ROOT="."
fi
if [ "$NAMED_ROOT" = "." ]; then PROJECT_ROOT="$HERE_ROOT"; else PROJECT_ROOT="$NAMED_ROOT"; fi

if [ -z "$CYCLE_NAME" ]; then
  echo "Error: Cycle name required"
  echo "Usage: create-cycle.sh <cycle-name> [cycle-title] [cycle-target] [project-root] [source-concepts] [source-issue] [authorized-stage] [go-author] [go-date]"
  exit 1
fi

yaml_quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/''/g")"; }

# A title or target is one line, cleaned by the same rule the values file gets:
# each line break or control character becomes one space.
one_line() { printf '%s' "$1" | python3 "$SCRIPT_DIR/cycle_values.py" clean; }
CYCLE_TITLE=$(one_line "$CYCLE_TITLE")
CYCLE_TARGET=$(one_line "$CYCLE_TARGET")

# Build source_concept YAML value (flow list with single-quoted items)
# Empty -> "[]"; comma-separated paths -> "['path1', 'path2']"
# Single-quoted items tolerate commas, brackets, and spaces in paths.
if [ -n "$SOURCE_CONCEPTS" ]; then
  QUOTED=""
  IFS=',' read -ra PATHS <<< "$SOURCE_CONCEPTS"
  for path in "${PATHS[@]}"; do
    # Trim leading/trailing whitespace
    path=$(echo "$path" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    # Skip empty entries (e.g., trailing comma or "a,,b")
    if [ -z "$path" ]; then continue; fi
    if [ -n "$QUOTED" ]; then QUOTED="${QUOTED}, "; fi
    QUOTED="${QUOTED}'${path}'"
  done
  if [ -n "$QUOTED" ]; then
    SOURCE_CONCEPT_YAML="[${QUOTED}]"
  else
    SOURCE_CONCEPT_YAML="[]"
  fi
else
  SOURCE_CONCEPT_YAML="[]"
fi

# Validate the tracker source before anything is created: a rejected call must
# leave no directory behind, which would take a cycle number.
tracker_error() { echo "Error: $1"; exit 1; }

for value in "$SOURCE_ISSUE" "$GRANTED_STAGE" "$GO_BY" "$GO_DATE"; do
  case "$value" in
    *$'\n'*|*$'\r'*) tracker_error "tracker source values must be single-line" ;;
  esac
done

if [ -z "$SOURCE_ISSUE" ]; then
  if [ -n "$GRANTED_STAGE" ] || [ -n "$GO_BY" ] || [ -n "$GO_DATE" ]; then
    tracker_error "a stage, Go author or Go date needs a source issue"
  fi
else
  case "$GRANTED_STAGE" in
    "")
      if [ -n "$GO_BY" ] || [ -n "$GO_DATE" ]; then
        tracker_error "a Go author or Go date needs an authorized stage"
      fi
      ;;
    hold) tracker_error "a hold Go creates no cycle, so nothing is created for $SOURCE_ISSUE" ;;
    plan) ;;
    build|"build and open the PR")
      if [ -z "$GO_BY" ] || [ -z "$GO_DATE" ]; then
        tracker_error "stage '$GRANTED_STAGE' needs the Go's author and date; no Go record, no build"
      fi
      ;;
    *) tracker_error "unknown stage '$GRANTED_STAGE' (use plan, build or build and open the PR)" ;;
  esac
fi

# A bad values file must leave no directory behind either.
if [ -n "$VALUES_FILE" ]; then
  if ! values_error=$(cycle_values check "$VALUES_FILE" --need title 2>&1); then
    tracker_error "${values_error#cycle_values.py: }"
  fi
fi

# Ensure .craft exists
if [ ! -d "${PROJECT_ROOT}/.craft" ]; then
  echo "Error: .craft directory not found at ${PROJECT_ROOT}. Run /craft:init first."
  exit 1
fi

# The number and the folder are one step under the project's cycle lock
# (story-lock.sh), so two terminals creating a cycle at once never share a
# number. The number is one above the highest in use, as create-story.sh numbers
# stories, so a deleted cycle's number is never given again. A terminal that
# finds the lock held waits a few seconds; a lock left by a crash does not count.
# shellcheck source=story-lock.sh
source "$SCRIPT_DIR/story-lock.sh"
CYCLE_LOCK="${PROJECT_ROOT}/.craft/.cycle-lock"
lock_tries=0
while :; do
  lock_rc=0; lock_try "$CYCLE_LOCK" || lock_rc=$?
  case "$lock_rc" in
    0) trap 'lock_release "$CYCLE_LOCK"' EXIT; break ;;
    2) echo "Error: could not take the cycle lock ($CYCLE_LOCK); nothing was made"; exit 1 ;;
    1) sleep 0.5 ;;
  esac
  lock_tries=$((lock_tries + 1))
  if [ "$lock_tries" -ge 10 ]; then
    echo "Error: another terminal is creating a cycle in this project right now; nothing was made. Try again in a moment."
    exit 1
  fi
done
highest=$(ls -d "${PROJECT_ROOT}/.craft/cycles"/*/ 2>/dev/null | sed 's|/$||; s|.*/||' | grep -o '^[0-9]*' | sed 's/^0*//' | sort -n | tail -1)
cycle_num=$(( ${highest:-0} + 1 ))
cycle_dir="${PROJECT_ROOT}/.craft/cycles/${cycle_num}-${CYCLE_NAME}"

# Format title with cycle number (e.g., "Cycle 08: Stability & Quality")
CYCLE_TITLE="Cycle $(printf '%02d' $cycle_num): $CYCLE_TITLE"

# Create cycle directory; once it exists its number is taken, and the lock goes.
mkdir -p "$cycle_dir/stories"
lock_release "$CYCLE_LOCK"

# Get current date
DATE=$(date +%Y-%m-%d)

# Placeholders are filled by awk reading the values from the environment, so
# no value (title, target, a path in source_concept) is ever part of a program
# text and backslashes, & and | stay literal. Each template line carries one
# placeholder; replaced text is never scanned again.
CYCLE_TITLE_YAML=$(yaml_quote "$CYCLE_TITLE")
CYCLE_TARGET_YAML=$(yaml_quote "$CYCLE_TARGET")

# Create cycle.yaml from template
if [ -f "$TEMPLATES_DIR/cycle.yaml" ]; then
  CC_CYCLE_NAME="$CYCLE_NAME" CC_CYCLE_TITLE="$CYCLE_TITLE_YAML" CC_DATE="$DATE" \
  CC_CYCLE_TARGET="$CYCLE_TARGET_YAML" CC_CYCLE_FOCUS="TBD" CC_GOAL_1="TBD" \
  CC_SOURCE_CONCEPT="$SOURCE_CONCEPT_YAML" awk '
    {
      line = $0
      out = ""
      while (match(line, /\{\{[A-Z_0-9]+\}\}/)) {
        name = substr(line, RSTART + 2, RLENGTH - 4)
        out = out substr(line, 1, RSTART - 1)
        if (name == "CYCLE_NAME") out = out ENVIRON["CC_CYCLE_NAME"]
        else if (name == "CYCLE_TITLE") out = out ENVIRON["CC_CYCLE_TITLE"]
        else if (name == "DATE") out = out ENVIRON["CC_DATE"]
        else if (name == "CYCLE_TARGET") out = out ENVIRON["CC_CYCLE_TARGET"]
        else if (name == "CYCLE_FOCUS") out = out ENVIRON["CC_CYCLE_FOCUS"]
        else if (name == "GOAL_1") out = out ENVIRON["CC_GOAL_1"]
        else if (name == "SOURCE_CONCEPT") out = out ENVIRON["CC_SOURCE_CONCEPT"]
        else out = out substr(line, RSTART, RLENGTH)
        line = substr(line, RSTART + RLENGTH)
      }
      print out line
    }
  ' "$TEMPLATES_DIR/cycle.yaml" > "$cycle_dir/cycle.yaml"
else
  # Fallback: create minimal cycle.yaml
  {
    printf 'name: %s\n' "$CYCLE_NAME"
    printf 'title: %s\n' "$CYCLE_TITLE_YAML"
    printf 'status: planning\ncreated: %s\nupdated: %s\n' "$DATE" "$DATE"
    printf 'target: %s\n' "$CYCLE_TARGET_YAML"
    printf 'focus: TBD\nsource_concept: %s\n\ngoals:\n  - TBD\n' "$SOURCE_CONCEPT_YAML"
  } > "$cycle_dir/cycle.yaml"
fi

# Tracker source: insert the record lines right after source_concept.
# Values are read from the environment so awk never expands backslashes.
if [ -n "$SOURCE_ISSUE" ]; then
  TRACKER_BLOCK="source_issue: $(yaml_quote "$SOURCE_ISSUE")"
  if [ -n "$GRANTED_STAGE" ]; then
    TRACKER_BLOCK="$TRACKER_BLOCK
authorized_stage: $(yaml_quote "$GRANTED_STAGE")
go_author: $(yaml_quote "$GO_BY")
go_date: $(yaml_quote "$GO_DATE")"
  fi
  TRACKER_BLOCK="$TRACKER_BLOCK" awk '
    { print }
    !done && /^source_concept:/ { print ENVIRON["TRACKER_BLOCK"]; done = 1 }
  ' "$cycle_dir/cycle.yaml" > "$cycle_dir/cycle.yaml.tmp"
  mv "$cycle_dir/cycle.yaml.tmp" "$cycle_dir/cycle.yaml"
fi

# Ticket-derived title and target: the one writer sets them, keeping the label.
if [ -n "$VALUES_FILE" ]; then
  if ! values_error=$(cycle_values write "$cycle_dir" "$VALUES_FILE" 2>&1); then
    rm -rf "$cycle_dir"
    tracker_error "${values_error#cycle_values.py: }"
  fi
fi

# Refresh the dashboard graph data. Silenced so callers still read this
# script's own final line; guarded so a missing wrapper never fails a flow.
bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

echo "$cycle_dir"

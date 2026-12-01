#!/bin/bash
# cycle-stage.sh - Say whether a cycle may be implemented, from its recorded stage
# Usage: cycle-stage.sh <cycle-dir>
#
# Output (exit 0), exactly four lines:
#   implement=<yes|no>
#   stage=<authorized_stage, or empty>
#   source_issue=<source_issue, or empty>
#   say=<one line to show the user when implement=no, else empty>
#
# A cycle with no source_issue is not tracker-sourced and may be implemented.
# So may a cycle with a source_issue and no authorized_stage key at all: the
# issue had no Go, so nothing limits it. Build stages may be implemented. Plan,
# hold and any present but empty or unknown stage stop, because a stage that
# cannot be read must never widen what is allowed.
# Read-only. A cycle dir without cycle.yaml prints one line on stderr, exit 1.

set -e

CYCLE_DIR="${1:-}"
YAML="$CYCLE_DIR/cycle.yaml"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=read-key.sh
source "$SCRIPT_DIR/read-key.sh"

if [ -z "$CYCLE_DIR" ] || [ ! -f "$YAML" ]; then
  echo "cycle-stage.sh: no cycle.yaml in '${CYCLE_DIR}'" >&2
  exit 1
fi

ISSUE_REF=$(read_field "$YAML" source_issue)
STAGE=$(read_field "$YAML" authorized_stage)
GO_BY=$(read_field "$YAML" go_author)

IMPLEMENT=yes
SAY=""

# A recorded stage key, even an empty one, is a limit; only its absence is not.
if [ -n "$ISSUE_REF" ] && grep -q "^authorized_stage:" "$YAML"; then
  case "$STAGE" in
    build|"build and open the PR") ;;
    plan)
      IMPLEMENT=no
      if [ -n "$GO_BY" ]; then
        SAY="Stage for $ISSUE_REF is plan, per the Go from $GO_BY, so I stop before implementing. Building needs a newer Go on $ISSUE_REF that says build."
      else
        SAY="Stage for $ISSUE_REF is plan because no readable Go is on record for it, so I stop before implementing. Building needs a Go on $ISSUE_REF that says build."
      fi
      ;;
    hold)
      IMPLEMENT=no
      if [ -n "$GO_BY" ]; then
        SAY="$ISSUE_REF is on hold, per the Go from $GO_BY, so I'm not starting anything new."
      else
        SAY="$ISSUE_REF is on hold, per its newest Go, so I'm not starting anything new."
      fi
      ;;
    *)
      IMPLEMENT=no
      SAY="This cycle names $ISSUE_REF but records no stage I know, so I stop before implementing."
      ;;
  esac
fi

printf 'implement=%s\nstage=%s\nsource_issue=%s\nsay=%s\n' "$IMPLEMENT" "$STAGE" "$ISSUE_REF" "$SAY"

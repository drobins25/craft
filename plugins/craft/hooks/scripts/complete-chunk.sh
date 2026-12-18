#!/bin/bash
# complete-chunk.sh - Close one chunk of one story: its snapshot, its Done When
# boxes, its counters and its event, in one step.
# Usage: complete-chunk.sh [--not-done] <story-file> <chunk-number> [< open-box list]
#
# The build closes chunk N of the story it is building with this one call. The
# story and the chunk are named by the caller, and the story's chunk numbers live
# only in its own file, so a close can only ever touch the chunk it names, and
# two stories of one cycle can each close their own. Nothing moves until every
# check passes, in this order:
#   1. Identity: the story file sits in a cycle's stories folder or in the
#      backlog (a backlog story is built where it is; story-cycle.sh), its
#      status is active, and N is between 1 and its chunks_total.
#   2. Ownership: refused when another session holds the story's write gate.
#   3. Where the story stands: chunks_complete must be N-1. When it is already
#      N, this close ran before: it is "already closed" only when chunk N's
#      snapshot is in the story's log, and then any later step a failure left
#      undone (the story's current_chunk, the chunk_completed event) is written
#      with the values N fixes. Without that
#      snapshot, or with any other count, it is refused.
#   4. The chunk-N snapshot (story-snapshot.sh take), before any counter moves.
#      One taken by an earlier attempt at this same close is used only when the
#      product files have not changed since; an old snapshot is never remade
#      from later work.
# Then, the checks passed:
#   5. With --not-done (the caller holds the builder's report): the chunk's open
#      Done When boxes are ticked, except the ones in the open-box list on
#      standard input, which stay open with the builder's reason. The list
#      comes in the same call, so it names one story and one chunk and no other
#      close can change it. A terminal or an empty input is no list: no box
#      changes. Without the flag no box changes and standard input is not read.
#   6. The story's chunks_complete becomes N and current_chunk N+1 (fixed
#      values, so running the close again writes the same), LAST_VALIDATION
#      (a cycle story's only: the backlog has no .state) and LAST_ACTIVITY, one
#      chunk_completed event in the story's build folder.
#   A refusal changes nothing, so the same call run again applies the same list.
# The checks read the log with awk and git, so a close needs no python3; only
# the box step uses it, and without it no box changes and the close goes on.
#
# Needs git (the snapshot). Exit 0: closed, or already closed. Exit 1: refused,
# with nothing changed: one "refused:" line that says why and what to do.
# Callers read the last line printed: "Chunk N complete...", "ALL CHUNKS
# COMPLETE...", or "Chunk N already closed...".

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

refuse() { echo "refused: $*"; exit 1; }

NOT_DONE=0
if [ "${1:-}" = "--not-done" ]; then
  NOT_DONE=1
  shift
fi

# The open-box list. The python heredoc below takes fd 0 with its own program,
# and the scripts and git run before it inherit fd 0, so the list moves to fd 3
# now and fd 0 reads nothing. A terminal is never waited on: no list. Run by hand
# (CONTRIBUTING's manual path) with standard input closed, the copy fails quietly
# and there is no list, instead of a "Bad file descriptor" error.
LIST_FD=""
if [ "$NOT_DONE" -eq 1 ] && [ ! -t 0 ]; then
  if { exec 3<&0; } 2>/dev/null; then LIST_FD=3; fi
  exec </dev/null
fi

STORY_FILE="${1:-}"
N="${2:-}"
if [ -z "$STORY_FILE" ] || [ -z "$N" ] || [ "$#" -ne 2 ]; then
  echo "Usage: complete-chunk.sh [--not-done] <story-file> <chunk-number>"
  exit 1
fi
[[ "$N" =~ ^[1-9][0-9]*$ ]] || refuse "the chunk number must be a whole number from 1: $N"
[ -f "$STORY_FILE" ] || refuse "no story file at: $STORY_FILE"

# --- 1. Identity ---
STORY_DIR="$(cd "$(dirname "$STORY_FILE")" && pwd -P)"
STORY_NAME="$(basename "$STORY_FILE" .md)"
STORY_FILE="$STORY_DIR/$STORY_NAME.md"
# shellcheck source=story-cycle.sh
source "$SCRIPT_DIR/story-cycle.sh"
CYCLE_DIR="$(story_cycle_dir "$STORY_FILE")"
BUILD_DIR="$(story_build_dir "$STORY_FILE")"
[ -n "$BUILD_DIR" ] || refuse "the story file is not in a cycle's stories folder or the backlog: $STORY_FILE"
# The project root is the folder above .craft, so the path must hold it.
case "$BUILD_DIR" in
  */.craft/cycles/*) PROJECT_ROOT="${BUILD_DIR%%/.craft/cycles/*}/" ;;
  */.craft/backlog) PROJECT_ROOT="${BUILD_DIR%/.craft/backlog}/" ;;
  *) refuse "the story file is not in a cycle's stories folder or the backlog: $STORY_FILE" ;;
esac
ROOT="${PROJECT_ROOT%/}"

front() { grep -m1 "^$1:" "$STORY_FILE" 2>/dev/null | sed "s/^$1: *//" | tr -d '\r' || true; }
STATUS="$(front status)"
[ "$STATUS" = "active" ] || refuse "story $STORY_NAME is not being built (status: ${STATUS:-none}); nothing was changed"
CHUNKS_TOTAL="$(front chunks_total)"; CHUNKS_TOTAL="${CHUNKS_TOTAL:-0}"
DONE="$(front chunks_complete)"; DONE="${DONE:-0}"
[[ "$CHUNKS_TOTAL" =~ ^[0-9]+$ ]] && [[ "$DONE" =~ ^[0-9]+$ ]] \
  || refuse "story $STORY_NAME has a chunks_total or chunks_complete that is not a number; nothing was changed"
[ "$N" -le "$CHUNKS_TOTAL" ] || refuse "story $STORY_NAME has $CHUNKS_TOTAL chunks, so there is no chunk $N; nothing was changed"

# --- 2. Ownership ---
GATE_ANSWER=$("$SCRIPT_DIR/write-gate.sh" --root "$ROOT" check story "$STORY_FILE" 2>/dev/null || true)
[ "$GATE_ANSWER" != "other" ] \
  || refuse "another session holds story $STORY_NAME's write gate (it was taken over), so that session closes its chunks; nothing was changed"

LOG="$BUILD_DIR/.events/$STORY_NAME.jsonl"
NEXT=$((N + 1))

# The chunk_completed event for chunk N since the story's newest start, or nothing.
chunk_event() {
  [ -f "$LOG" ] || return 0
  awk -v c="\"chunk\":\"$N\"" '
    match($0, /"snapshot":"[0-9a-f]*"/) { l = ""; next }
    index($0, "\"type\":\"chunk_completed\"") && index($0, c) { l = $0 }
    END { if (l != "") print l }' "$LOG"
}

# The tree of chunk N's snapshot since the story's newest start, when git still
# has it, or nothing. Read with awk, the same rule story-snapshot.sh reads by:
# the last line named chunk-N after the newest start line.
chunk_snapshot() {
  [ -f "$LOG" ] || return 0
  local tree
  tree=$(awk -v n="\"name\":\"chunk-$N\"" '
    match($0, /"snapshot":"[0-9a-f]*"/) { l = ""; next }
    index($0, "\"type\":\"story_snapshot_named\"") && index($0, n) { l = $0 }
    END { if (l != "") print l }' "$LOG" | sed -n 's/.*"tree":"\([0-9a-f]*\)".*/\1/p')
  [ -n "$tree" ] && git -C "$ROOT" cat-file -e "${tree}^{tree}" 2>/dev/null && printf '%s\n' "$tree"
  return 0
}

# The last line printed, for a close and for an already-closed chunk.
next_line() { # <lead>
  if [ "$NEXT" -gt "$CHUNKS_TOTAL" ]; then
    echo "$1 ALL CHUNKS COMPLETE ($CHUNKS_TOTAL/$CHUNKS_TOTAL). Story Final comes next."
  else
    echo "$1 Now on chunk $NEXT of $CHUNKS_TOTAL."
  fi
}

# What a close that got as far as its count still owes: the two timestamps. A
# close and a retry of one share these lines.
finish_close() {
  [ -z "$CYCLE_DIR" ] || "$SCRIPT_DIR/update-cycle-state.sh" "$CYCLE_DIR" LAST_VALIDATION "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  "$SCRIPT_DIR/update-global-state.sh" LAST_ACTIVITY "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PROJECT_ROOT"
}

# --- 3. Where the story stands ---
if [ "$DONE" -eq "$N" ]; then
  # This close ran before. Its snapshot came first, so without it nothing here
  # can show where chunk N ended, and it is never remade from later work.
  if [ -z "$(chunk_snapshot)" ]; then
    if [ "$NEXT" -gt "$CHUNKS_TOTAL" ]; then ON="every chunk is built: resume it to finish the story"
    else ON="the story is on chunk $NEXT: resume it to go on"; fi
    refuse "chunk $N of $STORY_NAME is counted complete, but its snapshot is not in the story's log, so where chunk $N ended cannot be shown. Nothing was changed; $ON, and do not close chunk $N again"
  fi
  # Snapshot, boxes and the story's count come first in a close, so only the
  # steps after them can be missing; their values follow from N.
  FINISHED=0
  if [ "$(front current_chunk)" != "$NEXT" ]; then
    sed -i.bak "s/^current_chunk:.*/current_chunk: $NEXT/" "$STORY_FILE"; rm -f "$STORY_FILE.bak"; FINISHED=1
  fi
  if [ -z "$(chunk_event)" ]; then
    "$SCRIPT_DIR/append-event.sh" "$BUILD_DIR/.events" "chunk_completed" "$STORY_NAME" chunk="$N" total="$CHUNKS_TOTAL" || true
    FINISHED=1
  fi
  if [ "$FINISHED" = 1 ]; then
    finish_close
    next_line "Chunk $N already closed; finished what an earlier attempt left undone."
  else
    next_line "Chunk $N already closed; nothing was redone."
  fi
  exit 0
fi
if [ "$DONE" -gt "$N" ]; then
  refuse "chunk $N of $STORY_NAME was closed earlier, and the story has moved on to chunk $((DONE + 1)); nothing was changed"
fi
if [ "$DONE" -ne $((N - 1)) ]; then
  refuse "chunk $N of $STORY_NAME cannot close before chunk $((DONE + 1)), the story's next chunk; nothing was changed"
fi

# --- 4. The chunk-N snapshot, before any counter moves ---
if ! TAKE_OUT=$(bash "$SCRIPT_DIR/story-snapshot.sh" take "$STORY_FILE" "$ROOT" "chunk-$N" 2>&1); then
  refuse "chunk $N's snapshot could not be taken: $(printf '%s' "$TAKE_OUT" | tail -1). Nothing was changed: run the same call again, with the same list, once that is fixed"
fi
if [ "$TAKE_OUT" = "kept: chunk-$N" ]; then
  # An earlier attempt at this close took it and then stopped. It still marks
  # where chunk N ended only when no product file (outside .craft/) changed since.
  KEPT="$(chunk_snapshot)"
  if [ -z "$KEPT" ] || ! NOW_TREE=$(bash "$SCRIPT_DIR/fix-checks.sh" snapshot "$ROOT" 2>/dev/null); then
    refuse "chunk $N's earlier snapshot could not be compared with the files now. Nothing was changed: run the same call again once the project can be read"
  fi
  SAME=0
  (cd "$ROOT" && git diff --quiet --no-ext-diff --no-renames "$KEPT" "$NOW_TREE" -- . ':(exclude).craft') || SAME=$?
  if [ "$SAME" -eq 1 ]; then
    refuse "chunk $N's snapshot was taken by an earlier attempt to close it, and files have changed since, so it no longer shows where chunk $N ended. Nothing was changed. To close the chunk, remove the story_snapshot_named line named chunk-$N from $LOG and run the same call again"
  elif [ "$SAME" -ne 0 ]; then
    refuse "chunk $N's earlier snapshot could not be compared with the files now. Nothing was changed: run the same call again once the project can be read"
  fi
fi

# --- 5. Done When boxes ---
# Guarded: a failure here, or no python3, must not stop the steps after it. The
# python block prints its own result line as its last act; when it did not get
# that far, the line below says no box changed.
if [ "$NOT_DONE" -eq 1 ]; then
  tick_rc=0
  python3 - "$STORY_FILE" "$N" "$STORY_NAME" \
    "$LIST_FD" "$SCRIPT_DIR" 2>/dev/null <<'PYEOF' || tick_rc=$?
import os
import re
import sys

story_path, chunk, story_name, list_fd, script_dir = sys.argv[1:6]


class Refuse(Exception):
    """The list cannot be applied exactly; no box changes."""


def collapse(text):
    return re.sub(r'\s+', ' ', text).strip()


def parse_list(one_line, fd):
    raw = b''
    if fd:
        try:
            with os.fdopen(int(fd), 'rb') as handle:
                raw = handle.read()
        except (OSError, ValueError):
            raw = b''
    if not raw.strip():
        raise Refuse('no open-box list was given')
    try:
        text = raw.decode('utf-8')
    except UnicodeDecodeError:
        raise Refuse('the open-box list is not readable text')
    story = None
    stamp = None
    entries = []  # type: list
    waiting = None
    for line in text.split('\n'):
        if line.endswith('\r'):
            line = line[:-1]
        if not line.strip():
            continue
        if ': ' in line:
            field, value = line.split(': ', 1)
        elif line.endswith(':'):
            field, value = line[:-1], ''
        else:
            raise Refuse('the open-box list is malformed')
        # one_line leaves a tab alone; a reason must not carry one into the story.
        value = one_line(value).replace('\t', ' ')
        if field == 'story' and story is None and waiting is None:
            story = value
        elif field == 'chunk' and stamp is None and waiting is None:
            stamp = value
        elif field == 'box' and waiting is None:
            waiting = value
        elif field == 'reason' and waiting is not None and value:
            entries.append((waiting, value))
            waiting = None
        else:
            raise Refuse('the open-box list is malformed')
    if waiting is not None or story is None or stamp is None:
        raise Refuse('the open-box list is malformed')
    return story, stamp, entries


def main():
    sys.path.insert(0, script_dir)
    from cycle_values import one_line
    from annotate_write import write_atomic
    from tracker_comments import split_lines

    listed_story, listed_chunk, entries = parse_list(one_line, list_fd)
    if listed_story != story_name or listed_chunk != chunk:
        raise Refuse('the open-box list was written for another chunk or story')
    if not os.path.isfile(story_path):
        raise Refuse('the story file was not found')
    try:
        with open(story_path, 'rb') as handle:
            text = handle.read().decode('utf-8')
    except (OSError, UnicodeDecodeError):
        raise Refuse('the story file is not readable text')
    lines = split_lines(text)

    fence = re.compile(r'^ {0,3}(```|~~~)')
    heading = re.compile(r'^### Chunk ' + re.escape(chunk) + r'(?:[:/\s]|$)')
    done_when = re.compile(r'^\*\*Done [Ww]hen:\*\*[ \t]*\r?\n?$')
    state = 'seek'
    in_fence = False
    boxes = []  # (index, is_open, text)
    for index, line in enumerate(lines):
        if fence.match(line):
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        if state == 'seek':
            if heading.match(line):
                state = 'chunk'
        elif state == 'chunk':
            if line.startswith('## ') or line.startswith('### '):
                break
            if done_when.match(line):
                state = 'list'
        elif state == 'list':
            if line.startswith('## ') or line.startswith('### ') or line.startswith('#') \
                    or line.startswith('**') or line.startswith('---'):
                break
            marker = line[:6]
            if marker in ('- [ ] ', '- [x] ', '- [X] '):
                boxes.append((index, marker == '- [ ] ', collapse(line[6:])))

    reasons = {}  # type: dict
    for name, reason in entries:
        wanted = collapse(name)
        hit = False
        for index, is_open, box_text in boxes:
            if box_text == wanted:
                hit = True
                reasons.setdefault(index, []).append(reason)
        if not hit:
            raise Refuse('a listed box is not in the chunk\'s Done When list')

    ticked = 0
    left_open = 0
    for index, is_open, box_text in boxes:
        if not is_open:
            continue
        line = lines[index]
        body = line.rstrip('\r\n')
        ending = line[len(body):]
        if index in reasons:
            lines[index] = body.rstrip(' \t') + ' (not done: ' + '; '.join(reasons[index]) + ')' + ending
            left_open += 1
        else:
            lines[index] = '- [x] ' + line[6:]
            ticked += 1
    if ticked or left_open:
        write_atomic(story_path, ''.join(lines), mode=os.stat(story_path).st_mode & 0o777)
    print('Done When: chunk %s - %d ticked, %d left open.' % (chunk, ticked, left_open))


try:
    main()
except Refuse as refusal:
    print('Done When: chunk %s - no boxes changed (%s).' % (chunk, refusal))
except Exception:
    print('Done When: chunk %s - no boxes changed (the tick step failed).' % chunk)
PYEOF
  if [ "$tick_rc" -ne 0 ]; then
    echo "Done When: chunk $N - no boxes changed (the tick step could not run)."
  fi
fi

# --- 6. Counters and event ---
sed -i.bak \
  -e "s/^chunks_complete:.*/chunks_complete: $N/" \
  -e "s/^current_chunk:.*/current_chunk: $NEXT/" \
  -e "s/^updated:.*/updated: $(date +%Y-%m-%d)/" "$STORY_FILE"
rm -f "$STORY_FILE.bak"
[ -n "$(chunk_event)" ] \
  || "$SCRIPT_DIR/append-event.sh" "$BUILD_DIR/.events" "chunk_completed" "$STORY_NAME" chunk="$N" total="$CHUNKS_TOTAL" || true

# --- The timestamps (by any close that got this far) ---
finish_close

# Refresh the dashboard graph data. Silenced so callers still read this
# script's own final line; guarded so a missing wrapper never fails a flow.
bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

if [ "$NEXT" -gt "$CHUNKS_TOTAL" ]; then
  echo "ALL CHUNKS COMPLETE ($CHUNKS_TOTAL/$CHUNKS_TOTAL). Story Final comes next."
else
  echo "Chunk $N complete. Now on chunk $NEXT of $CHUNKS_TOTAL."
fi

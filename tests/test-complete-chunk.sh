#!/bin/bash
# test-complete-chunk.sh — Tests for complete-chunk.sh
# Validates chunk completion: state increment, frontmatter update, last-chunk signal

# A holder's terminal is judged gone only by a caller that can see its own
# Claude process, so this file runs under a process named like one, the same
# under Claude Code and in CI.
if [ -z "${CRAFT_TEST_UNDER_CLAUDE:-}" ]; then
  export CRAFT_TEST_UNDER_CLAUDE=1
  exec -a claude-test bash "$0" "$@"
fi

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
source "$SCRIPT_DIR/fixtures/with-story.sh"

COMPLETE_CHUNK_SCRIPT="$SCRIPTS_DIR/complete-chunk.sh"

# complete-chunk.sh takes the chunk's snapshot with git, so every project in this
# file is a git repository (no commit needed): the fixture builders are wrapped.
eval "orig_$(declare -f create_craft_with_story)"
eval "orig_$(declare -f create_craft_with_cycle)"
create_craft_with_story() { local d; d=$(orig_create_craft_with_story "$@"); git -C "$d" init -q; echo "$d"; }
create_craft_with_cycle() { local d; d=$(orig_create_craft_with_cycle "$@"); git -C "$d" init -q; echo "$d"; }

# The open-box list the build sends on standard input. It lives outside every
# project folder, so it is never one of a project's files.
LIST_DIR=$(make_tmp)
ND="$LIST_DIR/list"
# The list as the close's standard input; with none written, an empty input.
list_in() { if [ -f "$ND" ]; then echo "$ND"; else echo /dev/null; fi; }

# close <dir> <story file> <N> [flags...]: the close the build runs; sets RESULT and EXIT_CODE.
close() {
  local dir="$1" story="$2" n="$3"; shift 3
  set +e
  RESULT=$(cd "$dir" && bash "$COMPLETE_CHUNK_SCRIPT" "$@" "$story" "$n" 2>/dev/null < "$(list_in)")
  EXIT_CODE=$?
  set -e
}

# --- Tests ---

echo "=== test-complete-chunk.sh ==="
echo ""

# Test 1: Happy path — chunk 1 of 3 increments to chunk 2
begin_test "Happy path — chunk 1→2 of 3"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
trap 'cleanup_test_dir; rm_tmp "$LIST_DIR"' EXIT
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
STORY_FILE="$CYCLE_DIR/stories/1-test-story.md"

close "$TEST_DIR" "$STORY_FILE" 1
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "chunks_complete is 1" "1" "$(grep "^chunks_complete:" "$STORY_FILE" | sed 's/chunks_complete: *//')"
assert_eq "current_chunk is 2" "2" "$(grep "^current_chunk:" "$STORY_FILE" | sed 's/current_chunk: *//')"
assert_contains "output shows chunk progress" "chunk 2" "$RESULT"
assert_contains "chunk 1's snapshot is in the story's log" '"name":"chunk-1"' "$(cat "$CYCLE_DIR/.events/1-test-story.jsonl")"

cleanup_test_dir
echo ""

# Test 2: Last chunk — signals all chunks complete
begin_test "Last chunk — signals all chunks complete"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "2" "active")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
STORY_FILE="$CYCLE_DIR/stories/1-test-story.md"
sed -i.bak 's/^chunks_complete:.*/chunks_complete: 1/' "$STORY_FILE"; rm -f "$STORY_FILE.bak"

close "$TEST_DIR" "$STORY_FILE" 2
assert_contains "signals ALL CHUNKS COMPLETE" "ALL CHUNKS COMPLETE" "$RESULT"
assert_eq "chunks_complete is 2" "2" "$(grep "^chunks_complete:" "$STORY_FILE" | sed 's/chunks_complete: *//')"

cleanup_test_dir
echo ""

# Test 3: Updates story frontmatter — updated date changes
begin_test "Updates story frontmatter — updated date changes"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
STORY_FILE="$CYCLE_DIR/stories/1-test-story.md"

close "$TEST_DIR" "$STORY_FILE" 1
assert_eq "updated date is today" "$(date +%Y-%m-%d)" "$(grep "^updated:" "$STORY_FILE" | sed 's/updated: *//')"

cleanup_test_dir
echo ""

# Test 4: No arguments — usage, exit 1, nothing read from the environment
begin_test "No arguments: usage and exit 1, never a story found from the environment"

TEST_DIR=$(mktemp -d)
mkdir -p "$TEST_DIR/.craft"
set +e
RESULT=$(cd "$TEST_DIR" && bash "$COMPLETE_CHUNK_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e
assert_eq "exits 1" "1" "$EXIT_CODE"
assert_contains "prints the usage" "Usage: complete-chunk.sh" "$RESULT"
set +e
RESULT=$(cd "$TEST_DIR" && bash "$COMPLETE_CHUNK_SCRIPT" --not-done "$TEST_DIR/.craft/cycles/1-x" 2>/dev/null < /dev/null)
EXIT_CODE=$?
set -e
assert_eq "the old cycle-folder call is refused: exit 1" "1" "$EXIT_CODE"

rm -rf "$TEST_DIR"
echo ""

# Test 5: The cycle names no story - the close still goes through
begin_test "The cycle names no story: the close goes through, only the named story moves"

TEST_DIR=$(create_craft_with_story "test-cycle" "test-story" "Test Story" "3" "active")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
STORY_FILE="$CYCLE_DIR/stories/1-test-story.md"
printf 'CYCLE_NAME="test-cycle"\n' > "$CYCLE_DIR/.state"
close "$TEST_DIR" "$STORY_FILE" 1
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "chunks_complete is 1" "1" "$(grep "^chunks_complete:" "$STORY_FILE" | sed 's/chunks_complete: *//')"
assert_eq "current_chunk is 2" "2" "$(grep "^current_chunk:" "$STORY_FILE" | sed 's/current_chunk: *//')"

cleanup_test_dir
echo ""

# --- Done When ticking (the --not-done flag) ---

# Story bodies below write their level-three headings as "@@@ " so a heredoc line
# never reads as a shell comment; put_story_body turns them into "### ".

# A story file named exactly tick-story.md with the frontmatter these tests
# expect; the body comes from stdin.
put_story_body() {
  {
    cat << 'EOF'
---
name: tick-story
title: "Tick Story"
status: active
priority: medium
created: 2026-02-14
updated: 2026-02-14
cycle: test-cycle
story_number: 1
chunks_total: 3
chunks_complete: 1
current_chunk: 2
---
EOF
    sed 's/^@@@ /### /'
  } > "$STORY"
}

default_body() {
  cat << 'EOF'

# Story: Tick

## Acceptance
- [ ] Acceptance one
- [ ] Safari check passes

## Chunks

@@@ Chunk 1: First
**Goal:** one

**Done When:**
- [ ] One A
- [ ] One B

@@@ Chunk 2: Second
**Goal:** two

**Done When:**
- [ ] Build passes
- [ ] Safari check passes
- [ ] Docs written

@@@ Chunk 3: Third
**Goal:** three

**Done When:**
- [ ] Three A

## Definition of Done
- [ ] DoD one
EOF
}

write_state() { # the cycle's state file as a build leaves it
  cat > "$CYCLE_DIR/.state" << EOF
CYCLE_NAME="test-cycle"
CYCLE_STATUS="active"
LAST_VALIDATION=""
LAST_CHECKPOINT=""
EOF
}

# A fixture with the default story and the cycle on its second of three chunks.
new_tick_fixture() {
  TEST_DIR=$(create_craft_with_story "test-cycle" "tick-story" "Tick Story" "3" "active")
  CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
  rm -f "$CYCLE_DIR/stories/1-tick-story.md"
  STORY="$CYCLE_DIR/stories/tick-story.md"
  rm -f "$ND"
  default_body | put_story_body
  write_state
  cp "$STORY" "$TEST_DIR/before.md"
}

# Replace the story with the body on stdin and remember it as the "before" copy.
set_story() {
  put_story_body
  cp "$STORY" "$TEST_DIR/before.md"
}

# write_nd <story> <chunk-number> [<box> <reason>]... - the open-box list the next
# close reads on standard input, written with printf so no value is ever read as
# shell syntax.
write_nd() {
  local story="$1" number="$2"
  shift 2
  {
    printf 'story: %s\n' "$story"
    printf 'chunk: %s\n' "$number"
    while [ $# -ge 2 ]; do
      printf 'box: %s\n' "$1"
      printf 'reason: %s\n' "$2"
      shift 2
    done
  } > "$ND"
}

# Close the story's next chunk the way the build loop does; sets RESULT and EXIT_CODE.
run_cc() {
  close "$TEST_DIR" "$STORY" "$(( $(fm_value "$STORY" chunks_complete) + 1 ))" "$@"
}

# The story without its frontmatter, as a file.
body_to() { # <story> <out>
  awk 'n >= 2 { print } /^---$/ { n++ }' "$1" > "$2"
}

# assert_body <desc> <expected-body-file>: the story's body is byte-identical to the file.
assert_body() {
  body_to "$STORY" "$TEST_DIR/after.body"
  if cmp -s "$2" "$TEST_DIR/after.body"; then
    assert_eq "$1" "same" "same"
  else
    assert_eq "$1" "same" "differs: $(diff "$2" "$TEST_DIR/after.body" | head -6 | tr '\n' '|')"
  fi
}

# The before body, unchanged, as the expected body.
same_body() { # <out>
  body_to "$TEST_DIR/before.md" "$1"
}

fm_value() { # <file> <key>
  grep "^$2:" "$1" | sed "s/$2: *//"
}

last_line() {
  printf '%s\n' "$1" | tail -1
}

# The default story's expected body once the second chunk is ticked. With "skip",
# the Safari line there stays as it was (the Acceptance one never changes).
tick_second_expected() { # <out> [skip]
  body_to "$TEST_DIR/before.md" "$TEST_DIR/before.body"
  awk -v skip="${2:-}" '
    /^### Chunk / { inchunk = ($3 == "2:") }
    inchunk && /^- \[ \] Build passes$/ { print "- [x] Build passes"; next }
    inchunk && /^- \[ \] Safari check passes$/ { if (skip == "") print "- [x] Safari check passes"; else print; next }
    inchunk && /^- \[ \] Docs written$/ { print "- [x] Docs written"; next }
    { print }
  ' "$TEST_DIR/before.body" > "$1"
}

echo "--- Done When ticking ---"
echo ""

# Test: a failing python3 never stops the chunk
begin_test "a failing python3 never stops the chunk"
new_tick_fixture
write_nd "tick-story" 2
mkdir -p "$TEST_DIR/fakebin"
printf '#!/bin/sh\nexit 2\n' > "$TEST_DIR/fakebin/python3"
chmod +x "$TEST_DIR/fakebin/python3"
set +e
RESULT=$(cd "$TEST_DIR" && PATH="$TEST_DIR/fakebin:$PATH" bash "$COMPLETE_CHUNK_SCRIPT" --not-done "$STORY" 2 2>/dev/null < "$ND")
EXIT_CODE=$?
set -e
assert_eq "exits 0" "0" "$EXIT_CODE"
assert_eq "chunks_complete moved" "2" "$(fm_value "$STORY" chunks_complete)"
assert_eq "event appended" "1" "$( (cat "$CYCLE_DIR"/.events/* 2>/dev/null || true) | grep -c chunk_completed || true)"
assert_contains_literal "reports no boxes changed" "Done When: chunk 2 - no boxes changed (" "$RESULT"
assert_eq "last line unchanged" "Chunk 2 complete. Now on chunk 3 of 3." "$(last_line "$RESULT")"
same_body "$TEST_DIR/exp.body"
assert_body "no box changed" "$TEST_DIR/exp.body"
cleanup_test_dir
echo ""

# Test: nothing left open ticks every open box in the current chunk only
begin_test "nothing left open ticks every open box in the current chunk only"
new_tick_fixture
write_nd "tick-story" 2
run_cc --not-done
tick_second_expected "$TEST_DIR/exp.body"
assert_body "second chunk's boxes ticked, every other line byte-identical" "$TEST_DIR/exp.body"
assert_contains_literal "ticked line reads as spec" "- [x] Build passes" "$(cat "$STORY")"
assert_contains_literal "output counts" "Done When: chunk 2 - 3 ticked, 0 left open." "$RESULT"
cleanup_test_dir
echo ""

# Test: a named box stays open with the reason on its line
begin_test "a named box stays open with the reason on its line"
new_tick_fixture
write_nd "tick-story" 2 "Safari check passes" "Chrome engine only, 2026-11-15. Safari not run."
run_cc --not-done
assert_contains_literal "reason on the box line" "- [ ] Safari check passes (not done: Chrome engine only, 2026-11-15. Safari not run.)" "$(cat "$STORY")"
tick_second_expected "$TEST_DIR/exp.body" skip
# Only the second chunk's Safari line carries the reason; the Acceptance line with the same text stays as it was.
awk '/^### Chunk / { c = ($3 == "2:") } c && /^- \[ \] Safari check passes$/ { print $0 " (not done: Chrome engine only, 2026-11-15. Safari not run.)"; next } { print }' "$TEST_DIR/exp.body" > "$TEST_DIR/exp2.body"
assert_body "other two ticked, nothing else moved" "$TEST_DIR/exp2.body"
assert_contains_literal "output counts" "Done When: chunk 2 - 2 ticked, 1 left open." "$RESULT"
cleanup_test_dir
echo ""

# Test: counters and final line with the flag
begin_test "with the flag, counters and final line move exactly as without it"
new_tick_fixture
write_nd "tick-story" 2
run_cc --not-done
assert_eq "chunks_complete" "2" "$(fm_value "$STORY" chunks_complete)"
assert_eq "current_chunk" "3" "$(fm_value "$STORY" current_chunk)"
assert_eq "last line mid-story" "Chunk 2 complete. Now on chunk 3 of 3." "$(last_line "$RESULT")"
write_state
write_nd "tick-story" 3
run_cc --not-done
assert_eq "last line on the last chunk" "ALL CHUNKS COMPLETE (3/3). Story Final comes next." "$(last_line "$RESULT")"
cleanup_test_dir
echo ""

# Test: without the flag no box changes
begin_test "without the flag no box changes, no Done When line prints and standard input is not read"
new_tick_fixture
write_nd "tick-story" 2
# The close, then whatever of its standard input it left unread.
set +e
RESULT=$(cd "$TEST_DIR" && { bash "$COMPLETE_CHUNK_SCRIPT" "$STORY" 2 2>/dev/null; echo "--- unread:"; cat; } < "$ND")
set -e
same_body "$TEST_DIR/exp.body"
assert_body "body byte-identical" "$TEST_DIR/exp.body"
assert_not_contains "no Done When line" "Done When:" "$RESULT"
assert_eq "chunks_complete moved" "2" "$(fm_value "$STORY" chunks_complete)"
assert_contains_literal "the chunk completes" "Chunk 2 complete. Now on chunk 3 of 3." "$RESULT"
assert_contains_literal "the list on standard input is left unread" "--- unread:
story: tick-story" "$RESULT"
cleanup_test_dir
echo ""

# Test: already ticked stays ticked
begin_test "an already-ticked box stays ticked, even when named"
new_tick_fixture
sed -e 's/^- \[ \] Build passes$/- [x] Build passes/' -e 's/^- \[ \] Docs written$/- [X] Docs written/' "$TEST_DIR/before.md" > "$TEST_DIR/swap.md"
cp "$TEST_DIR/swap.md" "$STORY"
cp "$STORY" "$TEST_DIR/before.md"
write_nd "tick-story" 2 "Build passes" "never ran"
run_cc --not-done
STORY_TEXT=$(cat "$STORY")
assert_contains_literal "x kept" "- [x] Build passes" "$STORY_TEXT"
assert_contains_literal "X kept" "- [X] Docs written" "$STORY_TEXT"
assert_not_contains "no reason on a ticked box" "never ran" "$STORY_TEXT"
assert_contains_literal "the one open box is ticked" "Done When: chunk 2 - 1 ticked, 0 left open." "$RESULT"
cleanup_test_dir
echo ""

# Test: plain bullets, indented, nested, inline
begin_test "plain bullets, indented lines, nested boxes and the inline Done When form never change"
new_tick_fixture
set_story << 'EOF'

## Chunks

@@@ Chunk 1: First
**Done When:** inline text, not a list
- [ ] Inline form box stays

@@@ Chunk 2: Second
**Done When:**
- [ ] Real box
- Plain bullet
  - [ ] Nested box
  continuation line with - [ ] inside
    - [ ] Indented box
-  [ ] Two spaces after dash
- [] No space
EOF
write_nd "tick-story" 2
run_cc --not-done
same_body "$TEST_DIR/exp.body"
sed 's/^- \[ \] Real box$/- [x] Real box/' "$TEST_DIR/exp.body" > "$TEST_DIR/exp2.body"
assert_body "only the column-0 box ticked" "$TEST_DIR/exp2.body"
assert_contains_literal "counts" "1 ticked, 0 left open." "$RESULT"
cleanup_test_dir
echo ""

# Test: no Done When list
begin_test "a chunk with no Done When list changes nothing and still completes"
new_tick_fixture
set_story << 'EOF'

## Chunks

@@@ Chunk 2: Second
**Goal:** no list here

- [ ] Stray box outside any Done When list
EOF
write_nd "tick-story" 2
run_cc --not-done
same_body "$TEST_DIR/exp.body"
assert_body "body unchanged" "$TEST_DIR/exp.body"
assert_contains_literal "zero counts" "Done When: chunk 2 - 0 ticked, 0 left open." "$RESULT"
assert_eq "counters moved" "2" "$(fm_value "$STORY" chunks_complete)"
cleanup_test_dir
echo ""

# Test: lower-case heading
begin_test "a lower-case Done when heading ticks the same"
new_tick_fixture
sed 's/^\*\*Done When:\*\*$/**Done when:**/' "$TEST_DIR/before.md" > "$TEST_DIR/swap.md"
cp "$TEST_DIR/swap.md" "$STORY"
cp "$STORY" "$TEST_DIR/before.md"
write_nd "tick-story" 2
run_cc --not-done
tick_second_expected "$TEST_DIR/exp.body"
assert_body "second chunk ticked" "$TEST_DIR/exp.body"
cleanup_test_dir
echo ""

# Test: chunk heading forms
begin_test "Chunk 2/3 heading form is found; Chunk 1 never matches Chunk 10"
new_tick_fixture
set_story << 'EOF'

## Chunks

@@@ Chunk 10: Tenth
**Done When:**
- [ ] Ten A

@@@ Chunk 2/3: Split heading
**Done When:**
- [ ] Split A
EOF
write_nd "tick-story" 2
run_cc --not-done
same_body "$TEST_DIR/exp.body"
sed 's/^- \[ \] Split A$/- [x] Split A/' "$TEST_DIR/exp.body" > "$TEST_DIR/exp2.body"
assert_body "slash form ticked, tenth untouched" "$TEST_DIR/exp2.body"
cleanup_test_dir
new_tick_fixture
set_story << 'EOF'

@@@ Chunk 10: Tenth
**Done When:**
- [ ] Ten A
EOF
write_state
sed -i.bak 's/^chunks_complete:.*/chunks_complete: 0/' "$STORY"; rm -f "$STORY.bak"
write_nd "tick-story" 1
run_cc --not-done
same_body "$TEST_DIR/exp.body"
assert_body "the first chunk does not touch the tenth" "$TEST_DIR/exp.body"
assert_contains_literal "zero counts" "0 ticked, 0 left open." "$RESULT"
cleanup_test_dir
echo ""

# Test: fences
begin_test "fenced examples are ignored"
new_tick_fixture
set_story << 'EOF'

## Chunks

@@@ Chunk 2: Second
Example of the format:

```
**Done When:**
- [ ] Fenced box
@@@ Chunk 3: Fenced heading
```

**Done When:**
- [ ] Real one
~~~
- [ ] Tilde fenced box
~~~
- [ ] Real two
EOF
write_nd "tick-story" 2
run_cc --not-done
same_body "$TEST_DIR/exp.body"
sed -e 's/^- \[ \] Real one$/- [x] Real one/' -e 's/^- \[ \] Real two$/- [x] Real two/' "$TEST_DIR/exp.body" > "$TEST_DIR/exp2.body"
assert_body "only the real list ticked" "$TEST_DIR/exp2.body"
assert_contains_literal "counts" "2 ticked, 0 left open." "$RESULT"
cleanup_test_dir
echo ""

# Test: box name matches nothing
begin_test "a box name that matches nothing changes no line"
new_tick_fixture
write_nd "tick-story" 2 "Nonexistent box" "whatever"
run_cc --not-done
same_body "$TEST_DIR/exp.body"
assert_body "no change (no match)" "$TEST_DIR/exp.body"
assert_contains_literal "refusal line" "no boxes changed (" "$RESULT"
assert_eq "counters still move" "2" "$(fm_value "$STORY" chunks_complete)"
cleanup_test_dir
new_tick_fixture
same_body "$TEST_DIR/exp.body"
write_nd "tick-story" 2 "One A" "a box of another chunk"
run_cc --not-done
assert_body "no change (box of another chunk)" "$TEST_DIR/exp.body"
assert_contains_literal "refusal line (other chunk)" "no boxes changed (" "$RESULT"
cleanup_test_dir
new_tick_fixture
same_body "$TEST_DIR/exp.body"
write_nd "tick-story" 2 "Acceptance one" "a box in Acceptance"
run_cc --not-done
assert_body "no change (Acceptance box)" "$TEST_DIR/exp.body"
assert_contains_literal "refusal line (Acceptance)" "no boxes changed (" "$RESULT"
cleanup_test_dir
echo ""

# Test: wrong chunk or story
begin_test "a list for another chunk or another story changes no line"
new_tick_fixture
write_nd "tick-story" 1
run_cc --not-done
same_body "$TEST_DIR/exp.body"
assert_body "list for the first chunk, second current" "$TEST_DIR/exp.body"
assert_contains_literal "refusal" "no boxes changed (" "$RESULT"
cleanup_test_dir
new_tick_fixture
same_body "$TEST_DIR/exp.body"
write_nd "other-story" 2
run_cc --not-done
assert_body "other story's list" "$TEST_DIR/exp.body"
assert_contains_literal "refusal" "no boxes changed (" "$RESULT"
assert_eq "completes anyway" "0" "$EXIT_CODE"
cleanup_test_dir
echo ""

# Test: malformed files
begin_test "a malformed list changes no line"
new_tick_fixture
same_body "$TEST_DIR/exp.body"
check_malformed() { # <desc>; the list is already written
  cp "$TEST_DIR/before.md" "$STORY"
  write_state
  rm -f "$CYCLE_DIR/.events/tick-story.jsonl"
  run_cc --not-done
  assert_body "$1: no change" "$TEST_DIR/exp.body"
  assert_contains_literal "$1: refusal line" "no boxes changed (" "$RESULT"
  assert_eq "$1: exit 0" "0" "$EXIT_CODE"
}
: > "$ND"
check_malformed "empty list"
printf 'story: tick-story\nchunk: 2\nbox: Build passes\n' > "$ND"
check_malformed "box with no reason"
printf 'story: tick-story\nchunk: 2\nbox: Build passes\nreason:\n' > "$ND"
check_malformed "empty reason"
printf 'story: tick-story\nchunk: 2\nbox: Build passes\nreason: \n' > "$ND"
check_malformed "blank reason"
printf 'story: tick-story\nchunk: 2\nfoo: bar\n' > "$ND"
check_malformed "unknown field"
printf 'story: tick-story\nchunk: 2\nchunk: 2\n' > "$ND"
check_malformed "chunk twice"
printf 'story: tick-story\nchunk: 2\nbox: Build passes\nreason: caf\351 \377\n' > "$ND"
check_malformed "non-UTF-8 bytes"
cleanup_test_dir
echo ""

# Test: flag with no list
begin_test "the flag with no list given changes no line and still completes"
new_tick_fixture
run_cc --not-done
same_body "$TEST_DIR/exp.body"
assert_body "no change" "$TEST_DIR/exp.body"
assert_contains_literal "says no list was given" "Done When: chunk 2 - no boxes changed (no open-box list was given)." "$RESULT"
assert_eq "exit 0" "0" "$EXIT_CODE"
assert_eq "counters moved" "2" "$(fm_value "$STORY" chunks_complete)"
assert_eq "last line" "Chunk 2 complete. Now on chunk 3 of 3." "$(last_line "$RESULT")"
cleanup_test_dir
echo ""

# Runs complete-chunk.sh --not-done <story> <N> with a terminal as its standard
# input, and gives up after 60 seconds, so a close that waits on the terminal
# fails here instead of hanging the suite.
cat > "$LIST_DIR/on-a-terminal.py" << 'EOF'
import os
import subprocess
import sys

script, story, number, folder = sys.argv[1:5]
master, slave = os.openpty()
try:
    done = subprocess.run(['bash', script, '--not-done', story, number], stdin=slave,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, cwd=folder, timeout=60)
except subprocess.TimeoutExpired:
    print('waited on the terminal')
    sys.exit(124)
sys.stdout.write(done.stdout.decode('utf-8', 'replace'))
sys.exit(done.returncode)
EOF

# Test: a terminal or an empty input is no list
begin_test "with the flag, a terminal or an empty input completes the chunk and changes no box"
for HOW in terminal empty-pipe blank-lines; do
  new_tick_fixture
  set +e
  case "$HOW" in
    terminal) RESULT=$(python3 "$LIST_DIR/on-a-terminal.py" "$COMPLETE_CHUNK_SCRIPT" "$STORY" 2 "$TEST_DIR") ;;
    empty-pipe) RESULT=$(cd "$TEST_DIR" && printf '' | bash "$COMPLETE_CHUNK_SCRIPT" --not-done "$STORY" 2 2>/dev/null) ;;
    blank-lines) RESULT=$(cd "$TEST_DIR" && printf '\n  \n' | bash "$COMPLETE_CHUNK_SCRIPT" --not-done "$STORY" 2 2>/dev/null) ;;
  esac
  EXIT_CODE=$?
  set -e
  assert_eq "[$HOW] exit 0" "0" "$EXIT_CODE"
  same_body "$TEST_DIR/exp.body"
  assert_body "[$HOW] no box changed" "$TEST_DIR/exp.body"
  assert_contains_literal "[$HOW] says no list was given" "Done When: chunk 2 - no boxes changed (no open-box list was given)." "$RESULT"
  assert_eq "[$HOW] the chunk completes" "Chunk 2 complete. Now on chunk 3 of 3." "$(last_line "$RESULT")"
  cleanup_test_dir
done
echo ""

# Test: a relative story path, from the project folder, the way the build loop calls it
begin_test "a story path relative to the project folder closes and ticks"
new_tick_fixture
write_nd "tick-story" 2
set +e
RESULT=$(cd "$TEST_DIR" && bash "$COMPLETE_CHUNK_SCRIPT" --not-done ".craft/cycles/1-test-cycle/stories/tick-story.md" 2 2>/dev/null < "$ND")
EXIT_CODE=$?
set -e
assert_eq "exit 0" "0" "$EXIT_CODE"
tick_second_expected "$TEST_DIR/exp.body"
assert_body "boxes ticked" "$TEST_DIR/exp.body"
assert_eq "counters moved" "2" "$(fm_value "$STORY" chunks_complete)"
cleanup_test_dir
echo ""

# Test: wrapped item
begin_test "a wrapped item is named by its box line"
new_tick_fixture
set_story << 'EOF'

@@@ Chunk 2: Second
**Done When:**
- [ ] A long item that wraps
  onto an indented continuation line
- [ ] Short item
EOF
write_nd "tick-story" 2 "A long item that wraps" "not run"
run_cc --not-done
same_body "$TEST_DIR/exp.body"
sed -e 's/^\(- \[ \] A long item that wraps\)$/\1 (not done: not run)/' -e 's/^- \[ \] Short item$/- [x] Short item/' "$TEST_DIR/exp.body" > "$TEST_DIR/exp2.body"
assert_body "reason on box line, continuation untouched" "$TEST_DIR/exp2.body"
cleanup_test_dir
echo ""

# Test: control characters in the reason
begin_test "a reason with line breaks, a tab and an escape character is written on one line"
new_tick_fixture
printf 'story: tick-story\nchunk: 2\nbox: Docs written\n' > "$ND"
printf 'reason: first\tsecond\033[31m third\rfourth\r\n' >> "$ND"
run_cc --not-done
assert_eq "one line, controls are spaces" "- [ ] Docs written (not done: first second [31m third fourth)" "$(grep '^- \[ \] Docs written' "$STORY")"
assert_eq "no escape character remains" "0" "$(grep -c "$(printf '\033')" "$STORY" || true)"
assert_eq "line count unchanged" "$(wc -l < "$TEST_DIR/before.md" | tr -d ' ')" "$(wc -l < "$STORY" | tr -d ' ')"
cleanup_test_dir
echo ""

# Test: hostile reason
begin_test "a reason holding command substitution, backticks and quotes is written verbatim and nothing runs"
new_tick_fixture
HOSTILE='$(touch pwned) `touch pwned2` "dq" '"'"'sq'"'"' \n $HOME'
# The call as the build writes it: the list in a quoted here-document.
CALL="bash \"\$0\" --not-done \"\$1\" 2 <<'LIST' && echo NEXT-STEP
story: tick-story
chunk: 2
box: Docs written
reason: $HOSTILE
LIST"
set +e
RESULT=$(cd "$TEST_DIR" && bash -c "$CALL" "$COMPLETE_CHUNK_SCRIPT" "$STORY" 2>/dev/null)
set -e
assert_file_not_exists "no pwned" "$TEST_DIR/pwned"
assert_file_not_exists "no pwned2" "$TEST_DIR/pwned2"
assert_contains_literal "verbatim" "(not done: $HOSTILE)" "$(cat "$STORY")"
assert_contains_literal "the chained next step runs" "NEXT-STEP" "$RESULT"
cleanup_test_dir
echo ""

# Test: duplicate text
begin_test "two boxes with the same text both stay open when named once"
new_tick_fixture
set_story << 'EOF'

@@@ Chunk 2: Second
**Done When:**
- [ ] Same text
- [ ] Same text
- [ ] Other
EOF
write_nd "tick-story" 2 "Same text" "reason"
run_cc --not-done
assert_eq "both annotated" "2" "$(grep -c '^- \[ \] Same text (not done: reason)$' "$STORY" || true)"
assert_contains_literal "other ticked" "- [x] Other" "$(cat "$STORY")"
assert_contains_literal "counts" "1 ticked, 2 left open." "$RESULT"
cleanup_test_dir
echo ""

# Test: CRLF, no final newline, mode
begin_test "CRLF lines keep CRLF, a missing final newline stays missing, and mode 0644 stays 0644"
new_tick_fixture
printf -- '---\nname: tick-story\nstatus: active\nchunks_total: 3\nchunks_complete: 1\ncurrent_chunk: 2\nupdated: 2026-02-14\n---\r\n### Chunk 2: Second\r\n**Done When:**\r\n- [ ] Crlf one\r\n- [ ] Crlf two\r\n- [ ] Last no newline' > "$STORY"
chmod 0644 "$STORY"
write_nd "tick-story" 2 "Crlf two" "r"
run_cc --not-done
printf -- '---\nname: tick-story\nstatus: active\nchunks_total: 3\nchunks_complete: 2\ncurrent_chunk: 3\nupdated: %s\n---\r\n### Chunk 2: Second\r\n**Done When:**\r\n- [x] Crlf one\r\n- [ ] Crlf two (not done: r)\r\n- [x] Last no newline' "$(date +%Y-%m-%d)" > "$TEST_DIR/exp.md"
if cmp -s "$TEST_DIR/exp.md" "$STORY"; then
  assert_eq "bytes exact (CRLF kept, no final newline)" "same" "same"
else
  assert_eq "bytes exact (CRLF kept, no final newline)" "same" "differs: $(od -c "$STORY" | tail -8 | tr '\n' '|')"
fi
MODE=$(stat -c '%a' "$STORY" 2>/dev/null || stat -f '%Lp' "$STORY")
assert_eq "mode kept" "644" "$MODE"
cleanup_test_dir
echo ""

# Test: names that contain one another
begin_test "two stories whose names contain one another: only the named story moves"
for FLAG in "" "--not-done"; do
  TEST_DIR=$(create_craft_with_story "test-cycle" "auth-x" "X" "3" "active")
  CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
  rm -f "$CYCLE_DIR/stories/1-auth-x.md"
  for NAME in 11-auth 1-auth; do
    printf -- '---\nname: auth\nstatus: active\nchunks_total: 3\nchunks_complete: 0\ncurrent_chunk: 1\nupdated: 2026-01-01\n---\n\n### Chunk 1: First\n**Done When:**\n- [ ] Auth box\n' > "$CYCLE_DIR/stories/$NAME.md"
  done
  write_state
  printf 'story: 1-auth\nchunk: 1\n' > "$ND"
  cp "$CYCLE_DIR/stories/11-auth.md" "$TEST_DIR/other.before"
  STORY="$CYCLE_DIR/stories/1-auth.md"
  if [ -n "$FLAG" ]; then run_cc "$FLAG"; else run_cc; fi
  assert_eq "[$FLAG] 1-auth chunks_complete" "1" "$(fm_value "$STORY" chunks_complete)"
  assert_eq "[$FLAG] 1-auth current_chunk" "2" "$(fm_value "$STORY" current_chunk)"
  assert_eq "[$FLAG] 11-auth untouched" "same" "$(cmp -s "$TEST_DIR/other.before" "$CYCLE_DIR/stories/11-auth.md" && echo same || echo differs)"
  if [ -n "$FLAG" ]; then
    assert_eq "1-auth box ticked" "1" "$(grep -c '^- \[x\] Auth box$' "$CYCLE_DIR/stories/1-auth.md" || true)"
    assert_eq "11-auth box still open" "1" "$(grep -c '^- \[ \] Auth box$' "$CYCLE_DIR/stories/11-auth.md" || true)"
  fi
  STORY="$CYCLE_DIR/stories/11-auth.md"
  run_cc
  assert_eq "[$FLAG] closing 11-auth, which the cycle does not name, goes through" "0" "$EXIT_CODE"
  assert_eq "[$FLAG] and moves 11-auth's chunk" "1" "$(fm_value "$STORY" chunks_complete)"
  assert_eq "[$FLAG] and leaves 1-auth where it was" "1" "$(fm_value "$CYCLE_DIR/stories/1-auth.md" chunks_complete)"
  cleanup_test_dir
done
echo ""

# Test: two numbered files with the cycle's name
begin_test "two numbered files carry the cycle's name: only the one named moves"
TEST_DIR=$(create_craft_with_story "test-cycle" "auth-x" "X" "3" "active")
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-test-cycle"
rm -f "$CYCLE_DIR/stories/1-auth-x.md"
for NAME in 1-auth 2-auth; do
  printf -- '---\nname: auth\nstatus: active\nchunks_total: 3\nchunks_complete: 0\ncurrent_chunk: 1\nupdated: 2026-01-01\n---\nbody\n' > "$CYCLE_DIR/stories/$NAME.md"
done
write_state
cp "$CYCLE_DIR/stories/2-auth.md" "$TEST_DIR/b.before"
STORY="$CYCLE_DIR/stories/1-auth.md"
run_cc
assert_eq "exit 0" "0" "$EXIT_CODE"
assert_eq "1-auth moved" "1" "$(fm_value "$STORY" chunks_complete)"
assert_eq "2-auth untouched" "same" "$(cmp -s "$TEST_DIR/b.before" "$CYCLE_DIR/stories/2-auth.md" && echo same || echo differs)"
assert_eq "last line" "Chunk 1 complete. Now on chunk 2 of 3." "$(last_line "$RESULT")"
cleanup_test_dir
echo ""

# --- The close as one step, on real builds ---
# A git project, started by the real start-story.sh (its start snapshot and its
# gate), with three chunks; session A builds it unless a test says otherwise.

new_build() {
  TEST_DIR=$(mktemp -d); TEST_DIR=$(cd "$TEST_DIR" && pwd -P)
  CYCLE_DIR="$TEST_DIR/.craft/cycles/1-c"
  STORY="$CYCLE_DIR/stories/1-s.md"
  rm -f "$ND"
  LOG="$CYCLE_DIR/.events/1-s.jsonl"
  mkdir -p "$CYCLE_DIR/stories" "$TEST_DIR/src"
  printf 'ACTIVE_CYCLE="1-c"\n' > "$TEST_DIR/.craft/.global-state"
  printf 'CYCLE_STATUS="active"\n' > "$CYCLE_DIR/.state"
  printf -- '---\ntitle: S\nstatus: ready\ncycle: 1-c\nstory_number: 1\ncurrent_chunk: 0\nchunks_total: 3\nchunks_complete: 0\nupdated: 2026-01-01\n---\n# S\n### Chunk 1: one\n**Done When:**\n- [ ] one works\n- [ ] one documented\n### Chunk 2: two\n**Done When:**\n- [ ] two works\n### Chunk 3: three\n**Done When:**\n- [ ] three works\n' > "$STORY"
  ( cd "$TEST_DIR" && git init -q && git config user.name t && git config user.email t@example.com \
    && echo base > src/base.txt && git add -A && git commit -q -m init )
  (cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessA bash "$SCRIPTS_DIR/start-story.sh" "$STORY" >/dev/null)
}
# close_as <session> <N> [flags]: sets RESULT and EXIT_CODE.
close_as() {
  local who="$1" n="$2"; shift 2
  set +e
  RESULT=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID="$who" bash "$COMPLETE_CHUNK_SCRIPT" "$@" "$STORY" "$n" 2>/dev/null < "$(list_in)")
  EXIT_CODE=$?
  set -e
}
count_in_log() { grep -c -- "$1" "$LOG" 2>/dev/null || true; }
fingerprint() { cat "$STORY" "$CYCLE_DIR/.state" "$LOG" 2>/dev/null | cksum; }

begin_test "the normal path: three chunks closed in turn, each with its own snapshot, boxes and event"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
printf 'story: 1-s\nchunk: 1\n' > "$ND"
close_as sessA 1 --not-done
assert_eq "chunk 1 closes" "Chunk 1 complete. Now on chunk 2 of 3." "$(last_line "$RESULT")"
echo c2 > "$TEST_DIR/src/c2.txt"
printf 'story: 1-s\nchunk: 2\nbox: two works\nreason: Safari not run\n' > "$ND"
close_as sessA 2 --not-done
echo c3 > "$TEST_DIR/src/c3.txt"
close_as sessA 3
assert_eq "the last close hands over to Story Final" "ALL CHUNKS COMPLETE (3/3). Story Final comes next." "$(last_line "$RESULT")"
assert_eq "chunks_complete is 3" "3" "$(fm_value "$STORY" chunks_complete)"
for n in 1 2 3; do
  assert_eq "one chunk-$n snapshot" "1" "$(count_in_log "\"name\":\"chunk-$n\"")"
  assert_eq "one chunk_completed for chunk $n" "1" "$(grep '"type":"chunk_completed"' "$LOG" | grep -c "\"chunk\":\"$n\"" || true)"
done
assert_contains_literal "chunk 1's boxes ticked" "- [x] one documented" "$(cat "$STORY")"
assert_contains_literal "chunk 2's open box keeps its reason" "- [ ] two works (not done: Safari not run)" "$(cat "$STORY")"
assert_contains_literal "chunk 3 without the flag: no box changed" "- [ ] three works" "$(cat "$STORY")"
CH=$(bash "$SCRIPTS_DIR/story-snapshot.sh" changes "$STORY" "$TEST_DIR" chunk-1 chunk-2)
assert_contains "chunk 2's look holds chunk 2's file" "src/c2.txt" "$CH"
assert_not_contains "and not chunk 1's" "src/c1.txt" "$CH"
assert_file_not_exists "no close writes a continuation note" "$TEST_DIR/.craft/.continuation"
cleanup_test_dir
echo ""

begin_test "a .craft linked from another checkout: the chunk snapshot holds this checkout's files"
new_build
# The other checkout is a git repository too, so a snapshot taken there would
# succeed and hold the wrong files: the bug this guards against was silent.
MAIN=$(make_tmp)
git -C "$MAIN" init -q
mv "$TEST_DIR/.craft" "$MAIN/.craft" && ln -s "$MAIN/.craft" "$TEST_DIR/.craft"
echo here > "$TEST_DIR/src/here.txt"
echo there > "$MAIN/there.txt"
close_as sessA 1
assert_eq "exit 0" "0" "$EXIT_CODE"
assert_eq "chunk 1 closes" "Chunk 1 complete. Now on chunk 2 of 3." "$(last_line "$RESULT")"
TREE=$(sed -n 's/.*"name":"chunk-1","tree":"\([0-9a-f]*\)".*/\1/p' "$MAIN/.craft/cycles/1-c/.events/1-s.jsonl" | tail -1)
# Taken in the other checkout, the tree is not in this one's git at all.
FILES=$(git -C "$TEST_DIR" ls-tree -r --name-only "$TREE" 2>/dev/null || true)
assert_contains "this checkout's new file is in the snapshot" "^src/here.txt$" "$FILES"
assert_not_contains "the other checkout's file is not" "there.txt" "$FILES"
rm_tmp "$MAIN"
cleanup_test_dir
echo ""

begin_test "a repeated close is idempotent: already closed, nothing redone, the next chunk still closes"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
printf 'story: 1-s\nchunk: 1\nbox: one documented\nreason: no docs yet\n' > "$ND"
close_as sessA 1 --not-done
BEFORE=$(fingerprint)
printf 'story: 1-s\nchunk: 1\nbox: one documented\nreason: no docs yet\n' > "$ND"
close_as sessA 1 --not-done
assert_eq "exit 0" "0" "$EXIT_CODE"
assert_contains "says already closed" "Chunk 1 already closed; nothing was redone. Now on chunk 2 of 3." "$(last_line "$RESULT")"
assert_eq "story, state and log unchanged" "$BEFORE" "$(fingerprint)"
assert_eq "the open box's reason is not written twice" "1" "$(grep -c 'not done: no docs yet' "$STORY" || true)"
assert_eq "chunk 2 is not marked complete" "1" "$(fm_value "$STORY" chunks_complete)"
echo c2 > "$TEST_DIR/src/c2.txt"
close_as sessA 2
assert_eq "chunk 2 then closes normally" "Chunk 2 complete. Now on chunk 3 of 3." "$(last_line "$RESULT")"
cleanup_test_dir
echo ""

begin_test "a close whose later steps were lost is finished by running it again"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
close_as sessA 1
# As if the close stopped after the story's count: its current_chunk and the event never written.
sed -i.bak 's/^current_chunk:.*/current_chunk: 1/' "$STORY"; rm -f "$STORY.bak"
grep -v '"type":"chunk_completed"' "$LOG" > "$LOG.tmp"; mv "$LOG.tmp" "$LOG"
close_as sessA 1
assert_eq "exit 0" "0" "$EXIT_CODE"
assert_contains "says it finished what was left undone" "Chunk 1 already closed; finished what an earlier attempt left undone." "$RESULT"
assert_eq "the story's current_chunk is put right" "2" "$(fm_value "$STORY" current_chunk)"
assert_eq "the event is written once" "1" "$(count_in_log '"type":"chunk_completed"')"
cleanup_test_dir
echo ""

begin_test "a close, and a retried close, write neither timestamp"
new_build
STATE_BEFORE=$(cat "$CYCLE_DIR/.state")
GLOBAL_BEFORE=$(cat "$TEST_DIR/.craft/.global-state")
echo c1 > "$TEST_DIR/src/c1.txt"
close_as sessA 1
assert_eq "the close leaves the cycle's .state as it was" "$STATE_BEFORE" "$(cat "$CYCLE_DIR/.state")"
assert_eq "the close leaves .global-state as it was" "$GLOBAL_BEFORE" "$(cat "$TEST_DIR/.craft/.global-state")"
# As if the close stopped after the story's count: its current_chunk and the event never written.
sed -i.bak 's/^current_chunk:.*/current_chunk: 1/' "$STORY"; rm -f "$STORY.bak"
printf 'story: 1-s\nchunk: 1\n' > "$ND"
close_as sessA 1 --not-done
assert_eq "exit 0" "0" "$EXIT_CODE"
assert_contains "says it finished what was left undone" "finished what an earlier attempt left undone" "$RESULT"
assert_not_contains "the cycle's .state gets no LAST_VALIDATION" 'LAST_VALIDATION=' "$(cat "$CYCLE_DIR/.state")"
assert_not_contains ".global-state gets no LAST_ACTIVITY" 'LAST_ACTIVITY=' "$(cat "$TEST_DIR/.craft/.global-state")"
assert_eq "the retry leaves .global-state as it was" "$GLOBAL_BEFORE" "$(cat "$TEST_DIR/.craft/.global-state")"
cleanup_test_dir
echo ""

begin_test "a chunk counted complete with no snapshot (an older build) is refused, never remade from later work"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
sed -i.bak 's/^chunks_complete:.*/chunks_complete: 1/' "$STORY"; rm -f "$STORY.bak"
echo later > "$TEST_DIR/src/later.txt"
BEFORE=$(fingerprint)
close_as sessA 1
assert_eq "exit 1" "1" "$EXIT_CODE"
assert_contains "says the snapshot is missing and what to do" "refused: chunk 1 of 1-s is counted complete, but its snapshot is not in the story's log" "$RESULT"
assert_contains "resume goes on to chunk 2" "resume it to go on" "$RESULT"
assert_eq "nothing changed" "$BEFORE" "$(fingerprint)"
assert_eq "no chunk-1 snapshot was made" "0" "$(count_in_log '"name":"chunk-1"')"
cleanup_test_dir
echo ""

begin_test "a snapshot that cannot be taken moves nothing; the same call with the same list run again applies it"
if [ "$(id -u)" = "0" ]; then
  echo "  SKIP: running as root, which reads any file"
else
  new_build
  echo c1 > "$TEST_DIR/src/c1.txt"
  echo secret > "$TEST_DIR/src/locked.txt"; chmod 000 "$TEST_DIR/src/locked.txt"
  printf 'story: 1-s\nchunk: 1\nbox: one documented\nreason: docs later\n' > "$ND"
  BEFORE=$(fingerprint)
  close_as sessA 1 --not-done
  assert_eq "exit 1" "1" "$EXIT_CODE"
  assert_contains "says the snapshot could not be taken" "refused: chunk 1's snapshot could not be taken" "$RESULT"
  assert_eq "story, state and log unchanged" "$BEFORE" "$(fingerprint)"
  chmod 644 "$TEST_DIR/src/locked.txt"
  close_as sessA 1 --not-done
  assert_eq "the same call run again closes" "Chunk 1 complete. Now on chunk 2 of 3." "$(last_line "$RESULT")"
  assert_contains_literal "and applies the list" "- [ ] one documented (not done: docs later)" "$(cat "$STORY")"
  assert_contains_literal "the other box is ticked" "- [x] one works" "$(cat "$STORY")"
  cleanup_test_dir
fi
echo ""

begin_test "an earlier attempt's snapshot is used only while the files are unchanged"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
# As if an earlier attempt took chunk 1's snapshot and stopped before its counters.
bash "$SCRIPTS_DIR/story-snapshot.sh" take "$STORY" "$TEST_DIR" chunk-1 >/dev/null
close_as sessA 1
assert_eq "files unchanged: the close goes on" "Chunk 1 complete. Now on chunk 2 of 3." "$(last_line "$RESULT")"
assert_eq "with that one snapshot" "1" "$(count_in_log '"name":"chunk-1"')"
cleanup_test_dir
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
bash "$SCRIPTS_DIR/story-snapshot.sh" take "$STORY" "$TEST_DIR" chunk-1 >/dev/null
echo "more chunk 1 work" > "$TEST_DIR/src/c1b.txt"
BEFORE=$(fingerprint)
close_as sessA 1
assert_eq "files changed since: exit 1" "1" "$EXIT_CODE"
assert_contains "names the snapshot line to remove" "remove the story_snapshot_named line named chunk-1 from $LOG" "$RESULT"
assert_eq "nothing changed" "$BEFORE" "$(fingerprint)"
grep -v '"name":"chunk-1"' "$LOG" > "$LOG.tmp"; mv "$LOG.tmp" "$LOG"
close_as sessA 1
assert_eq "after the recovery the close goes on" "Chunk 1 complete. Now on chunk 2 of 3." "$(last_line "$RESULT")"
CH=$(bash "$SCRIPTS_DIR/story-snapshot.sh" changes "$STORY" "$TEST_DIR" chunk-1)
assert_contains "and chunk 1's snapshot holds the later work" "changed: 0 files" "$CH"
cleanup_test_dir
echo ""

begin_test "a wrong chunk number or a story not being built is refused with nothing changed"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
BEFORE=$(fingerprint)
for n in 0 abc 4 2; do
  close_as sessA "$n"
  assert_eq "chunk '$n': exit 1" "1" "$EXIT_CODE"
  assert_contains "chunk '$n': a refused: line" "^refused: " "$RESULT"
done
assert_eq "nothing changed" "$BEFORE" "$(fingerprint)"
close_as sessA 1
echo c2 > "$TEST_DIR/src/c2.txt"
close_as sessA 2
BEFORE=$(fingerprint)
close_as sessA 1
assert_eq "a chunk the story has moved past: exit 1" "1" "$EXIT_CODE"
assert_contains "says it moved on" "has moved on to chunk 3" "$RESULT"
assert_eq "and nothing changed" "$BEFORE" "$(fingerprint)"
sed -i.bak 's/^status:.*/status: complete/' "$STORY"; rm -f "$STORY.bak"
close_as sessA 3
assert_eq "a story not active: exit 1" "1" "$EXIT_CODE"
assert_contains "says it is not being built" "is not being built" "$RESULT"
cleanup_test_dir
echo ""

begin_test "a new session: the one that lost the story is refused, the one that took it over closes, and a compaction redo is idempotent"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
close_as sessB 1
assert_eq "a session without the story's gate: exit 1" "1" "$EXIT_CODE"
assert_contains "says another session holds it" "another session holds story 1-s's write gate" "$RESULT"
close_as sessA 1
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/write-gate.sh" --root "$TEST_DIR" open story "$STORY" --take-over >/dev/null)
NEXT_N=$(( $(fm_value "$STORY" chunks_complete) + 1 ))
assert_eq "Resume reads chunk 2 as next" "2" "$NEXT_N"
RC=0; (cd "$TEST_DIR" && bash "$SCRIPTS_DIR/fix-checks.sh" changed "$TEST_DIR" "$(grep -o '"snapshot":"[0-9a-f]*"' "$LOG" | tail -1 | cut -d'"' -f4)" >/dev/null 2>&1) || RC=$?
assert_eq "Resume's start-snapshot check passes" "0" "$RC"
close_as sessB 1
assert_contains "the new session's redo of chunk 1 is already closed" "already closed" "$RESULT"
echo c2 > "$TEST_DIR/src/c2.txt"
close_as sessA 2
assert_eq "the session that lost the story cannot close chunk 2" "1" "$EXIT_CODE"
close_as sessB 2
assert_eq "the session holding it closes chunk 2" "Chunk 2 complete. Now on chunk 3 of 3." "$(last_line "$RESULT")"
cleanup_test_dir
echo ""

begin_test "a session judged gone that was alive: after another session picks the story up, its chunk close is refused and nothing moves"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
# Session A's terminal is recorded as ended, though A goes on: a wrong "gone".
sleep 0 & DEAD=$!; wait "$DEAD" 2>/dev/null || true
mkdir -p "$TEST_DIR/.craft/.session/sessA"
printf '%s\n' "$DEAD" > "$TEST_DIR/.craft/.session/sessA/owner.pid"
PICK=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/write-gate.sh" --root "$TEST_DIR" claim story "$STORY" --pick-up)
assert_contains "session B picks the story up" "opened " "$PICK"
BEFORE=$(fingerprint)
close_as sessA 1
assert_eq "session A's close: exit 1" "1" "$EXIT_CODE"
assert_contains "says another session holds it" "another session holds story 1-s's write gate" "$RESULT"
assert_eq "nothing moved" "$BEFORE" "$(fingerprint)"
close_as sessB 1
assert_eq "session B closes chunk 1" "Chunk 1 complete. Now on chunk 2 of 3." "$(last_line "$RESULT")"
cleanup_test_dir
echo ""

begin_test "the repeat-close check needs no python3: with a broken python3 a repeat close is still already closed"
new_build
echo c1 > "$TEST_DIR/src/c1.txt"
close_as sessA 1
mkdir -p "$TEST_DIR/fakebin"; printf '#!/bin/sh\nexit 2\n' > "$TEST_DIR/fakebin/python3"; chmod +x "$TEST_DIR/fakebin/python3"
set +e
RESULT=$(cd "$TEST_DIR" && PATH="$TEST_DIR/fakebin:$PATH" CLAUDE_CODE_SESSION_ID=sessA bash "$COMPLETE_CHUNK_SCRIPT" "$STORY" 1 2>/dev/null)
EXIT_CODE=$?
set -e
assert_eq "exit 0" "0" "$EXIT_CODE"
assert_contains "already closed" "Chunk 1 already closed; nothing was redone." "$RESULT"
rm -rf "$TEST_DIR/fakebin"
cleanup_test_dir
echo ""

begin_test "an older build with no chunk snapshots closes its next chunk normally"
new_build
sed -i.bak -e 's/^chunks_complete:.*/chunks_complete: 1/' -e 's/^current_chunk:.*/current_chunk: 2/' "$STORY"; rm -f "$STORY.bak"
echo "chunk 1 of the older build" > "$TEST_DIR/src/c1.txt"
echo "chunk 2" > "$TEST_DIR/src/c2.txt"
close_as sessA 2
assert_eq "chunk 2 closes" "Chunk 2 complete. Now on chunk 3 of 3." "$(last_line "$RESULT")"
assert_eq "with its own snapshot" "1" "$(count_in_log '"name":"chunk-2"')"
assert_eq "and none remade for chunk 1" "0" "$(count_in_log '"name":"chunk-1"')"
cleanup_test_dir
echo ""

begin_test "the last chunk counted closed without its snapshot says every chunk is built"
new_build
sed -i.bak 's/^chunks_complete:.*/chunks_complete: 3/' "$STORY"; rm -f "$STORY.bak"
close_as sessA 3
assert_eq "exit 1" "1" "$EXIT_CODE"
assert_contains "points to finishing the story" "every chunk is built: resume it to finish the story" "$RESULT"
assert_not_contains "and names no chunk past the last" "chunk 4" "$RESULT"
cleanup_test_dir
echo ""

begin_test "two stories started in one cycle by two sessions: each closes its own chunks"
new_build
T="$CYCLE_DIR/stories/2-t.md"
printf -- '---\ntitle: T\nstatus: ready\ncycle: 1-c\nstory_number: 2\ncurrent_chunk: 0\nchunks_total: 2\nchunks_complete: 0\n---\n# T\n### Chunk 1: one\n**Done When:**\n- [ ] t works\n### Chunk 2: two\n**Done When:**\n- [ ] t two works\n' > "$T"
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/start-story.sh" "$T" >/dev/null)
close_b() { set +e; RESULT=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$COMPLETE_CHUNK_SCRIPT" "$T" "$1" 2>/dev/null); EXIT_CODE=$?; set -e; }
echo c1 > "$TEST_DIR/src/c1.txt"
T_BEFORE=$(cksum < "$T")
close_as sessA 1
assert_eq "A closes its chunk while B's story is being built" "0" "$EXIT_CODE"
assert_eq "A's count moved" "1" "$(fm_value "$STORY" chunks_complete)"
assert_eq "B's story is untouched by A's close" "$T_BEFORE" "$(cksum < "$T")"
assert_eq "and the cycle's state names no story or chunk for B to lose" "" "$(grep -E '^(CURRENT_STORY|CURRENT_CHUNK|TOTAL_CHUNKS)=' "$CYCLE_DIR/.state" || true)"
echo t1 > "$TEST_DIR/src/t1.txt"
close_b 1
assert_eq "B closes its own chunk" "0" "$EXIT_CODE"
assert_eq "B's count moved" "1" "$(fm_value "$T" chunks_complete)"
assert_eq "A's count did not move" "1" "$(fm_value "$STORY" chunks_complete)"
echo c2 > "$TEST_DIR/src/c2.txt"; echo t2 > "$TEST_DIR/src/t2.txt"
close_as sessA 2
assert_eq "A closes chunk 2" "0" "$EXIT_CODE"
close_b 2
assert_eq "B closes chunk 2" "0" "$EXIT_CODE"
assert_eq "A is at chunk 2 of its own" "2" "$(fm_value "$STORY" chunks_complete)"
assert_eq "B is at chunk 2 of its own" "2" "$(fm_value "$T" chunks_complete)"
cleanup_test_dir
echo ""

begin_test "two stories built at once by two sessions: each close's list ticks and annotates only its own story"
new_build
T="$CYCLE_DIR/stories/2-t.md"
printf -- '---\ntitle: T\nstatus: ready\ncycle: 1-c\nstory_number: 2\ncurrent_chunk: 0\nchunks_total: 2\nchunks_complete: 0\n---\n# T\n### Chunk 1: one\n**Done When:**\n- [ ] t works\n- [ ] t documented\n### Chunk 2: two\n**Done When:**\n- [ ] t two works\n- [ ] t two documented\n' > "$T"
(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID=sessB bash "$SCRIPTS_DIR/start-story.sh" "$T" >/dev/null)
# close_with <session> <story file> <N>: the close with the list on stdin, as one call.
close_with() {
  set +e
  RESULT=$(cd "$TEST_DIR" && CLAUDE_CODE_SESSION_ID="$1" bash "$COMPLETE_CHUNK_SCRIPT" --not-done "$2" "$3" 2>/dev/null < "$ND")
  EXIT_CODE=$?
  set -e
}
echo a1 > "$TEST_DIR/src/a1.txt"
printf 'story: 1-s\nchunk: 1\nbox: one documented\nreason: A has no docs yet\n' > "$ND"
close_with sessA "$STORY" 1
assert_contains_literal "A's chunk 1 counts" "Done When: chunk 1 - 1 ticked, 1 left open." "$RESULT"
echo b1 > "$TEST_DIR/src/b1.txt"
printf 'story: 2-t\nchunk: 1\nbox: t works\nreason: B not run on Safari\n' > "$ND"
close_with sessB "$T" 1
assert_contains_literal "B's chunk 1 counts" "Done When: chunk 1 - 1 ticked, 1 left open." "$RESULT"
echo a2 > "$TEST_DIR/src/a2.txt"
printf 'story: 1-s\nchunk: 2\n' > "$ND"
close_with sessA "$STORY" 2
assert_contains_literal "A's chunk 2 counts" "Done When: chunk 2 - 1 ticked, 0 left open." "$RESULT"
echo b2 > "$TEST_DIR/src/b2.txt"
printf 'story: 2-t\nchunk: 2\nbox: t two documented\nreason: B docs later\n' > "$ND"
close_with sessB "$T" 2
assert_contains_literal "B's chunk 2 counts" "Done When: chunk 2 - 1 ticked, 1 left open." "$RESULT"
A_TEXT=$(cat "$STORY"); B_TEXT=$(cat "$T")
assert_contains_literal "A: chunk 1's other box ticked" "- [x] one works" "$A_TEXT"
assert_contains_literal "A: its own reason" "- [ ] one documented (not done: A has no docs yet)" "$A_TEXT"
assert_contains_literal "A: chunk 2 ticked" "- [x] two works" "$A_TEXT"
assert_not_contains "A: none of B's reasons" "B " "$(grep 'not done' "$STORY" || true)"
assert_contains_literal "B: its own reason on chunk 1" "- [ ] t works (not done: B not run on Safari)" "$B_TEXT"
assert_contains_literal "B: chunk 1's other box ticked" "- [x] t documented" "$B_TEXT"
assert_contains_literal "B: chunk 2's box ticked" "- [x] t two works" "$B_TEXT"
assert_contains_literal "B: its own reason on chunk 2" "- [ ] t two documented (not done: B docs later)" "$B_TEXT"
assert_not_contains "B: none of A's reasons" "A has" "$B_TEXT"
assert_eq "A is at chunk 2 of 3" "2" "$(fm_value "$STORY" chunks_complete)"
assert_eq "B is at chunk 2 of 2" "2" "$(fm_value "$T" chunks_complete)"
cleanup_test_dir
echo ""

begin_test "the background build's last close hands Story Final a story with every chunk's work since its start"
new_build
for n in 1 2 3; do
  echo "chunk $n" > "$TEST_DIR/src/c$n.txt"
  close_as sessA "$n"
done
assert_eq "every chunk counted" "3" "$(fm_value "$STORY" chunks_complete)"
assert_eq "Resume would finish the story (N is past chunks_total)" "yes" "$([ $(( $(fm_value "$STORY" chunks_complete) + 1 )) -gt 3 ] && echo yes || echo no)"
FINAL=$(bash "$SCRIPTS_DIR/story-snapshot.sh" changes "$STORY" "$TEST_DIR" start)
for n in 1 2 3; do assert_contains "Story Final's diff holds chunk $n's work" "src/c$n.txt" "$FINAL"; done
assert_not_contains "and not what was there before the start" "src/base.txt" "$FINAL"
assert_file_not_exists "no continuation note from the closes" "$TEST_DIR/.craft/.continuation"
cleanup_test_dir
echo ""

# Test: build loop wiring
begin_test "the build loop's passed-chunk call passes the flag"
IMPL_CMD="$SCRIPT_DIR/../plugins/craft/skills/story-build/SKILL.md"
assert_contains_literal "build loop uses the flag and sends the list in the call" 'complete-chunk.sh" --not-done "<story file>" <N> <<'"'"'LIST'"'"'' "$(cat "$IMPL_CMD")"
LOOP_CALLS=$(grep -c 'bash .*complete-chunk\.sh' "$IMPL_CMD" || true)
LOOP_FLAGGED=$(grep 'bash .*complete-chunk\.sh' "$IMPL_CMD" | grep -c -- '--not-done' || true)
assert_eq "every build loop call carries the flag" "$LOOP_CALLS" "$LOOP_FLAGGED"
echo ""

# --- Summary ---
finish_tests

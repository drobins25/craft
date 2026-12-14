#!/bin/bash
# test-build-stopped.sh - build-stopped.sh sets and clears a story's build_stopped
# frontmatter field, and changes no other byte of the story.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

STOPPED="$SCRIPTS_DIR/build-stopped.sh"

echo "=== test-build-stopped.sh ==="
echo ""

ROOT=$(mktemp -d)
trap 'rm -rf "$ROOT"' EXIT
STORY="$ROOT/s.md"

# A story whose body holds a build_stopped: line and a --- rule, which never change.
write_story() {
  cat > "$STORY" << 'EOF'
---
title: "S"
status: active
chunks_total: 3
---
# S

build_stopped: true is how the field reads.

---
EOF
}

# run <args...>: sets OUT and RC.
run() {
  RC=0
  OUT=$(bash "$STOPPED" "$@" 2>&1) || RC=$?
}

begin_test "set writes build_stopped: true under status and changes nothing else"
write_story
cp "$STORY" "$ROOT/before.md"
run "$STORY" set
assert_eq "exit 0" "0" "$RC"
assert_eq "the last line says it was set" "Build stopped set: $STORY" "$(printf '%s\n' "$OUT" | tail -1)"
assert_eq "the field sits right under status" "build_stopped: true" "$(sed -n 4p "$STORY")"
assert_eq "every other line is byte for byte" "same" "$(sed '4d' "$STORY" | cmp -s - "$ROOT/before.md" && echo same || echo differs)"
echo ""

begin_test "set twice leaves one field and the same bytes"
cp "$STORY" "$ROOT/once.md"
run "$STORY" set
assert_eq "exit 0" "0" "$RC"
assert_eq "the file is unchanged" "same" "$(cmp -s "$STORY" "$ROOT/once.md" && echo same || echo differs)"
assert_eq "one field in the frontmatter" "1" "$(sed -n '2,/^---$/p' "$STORY" | grep -c '^build_stopped:')"
echo ""

begin_test "clear removes the field and gives back the story as it was"
run "$STORY" clear
assert_eq "exit 0" "0" "$RC"
assert_eq "the last line says it was cleared" "Build stopped cleared: $STORY" "$(printf '%s\n' "$OUT" | tail -1)"
assert_eq "the story is byte for byte as before" "same" "$(cmp -s "$STORY" "$ROOT/before.md" && echo same || echo differs)"
echo ""

begin_test "clear with no field leaves the file alone"
run "$STORY" clear
assert_eq "exit 0" "0" "$RC"
assert_eq "the last line says it was cleared" "Build stopped cleared: $STORY" "$(printf '%s\n' "$OUT" | tail -1)"
assert_eq "the story is unchanged" "same" "$(cmp -s "$STORY" "$ROOT/before.md" && echo same || echo differs)"
echo ""

begin_test "a story with no status line gets the field just before the closing ---"
printf -- '---\ntitle: "S"\n---\nbody\n' > "$STORY"
run "$STORY" set
assert_eq "exit 0" "0" "$RC"
assert_eq "the field closes the block" '---
title: "S"
build_stopped: true
---
body' "$(cat "$STORY")"
echo ""

begin_test "an old value is rewritten, CRLF lines and the file's mode are kept, and no temp file is left"
printf -- '---\r\nstatus: active\r\nbuild_stopped: false\r\n---\r\nbody\r\n' > "$STORY"
chmod 0640 "$STORY"
run "$STORY" set
assert_eq "exit 0" "0" "$RC"
assert_eq "one field, now true" "build_stopped: true" "$(grep '^build_stopped:' "$STORY")"
assert_eq "the other four lines keep CRLF" "4" "$(grep -c $'\r$' "$STORY")"
assert_eq "mode kept" "640" "$(stat -c '%a' "$STORY" 2>/dev/null || stat -f '%Lp' "$STORY")"
assert_eq "no temp files left" "0" "$(find "$ROOT" -name '.story-field.*' | wc -l | tr -d ' ')"
echo ""

begin_test "a path relative to the folder it runs in"
write_story
RC=0; OUT=$(cd "$ROOT" && bash "$STOPPED" s.md set 2>&1) || RC=$?
assert_eq "exit 0" "0" "$RC"
assert_eq "names the absolute path" "Build stopped set: $ROOT/s.md" "$(printf '%s\n' "$OUT" | tail -1)"
echo ""

begin_test "a missing file, a file with no closed frontmatter block and a bad argument exit 1 and change nothing"
run "$ROOT/missing.md" set
assert_eq "missing file: exit 1" "1" "$RC"
assert_contains "missing file: says so" "Story file not found" "$OUT"
assert_file_not_exists "missing file: nothing created" "$ROOT/missing.md"
for BODY in 'no frontmatter\n' '---\nstatus: active\nno closing rule\n'; do
  printf -- "$BODY" > "$ROOT/bad.md"
  cp "$ROOT/bad.md" "$ROOT/bad.before"
  run "$ROOT/bad.md" set
  assert_eq "no closed block: exit 1" "1" "$RC"
  assert_eq "no closed block: refused, never set" "Error: Story file has no frontmatter block: $ROOT/bad.md" "$OUT"
  assert_eq "no closed block: unchanged" "same" "$(cmp -s "$ROOT/bad.md" "$ROOT/bad.before" && echo same || echo differs)"
done
write_story
cp "$STORY" "$ROOT/before.md"
run "$STORY" stopped
assert_eq "bad action: exit 1" "1" "$RC"
assert_contains "bad action: names it" "Invalid action 'stopped'" "$OUT"
run "$STORY"
assert_eq "no action: exit 1" "1" "$RC"
assert_contains "no action: prints the usage" "Usage: build-stopped.sh <story-file> <set|clear>" "$OUT"
assert_eq "the story is unchanged" "same" "$(cmp -s "$STORY" "$ROOT/before.md" && echo same || echo differs)"
echo ""

finish_tests

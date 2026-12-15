#!/bin/bash
# test-build-stopped.sh - build-stopped.sh sets and clears a story's build_stopped
# frontmatter field, and changes no other byte of the story.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

STOPPED="$SCRIPTS_DIR/build-stopped.sh"

echo "=== test-build-stopped.sh ==="
echo ""

# Stories live in a cycle's stories folder under .craft, as Craft's do.
BASE=$(mktemp -d)
trap 'rm -rf "$BASE"' EXIT
ROOT="$BASE/.craft/cycles/c/stories"
mkdir -p "$ROOT"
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
assert_eq "no temp files left" "0" "$(find "$BASE" -name '.story-field.*' | wc -l | tr -d ' ')"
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

begin_test "a write killed before its rename leaves nothing a commit can pick up"
P=$(mktemp -d); P=$(cd "$P" && pwd -P)
(cd "$P" && git init -q && git config user.name t && git config user.email t@example.com)
mkdir -p "$P/.craft/cycles/c/stories"
printf -- '---\nstatus: active\n---\nbody\n' > "$P/.craft/cycles/c/stories/k.md"
cp "$P/.craft/cycles/c/stories/k.md" "$P/k.before"
# The writer is killed where its rename would run: its own shell, so $$ is that shell.
bash -c 'source "$1"; mv() { kill -9 $$; }; story_field "$2" build_stopped true' _ \
  "$SCRIPTS_DIR/story-field.sh" "$P/.craft/cycles/c/stories/k.md" >/dev/null 2>&1 && KILL_RC=0 || KILL_RC=$?
assert_eq "the writer was killed" "137" "$KILL_RC"
assert_eq "the story is unchanged" "same" "$(cmp -s "$P/.craft/cycles/c/stories/k.md" "$P/k.before" && echo same || echo differs)"
assert_eq "the stories folder holds only the story" "k.md" "$(ls -A "$P/.craft/cycles/c/stories")"
assert_eq "git lists only the story as new under .craft" ".craft/cycles/c/stories/k.md" "$(cd "$P" && git ls-files --others --exclude-standard -- .craft)"
assert_eq "the gate folder made for it ignores everything" "*" "$(cat "$P/.craft/.gate/.gitignore")"
rm -rf "$P"
echo ""

begin_test "a story file under no .craft folder is refused, unchanged"
P=$(mktemp -d)
printf -- '---\nstatus: active\n---\nbody\n' > "$P/loose.md"
cp "$P/loose.md" "$P/loose.before"
run "$P/loose.md" set
assert_eq "exit 1" "1" "$RC"
assert_eq "names why" "Error: Story file is not under a .craft folder: $P/loose.md" "$OUT"
assert_eq "unchanged" "same" "$(cmp -s "$P/loose.md" "$P/loose.before" && echo same || echo differs)"
rm -rf "$P"
echo ""

begin_test "a gate folder whose ignore file the user deleted is left that way"
rm -f "$BASE/.craft/.gate/.gitignore"
write_story
run "$STORY" set
assert_eq "exit 0" "0" "$RC"
assert_file_not_exists "no ignore file is seeded again" "$BASE/.craft/.gate/.gitignore"
echo ""

begin_test "a .craft linked in from a folder with another name: set and clear go through the link"
LINKED=$(mktemp -d); LINKED=$(cd "$LINKED" && pwd -P)
mkdir -p "$LINKED/store/cycles/c/stories" "$LINKED/proj"
ln -s ../store "$LINKED/proj/.craft"
printf -- '---\nstatus: active\n---\nbody\n' > "$LINKED/store/cycles/c/stories/l.md"
run "$LINKED/proj/.craft/cycles/c/stories/l.md" set
assert_eq "set: exit 0" "0" "$RC"
assert_eq "set: written to the story" "build_stopped: true" "$(grep '^build_stopped:' "$LINKED/store/cycles/c/stories/l.md")"
run "$LINKED/proj/.craft/cycles/c/stories/l.md" clear
assert_eq "clear: exit 0" "0" "$RC"
assert_eq "clear: the field is gone" "" "$(grep '^build_stopped:' "$LINKED/store/cycles/c/stories/l.md" || true)"
assert_eq "the link is still a link" "link" "$([ -L "$LINKED/proj/.craft" ] && echo link)"
assert_eq "no temp files left" "0" "$(find "$LINKED/store" -name '.story-field.*' | wc -l | tr -d ' ')"
rm -rf "$LINKED"
echo ""

finish_tests

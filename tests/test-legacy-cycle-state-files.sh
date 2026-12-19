#!/bin/bash
# test-legacy-cycle-state-files.sh - TEMPORARY, REMOVE ON 2027-03-18.
# Delete this file together with the "TEMPORARY legacy cycle state files" block in
# hooks/scripts/session-start.sh. Nothing else depends on either.
#
# Craft 3.0.0 kept a .state file in each cycle beside cycle.yaml. Nothing reads it
# now, so a session start removes it, after the build-stopped carry has moved any
# stopped build onto its story. It stays while a story in its cycle is active (a
# 3.0.0 terminal may be building it), while it holds a stop the carry could not
# move, and while git tracks it; a tracked one is never carried from or
# rewritten either. A cycle without one is left as it is, and a
# second start (a compaction) changes nothing.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

SESSION_SCRIPT="$SCRIPTS_DIR/session-start.sh"

echo "=== test-legacy-cycle-state-files.sh ==="
echo ""

# A project with cycle 1-a (a .state naming a stopped build of story s) and cycle
# 2-b (no .state); sets TEST_DIR
project() {
  TEST_DIR=$(make_tmp)
  mkdir -p "$TEST_DIR/.craft/cycles/1-a/stories" "$TEST_DIR/.craft/cycles/2-b/stories"
  printf -- '---\nname: p\n---\n' > "$TEST_DIR/.craft/project.md"
  printf '# Craft Global State\n' > "$TEST_DIR/.craft/.global-state"
  printf 'title: "A"\nstatus: active\n' > "$TEST_DIR/.craft/cycles/1-a/cycle.yaml"
  printf -- '---\ntitle: "S"\nstatus: active\n---\nbody\n' > "$TEST_DIR/.craft/cycles/1-a/stories/s.md"
  printf '# Cycle State\nCYCLE_NAME="a"\nCYCLE_STATUS="active"\nBUILD_STOPPED="s"\n' > "$TEST_DIR/.craft/cycles/1-a/.state"
  printf 'title: "B"\nstatus: planning\n' > "$TEST_DIR/.craft/cycles/2-b/cycle.yaml"
}

start() {
  SESSION_EXIT=0
  (cd "$TEST_DIR" && env -u PROJECT_ROOT -u CRAFT_PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID -u CLAUDE_CODE_SESSION_ID -u CLAUDE_ENV_FILE \
    bash "$SESSION_SCRIPT" </dev/null >/dev/null 2>&1) || SESSION_EXIT=$?
}

begin_test "a stopped build reaches its story first; the .state goes once no story there is active"
project
start
assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_eq "the story carries the stop" "build_stopped: true" "$(grep '^build_stopped:' "$TEST_DIR/.craft/cycles/1-a/stories/s.md" || true)"
assert_eq "the stop line is gone, the rest kept while the story is active" '# Cycle State
CYCLE_NAME="a"
CYCLE_STATUS="active"' "$(cat "$TEST_DIR/.craft/cycles/1-a/.state")"
sed -i.bak 's/^status: active/status: complete/' "$TEST_DIR/.craft/cycles/1-a/stories/s.md" && rm -f "$TEST_DIR/.craft/cycles/1-a/stories/s.md.bak"
start
assert_file_not_exists "then the .state file is gone" "$TEST_DIR/.craft/cycles/1-a/.state"
assert_eq "no working file is left in the cycle" "" "$(ls -A "$TEST_DIR/.craft/cycles/1-a" | grep -vE '^(cycle.yaml|stories)$' || true)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a cycle without a .state is left as it is"
project
B="$TEST_DIR/.craft/cycles/2-b"
touch -t 202601010000 "$B/cycle.yaml"
BEFORE=$(ls -lA "$B" "$B/cycle.yaml")
start
assert_eq "byte-identical, mtime included, and no file made" "$BEFORE" "$(ls -lA "$B" "$B/cycle.yaml")"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a second start, as after a compaction, changes nothing"
project
start
SNAP=$(cd "$TEST_DIR/.craft/cycles" && find . -type f | sort | xargs cksum)
start
assert_eq "the session starts again" "0" "$SESSION_EXIT"
assert_eq "every cycle file is as the first start left it" "$SNAP" "$(cd "$TEST_DIR/.craft/cycles" && find . -type f | sort | xargs cksum)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "an active story keeps its cycle's .state; once it is done, the next start removes it"
project
printf '# Cycle State\nCYCLE_STATUS="active"\n' > "$TEST_DIR/.craft/cycles/1-a/.state"
start
assert_file_exists "kept while the story is active" "$TEST_DIR/.craft/cycles/1-a/.state"
sed -i.bak 's/^status: active/status: complete/' "$TEST_DIR/.craft/cycles/1-a/stories/s.md" && rm -f "$TEST_DIR/.craft/cycles/1-a/stories/s.md.bak"
start
assert_file_not_exists "removed once no story there is active" "$TEST_DIR/.craft/cycles/1-a/.state"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a .state git tracks is left as it is"
project
sed -i.bak 's/^status: active/status: complete/' "$TEST_DIR/.craft/cycles/1-a/stories/s.md" && rm -f "$TEST_DIR/.craft/cycles/1-a/stories/s.md.bak"
printf '# Cycle State\nCYCLE_STATUS="active"\n' > "$TEST_DIR/.craft/cycles/1-a/.state"
mkdir -p "$TEST_DIR/.craft/cycles/3-c"
printf 'title: "C"\nstatus: active\n' > "$TEST_DIR/.craft/cycles/3-c/cycle.yaml"
printf 'CYCLE_STATUS="active"\n' > "$TEST_DIR/.craft/cycles/3-c/.state"
(cd "$TEST_DIR" && git init -q && git config user.name t && git config user.email t@example.com \
  && git add .craft/cycles/1-a/.state .craft/cycles/1-a/cycle.yaml && git commit -qm base)
start
assert_file_exists "the tracked one stays" "$TEST_DIR/.craft/cycles/1-a/.state"
assert_eq "and git shows no change to it" "" "$(cd "$TEST_DIR" && git status --porcelain -- .craft/cycles/1-a/.state)"
assert_file_not_exists "an untracked one in the same repository goes" "$TEST_DIR/.craft/cycles/3-c/.state"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a stop the carry cannot move keeps its line and its file, for the next start"
project
# A story whose front matter never closes: build-stopped.sh refuses to set it.
printf -- '---\ntitle: "S"\nstatus: active\nbody\n' > "$TEST_DIR/.craft/cycles/1-a/stories/s.md"
cp "$TEST_DIR/.craft/cycles/1-a/.state" "$TEST_DIR/state.before"
start
assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_eq "the .state is unchanged, its stop line kept" "same" "$(cmp -s "$TEST_DIR/.craft/cycles/1-a/.state" "$TEST_DIR/state.before" && echo same || echo differs)"
sed -i.bak 's/^status: active/status: complete/' "$TEST_DIR/.craft/cycles/1-a/stories/s.md" && rm -f "$TEST_DIR/.craft/cycles/1-a/stories/s.md.bak"
start
assert_file_not_exists "a stop naming a complete story just goes, and so does the file" "$TEST_DIR/.craft/cycles/1-a/.state"
assert_eq "no working copy is left in .craft/.session" "" "$(find "$TEST_DIR/.craft/.session" -type f ! -name .gitignore 2>/dev/null)"
rm_tmp "$TEST_DIR"
echo ""

begin_test "a tracked .state holding a stop is left byte-identical, carries nothing, and git stays clean"
project
(cd "$TEST_DIR" && git init -q && git config user.name t && git config user.email t@example.com \
  && git add -A .craft/cycles && git commit -qm base)
cp "$TEST_DIR/.craft/cycles/1-a/.state" "$TEST_DIR/state.before"
cp "$TEST_DIR/.craft/cycles/1-a/stories/s.md" "$TEST_DIR/story.before"
start
assert_eq "the session starts" "0" "$SESSION_EXIT"
assert_eq "the .state is byte-identical" "same" "$(cmp -s "$TEST_DIR/.craft/cycles/1-a/.state" "$TEST_DIR/state.before" && echo same || echo differs)"
assert_eq "its story is unchanged" "same" "$(cmp -s "$TEST_DIR/.craft/cycles/1-a/stories/s.md" "$TEST_DIR/story.before" && echo same || echo differs)"
assert_eq "git status is clean under cycles" "" "$(cd "$TEST_DIR" && git status --porcelain -- .craft/cycles)"
rm_tmp "$TEST_DIR"
echo ""

finish_tests

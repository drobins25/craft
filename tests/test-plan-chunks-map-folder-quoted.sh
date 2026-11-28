#!/bin/bash
# test-plan-chunks-map-folder-quoted.sh - the map command the planning skill hands
# its planner quotes the folder argument, so a folder whose name holds glob
# characters (app/[slug], a Next.js route) reaches map-run.sh as one literal word.
#
# zsh, the default macOS shell, stops an unquoted app/[slug] with "no matches
# found"; bash's failglob option behaves the same way, and plain bash swaps the
# word for any file it happens to match. The test renders the skill's own line,
# runs it with a stub in place of map-run.sh that prints the words it received,
# and checks the folder arrives intact in every one of those shells' modes.
# Usage: bash tests/test-plan-chunks-map-folder-quoted.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

SKILL="$PLUGIN_ROOT/skills/plan-chunks/SKILL.md"
FOLDER='app/[slug]'

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
STUB_ROOT="$TMP/plugin"
mkdir -p "$STUB_ROOT/scripts/map" "$TMP/proj/app/[slug]" "$TMP/cwd/app"
printf '#!/bin/bash\nprintf "%%s\\n" "$@"\n' > "$STUB_ROOT/scripts/map/map-run.sh"
chmod +x "$STUB_ROOT/scripts/map/map-run.sh"
# A file the unquoted glob app/[slug] matches, so plain bash has something to swap in.
touch "$TMP/cwd/app/s"
EXPECTED="assemble
$FOLDER
--root
$TMP/proj"

# render <template line>: fill the skill's placeholders the way the skill tells
# the orchestrator to (resolved paths, the folder in place of [dir]).
render() {
  python3 - "$1" "$STUB_ROOT" "$FOLDER" "$TMP/proj" <<'PY'
import sys
line, root, folder, proj = sys.argv[1:5]
print(line.strip().replace("[PLUGIN_ROOT]", root).replace("[project root]", proj).replace("[dir]", folder))
PY
}

# run <shell options...> -- <command line>: run the line from a folder where the
# glob can match, print the words the stub received (or the shell's error).
run() {
  local opts=()
  while [ "$1" != "--" ]; do opts+=("$1"); shift; done
  shift
  (cd "$TMP/cwd" && bash "${opts[@]}" -c "$1" 2>&1)
}

LINE="$(grep -F 'scripts/map/map-run.sh assemble' "$SKILL")"

begin_test "the skill names one map command and quotes its folder"
assert_eq "exactly one map-run.sh assemble line in SKILL.md" "1" "$(printf '%s\n' "$LINE" | grep -c .)"
assert_contains_literal "the folder placeholder is in double quotes" 'assemble "[dir]" --root' "$LINE"

begin_test "the check can fail: the unquoted form loses the folder"
UNQUOTED="$(render "$(printf '%s' "$LINE" | sed 's/"\[dir\]"/[dir]/')")"
assert_not_eq "plain bash swaps app/[slug] for a matching file" "$EXPECTED" "$(run -- "$UNQUOTED")"
assert_not_eq "with failglob (zsh's default) the unquoted line stops" "$EXPECTED" "$(run -O failglob -- "$UNQUOTED")"

begin_test "the rendered line passes app/[slug] through as one literal word"
RENDERED="$(render "$LINE")"
assert_eq "plain bash" "$EXPECTED" "$(run -- "$RENDERED")"
assert_eq "bash with failglob (zsh's default)" "$EXPECTED" "$(run -O failglob -- "$RENDERED")"

finish_tests "test-plan-chunks-map-folder-quoted"

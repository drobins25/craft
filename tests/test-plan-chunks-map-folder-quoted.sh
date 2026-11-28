#!/bin/bash
# test-plan-chunks-map-folder-quoted.sh - every map command the planning
# instructions hand a planner quotes all three of its paths: the script path
# (the plugin root part), the folder, and the project root. A folder whose name
# holds glob characters (app/[slug], a Next.js route) and a plugin or project
# path with a space in it then reach map-run.sh as one literal word each.
#
# zsh, the default macOS shell, stops an unquoted app/[slug] with "no matches
# found"; bash's failglob option behaves the same way, and plain bash swaps the
# word for any file it happens to match. An unquoted path with a space splits
# into two words in every shell. The test finds every `map-run.sh assemble`
# line under plugins/craft, checks each one quotes all three paths, renders it,
# runs it with a stub in place of map-run.sh that prints the words it received,
# and checks every path arrives intact in plain bash and with failglob.
# Usage: bash tests/test-plan-chunks-map-folder-quoted.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

FOLDER='app/[slug]'

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
STUB_ROOT="$TMP/plugin root"
PROJ="$TMP/my project"
mkdir -p "$STUB_ROOT/scripts/map" "$PROJ/app/[slug]" "$TMP/cwd/app"
printf '#!/bin/bash\nprintf "%%s\\n" "$@"\n' > "$STUB_ROOT/scripts/map/map-run.sh"
chmod +x "$STUB_ROOT/scripts/map/map-run.sh"
# A file the unquoted glob app/[slug] matches, so plain bash has something to swap in.
touch "$TMP/cwd/app/s"
EXPECTED="assemble
$FOLDER
--root
$PROJ"

# render <template line>: fill the placeholders the way the instructions tell
# the orchestrator to (resolved paths, the folder in place of [dir]).
render() {
  python3 - "$1" "$STUB_ROOT" "$FOLDER" "$PROJ" <<'PY'
import sys
line, root, folder, proj = sys.argv[1:5]
line = line.strip()
for placeholder in ("[resolved PLUGIN_ROOT]", "[PLUGIN_ROOT]"):
    line = line.replace(placeholder, root)
print(line.replace("[project root]", proj).replace("[dir]", folder))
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

# all_quoted <template line>: "yes" when the script path, the folder and the
# project root are each in double quotes, "no" otherwise.
QUOTED_FORM='"\[(resolved )?PLUGIN_ROOT\]/scripts/map/map-run\.sh" assemble "\[dir\]" --root "\[project root\]"'
all_quoted() {
  if printf '%s\n' "$1" | grep -qE "$QUOTED_FORM"; then echo yes; else echo no; fi
}

# Every map command under plugins/craft, quoted or not. map-for-agents.md is
# left out: it is being removed and is not a planning instruction.
HITS="$(grep -rnE 'map-run\.sh"?[[:space:]]+assemble' "$PLUGIN_ROOT" --exclude=map-for-agents.md)"

count_in() { printf '%s\n' "$HITS" | grep -c "^$PLUGIN_ROOT/$1:"; }

begin_test "the finder sees every planning-mode map command"
assert_eq "SKILL.md has one" "1" "$(count_in skills/plan-chunks/SKILL.md)"
assert_eq "research-integration.md has two" "2" "$(count_in skills/plan-chunks/references/research-integration.md)"
assert_eq "team-planning.md has one" "1" "$(count_in skills/plan-chunks/references/team-planning.md)"
assert_eq "no other copies to check by hand" "4" "$(printf '%s\n' "$HITS" | grep -c .)"

while IFS= read -r hit; do
  [ -n "$hit" ] || continue
  file="${hit%%:*}"; rest="${hit#*:}"
  num="${rest%%:*}"; line="${rest#*:}"
  where="${file#"$PLUGIN_ROOT"/}:$num"

  begin_test "$where quotes all three paths and runs intact"
  assert_eq "the script path, folder and project root are each in double quotes" "yes" "$(all_quoted "$line")"
  rendered="$(render "$line")"
  assert_eq "plain bash" "$EXPECTED" "$(run -- "$rendered")"
  assert_eq "bash with failglob (zsh's default)" "$EXPECTED" "$(run -O failglob -- "$rendered")"
done <<< "$HITS"

# The controls: take one line and drop the quotes from one path at a time.
SAMPLE="$(printf '%s\n' "$HITS" | head -1)"; SAMPLE="${SAMPLE#*:}"; SAMPLE="${SAMPLE#*:}"
NO_SCRIPT_QUOTES="$(printf '%s' "$SAMPLE" | sed -E 's#"(\[[^]]*PLUGIN_ROOT\]/scripts/map/map-run\.sh)"#\1#')"
NO_FOLDER_QUOTES="$(printf '%s' "$SAMPLE" | sed 's/"\[dir\]"/[dir]/')"
NO_ROOT_QUOTES="$(printf '%s' "$SAMPLE" | sed 's/"\[project root\]"/[project root]/')"

begin_test "the check can fail: an unquoted script path is caught and splits"
assert_eq "the quote check flags it" "no" "$(all_quoted "$NO_SCRIPT_QUOTES")"
assert_not_eq "the space in the plugin root splits the command" "$EXPECTED" "$(run -- "$(render "$NO_SCRIPT_QUOTES")")"

begin_test "the check can fail: an unquoted folder is caught and loses app/[slug]"
assert_eq "the quote check flags it" "no" "$(all_quoted "$NO_FOLDER_QUOTES")"
assert_not_eq "plain bash swaps app/[slug] for a matching file" "$EXPECTED" "$(run -- "$(render "$NO_FOLDER_QUOTES")")"
assert_not_eq "with failglob (zsh's default) the unquoted line stops" "$EXPECTED" "$(run -O failglob -- "$(render "$NO_FOLDER_QUOTES")")"

begin_test "the check can fail: an unquoted project root is caught and splits"
assert_eq "the quote check flags it" "no" "$(all_quoted "$NO_ROOT_QUOTES")"
assert_not_eq "the space in the project root splits it" "$EXPECTED" "$(run -- "$(render "$NO_ROOT_QUOTES")")"

finish_tests "test-plan-chunks-map-folder-quoted"

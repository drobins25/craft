#!/bin/bash
# test-studio-wiring.sh - What a script can check about /craft:studio: the
# wording that keeps its page from breaking, the words the muse is given, the
# check behind the offer made while a story builds, and that the docs list it.
# Usage: bash tests/test-studio-wiring.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

STUDIO_CMD="$PLUGIN_ROOT/commands/craft-studio.md"
LAYOUT_FIXTURE="$TEST_HELPER_DIR/fixtures/craft-studio/layout-sentences.txt"

begin_test "the layout sentences are the ones Darin approved"
SENTENCES="$(cat "$LAYOUT_FIXTURE" 2>/dev/null || true)"
# An empty string is found in any file, so the fixture has to hold something.
assert_not_eq "the fixture holds the sentences" "" "$SENTENCES"
if [ -n "$SENTENCES" ] && [ -f "$STUDIO_CMD" ] && [[ "$(cat "$STUDIO_CMD")" == *"$SENTENCES"* ]]; then
  assert_eq "the command holds them exactly" "yes" "yes"
else
  assert_eq "the command holds them exactly" "yes" "no"
fi

MUSE_REF="$PLUGIN_ROOT/commands/references/let-the-muse-in.md"
MUSE_FIXTURE="$TEST_HELPER_DIR/fixtures/craft-studio/muse-words.txt"

begin_test "the muse's words are the ones that made K"
WORDS="$(cat "$MUSE_FIXTURE" 2>/dev/null || true)"
# The reference quotes nothing but those words, so every quoted line is compared.
QUOTED="$(sed -n -e 's/^> //p' -e 's/^>$//p' "$MUSE_REF" 2>/dev/null || true)"
assert_not_eq "the fixture holds the words" "" "$WORDS"
assert_eq "the quoted block equals the fixture" "$WORDS" "$QUOTED"
if [ -z "$WORDS" ] || [ "$WORDS" != "$QUOTED" ]; then
  echo "    These words are judged by the page they make on a plain project, not by this test. Show Darin the page first."
fi

IMPLEMENT_SKILL="$PLUGIN_ROOT/skills/story-implement/SKILL.md"
# The check is run exactly as the skill writes it, so it is read out of the skill.
OFFER_CHECK="$(grep -o "\`grep -s [^\`]*\`" "$IMPLEMENT_SKILL" | tr -d '`' || true)"
TMP=$(make_tmp)
trap 'rm_tmp "$TMP"' EXIT

# run_check <project root>: sets OUT and RC
run_check() {
  local cmd="${OFFER_CHECK//<its project root>/$1}"
  RC=0
  OUT="$(bash -c "$cmd" 2>&1)" || RC=$?
}
# tokens <project root> <printf format of the file>
tokens() {
  mkdir -p "$1/.craft/design"
  printf "$2" > "$1/.craft/design/tokens.yaml"
}
assert_offer() { # <label> <project root> <yes|no>
  run_check "$2"
  assert_eq "$1: exit 0" "0" "$RC"
  assert_eq "$1: prints a line" "$3" "$([ -n "$OUT" ] && echo yes || echo no)"
}

begin_test "the offer's check prints a line only for colors: at the start of a line"
assert_eq "the skill holds one such command" "1" "$(printf '%s' "$OFFER_CHECK" | grep -c 'grep -s' || true)"
tokens "$TMP/a site" 'colors:\n  ink: "#111111"\n'
tokens "$TMP/crlf" 'spacing:\r\n  s: 4px\r\ncolors:\r\n  ink: "#111111"\r\n'
tokens "$TMP/spacing" 'spacing:\n  s: 4px\n'
tokens "$TMP/indented" 'theme:\n  colors:\n    ink: "#111111"\n'
tokens "$TMP/commented" '# colors:\nnaming: kebab\n'
mkdir -p "$TMP/no-file/.craft"
assert_offer "colors:, a space in the path" "$TMP/a site" yes
assert_offer "Windows line endings" "$TMP/crlf" yes
assert_offer "spacing: alone" "$TMP/spacing" no
assert_offer "an indented colors:" "$TMP/indented" no
assert_offer "a commented colors:" "$TMP/commented" no
assert_offer "no tokens file" "$TMP/no-file" no

begin_test "a worktree story reads its own project's tokens"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1
# A sub-project with colors, in a repository whose top has tokens without them:
# a check run on any other folder than the story's project prints nothing.
REPO="$TMP/the repo"
WT="$TMP/my trees/login-bug"
git init -q -b main "$REPO"
tokens "$REPO" 'spacing:\n  s: 4px\n'
tokens "$REPO/apps/web" 'colors:\n  ink: "#111111"\n'
mkdir -p "$REPO/apps/web/.craft/backlog"
printf -- '---\nname: s\nworktree: login-bug\n---\n# s\n' > "$REPO/apps/web/.craft/backlog/s.md"
printf 'app\n' > "$REPO/apps/web/app.txt"
git -C "$REPO" add apps/web/app.txt
git -C "$REPO" commit -qm init
git -C "$REPO" worktree add -q "$WT" -b login-bug
ln -s "$REPO/apps/web/.craft" "$WT/apps/web/.craft"
ROOT_OUT="$(cd "$REPO" && bash "$SCRIPTS_DIR/story-root.sh" "$REPO/apps/web/.craft/backlog/s.md")" || true
STORY_PROJECT="$(printf '%s\n' "$ROOT_OUT" | sed -n 2p)"
assert_eq "story-root.sh names the worktree's sub-project" "$WT/apps/web" "$STORY_PROJECT"
assert_offer "the path it prints" "$STORY_PROJECT" yes
assert_contains_literal "its own colors line" "colors:" "$OUT"

begin_test "the docs match the commands"
DRIFT_RC=0
DRIFT_OUT="$(cd "$REPO_ROOT" && bash scripts/check-doc-drift.sh 2>&1)" || DRIFT_RC=$?
assert_eq "scripts/check-doc-drift.sh exits 0" "0" "$DRIFT_RC"
[ "$DRIFT_RC" -eq 0 ] || printf '%s\n' "$DRIFT_OUT"

finish_tests "test-studio-wiring"

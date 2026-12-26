#!/bin/bash
# test-worktree-essentials.sh - What a worktree must do on every system, kept
# free of path spellings so it can run under Git Bash on Windows as well: the
# worktree-windows CI job runs this file. The details are in test-worktree.sh.

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

# Git Bash copies where other systems link unless it is told to make real links.
export MSYS=winsymlinks:nativestrict
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
MAKE="$PLUGIN_ROOT/skills/worktree/scripts/make-worktree.sh"
SESSION=essentials-session

TMP=$(make_tmp)
trap 'rm_tmp "$TMP"' EXIT
# Windows can name one folder two ways (RUNNER~1); the long one is used throughout.
if command -v cygpath >/dev/null; then TMP=$(cygpath -u "$(cygpath -wl "$TMP")"); fi

P="$TMP/proj"
W="$P-worktrees/w"
mkdir -p "$P/.craft/backlog"
git init -q -b main "$P"
printf 'project\n' > "$P/.craft/project.md"
printf 'one\n' > "$P/.craft/backlog/1-s.md"
: > "$P/.craft/.global-state"
printf '.craft/\n' > "$P/.gitignore"
printf 'app\n' > "$P/app.txt"
git -C "$P" add -A && git -C "$P" commit -qm init

sums() { (cd "$P/.craft" && find . -type f ! -path './.gate/*' -exec cksum {} + | sort); }
yes_if() { if "$@"; then echo yes; else echo no; fi; }
# native <path>: as this system's own programs, and so Claude Code, write it
native() { if command -v cygpath >/dev/null; then cygpath -wl "$1"; else printf '%s' "$1"; fi; }
# gate_says <session's folder> <file>: blocked or allowed, as the write hook decides
gate_says() {
  local json out
  json=$(FILE=$(native "$2") DIR=$(native "$1") SID="$SESSION" python3 -c '
import json, os
print(json.dumps({"session_id": os.environ["SID"], "tool_name": "Edit", "cwd": os.environ["DIR"],
                  "tool_input": {"file_path": os.environ["FILE"]}}))')
  out=$(cd "$1" && printf '%s' "$json" | python3 "$SCRIPTS_DIR/check-write-permission.py")
  case "$out" in *'"deny"'*) echo blocked ;; *) echo allowed ;; esac
}
gate() { (cd "$P" && CLAUDE_CODE_SESSION_ID="$SESSION" bash "$SCRIPTS_DIR/write-gate.sh" "$@" >/dev/null); }

BEFORE=$(sums)

begin_test "where a link cannot be made, the script refuses and leaves nothing behind"
mkdir "$TMP/stub"
printf '#!/bin/bash\nexit 1\n' > "$TMP/stub/ln"
chmod +x "$TMP/stub/ln"
RC=0
(cd "$P" && PATH="$TMP/stub:$PATH" bash "$MAKE" nolink main) >/dev/null 2>"$TMP/err" || RC=$?
assert_eq "exit 1" "1" "$RC"
assert_contains_literal "says what to turn on" "Developer Mode" "$(tail -n 1 "$TMP/err")"
assert_eq "no folder" "no" "$(yes_if test -e "$P-worktrees/nolink")"
assert_eq "no branch" "" "$(git -C "$P" branch --list nolink)"
assert_eq "the real .craft is whole" "$BEFORE" "$(sums)"

begin_test "a worktree is made with the real .craft linked in, not copied"
RC=0
(cd "$P" && bash "$MAKE" w main) >/dev/null 2>"$TMP/err" || RC=$?
[ "$RC" = 0 ] || cat "$TMP/err"
assert_eq "exit 0" "0" "$RC"
assert_eq "it is a link" "yes" "$(yes_if test -L "$W/.craft")"
assert_eq "it leads to the real one" "yes" "$(yes_if test "$W/.craft" -ef "$P/.craft")"
printf 'two\n' > "$W/.craft/backlog/2-new.md"
assert_eq "a story saved in the worktree is in the project" "two" "$(cat "$P/.craft/backlog/2-new.md" 2>/dev/null)"
BEFORE=$(sums)
assert_eq "git shows nothing in the worktree" "" "$(git -C "$W" status --porcelain)"
assert_eq "or in the main folder" "" "$(git -C "$P" status --porcelain)"

begin_test "one approval covers the project and its worktree"
assert_eq "no approval: project file" "blocked" "$(gate_says "$P" "$P/app.txt")"
assert_eq "no approval: from the project, a worktree file" "blocked" "$(gate_says "$P" "$W/app.txt")"
assert_eq "no approval: from the worktree, a project file" "blocked" "$(gate_says "$W" "$P/app.txt")"
gate open approve
assert_eq "approved: project file" "allowed" "$(gate_says "$P" "$P/app.txt")"
assert_eq "approved: from the project, a worktree file" "allowed" "$(gate_says "$P" "$W/app.txt")"
assert_eq "approved: from the worktree, its own file" "allowed" "$(gate_says "$W" "$W/app.txt")"
gate close approve
assert_eq "closed again: a worktree file" "blocked" "$(gate_says "$P" "$W/app.txt")"

begin_test "removing the worktree leaves every real .craft file"
assert_eq "removed" "0" "$(git -C "$P" worktree remove "$W" >/dev/null 2>&1; echo $?)"
assert_eq "gone" "no" "$(yes_if test -e "$W")"
assert_eq "the real .craft is whole" "$BEFORE" "$(sums)"

finish_tests

#!/bin/bash
# test-worktree.sh - make-worktree.sh makes a git worktree beside the project
# with the real .craft linked in, and leaves the folder it ran from as it was.
# One repository per kind of project is shared by the tests to keep this quick.

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

MAKE="$PLUGIN_ROOT/skills/worktree/scripts/make-worktree.sh"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_NOSYSTEM=1
# git reads its global ignore file from here instead of the test's own HOME.
unset XDG_CONFIG_HOME

TMP=$(make_tmp)
trap 'rm_tmp "$TMP"' EXIT

g() { git -C "$1" "${@:2}"; }
status_of() { g "$1" status --porcelain --untracked-files=all; }

# new_project <repo> <commit|gitignore|bare> [subfolder]
# "commit" commits the project's .craft, "gitignore" ignores it in .gitignore,
# "plain" neither commits nor ignores it.
new_project() {
  local repo="$1" kind="$2" sub="${3:-}" proj
  proj="$repo${sub:+/$sub}"
  mkdir -p "$proj/.craft/cycles/1-c/stories"
  git init -q -b main "$repo"
  printf -- '---\nname: c\n---\n' > "$proj/.craft/project.md"
  printf 'one\n' > "$proj/.craft/cycles/1-c/stories/1-s.md"
  : > "$proj/.craft/.global-state"
  printf 'app\n' > "$proj/app.txt"
  [ "$kind" != gitignore ] || printf '.craft/\n' > "$repo/.gitignore"
  if [ "$kind" = plain ]; then
    ( cd "$proj" && git add app.txt )
  else
    g "$repo" add -A
  fi
  g "$repo" commit -qm init
}

# run_make <folder> <args>... : sets OUT, ERR, RC
run_make() {
  local dir="$1"
  shift
  RC=0
  OUT=$(cd "$dir" && bash "$MAKE" "$@" 2>"$TMP/err") || RC=$?
  ERR=$(cat "$TMP/err")
}
last_err() { tail -n 1 "$TMP/err"; }
assert_refused() { # <label>
  assert_eq "$1: exit 1" "1" "$RC"
  assert_eq "$1: nothing on stdout" "" "$OUT"
  assert_eq "$1: the last line says why" "make-worktree: " "$(last_err | cut -c1-15)"
}
branches() { g "$1" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '; }
entries() { g "$1" worktree list --porcelain | grep -c '^worktree '; }
craft_sums() { ( cd "$1/.craft" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do echo "$f $(cksum < "$f")"; done ); }
is_link_to() { # <label> <link> <real folder>
  assert_eq "$1: .craft is a link" "yes" "$([ -L "$2" ] && echo yes || echo no)"
  assert_eq "$1: it names the real folder" "$3" "$(readlink "$2" || true)"
}

SUB='apps/[w b]'
CR="$TMP/commits sub"   # commits .craft, project in a subfolder
TOP="$TMP/top"          # commits .craft, project at the top
IGN="$TMP/ignored"      # ignores .craft/ in .gitignore
new_project "$CR" commit "$SUB"
new_project "$TOP" commit
new_project "$IGN" gitignore

begin_test "a project in a subfolder named apps/[w b] that commits its .craft: work, merge both ways, rebase"
P="$CR/$SUB"
run_make "$P" feat main
assert_eq "exit 0" "0" "$RC"
W="$CR-worktrees/feat"
WP="$W/$SUB"
is_link_to "made" "$WP/.craft" "$P/.craft"
assert_eq "sparse patterns are exact" '/*
!/apps/\[w b]/.craft/' "$(g "$W" sparse-checkout list 2>/dev/null || true)"
assert_eq "not cone mode" "false" "$(g "$W" config --get core.sparseCheckoutCone || true)"
assert_eq "files outside the patterns are expected, in this worktree only" "true/" \
  "$(g "$W" config --worktree --get sparse.expectFilesOutsideOfPatterns || true)/$(g "$CR" config --worktree --get sparse.expectFilesOutsideOfPatterns || true)"
assert_eq "worktree clean" "" "$(status_of "$W" 2>&1)"
# main moves on, .craft included, and the branch merges it in
printf 'two\n' > "$P/.craft/cycles/1-c/stories/1-s.md"
printf 'new\n' > "$P/.craft/cycles/1-c/stories/2-n.md"
printf 'main work\n' > "$P/main.txt"
g "$CR" add -A && g "$CR" commit -qm main-work
printf 'work\n' > "$WP/work.txt" 2>/dev/null || true
g "$W" add -A 2>/dev/null && g "$W" commit -qm work >/dev/null 2>&1 || true
assert_eq "merge main into the branch" "0" "$(g "$W" merge -q --no-edit main >/dev/null 2>&1; echo $?)"
is_link_to "after merging in" "$WP/.craft" "$P/.craft"
# uncommitted new and edited .craft files in the main folder stay through both merges
printf 'edited\n' > "$P/.craft/cycles/1-c/stories/1-s.md"
printf 'fresh\n' > "$P/.craft/cycles/1-c/stories/3-f.md"
BEFORE=$(craft_sums "$P")
assert_eq "merge the branch into main" "0" "$(g "$CR" merge -q --no-edit feat >/dev/null 2>&1; echo $?)"
printf 'more\n' > "$P/more.txt"
g "$CR" add -- "$SUB/more.txt" && g "$CR" commit -qm more
printf 'work2\n' > "$WP/work2.txt" 2>/dev/null || true
g "$W" add -A 2>/dev/null && g "$W" commit -qm work2 >/dev/null 2>&1 || true
assert_eq "rebase the branch" "0" "$(g "$W" rebase -q main >/dev/null 2>&1; echo $?)"
is_link_to "after the rebase" "$WP/.craft" "$P/.craft"
assert_eq "worktree ends clean" "" "$(status_of "$W" 2>&1)"
assert_eq "main folder's .craft files are intact" "$BEFORE" "$(craft_sums "$P")"
assert_eq "main folder ends with only its own uncommitted .craft files" \
  ' M "apps/[w b]/.craft/cycles/1-c/stories/1-s.md"
?? "apps/[w b]/.craft/cycles/1-c/stories/3-f.md"' "$(status_of "$CR" | grep -v '\.global-state' || true)"

begin_test "a project at the top that commits its .craft: git add -A in the worktree takes only the work"
run_make "$TOP" login-bug main
assert_eq "exit 0" "0" "$RC"
W="$TOP-worktrees/login-bug"
is_link_to "made" "$W/.craft" "$TOP/.craft"
printf 'x\n' > "$W/work.txt" 2>/dev/null || true
g "$W" add -A 2>/dev/null && g "$W" commit -qm work >/dev/null 2>&1 || true
assert_eq "the commit lists the one work file" "work.txt" "$(g "$W" show --name-only --format= HEAD 2>/dev/null || true)"
assert_eq "the branch still holds the project's .craft files" \
  ".craft/.global-state .craft/cycles/1-c/stories/1-s.md .craft/project.md " \
  "$(g "$TOP" ls-tree -r --name-only login-bug -- .craft 2>/dev/null | tr '\n' ' ')"

begin_test "a new .craft file in the main folder of a project that commits .craft still shows as untracked"
printf 'n\n' > "$TOP/.craft/cycles/1-c/stories/9-new.md"
assert_eq "the worktree from the last test is there" "yes" "$([ -L "$TOP-worktrees/login-bug/.craft" ] && echo yes || echo no)"
assert_eq "it shows" "?? .craft/cycles/1-c/stories/9-new.md" "$(status_of "$TOP")"
rm -f "$TOP/.craft/cycles/1-c/stories/9-new.md"

begin_test "a project that ignores .craft/ in .gitignore: both folders clean"
run_make "$IGN" one main
assert_eq "exit 0" "0" "$RC"
is_link_to "made" "$IGN-worktrees/one/.craft" "$IGN/.craft"
assert_eq "main folder clean" "" "$(status_of "$IGN")"
assert_eq "worktree clean" "" "$(status_of "$IGN-worktrees/one" 2>&1)"

begin_test "a .craft ignored only by the global ignore file, or only by info/exclude, stays ignored in the main folder"
for where in global exclude; do
  R="$TMP/only-$where"
  new_project "$R" plain
  H="$TMP/home-$where"
  mkdir -p "$H/.config/git"
  if [ "$where" = global ]; then
    printf '.craft/\n' > "$H/.config/git/ignore"
  else
    printf '.craft/\n' > "$R/.git/info/exclude"
  fi
  BEFORE=$(HOME="$H" status_of "$R")
  assert_eq "$where: ignored before" "" "$BEFORE"
  HOME="$H" run_make "$R" w main
  assert_eq "$where: exit 0" "0" "$RC"
  assert_eq "$where: git status reads the same" "$BEFORE" "$(HOME="$H" status_of "$R")"
  assert_eq "$where: worktree clean" "" "$(HOME="$H" status_of "$R-worktrees/w" 2>&1)"
  HOME="$H" run_make "$R" w2 main
  assert_eq "$where: one line to hide the link, however many worktrees" "1/0" \
    "$(grep -cxF '/.craft' "$R/.git/info/exclude")/$(grep -cF '!' "$R/.git/info/exclude")"
done

begin_test "a private .craft in the folder you are in, which is not the repository's own folder, stays ignored"
H="$TMP/home-private"
mkdir -p "$H/.config/git"
printf '.craft/\n' > "$H/.config/git/ignore"
new_project "$TMP/private-seed" plain
git clone -q --bare "$TMP/private-seed" "$TMP/private-bare.git"
g "$TMP/private-bare.git" worktree add -q "$TMP/private-of-bare" main
git init -q -b main "$TMP/private-main"
g "$TMP/private-main" commit -q --allow-empty -m e
g "$TMP/private-main" worktree add -q "$TMP/private-linked" -b linked main
for R in "$TMP/private-of-bare" "$TMP/private-linked"; do
  mkdir -p "$R/.craft/cycles"
  printf 'secret\n' > "$R/.craft/project.md"
  assert_eq "${R##*/}: ignored before" "" "$(HOME="$H" status_of "$R")"
  HOME="$H" run_make "$R" "from-${R##*/}" main
  assert_eq "${R##*/}: exit 0" "0" "$RC"
  assert_eq "${R##*/}: git status reads the same" "" "$(HOME="$H" status_of "$R")"
done

begin_test "a global ignore file that is itself named .gitignore counts as this machine's, not the project's"
H="$TMP/home-named"
mkdir -p "$H"
printf '.craft/\n' > "$H/.gitignore"
printf '[core]\n\texcludesFile = ~/.gitignore\n' > "$H/.gitconfig"
R="$TMP/named-linked"
git init -q -b main "$TMP/named-main"
g "$TMP/named-main" commit -q --allow-empty -m e
g "$TMP/named-main" worktree add -q "$R" -b named main
mkdir -p "$R/.craft/cycles"
printf 'secret\n' > "$R/.craft/project.md"
assert_eq "ignored before" "" "$(HOME="$H" status_of "$R")"
HOME="$H" run_make "$R" from-named main
assert_eq "exit 0" "0" "$RC"
assert_eq "git status reads the same" "" "$(HOME="$H" status_of "$R")"

# A .gitignore that differs between checkouts or over time: new .craft files keep
# showing where .craft is committed.
new_story() { printf 'n\n' > "$1/.craft/new.md"; status_of "$1" | grep -F '.craft' || true; }

begin_test "the main folder commits .craft, the worktree is made from a linked folder that ignores it in .gitignore: main still shows new files"
R="$TMP/main-commits"
new_project "$R" commit
g "$R" worktree add -q "$R-side" -b side main
g "$R-side" rm -q -r --cached .craft
printf '.craft/\n' > "$R-side/.gitignore"
g "$R-side" add .gitignore && g "$R-side" commit -qm ignore
run_make "$R-side" from-side side
assert_eq "exit 0" "0" "$RC"
assert_eq "main shows the new file" "?? .craft/new.md" "$(new_story "$R")"

begin_test "the main folder ignores .craft in .gitignore, a second checkout commits it: the second still shows new files"
R="$TMP/main-ignores"
new_project "$R" gitignore
g "$R" worktree add -q "$R-side" -b side main
rm "$R-side/.gitignore"
mkdir -p "$R-side/.craft"
printf 'p\n' > "$R-side/.craft/project.md"
g "$R-side" add -A && g "$R-side" commit -qm commit-craft
run_make "$R" from-main main
assert_eq "exit 0" "0" "$RC"
assert_eq "the second checkout shows the new file" "?? .craft/new.md" "$(new_story "$R-side")"

begin_test "a .gitignore line removed after a worktree was made: .craft shows again"
R="$TMP/unignore"
new_project "$R" gitignore
run_make "$R" w main
assert_eq "exit 0" "0" "$RC"
: > "$R/.gitignore"
assert_eq "the new file shows" "?? .craft/new.md" "$(new_story "$R" | grep -F new.md)"

begin_test "two Craft projects in one repository, both .craft ignored only on this machine: a worktree from one changes neither status"
R="$TMP/two projects"
H="$TMP/home-two"
mkdir -p "$H/.config/git" "$R/a/.craft" "$R/b c/.craft"
printf '.craft/\n' > "$H/.config/git/ignore"
git init -q -b main "$R"
for p in a "b c"; do
  printf 'p\n' > "$R/$p/.craft/project.md"
  printf 'app\n' > "$R/$p/app.txt"
done
g "$R" add a/app.txt "b c/app.txt" && g "$R" commit -qm init
assert_eq "ignored before" "" "$(HOME="$H" status_of "$R")"
HOME="$H" run_make "$R/a" from-a main
assert_eq "from a: exit 0" "0" "$RC"
assert_eq "from a: the main folder reads the same" "" "$(HOME="$H" status_of "$R")"
assert_eq "from a: worktree clean" "" "$(HOME="$H" status_of "$R-worktrees/from-a" 2>&1)"
HOME="$H" run_make "$R/b c" from-b main
assert_eq "from b: exit 0" "0" "$RC"
assert_eq "from b: the main folder reads the same" "" "$(HOME="$H" status_of "$R")"
assert_eq "from b: worktree clean" "" "$(HOME="$H" status_of "$R-worktrees/from-b" 2>&1)"
PAIRS=$(cat "$R/.git/info/exclude")
HOME="$H" run_make "$R/a" from-a-again main
HOME="$H" run_make "$R/b c" from-b-again main
assert_eq "once per project, however many worktrees" "$PAIRS" "$(cat "$R/.git/info/exclude")"
assert_eq "both projects, their own lines" '/a/.craft /b c/.craft' \
  "$(grep -F '.craft' "$R/.git/info/exclude" | tr '\n' ' ' | sed 's/ $//')"

begin_test "an older plain .craft line in the exclude file: the main folder reads the same"
R="$TMP/plainline"
new_project "$R" plain
printf '.craft\n' > "$R/.git/info/exclude"
BEFORE=$(status_of "$R")
run_make "$R" w main
assert_eq "exit 0" "0" "$RC"
assert_eq "git status reads the same" "$BEFORE" "$(status_of "$R")"
assert_eq "worktree clean" "" "$(status_of "$R-worktrees/w" 2>&1)"

begin_test "the folder you are in is left alone"
printf 'staged\n' > "$TOP/staged.txt"
g "$TOP" add staged.txt
printf 'changed\n' > "$TOP/app.txt"
printf 'untracked\n' > "$TOP/loose.txt"
snap() { g "$TOP" rev-parse HEAD; g "$TOP" symbolic-ref HEAD; status_of "$TOP"; cat "$TOP/staged.txt" "$TOP/app.txt" "$TOP/loose.txt"; }
BEFORE=$(snap)
run_make "$TOP" alone main
assert_eq "exit 0" "0" "$RC"
assert_eq "same branch, HEAD, status and contents" "$BEFORE" "$(snap)"
g "$TOP" reset -q --hard HEAD && rm -f "$TOP/loose.txt"

begin_test "prints the three lines, and folder: is the subfolder for a subfolder project"
run_make "$CR/$SUB" lines main
assert_eq "exit 0" "0" "$RC"
assert_eq "stdout is exactly" "worktree: lines
folder: $CR-worktrees/lines/$SUB
branch: lines from main" "$OUT"

begin_test "starts from the branch given, not the current one, and the new branch tracks nothing"
git init -q --bare "$TMP/origin.git"
g "$IGN" remote add origin "$TMP/origin.git"
g "$IGN" checkout -q -b rel
printf 'release\n' > "$IGN/release.txt"
g "$IGN" add release.txt && g "$IGN" commit -qm release
g "$IGN" push -q origin rel:release
g "$IGN" fetch -q origin
g "$IGN" checkout -q main
g "$IGN" branch -q -D rel
run_make "$IGN" from-release origin/release
assert_eq "exit 0" "0" "$RC"
assert_eq "the new branch is at the start branch" "$(g "$IGN" rev-parse origin/release)" "$(g "$IGN" rev-parse from-release 2>/dev/null || true)"
assert_eq "no upstream remote" "" "$(g "$IGN" config --get branch.from-release.remote || true)"
assert_eq "no upstream merge" "" "$(g "$IGN" config --get branch.from-release.merge || true)"
assert_contains_literal "says where it came from" "branch: from-release from origin/release" "$OUT"

begin_test "a branch beats a tag of the same name, local or remote, and a tag or a commit still starts a worktree"
R="$TMP/samename"
new_project "$R" gitignore
OLD=$(g "$R" rev-parse HEAD)
g "$R" commit -q --allow-empty -m new
NEW=$(g "$R" rev-parse HEAD)
g "$R" branch rel
g "$R" tag rel "$OLD"
g "$R" update-ref refs/remotes/origin/release "$NEW"
g "$R" tag origin/release "$OLD"
g "$R" tag v1 "$OLD"
starts_at() { # <name> <start> <commit>
  run_make "$R" "$1" "$2"
  assert_eq "from $2" "0 $3" "$RC $(g "$R" rev-parse --verify --quiet "refs/heads/$1" || true)"
}
starts_at local rel "$NEW"
starts_at back 'rel~1' "$OLD"
starts_at remote origin/release "$NEW"
starts_at tag v1 "$OLD"
starts_at said-tag tags/rel "$OLD"
starts_at commit "$OLD" "$OLD"

begin_test "a story file saved through the worktree is the same file in the main folder"
printf 'saved\n' > "$IGN-worktrees/one/.craft/cycles/1-c/stories/4-w.md" 2>/dev/null || true
assert_eq "read through the main folder" "saved" "$(cat "$IGN/.craft/cycles/1-c/stories/4-w.md" 2>/dev/null || true)"
assert_eq "one file" "yes" "$([ "$IGN-worktrees/one/.craft/cycles/1-c/stories/4-w.md" -ef "$IGN/.craft/cycles/1-c/stories/4-w.md" ] && echo yes || echo no)"

begin_test "run from inside a worktree: the new one sits beside the main checkout and links to the original .craft"
run_make "$CR-worktrees/lines/$SUB" nested main
assert_eq "exit 0" "0" "$RC"
assert_contains_literal "beside the main checkout" "folder: $CR-worktrees/nested/$SUB" "$OUT"
is_link_to "nested" "$CR-worktrees/nested/$SUB/.craft" "$CR/$SUB/.craft"

begin_test "a second worktree adds no second pair of exclude lines, and an exclude file with no final newline keeps its last line"
R="$TMP/nonewline"
new_project "$R" gitignore
printf '# mine\nkeep-me' > "$R/.git/info/exclude"
run_make "$R" a main
assert_eq "first: exit 0" "0" "$RC"
run_make "$R" b main
assert_eq "second: exit 0" "0" "$RC"
assert_eq "the file is the old lines then one pair" '# mine
keep-me
/.craft
!/.craft/' "$(cat "$R/.git/info/exclude")"

begin_test "a project folder that is not on the start branch is made, and linked"
R="$TMP/late"
git init -q -b main "$R"
printf 'r\n' > "$R/r.txt"
g "$R" add r.txt && g "$R" commit -qm r
mkdir -p "$R/apps/new/.craft/cycles"
printf 'p\n' > "$R/apps/new/.craft/project.md"
run_make "$R/apps/new" late main
assert_eq "exit 0" "0" "$RC"
is_link_to "made" "$R-worktrees/late/apps/new/.craft" "$R/apps/new/.craft"

begin_test "refuses a missing start branch, an unknown one, an empty name, and the names -x, a/b, a..b, a.lock"
BEFORE_B=$(branches "$IGN")
BEFORE_E=$(entries "$IGN")
refused() { # <label> <args>...
  local label="$1"
  shift
  run_make "$IGN" "$@"
  assert_refused "$label"
  assert_eq "$label: no branch made" "$BEFORE_B" "$(branches "$IGN")"
  assert_eq "$label: no worktree entry" "$BEFORE_E" "$(entries "$IGN")"
}
refused "missing start branch" nostart
refused "empty start branch" nostart ""
refused "unknown start branch" nostart no-such-branch
refused "a start that is an option" nostart --all
refused "empty name" "" main
for bad in -x a/b a..b a.lock .hid 'a b' HEAD $'two\nlines'; do
  refused "name '$bad'" "$bad" main
  assert_eq "name '$bad': no folder" "no" "$([ -e "$IGN-worktrees/$bad" ] && echo yes || echo no)"
done
assert_eq "nostart: no folder" "no" "$([ -e "$IGN-worktrees/nostart" ] && echo yes || echo no)"

begin_test "a folder already at that path: exit 1, its files untouched, and no branch left behind"
mkdir -p "$IGN-worktrees/taken"
printf 'mine\n' > "$IGN-worktrees/taken/file"
mkdir -p "$IGN-worktrees/empty"
for n in taken empty; do
  run_make "$IGN" "$n" main
  assert_refused "$n"
  assert_eq "$n: no branch" "" "$(g "$IGN" branch --list "$n")"
  assert_eq "$n: the folder is still there" "yes" "$([ -d "$IGN-worktrees/$n" ] && echo yes || echo no)"
done
assert_eq "its files are as they were" "file mine" "$(ls "$IGN-worktrees/taken") $(cat "$IGN-worktrees/taken/file")"

begin_test "a name already in use: exit 1, and the first worktree and its branch are as they were"
HEAD_ONE=$(g "$IGN" rev-parse one 2>/dev/null || true)
run_make "$IGN" one main
assert_refused "same name"
assert_eq "branch unmoved" "$HEAD_ONE" "$(g "$IGN" rev-parse one 2>/dev/null || true)"
assert_eq "worktree still clean and linked" "yes" "$([ -L "$IGN-worktrees/one/.craft" ] && [ -z "$(status_of "$IGN-worktrees/one")" ] && echo yes || echo no)"
# the first one sits in another folder with the same name
g "$IGN" worktree add -q "$TMP/elsewhere/dup" -b other-branch main
BEFORE_E=$(entries "$IGN")
run_make "$IGN" dup main
assert_refused "same folder name elsewhere"
assert_eq "no branch" "" "$(g "$IGN" branch --list dup)"
assert_eq "no folder" "no" "$([ -e "$IGN-worktrees/dup" ] && echo yes || echo no)"
assert_eq "no entry added" "$BEFORE_E" "$(entries "$IGN")"
assert_eq "the first is as it was" "other-branch" "$(g "$TMP/elsewhere/dup" branch --show-current)"
g "$IGN" branch -q held main
run_make "$IGN" held main
assert_refused "a branch that already exists"
assert_eq "that branch is kept" "held" "$(g "$IGN" branch --list held | tr -d ' ')"

begin_test "two runs with the same name at once: one succeeds whole, one exits 1"
for round in 1 2 3; do
  n="race$round"
  ( cd "$IGN" && rc=0; bash "$MAKE" "$n" main >"$TMP/a.out" 2>/dev/null || rc=$?; echo "$rc" > "$TMP/a.rc" ) &
  ( cd "$IGN" && rc=0; bash "$MAKE" "$n" main >"$TMP/b.out" 2>/dev/null || rc=$?; echo "$rc" > "$TMP/b.rc" ) &
  wait
  assert_eq "round $round: one 0 and one 1" "0 1" "$(cat "$TMP/a.rc" "$TMP/b.rc" | sort | tr '\n' ' ' | sed 's/ $//')"
  is_link_to "round $round winner" "$IGN-worktrees/$n/.craft" "$IGN/.craft"
  assert_eq "round $round: its branch is there and it is clean" "$n/" \
    "$(g "$IGN-worktrees/$n" branch --show-current 2>/dev/null || true)/$(status_of "$IGN-worktrees/$n" 2>&1)"
done

begin_test "the sparse step fails: exit 1, nothing left behind, and the real .craft is whole"
REAL_GIT=$(command -v git)
mkdir -p "$TMP/stub"
printf '#!/bin/bash\nfor a in "$@"; do [ "$a" = sparse-checkout ] && { echo "stub: no sparse" >&2; exit 1; }; done\nexec "%s" "$@"\n' "$REAL_GIT" > "$TMP/stub/git"
chmod +x "$TMP/stub/git"
R="$TMP/sparsefail"
new_project "$R" commit
BEFORE=$(craft_sums "$R")
PATH="$TMP/stub:$PATH" run_make "$R" sf main
assert_refused "sparse fails"
assert_eq "no folder, not even the parent" "no" "$([ -e "$R-worktrees" ] && echo yes || echo no)"
assert_eq "no branch" "main " "$(branches "$R")"
assert_eq "no entry" "1" "$(entries "$R")"
assert_eq "the real .craft is whole" "$BEFORE" "$(craft_sums "$R")"

begin_test "a sparse step that quietly does nothing leaves a real .craft copy: exit 1, never linked into"
printf '#!/bin/bash\nfor a in "$@"; do case "$a" in sparse-checkout|sparse.expectFilesOutsideOfPatterns) exit 0 ;; esac; done\nexec "%s" "$@"\n' "$REAL_GIT" > "$TMP/stub/git"
R="$TMP/sparsesilent"
new_project "$R" commit
BEFORE=$(craft_sums "$R")
PATH="$TMP/stub:$PATH" run_make "$R" ss main
assert_refused "quiet sparse"
assert_contains_literal "says git put its own there" "a .craft of its own" "$(last_err)"
assert_eq "nothing left behind" "no/main /1" "$([ -e "$R-worktrees" ] && echo yes || echo no)/$(branches "$R")/$(entries "$R")"
assert_eq "the real .craft is whole" "$BEFORE" "$(craft_sums "$R")"

begin_test "a cancel right as git finishes a step leaves nothing behind, and the name works again"
# The stand-in lets the real git finish the step, then cancels the script that called it.
for step in "branch --no-track" "worktree add"; do
  printf '#!/bin/bash\ncase " $* " in *" %s "*) "%s" "$@"; rc=$?; kill -TERM "$PPID"; exit "$rc" ;; esac\nexec "%s" "$@"\n' "$step" "$REAL_GIT" "$REAL_GIT" > "$TMP/stub/git"
  PATH="$TMP/stub:$PATH" run_make "$IGN" cancelled main
  assert_refused "cancel at $step"
  assert_eq "cancel at $step: no folder, no branch" "no/" "$([ -e "$IGN-worktrees/cancelled" ] && echo yes || echo no)/$(g "$IGN" branch --list cancelled)"
  assert_eq "cancel at $step: no entry left for git to trip on" "no" "$([ -e "$IGN/.git/worktrees/cancelled" ] && echo yes || echo no)"
done
run_make "$IGN" cancelled main
assert_eq "the same name works afterwards" "0" "$RC"
is_link_to "afterwards" "$IGN-worktrees/cancelled/.craft" "$IGN/.craft"

begin_test "a folder the script cannot take back is left and named, and nothing in it is deleted"
# git refuses both the sparse step and taking the worktree back, so the folder stays.
printf '#!/bin/bash\ncase " $* " in *" sparse-checkout "*|*" worktree remove "*) echo "stub: refused" >&2; exit 1 ;; esac\nexec "%s" "$@"\n' "$REAL_GIT" > "$TMP/stub/git"
R="$TMP/leftover"
new_project "$R" commit
BEFORE=$(craft_sums "$R")
PATH="$TMP/stub:$PATH" run_make "$R" lo main
assert_refused "left behind"
assert_contains_literal "says a folder and its branch were left, and where" ". A folder was left at $R-worktrees/lo, and the branch 'lo' with it" "$(last_err)"
assert_eq "the branch is still there, as the line says" "lo main " "$(branches "$R")"
assert_eq "the folder and what git put in it are still there" "yes" "$([ -e "$R-worktrees/lo/.git" ] && echo yes || echo no)"
assert_eq "the real .craft is whole" "$BEFORE" "$(craft_sums "$R")"

begin_test "a .craft that git itself puts in the worktree is never linked into"
R="$TMP/linked-craft"
new_project "$R" plain
g "$R" checkout -q -b has-craft
mkdir -p "$TMP/other-craft"
ln -s "$TMP/other-craft" "$TMP/link-src"
mv "$R/.craft" "$TMP/real-craft-aside"
ln -s "$TMP/other-craft" "$R/.craft"
g "$R" add -f .craft && g "$R" commit -qm link
rm -f "$R/.craft"
g "$R" checkout -q main
mv "$TMP/real-craft-aside" "$R/.craft"
run_make "$R" nolink has-craft
assert_refused "a committed .craft link"
assert_eq "nothing was put into its target" "" "$(ls -A "$TMP/other-craft")"
assert_eq "no folder, no branch" "no/" "$([ -e "$R-worktrees/nolink" ] && echo yes || echo no)/$(g "$R" branch --list nolink)"

begin_test "a post-checkout hook that exits 1 does not cost the worktree"
printf '#!/bin/sh\necho hook-says-hi\nexit 1\n' > "$IGN/.git/hooks/post-checkout"
chmod +x "$IGN/.git/hooks/post-checkout"
run_make "$IGN" hooked main
assert_eq "exit 0" "0" "$RC"
assert_eq "the hook's words stay off stdout" "3" "$(printf '%s\n' "$OUT" | grep -c .)"
is_link_to "made" "$IGN-worktrees/hooked/.craft" "$IGN/.craft"
assert_eq "files are there" "app" "$(cat "$IGN-worktrees/hooked/app.txt" 2>/dev/null || true)"
rm -f "$IGN/.git/hooks/post-checkout"

begin_test "outside a Craft project: exit 1 with a make-worktree: line"
mkdir -p "$TMP/nocraft"
git init -q -b main "$TMP/nocraft"
g "$TMP/nocraft" commit -q --allow-empty -m e
run_make "$TMP/nocraft" x main
assert_refused "no project"
assert_eq "no branch" "main " "$(branches "$TMP/nocraft")"
mkdir -p "$TMP/nogit/.craft/cycles"
run_make "$TMP/nogit" x main
assert_refused "a project outside git"

begin_test "a submodule, whose own folder git does not name: exit 1 and nothing made"
new_project "$TMP/lib" commit
git init -q -b main "$TMP/super"
g "$TMP/super" -c protocol.file.allow=always submodule add -q "$TMP/lib" mod >/dev/null 2>&1
g "$TMP/super" commit -qm sub
run_make "$TMP/super/mod" x main
assert_refused "submodule"
assert_contains_literal "says it is that kind" "submodule" "$(last_err)"
assert_eq "nothing inside the git folder" "no" "$([ -e "$TMP/super/.git/modules/mod-worktrees" ] && echo yes || echo no)"

begin_test ".craft committed on only one of the start branch and the main folder: still left out of the worktree"
R="$TMP/oneside"
new_project "$R" plain
g "$R" branch without
g "$R" checkout -q -b with
g "$R" add -A && g "$R" commit -qm craft
g "$R" checkout -q -b main-has with
# the main folder is on a branch that commits .craft, the start branch does not
run_make "$R" from-without without
assert_eq "index only: exit 0" "0" "$RC"
assert_eq "index only: left out" '/*
!/.craft/' "$(g "$R-worktrees/from-without" sparse-checkout list 2>/dev/null || true)"
# and the other way round
g "$R" rm -r -q --cached .craft && g "$R" commit -qm uncommit
run_make "$R" from-with with
assert_eq "start branch only: exit 0" "0" "$RC"
is_link_to "start branch only" "$R-worktrees/from-with/.craft" "$R/.craft"
assert_eq "start branch only: clean" "" "$(status_of "$R-worktrees/from-with" 2>&1)"

begin_test "git worktree remove takes the worktree away without --force and leaves every real .craft file"
for pair in "$TOP|$TOP/.craft|login-bug" "$CR|$CR/$SUB/.craft|feat" "$IGN|$IGN/.craft|one"; do
  IFS='|' read -r repo real name <<< "$pair"
  BEFORE=$(craft_sums "${real%/.craft}")
  assert_eq "$name: it is there first" "yes" "$([ -d "$repo-worktrees/$name" ] && echo yes || echo no)"
  assert_eq "$name: removed" "0" "$(g "$repo" worktree remove "$repo-worktrees/$name" >/dev/null 2>&1; echo $?)"
  assert_eq "$name: gone" "no" "$([ -e "$repo-worktrees/$name" ] && echo yes || echo no)"
  assert_eq "$name: .craft whole" "$BEFORE" "$(craft_sums "${real%/.craft}")"
done

# ---------------------------------------------------------------------------
# Nothing that happens in a worktree may take the project's .craft files away.

begin_test ".craft committed only after the worktree was made: merging it keeps the link, and merging back keeps every .craft file"
R="$TMP/latecommit"
new_project "$R" plain
run_make "$R" w main
assert_eq "exit 0" "0" "$RC"
g "$R" add -A && g "$R" commit -qm "commit .craft"
BEFORE=$(craft_sums "$R")
W="$R-worktrees/w"
assert_eq "merge main: exit 0" "0" "$(g "$W" merge -q --no-edit main >/dev/null 2>&1; echo $?)"
is_link_to "after the merge" "$W/.craft" "$R/.craft"
assert_eq "worktree clean" "" "$(status_of "$W" 2>&1)"
printf 'w\n' > "$W/work.txt"
g "$W" add -A && g "$W" commit -qm work
assert_eq "the commit lists the one work file" "work.txt" "$(g "$W" show --name-only --format= HEAD)"
assert_eq "merge back: exit 0" "0" "$(g "$R" merge -q --no-edit w >/dev/null 2>&1; echo $?)"
assert_eq "the real .craft is whole" "$BEFORE" "$(craft_sums "$R")"

begin_test "a conflict inside .craft leaves a real folder, and the skill's restore steps lose nothing"
R="$TMP/conflict"
new_project "$R" commit
g "$R" checkout -q -b side
printf 'side\n' > "$R/.craft/cycles/1-c/stories/1-s.md"
g "$R" commit -qam side && g "$R" checkout -q main
printf 'main\n' > "$R/.craft/cycles/1-c/stories/1-s.md"
g "$R" commit -qam main
run_make "$R" w side
W="$R-worktrees/w"
BEFORE=$(craft_sums "$R")
g "$W" merge -q --no-edit main >/dev/null 2>&1 || true
assert_eq "git put a real folder there" "folder" "$([ -d "$W/.craft" ] && [ ! -L "$W/.craft" ] && echo folder || echo link)"
printf 'main\n' > "$W/.craft/cycles/1-c/stories/1-s.md"
g "$W" add --sparse .craft/cycles/1-c/stories/1-s.md && g "$W" commit -q --no-edit
mv "$W/.craft" "$TMP/conflict-aside"
g "$W" sparse-checkout reapply >/dev/null 2>&1 || true
ln -s "$R/.craft" "$W/.craft"
is_link_to "restored" "$W/.craft" "$R/.craft"
assert_eq "no .craft file reads as deleted" "" "$(status_of "$W" 2>&1)"
printf 'w\n' > "$W/work.txt"
g "$W" add -A && g "$W" commit -qm work
assert_eq "merge back: exit 0" "0" "$(g "$R" merge -q --no-edit w >/dev/null 2>&1; echo $?)"
assert_eq "the real .craft is whole" "$BEFORE" "$(craft_sums "$R")"

begin_test "a main folder that checks out only some folders gives the worktree the same ones, with .craft linked"
for kind in commit gitignore; do
  R="$TMP/partial-$kind"
  new_project "$R" "$kind"
  mkdir "$R/big" "$R/small"
  : > "$R/big/f"; : > "$R/small/f"
  g "$R" add big small && g "$R" commit -qm folders
  g "$R" sparse-checkout set small .craft >/dev/null 2>&1
  BEFORE=$(g "$R" sparse-checkout list)
  run_make "$R" w main
  assert_eq "$kind: exit 0" "0" "$RC"
  assert_eq "$kind: big left out, small there" "no/yes" \
    "$([ -e "$R-worktrees/w/big" ] && echo yes || echo no)/$([ -e "$R-worktrees/w/small/f" ] && echo yes || echo no)"
  is_link_to "$kind" "$R-worktrees/w/.craft" "$R/.craft"
  assert_eq "$kind: worktree clean" "" "$(status_of "$R-worktrees/w" 2>&1)"
  assert_eq "$kind: the main folder's own list is unchanged" "$BEFORE" "$(g "$R" sparse-checkout list)"
done

begin_test "a start branch whose project folder leads outside: refused, and nothing is made outside"
R="$TMP/leads-out"
new_project "$R" gitignore apps/web
mkdir "$TMP/outside"
BLOB=$(printf '%s' "$TMP/outside" | g "$R" hash-object -w --stdin)
TREE=$(printf '120000 blob %s\tapps\n' "$BLOB" | g "$R" mktree)
g "$R" branch leads "$(g "$R" commit-tree "$TREE" -m leads)"
run_make "$R/apps/web" out leads
assert_refused "leads outside"
assert_contains_literal "says so" "leads outside the worktree" "$(last_err)"
assert_eq "nothing made there" "" "$(ls -A "$TMP/outside")"

begin_test "the skill has its name and the one script call"
SKILL="$PLUGIN_ROOT/skills/worktree/SKILL.md"
assert_file_contains "name" '^name: worktree$' "$SKILL"
assert_contains_literal "the call" 'bash "${CLAUDE_SKILL_DIR}/scripts/make-worktree.sh" "<name>" "<start branch>"' "$(cat "$SKILL" 2>/dev/null || true)"

# ---------------------------------------------------------------------------
# A story remembers its worktree. The session stays in the main folder and names
# the story by its path inside the worktree only for the first start.
H="$PLUGIN_ROOT/hooks/scripts"
REL=.craft/cycles/1-c/stories

story() { # <file> [extra front matter line]
  cat > "$1" <<EOF
---
name: s
title: "S"
status: ready
cycle: 1-c
story_number: 1
decisions: []
chunks_total: 1
chunks_complete: 0
current_chunk: 1
updated: 2026-12-01${2:+
$2}
---

## Acceptance
- [ ] work.txt holds two

## Chunks

### Chunk 1: Put two in work.txt

**Run:**
- \`grep -q two work.txt\`

**Done When:**
- [ ] work.txt holds two
EOF
}

# at <folder> <command...>: as a session in that folder would run it. OUT and RC.
at() {
  local d="$1"
  shift
  RC=0
  OUT=$(cd "$d" && env -u PROJECT_ROOT -u CRAFT_PROJECT_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" "$@" 2>&1) || RC=$?
}
root_of() { at "$1" bash "$H/story-root.sh" "$2"; }
start() { at "$1" bash "$H/start-story.sh" "$2"; }
worktree_lines() { grep -c '^worktree:' "$1" || true; }
status_line() { grep -m1 '^status:' "$1"; }
refusal() { echo "story-root: this story is built in the worktree $1, and no worktree by that name with this project's .craft was found. To build it in another worktree, put that worktree's name on the worktree: line in the story file. To build it in the main folder, take that line out"; }
assert_no_worktree() { # <label> <name>
  assert_eq "$1: exit 1" "1" "$RC"
  assert_eq "$1: the exact line, and no path" "$(refusal "$2")" "$OUT"
}

ST="$TMP/story top"      # commits .craft, project at the top
SS="$TMP/story-sub"      # commits .craft, project in apps/web
new_project "$ST" commit
new_project "$SS" commit apps/web
for f in 1-s 2-keep 3-unclosed 4-named 5-body; do story "$ST/$REL/$f.md"; done
story "$SS/apps/web/$REL/1-s.md"
g "$ST" add -A && g "$ST" commit -qm stories
g "$SS" add -A && g "$SS" commit -qm stories
run_make "$ST" login-bug main
run_make "$SS/apps/web" web-fix main
STW="$ST-worktrees/login-bug"
SSW="$SS-worktrees/web-fix"

begin_test "starting in a worktree adds one line, worktree: login-bug, and completing the story keeps it"
F="$ST/$REL/2-keep.md"
cp "$F" "$TMP/before.md"
start "$ST" "$STW/$REL/2-keep.md"
assert_eq "start exit 0" "0" "$RC"
assert_eq "one line added, under status" "> worktree: login-bug" \
  "$(diff <(grep -vE '^(status|updated):' "$TMP/before.md") <(grep -vE '^(status|updated):' "$F") | grep '^[<>]' || true)"
at "$ST" bash "$H/complete-story.sh" --no-commit "$STW/$REL/2-keep.md"
assert_eq "complete exit 0" "0" "$RC"
assert_eq "it is complete" "status: complete" "$(status_line "$F")"
assert_eq "the line stays" "worktree: login-bug" "$(grep '^worktree:' "$F" || true)"

begin_test "start in a worktree, then resume, snapshot, close, full run and commit from the main folder by the readiness list's relative path"
R1="$REL/1-s.md"
MAIN_HEAD=$(g "$ST" rev-parse HEAD)
start "$ST" "$STW/$R1"
assert_eq "start exit 0" "0" "$RC"
# resume
root_of "$ST" "$R1"
assert_eq "story-root exit 0" "0" "$RC"
SF=$(printf '%s\n' "$OUT" | sed -n 1p)
PR=$(printf '%s\n' "$OUT" | sed -n 2p)
assert_eq "the story inside the worktree" "$STW/$R1" "$SF"
assert_eq "the worktree is the project" "$STW" "$PR"
printf 'two\n' > "$STW/work.txt"
at "$ST" bash "$H/build-stopped.sh" "$SF" clear
assert_eq "resume: exit 0" "0" "$RC"
at "$ST" bash "$H/fix-checks.sh" changed "$PR" "$(grep -o '"snapshot":"[0-9a-f]*"' "$PR/.craft/cycles/1-c/.events/1-s.jsonl" | tail -1 | cut -d'"' -f4)"
assert_eq "resume: the start snapshot is the worktree's" "0/work.txt" "$RC/$OUT"
at "$ST" bash "$H/write-gate.sh" claim story "$SF"
assert_eq "resume: the gate is this session's" "0/mine" "$RC/$OUT"
at "$ST" bash "$H/story-snapshot.sh" changes "$SF" "$PR"
assert_eq "snapshot: exit 0" "0" "$RC"
assert_contains_literal "snapshot: sees the worktree's work" "work.txt" "$OUT"
at "$ST" bash "$H/complete-chunk.sh" "$SF" 1
assert_eq "close: exit 0" "0" "$RC"
at "$ST" bash "$H/check-packet.sh" build "$SF" "$PR" "$(mktemp -d "$TMP/packet.XXXXXX")"
assert_eq "full run: exit 0" "0" "$RC"
assert_contains_literal "full run: the command passes" "commands: 1 run, all passed" "$OUT"
at "$ST" bash "$H/complete-story.sh" "$SF" <<'LIST'
story: 1-s
work.txt
LIST
assert_eq "commit: exit 0" "0" "$RC"
assert_eq "the commit is on the worktree's branch" "work.txt" "$(g "$ST" show --name-only --format= login-bug)"
assert_eq "the main folder's HEAD has not moved" "$MAIN_HEAD" "$(g "$ST" rev-parse HEAD)"
assert_eq "the story is complete" "status: complete" "$(status_line "$ST/$R1")"

begin_test "the same path answers for a project in a subfolder"
start "$SS/apps/web" "$SSW/apps/web/$REL/1-s.md"
assert_eq "start exit 0" "0" "$RC"
root_of "$SS/apps/web" "$REL/1-s.md"
assert_eq "exit 0" "0" "$RC"
assert_eq "both lines end inside the worktree's apps/web" "$SSW/apps/web/$REL/1-s.md
$SSW/apps/web" "$OUT"

begin_test "story-root.sh gives the same two lines for the relative path, the main folder's full path and the worktree's path"
story "$ST/$REL/4-named.md" "worktree: login-bug"
WANT="$STW/$REL/4-named.md
$STW"
for given in "$REL/4-named.md" "$ST/$REL/4-named.md" "$STW/$REL/4-named.md"; do
  root_of "$ST" "$given"
  assert_eq "$given: exit 0" "0" "$RC"
  assert_eq "$given: the worktree's two lines" "$WANT" "$OUT"
done
printf -- '---\r\nstatus: ready\r\nworktree: login-bug\r\n---\r\n' > "$ST/$REL/4-named.md"
root_of "$ST" "$REL/4-named.md"
assert_eq "a file with CRLF line ends" "$WANT" "$OUT"

begin_test "starting in the ordinary folder adds no line, and so does a plain project whose .craft is a link"
R="$TMP/story-plain-folder"
new_project "$R" commit
story "$R/$REL/1-s.md"
start "$R" "$REL/1-s.md"
assert_eq "ordinary: exit 0" "0" "$RC"
assert_eq "ordinary: active" "status: active" "$(status_line "$R/$REL/1-s.md")"
assert_eq "ordinary: no line" "0" "$(worktree_lines "$R/$REL/1-s.md")"
L="$TMP/story-linked"
mkdir -p "$L" "$TMP/kept/.craft/cycles/1-c/stories"
git init -q -b main "$L"
printf 'p\n' > "$TMP/kept/.craft/project.md"
ln -s "$TMP/kept/.craft" "$L/.craft"
story "$L/$REL/1-s.md"
start "$L" "$REL/1-s.md"
assert_eq "linked .craft: exit 0" "0" "$RC"
assert_eq "linked .craft: active" "status: active" "$(status_line "$L/$REL/1-s.md")"
assert_eq "linked .craft: no line" "0" "$(worktree_lines "$L/$REL/1-s.md")"

begin_test "a worktree with its own real .craft: no line"
R="$TMP/story-own"
new_project "$R" commit
story "$R/$REL/1-s.md"
g "$R" add -A && g "$R" commit -qm story
g "$R" worktree add -q "$R-own" -b own main
assert_eq "it is a real folder" "yes" "$([ -d "$R-own/.craft" ] && [ ! -L "$R-own/.craft" ] && echo yes || echo no)"
start "$R" "$R-own/$REL/1-s.md"
assert_eq "exit 0" "0" "$RC"
assert_eq "active" "status: active" "$(status_line "$R-own/$REL/1-s.md")"
assert_eq "no line" "0" "$(worktree_lines "$R-own/$REL/1-s.md")"

begin_test "a story's body holding a line 'worktree: other' changes nothing"
F="$ST/$REL/5-body.md"
printf '\n```\nworktree: other\n```\nworktree: other\n' >> "$F"
root_of "$ST" "$REL/5-body.md"
assert_eq "exit 0" "0" "$RC"
assert_eq "the two lines of today" "$F
$ST" "$OUT"

begin_test "a named worktree that is not there, or whose .craft is another project's: exit 1 with the exact line, and no path printed"
F="$ST/$REL/4-named.md"
story "$F" "worktree: nope"
root_of "$ST" "$REL/4-named.md"
assert_no_worktree "no such worktree" nope
g "$ST" worktree add -q "$TMP/theirs" -b theirs main
rm -rf "$TMP/theirs/.craft"
ln -s "$SS/apps/web/.craft" "$TMP/theirs/.craft"
mkdir -p "$SS/apps/web/$REL" && : > "$SS/apps/web/$REL/4-named.md"
story "$F" "worktree: theirs"
root_of "$ST" "$REL/4-named.md"
assert_no_worktree "another project's .craft" theirs
rm -f "$SS/apps/web/$REL/4-named.md"
g "$ST" worktree add -q "$TMP/gone" -b gone main
rm -rf "$TMP/gone"
story "$F" "worktree: gone"
root_of "$ST" "$ST/$REL/4-named.md"
assert_no_worktree "its folder was deleted" gone
at "$ST" bash "$H/start-story.sh" "$REL/4-named.md"
assert_eq "a start says the same line and exits 1" "1/$(refusal gone)" "$RC/$OUT"
assert_eq "and the story stays ready" "status: ready" "$(status_line "$F")"

begin_test "'worktree: ../../elsewhere' is refused with the same line"
F="$ST/$REL/4-named.md"
# What the value would reach if it were used as a path: a real, linked worktree.
mkdir -p "$ST/elsewhere"
printf '%s\n' "$STW/.git" > "$ST/elsewhere/gitdir"
printf '%s\n' "$STW/.git" > "$ST/.git/gitdir"
for bad in ../../elsewhere .. . a/b ""; do
  story "$F" "worktree: $bad"
  root_of "$ST" "$REL/4-named.md"
  assert_no_worktree "'$bad'" "$bad"
done
rm -rf "$ST/elsewhere" "$ST/.git/gitdir"

begin_test "a worktree moved with git worktree move, and one recorded with a relative path, are still found"
F="$ST/$REL/4-named.md"
story "$F" "worktree: login-bug"
g "$ST" worktree move "$STW" "$TMP/moved here"
root_of "$ST" "$REL/4-named.md"
assert_eq "moved: the new place" "$TMP/moved here/$REL/4-named.md
$TMP/moved here" "$OUT"
# written by hand: git new enough to write one is not everywhere
printf '../../../../moved here/.git\n' > "$ST/.git/worktrees/login-bug/gitdir"
assert_eq "the relative path names the worktree's .git file" "yes" \
  "$([ -f "$ST/.git/worktrees/login-bug/../../../../moved here/.git" ] && echo yes || echo no)"
root_of "$ST" "$REL/4-named.md"
assert_eq "relative: the same place" "$TMP/moved here/$REL/4-named.md
$TMP/moved here" "$OUT"
printf '%s\n' "$TMP/moved here/.git" > "$ST/.git/worktrees/login-bug/gitdir"
g "$ST" worktree move "$TMP/moved here" "$STW"

begin_test "a story file whose field can't be written: the start exits 1 and the status is still ready"
F="$ST/$REL/3-unclosed.md"
# front matter that never closes: nothing can set a field in it
printf -- '---\nname: u\nstatus: ready\ncycle: 1-c\nstory_number: 3\ncurrent_chunk: 1\n' > "$F"
start "$ST" "$STW/$REL/3-unclosed.md"
assert_eq "exit 1" "1" "$RC"
assert_contains_literal "says why" "no frontmatter block" "$OUT"
assert_contains_literal "says nothing started" "the story was not started" "$OUT"
assert_eq "still ready" "status: ready" "$(status_line "$F")"
assert_eq "no story_started event" "0" "$(grep -c story_started "$ST/.craft/cycles/1-c/.events/3-unclosed.jsonl" || true)"

# A story started in the main folder has no worktree: line. Asked for from a
# worktree, it is built where its finished chunks are.
begin_test "a story started in the main folder resumes there, also when asked for from a worktree"
R="$TMP/started main"
new_project "$R" gitignore
F="$R/$REL/1-s.md"
printf -- '---\nname: s\nstatus: active\n---\n' > "$F"
run_make "$R" w main
RW=$(cd "$R-worktrees/w" && pwd -P)
RR=$(cd "$R" && pwd -P)
for given in "$REL/1-s.md" "$RW/$REL/1-s.md"; do
  root_of "$RW" "$given"
  assert_eq "active: the main folder's two lines" "$RR/$REL/1-s.md
$RR" "$OUT"
done
printf -- '---\nname: s\nstatus: ready\n---\n' > "$F"
root_of "$RW" "$RW/$REL/1-s.md"
assert_eq "not started yet: the worktree it was asked for in" "$RW/$REL/1-s.md
$RW" "$OUT"

# The project's own .craft is a link to a folder outside the repository.
mv "$R/.craft" "$TMP/started store"
ln -s "$TMP/started store" "$R/.craft"
printf '.craft\n' >> "$R/.gitignore"
rm "$RW/.craft"
ln -s "$TMP/started store" "$RW/.craft"
printf -- '---\nname: s\nstatus: active\n---\n' > "$F"
root_of "$RW" "$RW/$REL/1-s.md"
assert_eq "active, the .craft kept elsewhere: the main folder's two lines" "$RR/$REL/1-s.md
$RR" "$OUT"

# Two folders of one checkout sharing a .craft: the story stays in the folder it was asked for in.
mkdir -p "$RW/shared" "$RW/app"
cp -R "$TMP/started store" "$RW/shared/.craft"
ln -s "../shared/.craft" "$RW/app/.craft"
root_of "$RW/app" "$RW/app/$REL/1-s.md"
assert_eq "active, .craft shared inside one checkout: the folder it was asked for in" "$RW/app/$REL/1-s.md
$RW/app" "$OUT"

# What the refusal tells the user to do works.
begin_test "a story whose worktree is gone is built where its worktree: line says next"
R="$TMP/gone wt"
new_project "$R" gitignore
F="$R/$REL/1-s.md"
run_make "$R" new main
RW=$(cd "$R-worktrees/new" && pwd -P)
RR=$(cd "$R" && pwd -P)
printf -- '---\nname: s\nstatus: active\nworktree: gone\n---\n' > "$F"
root_of "$RW" "$RW/$REL/1-s.md"
assert_eq "the worktree is gone: refused" "$(refusal gone)" "$OUT"
printf -- '---\nname: s\nstatus: active\nworktree: new\n---\n' > "$F"
root_of "$RW" "$RW/$REL/1-s.md"
assert_eq "another worktree's name on the line: that worktree" "$RW/$REL/1-s.md
$RW" "$OUT"
printf -- '---\nname: s\nstatus: active\n---\n' > "$F"
root_of "$RW" "$RW/$REL/1-s.md"
assert_eq "the line taken out: the main folder" "$RR/$REL/1-s.md
$RR" "$OUT"

begin_test "a .gitignore that brings .craft back: refused when git would commit the link, made when the line covers the folder only"
R="$TMP/brought back"
new_project "$R" commit
printf '.*\n!.gitignore\n!/.craft\n' > "$R/.gitignore"
g "$R" add -A && g "$R" commit -qm ignore
BEFORE=$(craft_sums "$R")
run_make "$R" back main
assert_refused "the link would show"
assert_contains "it says what to change" "'!.craft/'" "$(last_err)"
assert_eq "no folder is left" "no" "$([ -e "$R-worktrees/back" ] && echo yes || echo no)"
assert_eq "no branch is left" "main " "$(branches "$R")"
assert_eq "the real .craft is whole" "$BEFORE" "$(craft_sums "$R")"
printf '.*\n!.gitignore\n!/.craft/\n' > "$R/.gitignore"
g "$R" commit -qam slash
run_make "$R" back main
assert_eq "with the slash: made" "0" "$RC"
g "$R-worktrees/back" add -A
assert_eq "with the slash: git add -A in the worktree stages nothing" "" "$(status_of "$R-worktrees/back")"
echo two > "$R/.craft/new.md"
assert_eq "with the slash: the main folder still shows new .craft files" "?? .craft/new.md" "$(status_of "$R")"

begin_test "the session that made a worktree is told about it again when it starts over, as after a compaction"
R="$TMP/told again"
new_project "$R" commit
start_line() { # <folder> <session id>
  ( cd "$1" && printf '{"session_id":"%s","source":"compact"}' "$2" \
    | HOME="$TMP" CLAUDE_ENV_FILE= bash "$PLUGIN_ROOT/hooks/scripts/session-start.sh" 2>&1 | grep '^Craft: ' || true )
}
QUIET=$(start_line "$R" sess-a)
CLAUDE_CODE_SESSION_ID=sess-a run_make "$R" one main
CLAUDE_CODE_SESSION_ID=sess-a run_make "$R" two main
RW=$(cd "$R-worktrees" && pwd -P)
SAID="$(start_line "$R" sess-a)"
assert_contains "both are named" "This session made the worktree one: $RW/one | This session made the worktree two: $RW/two" "$SAID"
assert_contains "from inside a worktree too" "This session made the worktree one: $RW/one" "$(start_line "$RW/one" sess-a)"
assert_eq "another session hears nothing of it" "$QUIET" "$(start_line "$R" sess-b)"
assert_eq "git shows nothing new in the project" "" "$(status_of "$R")"
rm "$RW/one/.craft"
g "$R" worktree remove --force "$RW/one"
SAID="$(start_line "$R" sess-a)"
assert_not_contains "a worktree that is gone is not named" "worktree one" "$SAID"
assert_contains "the other still is" "worktree two: $RW/two" "$SAID"
CLAUDE_CODE_SESSION_ID= run_make "$R" three main
assert_eq "with no session id the worktree is made all the same" "0" "$RC"

# ---------------------------------------------------------------------------
# A branch named its own way: the third argument is the branch, the first stays
# the folder and the worktree's name.

BN="$TMP/branch names"
new_project "$BN" gitignore

begin_test "a branch with a slash gets a folder without one"
run_make "$BN" ABC-123_login-bug main feature/ABC-123_login-bug
assert_eq "exit 0" "0" "$RC"
W="$BN-worktrees/ABC-123_login-bug"
assert_eq "stdout is exactly" "worktree: ABC-123_login-bug
folder: $W
branch: feature/ABC-123_login-bug from main" "$OUT"
assert_eq "no branch under the folder's name" "feature/ABC-123_login-bug main " "$(branches "$BN")"
assert_eq "the worktree is on the branch" "feature/ABC-123_login-bug" "$(g "$W" branch --show-current 2>/dev/null || true)"
assert_eq "no upstream" "" "$(g "$BN" config --get branch.feature/ABC-123_login-bug.merge || true)"
is_link_to "made" "$W/.craft" "$BN/.craft"
assert_eq "both folders clean" "/" "$(status_of "$BN")/$(status_of "$W" 2>&1)"

begin_test "a branch name git would not take as written is refused, and nothing is made"
# gives @{-1} a branch to expand to
g "$BN" checkout -q -b prior && g "$BN" checkout -q main
BEFORE_B=$(branches "$BN")
BEFORE_E=$(entries "$BN")
for bad in '@{-1}' -x HEAD a..b 'a b' a//b /a a/ x.lock/y $'two\nlines'; do
  run_make "$BN" badbranch main "$bad"
  assert_refused "branch '$bad'"
  assert_contains_literal "branch '$bad': says it is the branch name" "as a branch name" "$(last_err)"
  assert_eq "branch '$bad': nothing made" "no/$BEFORE_B/$BEFORE_E" \
    "$([ -e "$BN-worktrees/badbranch" ] && echo yes || echo no)/$(branches "$BN")/$(entries "$BN")"
done
assert_contains_literal "a line break is shown as ?" "'two?lines'" "$(last_err)"
run_make "$BN" badbranch main ""
assert_refused "an empty branch name"
assert_contains_literal "says it is empty" "the branch name is empty" "$(last_err)"
run_make "$BN" badbranch main feature/ok extra
assert_refused "a fourth argument"
run_make "$BN" a/b main feature/ok
assert_refused "a slash in the folder name, branch given"
assert_eq "none of these made a branch" "$BEFORE_B" "$(branches "$BN")"

begin_test "a branch with a slash that is already there is kept, and no folder is made"
g "$BN" branch -q feature/held main
HELD=$(g "$BN" rev-parse feature/held)
run_make "$BN" held-folder main feature/held
assert_refused "branch already there"
assert_contains_literal "names the branch" "the branch 'feature/held' could not be created" "$(last_err)"
assert_eq "unmoved, and no folder" "$HELD/no" "$(g "$BN" rev-parse feature/held)/$([ -e "$BN-worktrees/held-folder" ] && echo yes || echo no)"

begin_test "a failed run removes the branch it made, slash and all, and no other"
R="$TMP/slashfail"
new_project "$R" commit
g "$R" branch feature/keep main
# The stand-in notes that the branch is there when the sparse step fails.
printf '#!/bin/bash\nfor a in "$@"; do [ "$a" = sparse-checkout ] && { "%s" -C "%s" show-ref --verify --quiet refs/heads/feature/gone && : > "%s"; exit 1; }; done\nexec "%s" "$@"\n' "$REAL_GIT" "$R" "$TMP/slashfail-made" "$REAL_GIT" > "$TMP/stub/git"
PATH="$TMP/stub:$PATH" run_make "$R" sf main feature/gone
assert_refused "sparse fails"
assert_eq "the branch had been made" "yes" "$([ -e "$TMP/slashfail-made" ] && echo yes || echo no)"
assert_eq "it is gone, the other stays" "feature/keep main " "$(branches "$R")"
assert_eq "no folder, no entry" "no/1" "$([ -e "$R-worktrees" ] && echo yes || echo no)/$(entries "$R")"
# a cancel right after git made the branch
printf '#!/bin/bash\ncase " $* " in *" branch --no-track "*) "%s" "$@" && : > "%s"; kill -TERM "$PPID"; exit 0 ;; esac\nexec "%s" "$@"\n' "$REAL_GIT" "$TMP/slashcancel-made" "$REAL_GIT" > "$TMP/stub/git"
PATH="$TMP/stub:$PATH" run_make "$R" sf main feature/gone
assert_refused "cancelled"
assert_eq "cancelled: the branch had been made" "yes" "$([ -e "$TMP/slashcancel-made" ] && echo yes || echo no)"
assert_eq "cancelled: it is gone" "feature/keep main " "$(branches "$R")"
# git cannot take the worktree back, so the branch stays and is named
printf '#!/bin/bash\ncase " $* " in *" sparse-checkout "*|*" worktree remove "*) exit 1 ;; esac\nexec "%s" "$@"\n' "$REAL_GIT" > "$TMP/stub/git"
PATH="$TMP/stub:$PATH" run_make "$R" lo main feature/lo
assert_refused "left behind"
assert_contains_literal "names the folder and the branch" ". A folder was left at $R-worktrees/lo, and the branch 'feature/lo' with it" "$(last_err)"

begin_test "the folder is claimed by another branch's run after this one made its branch: only its own branch is taken back"
R="$TMP/claimed"
new_project "$R" gitignore
# The stand-in lets this run make its branch, then another run takes the folder.
printf '#!/bin/bash\ncase " $* " in *" branch --no-track "*) "%s" "$@" || exit; exec "%s" -C "%s" worktree add -q "%s" -b feature/winner main ;; esac\nexec "%s" "$@"\n' "$REAL_GIT" "$REAL_GIT" "$R" "$R-worktrees/dup" "$REAL_GIT" > "$TMP/stub/git"
PATH="$TMP/stub:$PATH" run_make "$R" dup main feature/loser
assert_refused "lost the folder"
assert_contains_literal "it got as far as the folder" "$R-worktrees/dup could not be made" "$(last_err)"
assert_eq "only the other branch is left" "feature/winner main " "$(branches "$R")"
assert_eq "the other worktree is as it was" "feature/winner/" \
  "$(g "$R-worktrees/dup" branch --show-current 2>/dev/null || true)/$(status_of "$R-worktrees/dup" 2>&1 | grep -v '\.craft' || true)"

begin_test "two runs with one folder name and two branches at once: one succeeds whole, the other leaves no branch"
for round in 1 2 3; do
  n="two$round"
  ( cd "$R" && rc=0; bash "$MAKE" "$n" main "feature/a$round" >"$TMP/a.out" 2>/dev/null || rc=$?; echo "$rc" > "$TMP/a.rc" ) &
  ( cd "$R" && rc=0; bash "$MAKE" "$n" main "feature/b$round" >"$TMP/b.out" 2>/dev/null || rc=$?; echo "$rc" > "$TMP/b.rc" ) &
  wait
  assert_eq "round $round: one 0 and one 1" "0 1" "$(cat "$TMP/a.rc" "$TMP/b.rc" | sort | tr '\n' ' ' | sed 's/ $//')"
  if [ "$(cat "$TMP/a.rc")" = 0 ]; then won="feature/a$round"; else won="feature/b$round"; fi
  assert_eq "round $round: the worktree is on the winner's branch" "$won" "$(g "$R-worktrees/$n" branch --show-current 2>/dev/null || true)"
  assert_eq "round $round: and it is the only one of the two" "$won" \
    "$(g "$R" for-each-ref --format='%(refname:short)' "refs/heads/feature/a$round" "refs/heads/feature/b$round")"
  is_link_to "round $round winner" "$R-worktrees/$n/.craft" "$R/.craft"
done

begin_test "a mkdir that reports success for a folder another run just made does not let both runs win"
R="$TMP/gap"
new_project "$R" gitignore
mkdir -p "$TMP/gapstub" "$TMP/gap-branch" "$TMP/gap-mkdir"
# Each run waits for the other twice: once its branch is made, so both are past the
# early "already there" checks, and again inside mkdir, between the check and the
# call. The mkdir stand-in then does what uutils 0.10 does: a folder that appeared
# after the check counts as success.
printf 'meet() { : > "$1/$PPID"; n=0; while [ "$(ls "$1" | wc -l)" -lt 2 ] && [ "$n" -lt 100 ]; do sleep 0.1; n=$((n + 1)); done; }\n' > "$TMP/gapstub/meet.sh"
printf '#!/bin/bash\n. "%s"\ncase " $* " in *" branch --no-track "*) "%s" "$@" || exit; meet "%s"; exit 0 ;; esac\nexec "%s" "$@"\n' \
  "$TMP/gapstub/meet.sh" "$REAL_GIT" "$TMP/gap-branch" "$REAL_GIT" > "$TMP/gapstub/git"
printf '#!/bin/bash\n. "%s"\ncase "$#:$1" in "1:%s") [ ! -e "$1" ] || exit 1; meet "%s"; "%s" "$1" 2>/dev/null || [ -d "$1" ]; exit ;; esac\nexec "%s" "$@"\n' \
  "$TMP/gapstub/meet.sh" "$R-worktrees/one" "$TMP/gap-mkdir" "$(command -v mkdir)" "$(command -v mkdir)" > "$TMP/gapstub/mkdir"
chmod +x "$TMP/gapstub/git" "$TMP/gapstub/mkdir"
( cd "$R" && rc=0; PATH="$TMP/gapstub:$PATH" bash "$MAKE" one main feature/a >/dev/null 2>"$TMP/a.err" || rc=$?; echo "$rc" > "$TMP/a.rc" ) &
( cd "$R" && rc=0; PATH="$TMP/gapstub:$PATH" bash "$MAKE" one main feature/b >/dev/null 2>"$TMP/b.err" || rc=$?; echo "$rc" > "$TMP/b.rc" ) &
wait
assert_eq "one 0 and one 1" "0 1" "$(cat "$TMP/a.rc" "$TMP/b.rc" | sort | tr '\n' ' ' | sed 's/ $//')"
if [ "$(cat "$TMP/a.rc")" = 0 ]; then won=a lost=b; else won=b lost=a; fi
assert_eq "the loser stops at the folder and leaves nothing of its own" \
  "make-worktree: $R-worktrees/one could not be made" "$(tail -n 1 "$TMP/$lost.err")"
assert_eq "only the winner's branch is there" "feature/$won main " "$(branches "$R")"
assert_eq "the worktree is on it" "feature/$won" "$(g "$R-worktrees/one" branch --show-current 2>/dev/null || true)"
is_link_to "winner" "$R-worktrees/one/.craft" "$R/.craft"

begin_test "a branch folder already there in other letter case: refused where the disk ignores case, made as asked where it does not"
R="$TMP/spelling"
new_project "$R" gitignore
g "$R" branch Team/one main
# The disk is asked, not the system's name: does "team" find the folder "Team"?
folds=no
[ ! -e "$R/.git/refs/heads/team" ] || folds=yes
run_make "$R" login main team/two
if [ "$folds" = yes ]; then
  assert_refused "another spelling"
  assert_contains_literal "it says why and what to do" \
    "git stored the branch 'team/two' under another spelling" "$(last_err)"
  assert_contains_literal "and names the way out" "(use that folder's spelling in the branch name)" "$(last_err)"
  assert_eq "no branch is left" "Team/one main " "$(branches "$R")"
  assert_eq "no folder, no entry" "no/1" "$([ -e "$R-worktrees" ] && echo yes || echo no)/$(entries "$R")"
else
  assert_eq "exit 0" "0" "$RC"
  assert_contains_literal "the branch as asked" "branch: team/two from main" "$OUT"
  assert_eq "git lists it as asked" "1" \
    "$(g "$R" for-each-ref --format='%(refname)' refs/heads | grep -cxF refs/heads/team/two)"
fi
run_make "$R" same main Team/three
assert_eq "the folder's own spelling: exit 0" "0" "$RC"
assert_contains_literal "the folder's own spelling: the branch" "branch: Team/three from main" "$OUT"

begin_test "a story started in a worktree whose branch has a slash carries the folder's name and commits on that branch"
R="$TMP/slash story"
new_project "$R" commit
story "$R/$REL/1-s.md"
g "$R" add -A && g "$R" commit -qm story
MAIN_HEAD=$(g "$R" rev-parse HEAD)
run_make "$R" ABC-9_fix main feature/ABC-9_fix
W="$R-worktrees/ABC-9_fix"
start "$R" "$W/$REL/1-s.md"
assert_eq "start exit 0" "0" "$RC"
assert_eq "the folder's name" "worktree: ABC-9_fix" "$(grep '^worktree:' "$R/$REL/1-s.md" || true)"
root_of "$R" "$REL/1-s.md"
assert_eq "found from the main folder" "$W/$REL/1-s.md
$W" "$OUT"
printf 'two\n' > "$W/work.txt"
at "$R" bash "$H/write-gate.sh" claim story "$W/$REL/1-s.md"
at "$R" bash "$H/complete-chunk.sh" "$W/$REL/1-s.md" 1
assert_eq "close: exit 0" "0" "$RC"
at "$R" bash "$H/check-packet.sh" build "$W/$REL/1-s.md" "$W" "$(mktemp -d "$TMP/packet.XXXXXX")"
assert_eq "full run: exit 0" "0" "$RC"
at "$R" bash "$H/complete-story.sh" "$W/$REL/1-s.md" <<'LIST'
story: 1-s
work.txt
LIST
assert_eq "commit: exit 0" "0" "$RC"
assert_eq "the commit is on the slash branch" "work.txt" "$(g "$R" show --name-only --format= feature/ABC-9_fix)"
assert_eq "the main folder's HEAD has not moved" "$MAIN_HEAD" "$(g "$R" rev-parse HEAD)"

finish_tests

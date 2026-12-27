#!/bin/bash
# test-annotate-session-lookup.sh - An annotate command that names a session or
# a record finds it from any folder under the folder it was made in, on a
# project that never ran /craft:init, with no --root and no CRAFT_PROJECT_ROOT.
# A never-armed id says so, and nothing that names no session ever walks up.
# Usage: bash tests/test-annotate-session-lookup.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

RUN="$SCRIPTS_DIR/annotate-run.sh"
RESOLVE="$SCRIPTS_DIR/annotate-resolve.sh"
RECORD="$SCRIPTS_DIR/annotate-record.sh"

TMP_ROOTS=()

BOUNDARY_ROOT="$(mktemp -d)"
TMP_ROOTS+=("$BOUNDARY_ROOT")
export CRAFT_ANNOTATE_BOUNDARY_DIR="$BOUNDARY_ROOT/boundary"

cleanup() {
  local r p f
  for r in "${TMP_ROOTS[@]:-}"; do
    [ -n "$r" ] || continue
    for f in "$r"/.craft/annotations/*/listener.pid "$r"/*/.craft/annotations/*/listener.pid; do
      [ -f "$f" ] || continue
      p="$(cat "$f" 2>/dev/null || true)"
      case "$p" in ''|*[!0-9]*) ;; *) kill "$p" 2>/dev/null || true ;; esac
    done
    rm -rf "$r"
  done
  return 0
}
trap cleanup EXIT

# new_dir - sets NEW_DIR to a fresh folder that is not a git repo
new_dir() {
  NEW_DIR="$(cd "$(mktemp -d)" && pwd -P)"
  TMP_ROOTS+=("$NEW_DIR")
}

# new_repo - sets NEW_DIR to a fresh git repo
new_repo() {
  new_dir
  git -C "$NEW_DIR" init -q
  git -C "$NEW_DIR" config user.name test
  git -C "$NEW_DIR" config user.email test@example.com
}

# in_dir <dir> <script> <args...> - run a script from <dir> with no root hints
in_dir() {
  local dir="$1" script="$2"; shift 2
  ( cd "$dir" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT \
      bash "$script" "$@" 2>&1 ) || true
}

# arm_at <dir> <id> - arm a session with an explicit root (detached, today's launch)
arm_at() {
  ( cd "$1" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT \
      bash "$RUN" arm --root "$1" --session "$2" --owner-pid "$$" 2>&1 ) || true
}

begin_test "a session armed in a non-git folder is found from a sibling subfolder"
new_dir; N="$NEW_DIR"
mkdir -p "$N/a/b" "$N/a/c"
OUT="$(arm_at "$N/a" lk1)"
assert_contains "arm lands under the folder it was given" "^SESSION lk1 PORT [0-9]" "$OUT"
assert_eq "the session folder is under N/a" "yes" "$([ -d "$N/a/.craft/annotations/lk1" ] && echo yes || echo no)"
assert_contains "status finds it from a sibling subfolder" "^SESSION lk1 PORT [0-9]" "$(in_dir "$N/a/c" "$RUN" status --session lk1)"
assert_contains "status finds it from a nested subfolder" "^SESSION lk1 PORT [0-9]" "$(in_dir "$N/a/b" "$RUN" status --session lk1)"
assert_eq "nothing was created in the sibling" "no" "$([ -e "$N/a/c/.craft" ] && echo yes || echo no)"

begin_test "status, begin, ensure, clear and loader find the session from a subfolder of a git repo"
new_repo; G="$NEW_DIR"
mkdir -p "$G/src/deep"
arm_at "$G" lk2 >/dev/null
assert_contains "status" "^SESSION lk2 PORT [0-9]" "$(in_dir "$G/src/deep" "$RUN" status --session lk2)"
assert_contains "ensure" "^OK PORT [0-9]" "$(in_dir "$G/src/deep" "$RUN" ensure --session lk2)"
OUT="$(in_dir "$G/src/deep" "$RUN" begin --session lk2 --subject "lookup check")"
assert_eq "begin writes run.json under the arm root" "yes" "$([ -f "$G/.craft/annotations/lk2/run.json" ] && echo yes || echo no)"
assert_eq "begin names no missing root or session" "0" "$(echo "$OUT" | grep -c 'no craft project root\|no such session' || true)"
OUT="$(in_dir "$G/src" "$RUN" clear --session lk2)"
assert_eq "clear names no missing root or session" "0" "$(echo "$OUT" | grep -c 'no craft project root\|no such session' || true)"
OUT="$(in_dir "$G/src/deep" "$RUN" loader --session lk2 --page http://localhost:3000/)"
assert_eq "loader names no missing root or session" "0" "$(echo "$OUT" | grep -c 'no craft project root\|no such session' || true)"
LK2_PORT="$(in_dir "$G/src/deep" "$RUN" status --session lk2 | sed -n 's/^SESSION lk2 PORT \([0-9]*\).*/\1/p')"
assert_contains "loader prints a loader carrying the port" "$LK2_PORT" "$OUT"
assert_contains "listen on the live listener finds it from a subfolder and prints the port" "^SESSION lk2 PORT $LK2_PORT" "$(in_dir "$G/src/deep" "$RUN" listen --session lk2)"
assert_contains "ready finds it from a subfolder and prints the port" "^SESSION lk2 PORT $LK2_PORT" "$(in_dir "$G/src/deep" "$RUN" ready --session lk2)"
assert_eq "listen on a live listener started no second one" "1" "$(ps -ax -o command= 2>/dev/null | grep -F "annotate-channel.py --dir $G/" | grep -vc grep || true)"
assert_eq "no .craft appears in the subfolders" "no" "$([ -e "$G/src/.craft" ] || [ -e "$G/src/deep/.craft" ] && echo yes || echo no)"

begin_test "with --root, commands reach the session from an unrelated folder"
# --since is the session's current seq, so a reached session answers WAITING (nothing newer);
# a lookup miss would die with a message instead.
LK2_SEQ="$(grep -o '"seq": *[0-9]*' "$G/.craft/annotations/lk2/current.json" 2>/dev/null | grep -o '[0-9]*$' || echo 0)"
OUT="$(cd "$BOUNDARY_ROOT" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT bash "$RUN" wait --root "$G" --session lk2 --since "${LK2_SEQ:-0}" --timeout 0 2>&1 || true)"
assert_eq "the read beat's wait reaches the session from outside the project" "WAITING" "$OUT"
set +e
(cd "$BOUNDARY_ROOT" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT bash "$RUN" clear --root "$G" --session lk2 >/dev/null 2>&1)
CLEAR_RC=$?
set -e
assert_eq "the acceptance clear reaches the session from outside the project" "0" "$CLEAR_RC"

begin_test "resolve where and record file find the session with no root"
OUT="$(in_dir "$G/src" "$RESOLVE" where --session lk2 --ts 1)"
assert_eq "resolve where does not say the folder is missing" "0" "$(echo "$OUT" | grep -c 'no session folder\|no craft project root' || true)"
OUT="$(in_dir "$G/src/deep" "$RECORD" file --session lk2 --outcome nothing)"
assert_contains "record file prints a record under the arm root" "^$G/.craft/annotations/.*/record.md$" "$OUT"
assert_eq "no record is made under the subfolder" "no" "$([ -e "$G/src/deep/.craft" ] && echo yes || echo no)"
REC_NAME="$(basename "$(dirname "$(echo "$OUT" | tail -1)")")"

begin_test "graduate finds a record by name from a subfolder"
OUT="$(in_dir "$G/src" "$RECORD" graduate --record "$REC_NAME" --to some-tweak --outcome tweak)"
assert_contains "graduate prints the record path" "$REC_NAME/record.md" "$OUT"
assert_contains "the record now reads graduated" "^status: graduated" "$(cat "$G/.craft/annotations/$REC_NAME/record.md")"

begin_test "a never-armed id says no such session and creates nothing"
new_repo; B="$NEW_DIR"
mkdir -p "$B/sub"
assert_contains "run" "no such session: nope" "$(in_dir "$B/sub" "$RUN" status --session nope)"
assert_contains "run begin" "no such session: nope" "$(in_dir "$B/sub" "$RUN" begin --session nope)"
assert_eq "ensure prints GONE" "GONE" "$(in_dir "$B/sub" "$RUN" ensure --session nope)"
assert_contains "resolve" "no session folder for nope" "$(in_dir "$B/sub" "$RESOLVE" where --session nope --ts 1)"
assert_contains "record file" "no run to file for session nope (run.json is missing)" "$(in_dir "$B/sub" "$RECORD" file --session nope --outcome nothing)"
assert_contains "record graduate" "no such record: nope" "$(in_dir "$B/sub" "$RECORD" graduate --record nope --to x)"
assert_eq "no .craft appears" "no" "$([ -e "$B/.craft" ] || [ -e "$B/sub/.craft" ] && echo yes || echo no)"

begin_test "the folder an app runs from is kept for its run or dial, and no longer"
new_dir; C="$NEW_DIR"
mkdir -p "$C/main/.craft" "$C/side"
echo "name: x" > "$C/main/.craft/project.md"
printf '.name { color: red; }\n' > "$C/main/app.css"
printf '\n\n.name { color: red; }\n' > "$C/side/app.css"
arm_at "$C/main" cf1 >/dev/null
CF="$C/main/.craft/annotations/cf1"
# source_line [session] - the line of the app's file a pin on .name is matched to
source_line() {
  printf '[{"page":"http://localhost:3000/","ts":7,"selector":"p","found":true,"component":null,"inline":false,"blocked":[],"rules":[{"selector":".name","href":"http://localhost:3000/app.css","devId":null,"order":1,"matches":1}]}]' \
    | (cd "$C/main" && bash "$RESOLVE" resolve --root "$C/main" --session "${1:-cf1}") >/dev/null
  in_dir "$C/main" "$RESOLVE" where --session "${1:-cf1}" --ts 7 | sed -n 's/.*app.css:\([0-9]*\)$/\1/p'
}
in_dir "$C/main" "$RUN" begin --session cf1 --subject one >/dev/null
assert_eq "with no --code, the project folder's file" "1" "$(source_line)"
in_dir "$C/main" "$RUN" begin --session cf1 --subject two --code ../side >/dev/null
assert_eq "with --code, that folder's file, even past a --root" "3" "$(source_line)"
mv "$C/side" "$C/gone"
assert_eq "a folder that is gone falls back to the project folder" "1" "$(source_line)"
mv "$C/gone" "$C/side"
echo '/* annotate-key 7 */' > "$CF/session.css"
OUT="$(in_dir "$C/main" "$RECORD" file --session cf1 --outcome error)"
assert_contains "the record carries the folder" "^code_folder: $C/side\$" "$(cat "$OUT")"
in_dir "$C/main" "$RUN" begin --session cf1 --subject three --code "$C/side" >/dev/null
echo '/* annotate-key 7 */' > "$CF/session.css"
in_dir "$C/main" "$RUN" begin --session cf1 --subject three --resume "$(basename "$(dirname "$OUT")")" >/dev/null
assert_eq "a run picked up in the same session keeps it" "3" "$(source_line)"
in_dir "$C/main" "$RUN" begin --session cf1 --subject four >/dev/null
assert_eq "the next run starts without it" "1" "$(source_line)"
rm -f "$CF/run.json"
in_dir "$C/main" "$RUN" open --session cf1 --page http://localhost:1/ --flow dial --no-show --code "$C/side" >/dev/null
assert_eq "a dial keeps it" "3" "$(source_line)"
in_dir "$C/main" "$RUN" clear --session cf1 >/dev/null
assert_eq "until it is cleared" "1" "$(source_line)"
in_dir "$C/main" "$RUN" open --session cf1 --page http://localhost:1/ --flow dial --no-show --code "$C/side" >/dev/null
in_dir "$C/main" "$RUN" begin --session cf1 --subject five >/dev/null
assert_eq "a run after a dial that was never cleared starts without it" "1" "$(source_line)"

# save_run <folder> - sets SAVED to the record of a cut-short run whose app ran from <folder>
save_run() {
  in_dir "$C/main" "$RUN" begin --session cf1 --subject saved --code "$1" >/dev/null
  echo '/* annotate-key 7 */' > "$CF/session.css"
  SAVED="$(in_dir "$C/main" "$RECORD" file --session cf1 --outcome error)"
}
# pick_up [--code <folder>] - a new session, cf2, opens its page with these
# arguments, then picks SAVED up; prints what the pick-up printed
pick_up() {
  rm -rf "$C/main/.craft/annotations/cf2"
  mkdir -p "$C/main/.craft/annotations/cf2"
  in_dir "$C/main" "$RUN" begin --session cf2 --subject opened "$@" >/dev/null
  in_dir "$C/main" "$RUN" begin --session cf2 --subject saved --resume "$(basename "$(dirname "$SAVED")")"
}

# A new session goes by the folder it opened its page with, never by the
# record's: the app may have moved since the run was saved.
save_run "$C/side"
pick_up >/dev/null
assert_eq "picked up in a new session opened without --code, the project folder's file" "1" "$(source_line cf2)"
OUT="$(in_dir "$C/main" "$RECORD" file --session cf2 --outcome error)"
assert_contains "its record takes over from the old one" "^graduated_to: $(basename "$(dirname "$OUT")")\$" "$(cat "$SAVED")"
assert_eq "and names no folder" "" "$(grep '^code_folder:' "$OUT" || true)"
assert_contains "the old record keeps its folder" "^code_folder: $C/side\$" "$(cat "$SAVED")"

mkdir -p "$C/now"
printf '\n\n\n\n.name { color: red; }\n' > "$C/now/app.css"
save_run "$C/side"
pick_up --code "$C/now" >/dev/null
assert_eq "picked up in a new session opened with --code, that folder's file" "5" "$(source_line cf2)"
OUT="$(in_dir "$C/main" "$RECORD" file --session cf2 --outcome error)"
assert_contains "and its record names that folder" "^code_folder: $C/now\$" "$(cat "$OUT")"
assert_contains "the old record still keeps its own" "^code_folder: $C/side\$" "$(cat "$SAVED")"

# A plain value has its double spaces folded and YAML can misread it, so a name
# at risk of either is written quoted.
for ODD in "my side" "two  spaces" "side #2: new"; do
  mkdir -p "$C/$ODD"
  save_run "$C/$ODD"
  case "$ODD" in "my side") LINE="code_folder: $C/$ODD" ;; *) LINE="code_folder: \"$C/$ODD\"" ;; esac
  assert_eq "the record names an odd folder whole: $ODD" "$LINE" "$(grep '^code_folder:' "$SAVED" || true)"
done

save_run "$C/side"
rm -rf "$C/side"
assert_contains "picked up once its folder is gone, the run still begins" "^RUN " "$(pick_up)"
assert_eq "with the project folder's file" "1" "$(source_line cf2)"
assert_eq "and no folder kept" "no" "$([ -e "$C/main/.craft/annotations/cf2/code-folder" ] && echo yes || echo no)"
assert_contains "a folder that does not exist is refused" "no such folder: nowhere" "$(in_dir "$C/main" "$RUN" begin --session cf1 --code nowhere)"

begin_test "arm with no root on a bare folder still refuses"
new_dir; E="$NEW_DIR"
OUT="$(in_dir "$E" "$RUN" arm --session bare1 --owner-pid "$$")"
assert_contains "refuses" "no craft project root" "$OUT"
assert_eq "no .craft appears" "no" "$([ -e "$E/.craft" ] && echo yes || echo no)"

begin_test "a set-up project's lookup still wins"
new_dir; S="$NEW_DIR"
mkdir -p "$S/.craft" "$S/other"
echo "name: x" > "$S/.craft/project.md"
arm_at "$S" dup1 >/dev/null
mkdir -p "$S/other/.craft/annotations/dup1"
OUT="$( cd "$S/other" && env -u PROJECT_ROOT CRAFT_PROJECT_ROOT="$S" bash "$RUN" status --session dup1 2>&1 )" || true
assert_contains "resolves to the set-up project's listener" "^SESSION dup1 PORT [0-9]" "$OUT"

begin_test "sweep and status --all never walk"
new_dir; W="$NEW_DIR"
mkdir -p "$W/a/b"
arm_at "$W/a" wk1 >/dev/null
assert_contains "status --all has no root" "no craft project root" "$(in_dir "$W/a/b" "$RUN" status --all)"
OUT="$(in_dir "$W/a/b" "$RUN" sweep)"
assert_eq "sweep prints nothing" "" "$OUT"
assert_eq "sweep left the session folder alone" "yes" "$([ -d "$W/a/.craft/annotations/wk1" ] && echo yes || echo no)"
assert_eq "neither created anything" "no" "$([ -e "$W/a/b/.craft" ] && echo yes || echo no)"

finish_tests "test-annotate-session-lookup"

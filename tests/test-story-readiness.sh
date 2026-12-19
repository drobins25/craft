#!/bin/bash
# test-story-readiness.sh - the coordinator's readiness script reads story files
# and prints which stories can be resumed, built, or what each other one needs.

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

READY="$PLUGIN_ROOT/skills/story-implement/scripts/story-readiness.sh"

# The suite runs inside sessions that pin a project; every fixture must find its own.
unset CRAFT_PROJECT_ROOT PROJECT_ROOT

TMPS=()
cleanup_all() { for d in "${TMPS[@]}"; do rm -rf "$d"; done; }
trap cleanup_all EXIT

# mkproj <ACTIVE_CYCLE value or ""> - an initialized project with no stories. The
# value is an old shared one the script ignores: a cycle is active when its
# cycle.yaml says so.
mkproj() {
  local d
  d=$(mktemp -d)
  TMPS+=("$d")
  mkdir -p "$d/.craft/cycles" "$d/.craft/backlog"
  printf 'ACTIVE_CYCLE="%s"\n' "$1" > "$d/.craft/.global-state"
  echo "$d"
}

# mkcycle <proj> <folder> <title> <status>
mkcycle() {
  mkdir -p "$1/.craft/cycles/$2/stories"
  printf 'name: x\ntitle: "%s"\nstatus: %s\n' "$3" "$4" > "$1/.craft/cycles/$2/cycle.yaml"
}

# mkstory <file> <status> <chunks or ""> <title>
mkstory() {
  mkdir -p "$(dirname "$1")"
  {
    echo "---"
    echo "name: s"
    [ -n "$4" ] && echo "title: $4"
    echo "status: $2"
    [ -n "$3" ] && echo "chunks_total: $3"
    echo "---"
    echo ""
    echo "# Story"
  } > "$1"
}

# run <proj> - the script run from the project folder, stdout only
run() { (cd "$1" && bash "$READY" 2>/dev/null); }

check_exit() { # check_exit <desc> <proj>
  local out err code
  err=$(mktemp)
  out=$(cd "$2" && bash "$READY" 2>"$err") && code=0 || code=$?
  assert_eq "$1: exits 0" "0" "$code"
  assert_eq "$1: nothing on stderr" "" "$(cat "$err")"
  rm -f "$err"
}

echo "=== test-story-readiness.sh ==="
echo ""

# ---- first: assign then build (the Pitch's weakest condition) ----
begin_test "assign then build: a planned backlog story moved by move-story.sh prints build at its new path"
P=$(mkproj "1-a")
mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/backlog/login.md" ready 3 '"Login"'
(cd "$P" && bash "$SCRIPTS_DIR/move-story.sh" "$P/.craft/backlog/login.md" 1-a >/dev/null 2>&1)
assert_eq "output" "active cycle: 1-a | Alpha
build .craft/cycles/1-a/stories/1-login.md | Login" "$(run "$P")"
echo ""

begin_test "an active story with 3 chunks prints resume"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/2-x.md" active 3 '"X"'
assert_eq "resume line" "active cycle: 1-a | Alpha
resume .craft/cycles/1-a/stories/2-x.md | X" "$(run "$P")"
check_exit "resume" "$P"
echo ""

begin_test "a ready story with chunks prints build"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-y.md" ready 2 '"Y"'
assert_eq "build line" "build .craft/cycles/1-a/stories/1-y.md | Y" "$(run "$P" | sed -n 2p)"
echo ""

begin_test "a ready story with chunks_total 0 prints not ready, needs its chunks planned"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-y.md" ready 0 '"Y"'
assert_eq "line" "not ready .craft/cycles/1-a/stories/1-y.md | Y | needs its chunks planned" "$(run "$P" | sed -n 2p)"
echo ""

begin_test "a ready story with no chunks_total line prints not ready, needs its chunks planned"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-y.md" ready "" '"Y"'
assert_eq "line" "not ready .craft/cycles/1-a/stories/1-y.md | Y | needs its chunks planned" "$(run "$P" | sed -n 2p)"
echo ""

begin_test "a planning story with chunks_total 3 prints not ready, needs its chunks planned"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-y.md" planning 3 '"Y"'
assert_eq "line" "not ready .craft/cycles/1-a/stories/1-y.md | Y | needs its chunks planned" "$(run "$P" | sed -n 2p)"
echo ""

begin_test "complete and superseded stories print nothing"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-y.md" complete 3 '"Y"'
mkstory "$P/.craft/cycles/1-a/stories/2-z.md" superseded 3 '"Z"'
mkstory "$P/.craft/backlog/b.md" complete 3 '"B"'
assert_eq "output" "active cycle: 1-a | Alpha
nothing waiting" "$(run "$P")"
echo ""

begin_test "a planned backlog story prints build with its date; an unplanned one prints needs its chunks planned"
P=$(mkproj "");
mkstory "$P/.craft/backlog/a.md" ready 2 '"A"'
mkstory "$P/.craft/backlog/b.md" backlog 0 '"B"'
assert_eq "lines" "active cycle: none
build .craft/backlog/a.md | A | 
not ready .craft/backlog/b.md | B | needs its chunks planned" "$(run "$P")"
echo ""

begin_test "a backlog story with status: backlog and chunks_total 2 prints needs its chunks planned"
P=$(mkproj "")
mkstory "$P/.craft/backlog/a.md" backlog 2 '"A"'
assert_eq "line" "not ready .craft/backlog/a.md | A | needs its chunks planned" "$(run "$P" | sed -n 2p)"
echo ""

begin_test "an active backlog story with chunks prints resume, held by this terminal, another, or none"
P=$(mkproj "")
mkstory "$P/.craft/backlog/a-free.md" active 2 '"Free"'
mkstory "$P/.craft/backlog/b-mine.md" active 2 '"Mine"'
mkstory "$P/.craft/backlog/c-theirs.md" active 2 '"Theirs"'
mkstory "$P/.craft/backlog/d-unplanned.md" active 0 '"Unplanned"'
(cd "$P" && CLAUDE_CODE_SESSION_ID=sessMine bash "$SCRIPTS_DIR/write-gate.sh" open story "$P/.craft/backlog/b-mine.md" >/dev/null)
(cd "$P" && CLAUDE_CODE_SESSION_ID=sessTheirs bash "$SCRIPTS_DIR/write-gate.sh" open story "$P/.craft/backlog/c-theirs.md" >/dev/null)
rm -rf "$P/.craft/.session/sessTheirs"   # no record: a holder Craft cannot confirm
assert_eq "lines" "active cycle: none
resume .craft/backlog/b-mine.md | Mine | this terminal's story
resume .craft/backlog/a-free.md | Free
resume .craft/backlog/c-theirs.md | Theirs | being built in another terminal
not ready .craft/backlog/d-unplanned.md | Unplanned | needs its chunks planned" "$(cd "$P" && CLAUDE_CODE_SESSION_ID=sessMine bash "$READY" 2>/dev/null)"
echo ""

begin_test "a backlog file with no frontmatter prints nothing"
P=$(mkproj "")
printf '# just notes\nstatus: ready\nchunks_total: 4\n' > "$P/.craft/backlog/.alignment-transcript.md"
printf '# notes\nstatus: ready\nchunks_total: 4\n' > "$P/.craft/backlog/notes.md"
assert_eq "output" "active cycle: none
nothing waiting" "$(run "$P")"
echo ""

begin_test "status: ready and chunks_total: 4 in the story body never count"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-y.md" planning "" '"Y"'
printf 'status: ready\nchunks_total: 4\n' >> "$P/.craft/cycles/1-a/stories/1-y.md"
assert_eq "line" "not ready .craft/cycles/1-a/stories/1-y.md | Y | needs its chunks planned" "$(run "$P" | sed -n 2p)"
mkstory "$P/.craft/cycles/1-a/stories/2-z.md" ready "" '"Z"'
printf 'chunks_total: 4\ntitle: Body title\n' >> "$P/.craft/cycles/1-a/stories/2-z.md"
assert_eq "ready with no chunks_total in frontmatter" "not ready .craft/cycles/1-a/stories/2-z.md | Z | needs its chunks planned" "$(run "$P" | sed -n 3p)"
echo ""

begin_test "a frontmatter block not closed within 200 lines prints nothing"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
{ echo "---"; echo "status: ready"; echo "chunks_total: 2"; for i in $(seq 1 210); do echo "k$i: v"; done; echo "---"; } > "$P/.craft/cycles/1-a/stories/1-y.md"
assert_eq "output" "active cycle: 1-a | Alpha
nothing waiting" "$(run "$P")"
echo ""

begin_test "every cycle whose cycle.yaml says active has a line, touched most recently first, and its build lines come in that order"
P=$(mkproj "")
mkcycle "$P" 1-a "Alpha" active; printf 'updated: 2026-12-10\n' >> "$P/.craft/cycles/1-a/cycle.yaml"
mkcycle "$P" 2-b "Beta" active; printf 'updated: 2026-11-01\n' >> "$P/.craft/cycles/2-b/cycle.yaml"
mkstory "$P/.craft/cycles/1-a/stories/1-a1.md" ready 1 '"A1"'
mkstory "$P/.craft/cycles/2-b/stories/1-b1.md" ready 1 '"B1"'
assert_eq "output" "active cycle: 1-a | Alpha
active cycle: 2-b | Beta
build .craft/cycles/1-a/stories/1-a1.md | A1
build .craft/cycles/2-b/stories/1-b1.md | B1" "$(run "$P")"
echo ""

begin_test "an active cycle whose every story is done is listed after the open ones, whatever its date"
P=$(mkproj "")
mkcycle "$P" 1-a "Alpha" active; printf 'updated: 2026-12-10\n' >> "$P/.craft/cycles/1-a/cycle.yaml"
mkstory "$P/.craft/cycles/1-a/stories/1-a1.md" complete 1 '"A1"'
mkcycle "$P" 2-b "Beta" active; printf 'updated: 2026-01-01\n' >> "$P/.craft/cycles/2-b/cycle.yaml"
mkstory "$P/.craft/cycles/2-b/stories/1-b1.md" ready 1 '"B1"'
assert_eq "open first, then finished" "active cycle: 2-b | Beta
active cycle: 1-a | Alpha" "$(run "$P" | sed -n 1,2p)"
echo ""

begin_test "an old ACTIVE_CYCLE in .global-state naming a planning cycle changes nothing"
P=$(mkproj "3-p")
mkcycle "$P" 2-b "Beta" active
mkcycle "$P" 3-p "Planned" planning
mkstory "$P/.craft/cycles/2-b/stories/1-b1.md" ready 1 '"B1"'
mkstory "$P/.craft/cycles/3-p/stories/1-p1.md" ready 1 '"P1"'
assert_eq "output" "active cycle: 2-b | Beta
build .craft/cycles/2-b/stories/1-b1.md | B1
build .craft/cycles/3-p/stories/1-p1.md | P1" "$(run "$P")"
echo ""

begin_test "a complete cycle's ready story prints nothing; an open cycle's ready story prints build after the active cycle's"
P=$(mkproj "2-b")
mkcycle "$P" 1-a "Alpha" complete
mkcycle "$P" 2-b "Beta" active
mkcycle "$P" 3-c "Gamma" planning
mkstory "$P/.craft/cycles/1-a/stories/1-a1.md" ready 1 '"A1"'
mkstory "$P/.craft/cycles/2-b/stories/1-b1.md" ready 1 '"B1"'
mkstory "$P/.craft/cycles/3-c/stories/1-c1.md" ready 1 '"C1"'
assert_eq "output" "active cycle: 2-b | Beta
build .craft/cycles/2-b/stories/1-b1.md | B1
build .craft/cycles/3-c/stories/1-c1.md | C1" "$(run "$P")"
echo ""

begin_test "resume lines, then build, then not ready; story 2 before 3 before 13"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
S="$P/.craft/cycles/1-a/stories"
mkstory "$S/13-m.md" ready 1 '"M"'
mkstory "$S/3-l.md" ready 1 '"L"'
mkstory "$S/2-k.md" ready 1 '"K"'
mkstory "$S/4-n.md" planning 1 '"N"'
mkstory "$S/5-o.md" active 2 '"O"'
mkstory "$S/zeta.md" ready 1 '"Z"'
assert_eq "order" "active cycle: 1-a | Alpha
resume .craft/cycles/1-a/stories/5-o.md | O
build .craft/cycles/1-a/stories/2-k.md | K
build .craft/cycles/1-a/stories/3-l.md | L
build .craft/cycles/1-a/stories/13-m.md | M
build .craft/cycles/1-a/stories/zeta.md | Z
not ready .craft/cycles/1-a/stories/4-n.md | N | needs its chunks planned" "$(run "$P")"
echo ""

# event <proj> <story file> <timestamp>: the story's last event, as append-event.sh writes it
event() {
  local log
  log="$(dirname "$(dirname "$2")")/.events/$(basename "$2" .md).jsonl"
  mkdir -p "$(dirname "$log")"
  printf '{"timestamp":"%s","type":"chunk_completed","story":"%s"}\n' "$3" "$(basename "$2" .md)" >> "$log"
}
# gate_for <proj> <session> <story file>: that session's write gate names the story
# gate_for <project> <session id> <story>: that session opens the story's gate.
# Opening records the nearest claude process as its owner, which depends on
# where the tests run, so the record is removed: a holder with no record is one
# Craft cannot confirm. owner_for sets a record when a test needs one.
gate_for() {
  (cd "$1" && CLAUDE_CODE_SESSION_ID="$2" bash "$PLUGIN_ROOT/hooks/scripts/write-gate.sh" open story "$3" >/dev/null)
  rm -rf "$1/.craft/.session/$2"
}
owner_for() { # <project> <session id> <pid>
  mkdir -p "$1/.craft/.session/$2"
  printf '%s\n' "$3" > "$1/.craft/.session/$2/owner.pid"
}

begin_test "resume lines in a cycle go by each story's last event, newest first; stories with no log follow by number"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
S="$P/.craft/cycles/1-a/stories"
mkstory "$S/1-p.md" active 2 '"P"'
mkstory "$S/2-q.md" active 2 '"Q"'
mkstory "$S/3-r.md" active 2 '"R"'
mkstory "$S/4-s.md" active 2 '"S"'
event "$P" "$S/1-p.md" "2026-12-14T10:00:00Z"
event "$P" "$S/2-q.md" "2026-12-14T08:00:00Z"
event "$P" "$S/2-q.md" "2026-12-14T11:00:00Z"
event "$P" "$S/4-s.md" "2026-12-14T09:00:00Z"
assert_eq "order" "active cycle: 1-a | Alpha
resume .craft/cycles/1-a/stories/2-q.md | Q
resume .craft/cycles/1-a/stories/1-p.md | P
resume .craft/cycles/1-a/stories/4-s.md | S
resume .craft/cycles/1-a/stories/3-r.md | R" "$(run "$P")"
echo ""

begin_test "another terminal's story: its Claude process number when confirmed running, the mark alone when not confirmed, a plain resume when its terminal is gone"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
S="$P/.craft/cycles/1-a/stories"
mkstory "$S/1-running.md" active 2 '"Running"'
mkstory "$S/2-unconfirmed.md" active 2 '"Unconfirmed"'
mkstory "$S/3-gone.md" active 2 '"Gone"'
mkstory "$S/4-free.md" active 2 '"Free"'
( exec -a claude-max sleep 60 ) & LIVE=$!
for _i in 1 2 3 4 5 6 7 8 9 10; do case "$(ps -o command= -p "$LIVE" 2>/dev/null)" in claude-max*) break ;; esac; sleep 0.1; done
sleep 0 & DEAD=$!; wait "$DEAD" 2>/dev/null || true
gate_for "$P" sessRun "$S/1-running.md"; owner_for "$P" sessRun "$LIVE"
gate_for "$P" sessUnk "$S/2-unconfirmed.md"
gate_for "$P" sessGone "$S/3-gone.md"; owner_for "$P" sessGone "$DEAD"
assert_eq "lines" "active cycle: 1-a | Alpha
resume .craft/cycles/1-a/stories/3-gone.md | Gone
resume .craft/cycles/1-a/stories/4-free.md | Free
resume .craft/cycles/1-a/stories/1-running.md | Running | being built in another terminal | Claude process $LIVE
resume .craft/cycles/1-a/stories/2-unconfirmed.md | Unconfirmed | being built in another terminal" "$(run "$P")"
kill "$LIVE" 2>/dev/null || true; wait "$LIVE" 2>/dev/null || true
echo ""

begin_test "this session's own stopped build comes first; another terminal's comes last and says so; build lines keep their order"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
S="$P/.craft/cycles/1-a/stories"
mkstory "$S/1-other.md" active 2 '"Other"'
mkstory "$S/2-free.md" active 2 '"Free"'
mkstory "$S/3-mine.md" active 2 '"Mine"'
mkstory "$S/4-ready.md" ready 2 '"Ready"'
gate_for "$P" craft-test-session "$S/3-mine.md"
gate_for "$P" sessOther "$S/1-other.md"
assert_eq "this session" "active cycle: 1-a | Alpha
resume .craft/cycles/1-a/stories/3-mine.md | Mine | this terminal's story
resume .craft/cycles/1-a/stories/2-free.md | Free
resume .craft/cycles/1-a/stories/1-other.md | Other | being built in another terminal
build .craft/cycles/1-a/stories/4-ready.md | Ready" "$(run "$P")"
assert_eq "a run with no session id answers free for every story, and marks none" "active cycle: 1-a | Alpha
resume .craft/cycles/1-a/stories/1-other.md | Other
resume .craft/cycles/1-a/stories/2-free.md | Free
resume .craft/cycles/1-a/stories/3-mine.md | Mine
build .craft/cycles/1-a/stories/4-ready.md | Ready" "$(cd "$P" && env -u CLAUDE_CODE_SESSION_ID bash "$READY" 2>/dev/null)"
check_exit "with gates" "$P"
echo ""

begin_test "an empty active cycle and another open cycle's ready story: the build line is outside the active cycle, so /craft does not hand it off"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkcycle "$P" 2-b "Beta" planning
mkstory "$P/.craft/cycles/2-b/stories/1-b1.md" ready 1 '"B1"'
OUT=$(run "$P")
assert_eq "output" "active cycle: 1-a | Alpha
build .craft/cycles/2-b/stories/1-b1.md | B1" "$OUT"
assert_eq "no resume or build line is in the active cycle" "0" "$(printf '%s\n' "$OUT" | grep -cE '^(resume|build) \.craft/cycles/1-a/' || true)"
echo ""

begin_test "this session's own stopped story in a cycle that is no longer active comes first and says it is this terminal's"
P=$(mkproj "2-d"); mkcycle "$P" 1-c "C" ready; mkcycle "$P" 2-d "D" active
mkstory "$P/.craft/cycles/1-c/stories/1-a.md" active 2 '"A"'
mkstory "$P/.craft/cycles/2-d/stories/1-e.md" ready 2 '"E"'
gate_for "$P" craft-test-session "$P/.craft/cycles/1-c/stories/1-a.md"
assert_eq "output" "active cycle: 2-d | D
resume .craft/cycles/1-c/stories/1-a.md | A | this terminal's story
build .craft/cycles/2-d/stories/1-e.md | E" "$(run "$P")"
echo ""

begin_test "no cycle whose cycle.yaml says active prints active cycle: none, whatever ACTIVE_CYCLE names"
P=$(mkproj "")
assert_eq "none" "active cycle: none" "$(run "$P" | sed -n 1p)"
P=$(mkproj "9-gone")
assert_eq "an old value naming a missing folder" "active cycle: none" "$(run "$P" | sed -n 1p)"
echo ""

begin_test "an active cycle with no title prints the folder name; a folder with no cycle.yaml is not active, and its stories still print"
P=$(mkproj "1-a")
mkdir -p "$P/.craft/cycles/1-a/stories" "$P/.craft/cycles/2-b/stories" "$P/.craft/cycles/3-c/stories"
printf 'status: active\n' > "$P/.craft/cycles/3-c/cycle.yaml"
mkstory "$P/.craft/cycles/2-b/stories/1-q.md" ready 1 '"Q"'
assert_eq "output" "active cycle: 3-c | 3-c
build .craft/cycles/2-b/stories/1-q.md | Q" "$(run "$P")"
echo ""

begin_test "outside any project prints only readiness: no Craft project found, and exits 0"
OUT_DIR=$(mktemp -d); TMPS+=("$OUT_DIR")
assert_eq "output" "readiness: no Craft project found" "$(cd "$OUT_DIR" && bash "$READY" 2>/dev/null)"
check_exit "outside" "$OUT_DIR"
echo ""

begin_test "25 unplanned backlog stories print 20 not-ready lines and not ready: 5 more outside the active cycles"
P=$(mkproj "")
for i in $(seq 1 25); do mkstory "$P/.craft/backlog/s$(printf '%02d' "$i").md" backlog 0 "\"S$i\""; done
OUT=$(run "$P")
assert_eq "not ready line count" "20" "$(printf '%s\n' "$OUT" | grep -c '^not ready \.craft')"
assert_eq "last line" "not ready: 5 more outside the active cycles" "$(printf '%s\n' "$OUT" | tail -1)"
echo ""

begin_test "backlog build lines sort after the cycles' build lines and before not ready, capped at 20 with their own more line"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-k.md" ready 1 '"K"'
mkstory "$P/.craft/cycles/1-a/stories/2-n.md" planning 1 '"N"'
for i in $(seq 1 22); do mkstory "$P/.craft/backlog/p$(printf '%02d' "$i").md" ready 2 "\"P$i\""; done
for i in $(seq 1 22); do mkstory "$P/.craft/backlog/u$(printf '%02d' "$i").md" backlog 0 "\"U$i\""; done
OUT=$(run "$P")
assert_eq "build first" "build .craft/cycles/1-a/stories/1-k.md | K" "$(printf '%s\n' "$OUT" | sed -n 2p)"
assert_eq "then 20 backlog build lines" "20" "$(printf '%s\n' "$OUT" | sed -n '3,22p' | grep -c '^build \.craft/backlog/')"
assert_eq "then the backlog count" "build: 2 more in the backlog" "$(printf '%s\n' "$OUT" | sed -n 23p)"
assert_eq "then not ready" "not ready .craft/cycles/1-a/stories/2-n.md | N | needs its chunks planned" "$(printf '%s\n' "$OUT" | sed -n 24p)"
assert_eq "the not-ready cap keeps its own line" "not ready: 2 more outside the active cycles" "$(printf '%s\n' "$OUT" | tail -1)"
echo ""

begin_test "backlog build lines come newest first by updated:, else created:, with their date; an undated one last"
P=$(mkproj "")
printf -- '---\ntitle: "Old"\nstatus: ready\nchunks_total: 1\nupdated: 2026-04-13\n---\n' > "$P/.craft/backlog/a-old.md"
printf -- '---\ntitle: "New"\nstatus: ready\nchunks_total: 1\nupdated: 2026-12-15\n---\n' > "$P/.craft/backlog/b-new.md"
printf -- '---\ntitle: "Made"\nstatus: ready\nchunks_total: 1\ncreated: 2025-06-01\n---\n' > "$P/.craft/backlog/c-made.md"
printf -- '---\ntitle: "None"\nstatus: ready\nchunks_total: 1\n---\n' > "$P/.craft/backlog/0-none.md"
assert_eq "the lines" "active cycle: none
build .craft/backlog/b-new.md | New | yesterday
build .craft/backlog/a-old.md | Old | Apr 13
build .craft/backlog/c-made.md | Made | Jun 1, 2025
build .craft/backlog/0-none.md | None | " "$(cd "$P" && CRAFT_TODAY=2026-12-16 bash "$READY" 2>/dev/null)"
echo ""

begin_test "active-cycle not-ready lines are never cut"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
for i in $(seq 1 25); do mkstory "$P/.craft/cycles/1-a/stories/$i-s.md" planning 2 "\"S$i\""; done
OUT=$(run "$P")
assert_eq "all 25 shown" "25" "$(printf '%s\n' "$OUT" | grep -c '^not ready \.craft')"
assert_eq "no more line" "0" "$(printf '%s\n' "$OUT" | grep -c '^not ready: ')"
echo ""

begin_test "past the cap, the active cycle comes first, then the newest open cycle; the oldest and the backlog are cut"
P=$(mkproj "2-b")
mkcycle "$P" 2-b "Beta" active
mkcycle "$P" 1-a "Alpha" planning
mkcycle "$P" 10-j "Juliet" planning
mkcycle "$P" 3-c "Gamma" planning
mkcycle "$P" notes "Notes" planning
mkstory "$P/.craft/cycles/2-b/stories/1-b.md" planning 1 '"B"'
for i in $(seq 1 12); do mkstory "$P/.craft/cycles/10-j/stories/$i-j.md" planning 1 "\"J$i\""; done
for i in $(seq 1 6); do mkstory "$P/.craft/cycles/3-c/stories/$i-c.md" planning 1 "\"C$i\""; done
mkstory "$P/.craft/cycles/notes/stories/1-n.md" planning 1 '"N"'
for i in $(seq 1 4); do mkstory "$P/.craft/cycles/1-a/stories/$i-a.md" planning 1 "\"A$i\""; done
mkstory "$P/.craft/backlog/x.md" planning 1 '"X"'
OUT=$(run "$P")
assert_eq "the cycles in order" "2-b
10-j
3-c
1-a" "$(printf '%s\n' "$OUT" | sed -n 's|^not ready \.craft/cycles/\([^/]*\)/.*|\1|p' | uniq)"
assert_eq "two of Alpha's four are shown" "2" "$(printf '%s\n' "$OUT" | grep -c '^not ready \.craft/cycles/1-a/')"
assert_eq "the rest are counted" "not ready: 4 more outside the active cycles" "$(printf '%s\n' "$OUT" | tail -1)"
echo ""

begin_test "a project with no waiting story ends with nothing waiting"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
assert_eq "last line" "nothing waiting" "$(run "$P" | tail -1)"
echo ""

begin_test "a story file name holding a newline prints ? on one line with needs its file renamed"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
BAD="$P/.craft/cycles/1-a/stories/$(printf '1-a\nbuild injected')x.md"
mkstory "$BAD" ready 2 '"Bad"'
OUT=$(run "$P")
assert_eq "line count" "2" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
assert_eq "line" "not ready .craft/cycles/1-a/stories/1-a?build injectedx.md | Bad | needs its file renamed" "$(printf '%s\n' "$OUT" | sed -n 2p)"
echo ""

begin_test "title: 'It''s here' prints It's here; a missing title prints the file name"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-a.md" ready 1 "'It''s here'"
mkstory "$P/.craft/cycles/1-a/stories/2-b.md" ready 1 ""
assert_eq "lines" "build .craft/cycles/1-a/stories/1-a.md | It's here
build .craft/cycles/1-a/stories/2-b.md | 2-b" "$(run "$P" | tail -2)"
echo ""

begin_test "an unreadable story file is skipped and the script exits 0"
if [ "$(id -u)" = "0" ]; then
  echo "  SKIP: running as root"
else
  P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
  mkstory "$P/.craft/cycles/1-a/stories/1-a.md" ready 1 '"A"'
  mkstory "$P/.craft/cycles/1-a/stories/2-b.md" ready 1 '"B"'
  chmod 000 "$P/.craft/cycles/1-a/stories/1-a.md"
  assert_eq "readable one prints" "active cycle: 1-a | Alpha
build .craft/cycles/1-a/stories/2-b.md | B" "$(run "$P")"
  check_exit "unreadable" "$P"
  chmod 644 "$P/.craft/cycles/1-a/stories/1-a.md"
fi
echo ""

begin_test "run from a subfolder with CRAFT_PROJECT_ROOT unset, it finds the project"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-a.md" ready 1 '"A"'
mkdir -p "$P/src/deep"
assert_eq "found" "active cycle: 1-a | Alpha
build .craft/cycles/1-a/stories/1-a.md | A" "$(cd "$P/src/deep" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT bash "$READY" 2>/dev/null)"
echo ""

begin_test "an inherited PROJECT_ROOT is ignored"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
OTHER=$(mkproj "9-z")
assert_eq "own project" "active cycle: 1-a | Alpha" "$(cd "$P" && PROJECT_ROOT="$OTHER/" bash "$READY" 2>/dev/null | head -1)"
echo ""

begin_test "a run writes nothing"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-a.md" ready 1 '"A"'
mkstory "$P/.craft/backlog/b.md" backlog 0 '"B"'
before=$(cd "$P" && find . -type f -exec shasum {} + | sort; find . | sort)
run "$P" >/dev/null
after=$(cd "$P" && find . -type f -exec shasum {} + | sort; find . | sort)
assert_eq "files and checksums identical" "$before" "$after"
echo ""

begin_test "every case exits 0 with nothing on stderr"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-a.md" ready 1 '"A"'
check_exit "project" "$P"
P=$(mkproj "9-gone"); check_exit "missing cycle folder" "$P"
echo ""

begin_test "runs with no python3 on PATH"
BIN=$(mktemp -d); TMPS+=("$BIN")
for t in bash sh awk sed grep sort tr cat dirname basename head tail cut wc ls date git mkdir rm env uname readlink pwd cd; do
  tp=$(command -v "$t" 2>/dev/null || true)
  [ -n "$tp" ] && [ -x "$tp" ] && ln -sf "$tp" "$BIN/$t"
done
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-a.md" ready 1 '"A"'
assert_eq "python3 is absent" "no" "$(PATH="$BIN" command -v python3 >/dev/null 2>&1 && echo yes || echo no)"
OUT=$(cd "$P" && PATH="$BIN" "$BIN/bash" "$READY" 2>/dev/null) && CODE=0 || CODE=$?
assert_eq "exit" "0" "$CODE"
assert_eq "output" "active cycle: 1-a | Alpha
build .craft/cycles/1-a/stories/1-a.md | A" "$OUT"
echo ""

# ---- the coordinator's skill file runs the script at load ----
SKILL_MD="$PLUGIN_ROOT/skills/story-implement/SKILL.md"
SKILL_DIR_REAL="$PLUGIN_ROOT/skills/story-implement"
EXPECT_CMD='bash "${CLAUDE_SKILL_DIR}/scripts/story-readiness.sh"'
# The allowed-tools line, from the frontmatter only.
RULES=$(awk 'NR==1 && /^---/ {fm=1; next} fm && /^---/ {exit} fm && /^allowed-tools:/' "$SKILL_MD")
# The load-time line: a line of its own that is exactly !`...`.
LOADLINE=$(grep -E '^!`.*`$' "$SKILL_MD" | head -1 | sed -e 's/^!`//' -e 's/`$//')

begin_test "the allowed-tools list pre-approves the load-time command exactly"
assert_contains_literal "the list holds the load-time call" "\"Bash($(printf '%s' "$LOADLINE" | sed 's/"/\\"/g'))\"" "$RULES"
case "$LOADLINE" in *scripts/story-readiness.sh*) assert_eq "names the script" "yes" "yes";; *) assert_eq "names the script" "yes" "no";; esac
assert_eq "exactly one allowed-tools line" "1" "$(awk 'NR==1 && /^---/ {fm=1; next} fm && /^---/ {exit} fm && /^allowed-tools:/' "$SKILL_MD" | wc -l | tr -d ' ')"
echo ""

begin_test "the two command texts are identical and quoted"
assert_eq "load-time text" "$EXPECT_CMD" "$LOADLINE"
echo ""

begin_test "the load-time line runs: with CLAUDE_SKILL_DIR filled in, it exits 0 and its first line starts active cycle:"
P=$(mkproj "1-a"); mkcycle "$P" 1-a "Alpha" active
mkstory "$P/.craft/cycles/1-a/stories/1-a.md" ready 1 '"A"'
CMD="${LOADLINE//\$\{CLAUDE_SKILL_DIR\}/$SKILL_DIR_REAL}"
OUT=$(cd "$P" && eval "$CMD" 2>/dev/null) && CODE=0 || CODE=$?
assert_eq "exit" "0" "$CODE"
assert_eq "first line" "active cycle:" "$(printf '%s\n' "$OUT" | head -1 | cut -c1-13)"
# A plugin folder with a space must still be one argument.
SP=$(mktemp -d); TMPS+=("$SP"); mkdir -p "$SP/my plugin"
cp -R "$PLUGIN_ROOT/skills" "$SP/my plugin/skills"; cp -R "$PLUGIN_ROOT/hooks" "$SP/my plugin/hooks"
CMD2="${LOADLINE//\$\{CLAUDE_SKILL_DIR\}/$SP/my plugin/skills/story-implement}"
OUT2=$(cd "$P" && eval "$CMD2" 2>/dev/null) && CODE=0 || CODE=$?
assert_eq "space in path: exit" "0" "$CODE"
assert_eq "space in path: first line" "active cycle: 1-a | Alpha" "$(printf '%s\n' "$OUT2" | head -1)"
echo ""

begin_test "the load-time line run outside any project prints readiness: no Craft project found and exits 0"
NP=$(mktemp -d); TMPS+=("$NP")
OUT=$(cd "$NP" && eval "$CMD" 2>/dev/null) && CODE=0 || CODE=$?
assert_eq "exit" "0" "$CODE"
assert_eq "output" "readiness: no Craft project found" "$OUT"
echo ""

begin_test "the coordinator names the script, launches craft:wright, re-invokes itself, and offers cycle-complete and plan-chunks after Next: lines"
SCTXT="$(cat "$SKILL_MD")"
hasn() { if printf '%s\n' "$2" | grep -qF -- "$3"; then assert_eq "$1" "y" "y"; else assert_eq "$1 ($3)" "y" "n"; fi; }
hasn "names the script" "$SCTXT" 'scripts/story-readiness.sh'
hasn "launches craft:wright" "$SCTXT" 'craft:wright'
hasn "later launches invoke craft:story-implement again" "$SCTXT" 'invokes `craft:story-implement` again'
hasn "names craft:craft-cycle-complete" "$SCTXT" 'craft:craft-cycle-complete'
hasn "names craft:plan-chunks" "$SCTXT" 'craft:plan-chunks'
hasn "launches only on resume or build lines" "$SCTXT" '`resume` or `build` line'
hasn "not-ready line wording" "$SCTXT" 'is not ready to build: it [need].'
hasn "already building wording" "$SCTXT" 'is already being built.'
hasn "fallback first Bash call" "$SCTXT" 'ordinary Bash call'
NEXTPOS=$(grep -n 'Next:` lines lead' "$SKILL_MD" | head -1 | cut -d: -f1)
CCPOS=$(grep -n 'craft:craft-cycle-complete' "$SKILL_MD" | head -1 | cut -d: -f1)
assert_eq "Wright's Next: lines come before the cycle next step" "yes" "$([ -n "$NEXTPOS" ] && [ -n "$CCPOS" ] && [ "$NEXTPOS" -lt "$CCPOS" ] && echo yes || echo no)"
echo ""

finish_tests

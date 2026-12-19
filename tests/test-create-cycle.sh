#!/bin/bash
# test-create-cycle.sh — Tests for create-cycle.sh
# Validates cycle creation: directory structure, numbering, yaml content, state file

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"
# Run from a throwaway folder: a script that misreads its arguments and falls back
# to the current folder must never write into the real project.
cd "$(mktemp -d)"
source "$SCRIPT_DIR/fixtures/minimal.sh"

CREATE_CYCLE_SCRIPT="$SCRIPTS_DIR/create-cycle.sh"

# --- Tests ---

echo "=== test-create-cycle.sh ==="
echo ""

# Test 1: Creates directory structure with cycle.yaml + stories/, and no .state
begin_test "Creates directory with cycle.yaml and stories/, and no .state"

TEST_DIR=$(create_minimal_craft)
trap cleanup_test_dir EXIT

set +e
RESULT=$(CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Authentication" "Login flow" "$TEST_DIR" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 0" "0" "$EXIT_CODE"

# Should create 1-auth/ directory
CYCLE_DIR="$TEST_DIR/.craft/cycles/1-auth"
assert_dir_exists "cycle directory created" "$CYCLE_DIR"
assert_file_exists "cycle.yaml exists" "$CYCLE_DIR/cycle.yaml"
assert_file_not_exists "no .state" "$CYCLE_DIR/.state"
assert_dir_exists "stories/ directory exists" "$CYCLE_DIR/stories"

# Output should be the cycle dir path
assert_contains "output is cycle dir" "1-auth" "$RESULT"

cleanup_test_dir
echo ""

# Test 2: Auto-numbering — second cycle gets prefix 2-
begin_test "Auto-numbering — second cycle gets prefix 2-"

TEST_DIR=$(create_minimal_craft)

# Create first cycle
CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Auth" "Login" "$TEST_DIR" >/dev/null 2>&1

# Create second cycle
set +e
RESULT=$(CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "dashboard" "Dashboard" "UI" "$TEST_DIR" 2>/dev/null)
set -e

assert_dir_exists "cycle 1-auth exists" "$TEST_DIR/.craft/cycles/1-auth"
assert_dir_exists "cycle 2-dashboard exists" "$TEST_DIR/.craft/cycles/2-dashboard"

cleanup_test_dir
echo ""

# create_in <dir> <slug>: create-cycle for an explicit project, from a throwaway
# folder; sets OUT and RC
create_in() {
  RC=0
  OUT=$(env -u CRAFT_PROJECT_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "$2" "T" "" "$1" 2>&1) || RC=$?
}
# lock_files <dir>: the cycle lock and its scratch files, one per line
lock_files() { ls -a "$1/.craft" | grep '^\.cycle-lock' || true; }

begin_test "a deleted cycle's number is never given again"
TEST_DIR=$(create_minimal_craft)
for s in a b c d e; do create_in "$TEST_DIR" "$s"; done
rm -rf "$TEST_DIR/.craft/cycles/3-c"
create_in "$TEST_DIR" after
assert_eq "exit 0" "0" "$RC"
assert_dir_exists "one above the highest" "$TEST_DIR/.craft/cycles/6-after"
assert_eq "no other cycle numbered 5" "5-e" "$(ls "$TEST_DIR/.craft/cycles" | grep '^5-')"
cleanup_test_dir
echo ""

begin_test "numbers are compared as numbers: after 9 and 10 the next is 11"
TEST_DIR=$(create_minimal_craft)
mkdir -p "$TEST_DIR/.craft/cycles/9-a" "$TEST_DIR/.craft/cycles/10-b" "$TEST_DIR/.craft/cycles/notes"
create_in "$TEST_DIR" next
assert_dir_exists "11" "$TEST_DIR/.craft/cycles/11-next"
cleanup_test_dir
echo ""

begin_test "a live holder of the cycle lock: the call waits, then refuses with nothing made"
TEST_DIR=$(create_minimal_craft)
sleep 30 &
HOLDER=$!
echo "$HOLDER" > "$TEST_DIR/.craft/.cycle-lock"
create_in "$TEST_DIR" held
kill "$HOLDER" 2>/dev/null; wait "$HOLDER" 2>/dev/null || true
assert_eq "exit 1" "1" "$RC"
assert_contains "says another terminal is creating one" "^Error: another terminal is creating a cycle in this project right now; nothing was made" "$OUT"
assert_dir_not_exists "nothing made" "$TEST_DIR/.craft/cycles/1-held"
assert_eq "the holder's lock is left alone" "$HOLDER" "$(cat "$TEST_DIR/.craft/.cycle-lock")"
cleanup_test_dir
echo ""

begin_test "a cycle lock left by a crash is taken over and removed"
TEST_DIR=$(create_minimal_craft)
sh -c 'exit 0' & DEAD=$!; wait "$DEAD" 2>/dev/null || true
echo "$DEAD" > "$TEST_DIR/.craft/.cycle-lock"
create_in "$TEST_DIR" after-crash
assert_eq "exit 0" "0" "$RC"
assert_dir_exists "the cycle is made" "$TEST_DIR/.craft/cycles/1-after-crash"
assert_eq "no lock left" "" "$(lock_files "$TEST_DIR")"
cleanup_test_dir
echo ""

begin_test "two calls at once never share a number"
TEST_DIR=$(create_minimal_craft)
for r in 1 2 3 4 5; do
  env -u CRAFT_PROJECT_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "a$r" "A" "" "$TEST_DIR" >/dev/null 2>&1 &
  env -u CRAFT_PROJECT_ROOT CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "b$r" "B" "" "$TEST_DIR" >/dev/null 2>&1 &
  wait
done
assert_eq "ten cycles" "10" "$(ls "$TEST_DIR/.craft/cycles" | wc -l | tr -d ' ')"
assert_eq "no number used twice" "" "$(ls "$TEST_DIR/.craft/cycles" | cut -d- -f1 | sort -n | uniq -d)"
assert_eq "numbered 1 to 10" "1 2 3 4 5 6 7 8 9 10" "$(ls "$TEST_DIR/.craft/cycles" | cut -d- -f1 | sort -n | tr '\n' ' ' | sed 's/ $//')"
assert_eq "no lock left" "" "$(lock_files "$TEST_DIR")"
cleanup_test_dir
echo ""

# Test 3: cycle.yaml content — title, status, created
begin_test "cycle.yaml has correct content"

TEST_DIR=$(create_minimal_craft)

CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Authentication Flow" "Login and signup" "$TEST_DIR" >/dev/null 2>&1

CYCLE_YAML="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"
assert_file_exists "cycle.yaml exists" "$CYCLE_YAML"

# Check key fields
assert_file_contains "has title" "title:" "$CYCLE_YAML"
assert_file_contains "has status: planning" "status: planning" "$CYCLE_YAML"
assert_file_contains "has created date" "created:" "$CYCLE_YAML"

cleanup_test_dir
echo ""

# Test 4: the cycle's status is its cycle.yaml's alone
begin_test "a new cycle's cycle.yaml says planning, and nothing else records its status"

TEST_DIR=$(create_minimal_craft)

CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Auth" "Login" "$TEST_DIR" >/dev/null 2>&1

assert_eq "cycle.yaml says planning" "status: planning" "$(grep '^status:' "$TEST_DIR/.craft/cycles/1-auth/cycle.yaml")"
assert_eq "the folder holds cycle.yaml and stories/ only" "cycle.yaml stories" "$(ls -A "$TEST_DIR/.craft/cycles/1-auth" | tr '\n' ' ' | sed 's/ $//')"

cleanup_test_dir
echo ""

# Test 5: No .craft/ directory — exits 1
begin_test "No .craft/ — exits 1"

TEST_DIR=$(mktemp -d)

set +e
RESULT=$(CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Auth" "Login" "$TEST_DIR" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 without .craft/" "1" "$EXIT_CODE"

rm -rf "$TEST_DIR"
echo ""

# Test 6: No cycle name — exits 1
begin_test "No cycle name — exits 1"

TEST_DIR=$(create_minimal_craft)

set +e
RESULT=$(CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" 2>/dev/null)
EXIT_CODE=$?
set -e

assert_eq "exits 1 with no name" "1" "$EXIT_CODE"

cleanup_test_dir
echo ""

# A cycle makes no learnings file: nothing writes entries to it any more, and an
# empty one would ride in the next story's commit. One a project already has stays.
begin_test "a new cycle makes no learnings file, and one already there is left as it was"

TEST_DIR=$(create_minimal_craft)

CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Auth" "Login" "$TEST_DIR" >/dev/null 2>&1

assert_file_not_exists "no .learnings.yaml made" "$TEST_DIR/.craft/.learnings.yaml"

printf 'conventions:\n  - id: c1\n    status: pending\n' > "$TEST_DIR/.craft/.learnings.yaml"
BEFORE=$(cat "$TEST_DIR/.craft/.learnings.yaml")
CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "dash" "Dash" "UI" "$TEST_DIR" >/dev/null 2>&1
assert_eq "an existing file is left byte for byte" "$BEFORE" "$(cat "$TEST_DIR/.craft/.learnings.yaml")"

cleanup_test_dir
echo ""

# Test 8: Title includes cycle number prefix
begin_test "Title includes cycle number prefix (Cycle NN: Title)"

TEST_DIR=$(create_minimal_craft)

CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Authentication Flow" "Login" "$TEST_DIR" >/dev/null 2>&1

CYCLE_YAML="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"
TITLE_LINE=$(grep "^title:" "$CYCLE_YAML")

if echo "$TITLE_LINE" | grep -q "Cycle 01:"; then
  echo "  PASS: title has cycle number prefix"
  PASS=$((PASS + 1))
else
  echo "  FAIL: title missing cycle number prefix"
  echo "    expected: Cycle 01: Authentication Flow"
  echo "    actual:   $TITLE_LINE"
  FAIL=$((FAIL + 1))
fi

cleanup_test_dir
echo ""

# Test 9: Title is quoted in YAML (colon-safe)
begin_test "Title is quoted in YAML (colon in 'Cycle NN:' requires quotes)"

TEST_DIR=$(create_minimal_craft)

CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Auth" "Login" "$TEST_DIR" >/dev/null 2>&1

CYCLE_YAML="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"
TITLE_LINE=$(grep "^title:" "$CYCLE_YAML")

if echo "$TITLE_LINE" | grep -qE "^title: '.*'\$"; then
  echo "  PASS: title is quoted"
  PASS=$((PASS + 1))
else
  echo "  FAIL: title is NOT single-quoted - colon will break YAML parsing"
  echo "    actual: $TITLE_LINE"
  FAIL=$((FAIL + 1))
fi

cleanup_test_dir
echo ""

# Test 10: Goals array has no null/empty entries
begin_test "Goals array has no null/empty entries"

TEST_DIR=$(create_minimal_craft)

CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Auth" "Login" "$TEST_DIR" >/dev/null 2>&1

CYCLE_YAML="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"

# Check for bare "- " lines (empty list entries that parse as null)
EMPTY_ENTRIES=$(grep -n "^  - $" "$CYCLE_YAML" 2>/dev/null || true)
if [ -z "$EMPTY_ENTRIES" ]; then
  echo "  PASS: no empty list entries"
  PASS=$((PASS + 1))
else
  echo "  FAIL: found empty list entries (parse as null, break Zod validation)"
  echo "    lines: $EMPTY_ENTRIES"
  FAIL=$((FAIL + 1))
fi

cleanup_test_dir
echo ""

# Test 11: Auto-numbering carries into title
begin_test "Second cycle title has Cycle 02 prefix"

TEST_DIR=$(create_minimal_craft)

CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "auth" "Auth" "Login" "$TEST_DIR" >/dev/null 2>&1
CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "dashboard" "Dashboard" "UI" "$TEST_DIR" >/dev/null 2>&1

CYCLE_YAML="$TEST_DIR/.craft/cycles/2-dashboard/cycle.yaml"
TITLE_LINE=$(grep "^title:" "$CYCLE_YAML")

if echo "$TITLE_LINE" | grep -q "Cycle 02:"; then
  echo "  PASS: second cycle title has Cycle 02 prefix"
  PASS=$((PASS + 1))
else
  echo "  FAIL: second cycle title has wrong prefix"
  echo "    expected: Cycle 02: Dashboard"
  echo "    actual:   $TITLE_LINE"
  FAIL=$((FAIL + 1))
fi

cleanup_test_dir
echo ""

# --- Tracker source (args 6-9) ---

TRACKER_TS="2026-10-31T23:40:12.000Z"
FIXTURE="$SCRIPT_DIR/fixtures/cycle-yaml-freeform.expected"

# run_create <args...> sets TC_EXIT, TC_OUT against a fresh TEST_DIR
run_create() {
  set +e
  TC_OUT=$(CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" "$@" 2>&1)
  TC_EXIT=$?
  set -e
}

begin_test "No tracker args = byte-identical cycle.yaml"
TEST_DIR=$(create_minimal_craft)
sed "s/{{DATE}}/$(date +%Y-%m-%d)/g" "$FIXTURE" > "$TEST_DIR/expected.yaml"
run_create auth "Authentication" "Login flow" "$TEST_DIR" >/dev/null
cmp -s "$TEST_DIR/expected.yaml" "$TEST_DIR/.craft/cycles/1-auth/cycle.yaml" && R=same || R=differs
assert_eq "5 args matches fixture" "same" "$R"
rm -rf "$TEST_DIR/.craft/cycles/1-auth"
run_create auth "Authentication" "Login flow" "$TEST_DIR" "" "" "" "" "" >/dev/null
cmp -s "$TEST_DIR/expected.yaml" "$TEST_DIR/.craft/cycles/1-auth/cycle.yaml" && R=same || R=differs
assert_eq "9 args with empty 6th matches fixture" "same" "$R"
cleanup_test_dir
echo ""

begin_test "Tracker args write four quoted lines after source_concept"
TEST_DIR=$(create_minimal_craft)
run_create auth "Authentication" "Login flow" "$TEST_DIR" "" "DRO-21" "build and open the PR" "Darin O'Neil" "$TRACKER_TS" >/dev/null
Y="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"
assert_eq "exits 0" "0" "$TC_EXIT"
EXPECTED_BLOCK="source_concept: []
source_issue: 'DRO-21'
authorized_stage: 'build and open the PR'
go_author: 'Darin O''Neil'
go_date: '$TRACKER_TS'
"
ACTUAL_BLOCK=$(grep -A4 '^source_concept:' "$Y"; echo x)
assert_eq "lines in order right after source_concept" "${EXPECTED_BLOCK}x" "$ACTUAL_BLOCK"
assert_eq "goals still present" "1" "$(grep -c '^goals:' "$Y")"
cleanup_test_dir
echo ""

begin_test "Plan stage may carry empty author and date"
TEST_DIR=$(create_minimal_craft)
run_create auth "Authentication" "Login flow" "$TEST_DIR" "" "DRO-21" "plan" "" "" >/dev/null
Y="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"
assert_eq "exits 0" "0" "$TC_EXIT"
assert_file_contains "empty author is ''" "go_author: ''" "$Y"
assert_file_contains "empty date is ''" "go_date: ''" "$Y"
cleanup_test_dir
echo ""

begin_test "Issue alone records source_issue only"
TEST_DIR=$(create_minimal_craft)
run_create auth "Authentication" "Login flow" "$TEST_DIR" "" "DRO-21" "" "" "" >/dev/null
Y="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"
assert_eq "exits 0" "0" "$TC_EXIT"
EXPECTED_BLOCK="source_concept: []
source_issue: 'DRO-21'

"
ACTUAL_BLOCK=$(grep -A2 '^source_concept:' "$Y"; echo x)
assert_eq "only source_issue follows source_concept" "${EXPECTED_BLOCK}x" "$ACTUAL_BLOCK"
assert_eq "no stage key" "0" "$(grep -c '^authorized_stage:' "$Y")"
assert_eq "no author key" "0" "$(grep -c '^go_author:' "$Y")"
assert_eq "no date key" "0" "$(grep -c '^go_date:' "$Y")"
cleanup_test_dir
echo ""

begin_test "Lifecycle seds leave the tracker keys alone"
TEST_DIR=$(create_minimal_craft)
run_create auth "Authentication" "Login flow" "$TEST_DIR" "" "DRO-21" "build" "Darin" "$TRACKER_TS" >/dev/null
Y="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"
BEFORE=$(grep -E '^(source_issue|authorized_stage|go_author|go_date):' "$Y")
sed -i.bak "s/^status:.*/status: active/" "$Y" && rm -f "$Y.bak"
sed -i.bak "s/^updated:.*/updated: 2030-01-01/" "$Y" && rm -f "$Y.bak"
AFTER=$(grep -E '^(source_issue|authorized_stage|go_author|go_date):' "$Y")
assert_eq "four lines unchanged" "$BEFORE" "$AFTER"
cleanup_test_dir
echo ""

reject_tracker() {
  local label="$1" issue="$2" stage="$3" author="$4" date="$5"
  begin_test "$label"
  TEST_DIR=$(create_minimal_craft)
  run_create auth "Authentication" "Login flow" "$TEST_DIR" "" "$issue" "$stage" "$author" "$date" >/dev/null
  assert_eq "exits 1" "1" "$TC_EXIT"
  assert_contains "prints an Error line" "Error:" "$TC_OUT"
  assert_eq "no cycle dir created" "0" "$(ls -d "$TEST_DIR"/.craft/cycles/*/ 2>/dev/null | wc -l | tr -d ' ')"
  cleanup_test_dir
  echo ""
}

reject_tracker "Hold rejected, no dir" "DRO-21" "hold" "Darin" "$TRACKER_TS"
reject_tracker "Build without a Go record rejected" "DRO-21" "build" "" ""
reject_tracker "Build without go_date rejected" "DRO-21" "build and open the PR" "Darin" ""
reject_tracker "Unknown stage rejected" "DRO-21" "ship" "Darin" "$TRACKER_TS"
reject_tracker "Stage without issue rejected" "" "plan" "" ""
reject_tracker "Author without issue rejected" "" "" "Darin" ""
reject_tracker "Author without stage rejected, even with an issue" "DRO-21" "" "Darin" ""
reject_tracker "Date without stage rejected, even with an issue" "DRO-21" "" "" "$TRACKER_TS"
reject_tracker "Newline in issue rejected" "DRO-21
x" "plan" "" ""
reject_tracker "Newline in author rejected" "DRO-21" "plan" "Da
rin" ""

# --- Awkward text and the --values path ---

READ_KEY_SH="$SCRIPTS_DIR/read-key.sh"
DASH_ROOT="$SCRIPT_DIR/../plugins/craft/scripts/dashboard"
TAB=$(printf '\t')
BT='`'

py_read_key() {
  python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
import tracker_comments
sys.stdout.write(tracker_comments.read_field(open(sys.argv[2], encoding="utf-8").read(), sys.argv[3]))
' "$SCRIPTS_DIR" "$1" "$2"
}
sh_read_key() {
  /bin/bash -c 'source "$1"; read_field "$2" "$3"' _ "$READ_KEY_SH" "$1" "$2"
}
dash_get() {
  python3 -c '
import sys
sys.path.insert(0, sys.argv[1])
from src import frontmatter
fields = frontmatter.parse_mapping(open(sys.argv[2], encoding="utf-8").read().split("\n"))
sys.stdout.write(fields[sys.argv[3]])
' "$DASH_ROOT" "$1" "$2"
}
# assert_all_readers <label> <yaml> <key> <expected>
assert_all_readers() {
  assert_eq "$1 shell $3" "$4" "$(sh_read_key "$2" "$3")"
  assert_eq "$1 python $3" "$4" "$(py_read_key "$2" "$3")"
  assert_eq "$1 strict $3" "$4" "$(strict_get "$2" "$3")"
  assert_eq "$1 dashboard $3" "$4" "$(dash_get "$2" "$3")"
}

AWKWARD=(
  '"' "'" '\' '#' 'x # y' 'a: b' '[x]' 'null' '42' '2026-11-06'
  '$(touch pwned)' "$BT" '~' "a${TAB}b" "''" '|&/' 'a|b&c\d/e' '%s' '- lead'
)

begin_test "awkward positional title and target survive the template"
TEST_DIR=$(create_minimal_craft)
n=0
for v in "${AWKWARD[@]}"; do
  n=$((n + 1))
  run_create "c$n" "$v" "$v" "$TEST_DIR" >/dev/null
  assert_eq "[$v] exits 0" "0" "$TC_EXIT"
  Y=$(ls -d "$TEST_DIR"/.craft/cycles/${n}-c*/ | head -1)cycle.yaml
  assert_all_readers "[$v]" "$Y" title "Cycle $(printf '%02d' $n): $v"
  assert_all_readers "[$v]" "$Y" target "$v"
  assert_eq "[$v] focus stays TBD" "TBD" "$(sh_read_key "$Y" focus)"
done
run_create nl "line one
line two" "t1
t2" "$TEST_DIR" >/dev/null
Y=$(ls -d "$TEST_DIR"/.craft/cycles/*-nl/ | head -1)cycle.yaml
assert_all_readers "[newline]" "$Y" title "Cycle $(printf '%02d' $((n + 1))): line one line two"
assert_all_readers "[newline]" "$Y" target "t1 t2"
assert_eq "no ticket text was run as a command" "no" "$([ -e pwned ] && echo yes || echo no)"
cleanup_test_dir
echo ""

begin_test "awkward title and target survive the no-template fallback"
TEST_DIR=$(create_minimal_craft)
EMPTY_PLUGIN=$(mktemp -d)
n=0
for v in "${AWKWARD[@]}"; do
  n=$((n + 1))
  set +e
  CLAUDE_PLUGIN_ROOT="$EMPTY_PLUGIN" bash "$CREATE_CYCLE_SCRIPT" "f$n" "$v" "$v" "$TEST_DIR" >/dev/null 2>&1
  TC_EXIT=$?
  set -e
  assert_eq "[$v] exits 0" "0" "$TC_EXIT"
  Y=$(ls -d "$TEST_DIR"/.craft/cycles/${n}-f*/ | head -1)cycle.yaml
  assert_all_readers "[$v]" "$Y" title "Cycle $(printf '%02d' $n): $v"
  assert_all_readers "[$v]" "$Y" target "$v"
done
rm -rf "$EMPTY_PLUGIN"
cleanup_test_dir
echo ""

begin_test "--values sets title and target with the label"
TEST_DIR=$(create_minimal_craft)
n=0
for v in "${AWKWARD[@]}"; do
  n=$((n + 1))
  printf 'title: %s\ntarget: %s\n' "$v" "$v" > "$TEST_DIR/values.txt"
  run_create --values "$TEST_DIR/values.txt" "v$n" "" "" "$TEST_DIR" >/dev/null
  assert_eq "[$v] exits 0" "0" "$TC_EXIT"
  Y=$(ls -d "$TEST_DIR"/.craft/cycles/${n}-v*/ | head -1)cycle.yaml
  want="$v"
  assert_all_readers "[$v]" "$Y" title "Cycle $(printf '%02d' $n): $want"
  assert_all_readers "[$v]" "$Y" target "$want"
done
cleanup_test_dir
echo ""

begin_test "--values with tracker args keeps the tracker lines and a title-only file keeps the default target"
TEST_DIR=$(create_minimal_craft)
printf 'title: Login fails: "Remember me" ignored\n' > "$TEST_DIR/values.txt"
run_create --values "$TEST_DIR/values.txt" auth "" "" "$TEST_DIR" "" "DRO-21" "plan" "" "" >/dev/null
assert_eq "exits 0" "0" "$TC_EXIT"
Y="$TEST_DIR/.craft/cycles/1-auth/cycle.yaml"
assert_all_readers "" "$Y" title 'Cycle 01: Login fails: "Remember me" ignored'
assert_all_readers "" "$Y" target "TBD"
assert_eq "source_issue present" "DRO-21" "$(sh_read_key "$Y" source_issue)"
cleanup_test_dir
echo ""

begin_test "--values with a non-empty positional title or target refuses, nothing created"
TEST_DIR=$(create_minimal_craft)
printf 'title: T\n' > "$TEST_DIR/values.txt"
run_create --values "$TEST_DIR/values.txt" auth "Title" "" "$TEST_DIR" >/dev/null
assert_eq "title: exits 1" "1" "$TC_EXIT"
assert_contains "title: Error line" "Error:" "$TC_OUT"
run_create --values "$TEST_DIR/values.txt" auth "" "Target" "$TEST_DIR" >/dev/null
assert_eq "target: exits 1" "1" "$TC_EXIT"
assert_eq "no cycle dir created" "0" "$(ls -d "$TEST_DIR"/.craft/cycles/*/ 2>/dev/null | wc -l | tr -d ' ')"
cleanup_test_dir
echo ""

begin_test "a bad values file leaves no directory"
TEST_DIR=$(create_minimal_craft)
printf 'target: only a target\n' > "$TEST_DIR/no-title.txt"
printf 'title T without separator\n' > "$TEST_DIR/bad.txt"
run_create --values "$TEST_DIR/no-title.txt" auth "" "" "$TEST_DIR" >/dev/null
assert_eq "no title: exits 1" "1" "$TC_EXIT"
assert_contains "no title: says why" "no title" "$TC_OUT"
run_create --values "$TEST_DIR/bad.txt" auth "" "" "$TEST_DIR" >/dev/null
assert_eq "malformed: exits 1" "1" "$TC_EXIT"
run_create --values "$TEST_DIR/missing.txt" auth "" "" "$TEST_DIR" >/dev/null
assert_eq "missing file: exits 1" "1" "$TC_EXIT"
assert_eq "no cycle dir created" "0" "$(ls -d "$TEST_DIR"/.craft/cycles/*/ 2>/dev/null | wc -l | tr -d ' ')"
cleanup_test_dir
echo ""

begin_test "control characters in a positional title and target become spaces"
TEST_DIR=$(create_minimal_craft)
ESC=$(printf '\033')
BEL=$(printf '\007')
run_create ctl "Bad${ESC}[31mtitle${BEL}" "tgt${ESC}x" "$TEST_DIR" >/dev/null
assert_eq "exits 0" "0" "$TC_EXIT"
Y=$(ls -d "$TEST_DIR"/.craft/cycles/*-ctl/ | head -1)cycle.yaml
assert_all_readers "[control]" "$Y" title "Cycle 01: Bad [31mtitle"
assert_all_readers "[control]" "$Y" target "tgt x"
cleanup_test_dir
echo ""

# A monorepo top that registers projects a and b; sets M
mono_top() {
  M=$(make_tmp)
  git -C "$M" init -q
  mkdir -p "$M/.craft/projects" "$M/a/.craft" "$M/b/.craft"
  printf '# Craft Global State\n' > "$M/.craft/.global-state"
  printf '# Craft Global State\n' > "$M/a/.craft/.global-state"
  printf '# Craft Global State\n' > "$M/b/.craft/.global-state"
  printf -- '---\nname: a\npath: a\n---\n' > "$M/.craft/projects/a.md"
  printf -- '---\nname: b\npath: b\n---\n' > "$M/.craft/projects/b.md"
}
# create_at <dir> <session id> <project arg>: create-cycle from <dir>, as a Bash call
# from that terminal (no CRAFT_PROJECT_ROOT exported); sets OUT, ERR and RC
create_at() {
  RC=0
  OUT=$(cd "$1" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID \
    CLAUDE_CODE_SESSION_ID="$2" CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" mono "Mono" "" "$3" 2>"$M/err") || RC=$?
  ERR=$(cat "$M/err"); rm -f "$M/err"
}

begin_test "at a monorepo top, '.' is this terminal's pick"
mono_top
mkdir -p "$M/.craft/.session/sessP"
printf '%s\n%s\n' "$M/b" "b" > "$M/.craft/.session/sessP/pinned-project"
create_at "$M" sessP .
assert_eq "exit 0" "0" "$RC"
assert_dir_exists "the cycle is in the picked project" "$M/b/.craft/cycles/1-mono"
assert_dir_not_exists "nothing at the top" "$M/.craft/cycles"
assert_dir_not_exists "nothing in the other project" "$M/a/.craft/cycles"
assert_eq "it prints the picked project's cycle folder" "$M/b/.craft/cycles/1-mono" "$OUT"
rm_tmp "$M"
echo ""

begin_test "at a monorepo top with no pick, '.' is refused and nothing is made"
mono_top
create_at "$M" sessNone .
assert_eq "exit 1" "1" "$RC"
assert_contains "the captures' refusal" "^nothing written: .* is a monorepo's top level, and a cycle filed here" "$ERR"
assert_dir_not_exists "nothing at the top" "$M/.craft/cycles"
assert_dir_not_exists "nothing in a" "$M/a/.craft/cycles"
assert_dir_not_exists "nothing in b" "$M/b/.craft/cycles"
rm_tmp "$M"
echo ""

begin_test "with a pick, a named project is used as given; the top named outright is used, pick or not"
mono_top
mkdir -p "$M/.craft/.session/sessP"
printf '%s\n%s\n' "$M/b" "b" > "$M/.craft/.session/sessP/pinned-project"
create_at "$M" sessP "$M/a"
assert_eq "exit 0" "0" "$RC"
assert_dir_exists "the named project" "$M/a/.craft/cycles/1-mono"
assert_dir_not_exists "not the pick" "$M/b/.craft/cycles"
create_at "$M" sessNone "$M"
assert_eq "the top, named outright: exit 0" "0" "$RC"
assert_dir_exists "the top, named outright, gets it" "$M/.craft/cycles/1-mono"
rm_tmp "$M"
echo ""

begin_test "at a monorepo top with no pick, a named sub-project is refused and nothing is made"
mono_top
create_at "$M" sessNone "$M/a"
assert_eq "named absolute: exit 1" "1" "$RC"
assert_contains "says why, naming it" "^nothing written: .* is a monorepo's top level, and this terminal has no project picked, so it changes nothing in a\. Projects found: a, b\. Pick one with /craft:project\.$" "$ERR"
assert_not_contains "no way round offered" "CRAFT_PROJECT_ROOT" "$ERR"
create_at "$M" sessNone b
assert_eq "named relative: exit 1" "1" "$RC"
assert_contains "names it" "changes nothing in b\." "$ERR"
assert_dir_not_exists "nothing in a" "$M/a/.craft/cycles"
assert_dir_not_exists "nothing in b" "$M/b/.craft/cycles"
assert_dir_not_exists "nothing at the top" "$M/.craft/cycles"
rm_tmp "$M"
echo ""

begin_test "from inside a sub-project, or with CRAFT_PROJECT_ROOT given, a named project is used as given"
mono_top
create_at "$M/a" sessNone "$M/b"
assert_eq "from inside a: exit 0" "0" "$RC"
assert_dir_exists "the named project" "$M/b/.craft/cycles/1-mono"
RC=0
OUT=$(cd "$M" && env -u PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID CRAFT_PROJECT_ROOT="$M/a" \
  CLAUDE_CODE_SESSION_ID=sessNone CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash "$CREATE_CYCLE_SCRIPT" mono "Mono" "" "$M/a" 2>&1) || RC=$?
assert_eq "CRAFT_PROJECT_ROOT given: exit 0" "0" "$RC"
assert_dir_exists "the given project" "$M/a/.craft/cycles/1-mono"
rm_tmp "$M"
echo ""

# cycle-design Step 1's block, run as the prompt writes it (from its
# create-cycle.sh call to the line that prints the result), placeholders filled.
# run_step1 <dir> <session id>: sets OUT (stdout and stderr together) and RC
STEP1=$(awk '/create-cycle\.sh --values - /,/^printf .%s\\n. "\$cycle_dir"$/' "$PLUGIN_ROOT/commands/craft-cycle-design.md" \
  | sed -e 's/VALUES_\[random\]/VALUES_t4Kq9Wz2Lm7c/g' -e 's/\[cycle-slug\]/step1/' -e 's/"\[[a-z-]*\]"/""/g' \
        -e 's/^title: \[cycle name\]/title: Step One/' -e 's/^target: \[goal\]/target: A goal/')
run_step1() {
  RC=0
  OUT=$(cd "$1" && env -u CRAFT_PROJECT_ROOT -u PROJECT_ROOT -u CRAFT_MULTI_PROJECT -u CRAFT_SESSION_ID \
    CLAUDE_CODE_SESSION_ID="$2" CLAUDE_PLUGIN_ROOT="$PLUGIN_ROOT" bash -c "$STEP1" 2>&1) || RC=$?
}

begin_test "cycle-design Step 1's block: a refusal records nothing and prints no planning-cycle line"
assert_contains "the block was found in the prompt" "planning-cycle.sh\" set" "$STEP1"
mono_top
run_step1 "$M" sessNone
assert_contains "the monorepo-top refusal shows" "nothing written: " "$OUT"
assert_not_contains "no planning-cycle line" "planning-cycle:" "$OUT"
assert_eq "no record anywhere" "" "$(find "$M" -name planning-cycle -path '*/.session/*')"
assert_dir_not_exists "no cycle" "$M/.craft/cycles"
rm_tmp "$M"
D=$(make_tmp)
run_step1 "$D" sessNone
assert_contains "with no project at all, the script's Error line shows" "Error: .craft directory not found" "$OUT"
assert_not_contains "and no planning-cycle line" "planning-cycle:" "$OUT"
assert_dir_not_exists "nothing made" "$D/.craft"
rm_tmp "$D"
echo ""

begin_test "cycle-design Step 1's block: success records the cycle this terminal is designing"
P=$(make_tmp)
mkdir -p "$P/.craft"; printf '# Craft Global State\n' > "$P/.craft/.global-state"
run_step1 "$P" sessOK
assert_eq "exit 0" "0" "$RC"
assert_eq "it prints the new cycle's folder" "$P/.craft/cycles/1-step1" "$OUT"
assert_eq "the record names it" "1-step1" "$(cat "$P/.craft/.session/sessOK/planning-cycle" 2>/dev/null)"
rm_tmp "$P"
mono_top
mkdir -p "$M/.craft/.session/sessP"
printf '%s\n%s\n' "$M/b" "b" > "$M/.craft/.session/sessP/pinned-project"
run_step1 "$M" sessP
assert_eq "at a monorepo top after a pick: the picked project's cycle" "$M/b/.craft/cycles/1-step1" "$OUT"
assert_eq "and the record sits in that project" "1-step1" "$(cat "$M/b/.craft/.session/sessP/planning-cycle" 2>/dev/null)"
rm_tmp "$M"
echo ""

# --- Summary ---
finish_tests

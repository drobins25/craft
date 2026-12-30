#!/bin/bash
# test-check-packet.sh - Evals for hooks/scripts/check-packet.sh: the command
# list it works out from a story and a project, what it runs, the page it
# writes, what verify holds a results page to, and its exit statuses.
#
# Every project and story here is invented and built in a temp folder.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

CHECK_PACKET="$SCRIPT_DIR/../plugins/craft/hooks/scripts/check-packet.sh"

# Nearly every call below is read for its exit status, failing ones included.
set +e

ROOT="$(mktemp -d)"
ROOT="$(cd "$ROOT" && pwd -P)"
trap 'rm -rf "$ROOT"' EXIT

# --- Assertions the shared helper does not have ---
ok() { echo "  PASS: $1"; PASS=$((PASS + 1)); }
no() { echo "  FAIL: $1"; [ -n "${2:-}" ] && echo "    $2"; FAIL=$((FAIL + 1)); return 0; }

assert_has_line() { # <desc> <whole line> <haystack>
  if grep -qxF -- "$2" <<< "$3"; then ok "$1"; else no "$1" "no line: '$2' in: $(head -12 <<< "$3")"; fi
}
assert_lacks() { # <desc> <literal needle, any case> <haystack>; an empty haystack fails
  if [ -z "$3" ]; then no "$1" "nothing to look in"
  elif grep -qiF -- "$2" <<< "$3"; then no "$1" "found: '$2'"
  else ok "$1"; fi
}
assert_no_file() { # <desc> <path> <a file that must exist, proving the run happened>
  if [ ! -f "$3" ]; then no "$1" "the run left no $3"
  elif [ -e "$2" ]; then no "$1" "exists: $2"
  else ok "$1"; fi
}

# --- Running the script ---
OUT=""; RC=0
run() { OUT="$("$@" 2>&1)"; RC=$?; }
list() { run bash "$CHECK_PACKET" list "$1" "$2"; }
build() { run bash "$CHECK_PACKET" build "$1" "$2" "$3"; }
commands_of() { grep -E '^[0-9]+\. ' <<< "$1" || true; }
page() { cat "$1/packet.md" 2>/dev/null || true; }
no_paths() { printf '%s\n' "${1//$ROOT/}"; }   # the temp folder's own name is not the script's wording

# --- Fixtures ---
new_project() { # <name> -> path of a git repository with one commit
  local dir="$ROOT/$1"
  mkdir -p "$dir"
  (
    cd "$dir" && git init -q . && git config user.email tester@example.invalid \
      && git config user.name Tester && git config commit.gpgsign false \
      && echo seed > README.md && git add README.md && git commit -q -m seed
  ) > /dev/null 2>&1
  echo "$dir"
}

old_story() { # <path>: a chunked story with no commands of its own
  cat > "$1" <<'EOF'
---
name: lantern-shelf
title: "Lantern shelf sorting"
status: active
---

# Story: Lantern shelf sorting

## Acceptance
- [ ] Shelves sort by height

## Chunks

### Chunk 1: Sort the shelves

**Goal:** Shelves come back sorted.

**Done When:**
- [ ] Shelves are sorted
EOF
}

gates_file() { mkdir -p "$1/.craft"; cat > "$1/.craft/quality.yaml"; }
package_file() { cat > "$1/package.json"; }

echo "=== test-check-packet.sh ==="
echo ""

# =====================================================================================
begin_test "the story's own commands: several chunks, a repeat, notes, fenced examples"

P="$(new_project plain)"
cat > "$ROOT/plain-story.md" <<'EOF'
---
name: kettle-timer
title: "Kettle timer rings once"
---

# Story: Kettle timer rings once

## Acceptance
- [ ] The timer rings once

## Chunks

An example of the format, which is not part of the plan:

```markdown
### Chunk 9: An example chunk

**Run:**
- `echo from-the-example > example.txt`
```

### Chunk 1: Ring

**Goal:** It rings.

**Run tests the way this project already runs them.** `echo not-a-list > heading.txt`

**Run:**
- `echo one >> ran.txt`
- `echo shared >> shared.txt`

**Done When:**
- [ ] Every command passes
- `echo done-when >> done.txt`

### Chunk 2: Ring once

**Run:**
- `echo two >> ran.txt` (the full pass, last)
- `echo shared >> shared.txt`
* `echo three >> ran.txt` (use `--slow` when the kettle (the big one) is cold)
1. `echo four >> ran.txt`
- `echo five >> ran.txt` (wrapped note that
  runs on to a second line)

**Done When:**
- [ ] Every command passes

### Chunk 3: No commands here

**Goal:** Words only.
EOF

list "$ROOT/plain-story.md" "$P"
assert_eq "list exits 0 when there are commands" "0" "$RC"
assert_eq "commands come in chunk order, a repeat once at its first place, notes dropped" \
"1. echo one >> ran.txt
2. echo shared >> shared.txt
3. echo two >> ran.txt
4. echo three >> ran.txt
5. echo four >> ran.txt
6. echo five >> ran.txt" "$(commands_of "$OUT")"
assert_lacks "a chunk inside a code fence adds no command" "from-the-example" "$OUT"
assert_lacks "a heading that only starts with the word Run adds no command" "not-a-list" "$OUT"
assert_lacks "a line under Done When adds no command" "done-when" "$OUT"
assert_no_file "list runs nothing" "$P/ran.txt" "$P/README.md"
assert_eq "list writes nothing into the project" "" "$(cd "$P" && git status --porcelain)"

build "$ROOT/plain-story.md" "$P" "$ROOT/plain-out"
assert_eq "build exits 0 when every command passes" "0" "$RC"
assert_eq "every command ran once, in order" "one two three four five" "$(tr '\n' ' ' < "$P/ran.txt" 2>/dev/null | sed 's/ $//')"
assert_eq "the repeated command ran once" "1" "$(wc -l < "$P/shared.txt" 2>/dev/null | tr -d ' ')"
assert_contains_literal "the summary says all passed" "commands: 6 run, all passed" "$OUT"
PAGE="$(page "$ROOT/plain-out")"
assert_has_line "the page lists a command as passed" '| 3 | `echo two >> ran.txt` | passed | 0 |' "$(sed -E 's/\| [0-9]+ \|$/| 0 |/' <<< "$PAGE")"
assert_has_line "the page names the story" "Story: Kettle timer rings once" "$PAGE"
assert_has_line "the page numbers the Acceptance item" "1. The timer rings once" "$PAGE"
assert_lacks "a page with no odd lines has no not-run heading" "Not run" "$PAGE"
echo ""

# =====================================================================================
begin_test "lines that are not a plain command are never run and go on the page word for word"

P="$(new_project oddlines)"
cat > "$ROOT/odd-story.md" <<'EOF'
# Story: Odd lines

## Acceptance
- [ ] Nothing odd runs

### Chunk 1: First

**Run:**
- `echo good >> good.txt`
- From the tools folder: `touch words-simple.txt`
- Only when the harbor database (`harbor9`) is up: `touch words-before.txt`
- `touch expectation-after.txt` prints nothing
- touch no-backticks.txt
- `touch first.txt` and then `touch second.txt`
- `touch nested.txt`
  - expect twelve passing

### Chunk 2: Second

**Run:**
Run these from the tools folder:
```bash
touch fenced.txt
```
- `touch trailing-dot.txt`.
- `touch unbalanced.txt` (see step 2) and 3)
EOF

list "$ROOT/odd-story.md" "$P"
assert_eq "only the plain line is a command" "1. echo good >> good.txt" "$(commands_of "$OUT")"
assert_contains_literal "list shows the lines it will not run" "Not run, needs a reader:" "$OUT"

build "$ROOT/odd-story.md" "$P" "$ROOT/odd-out"
assert_eq "build exits 0: the one plain command passed" "0" "$RC"
assert_file_exists "the plain command ran" "$P/good.txt"
for name in words-simple words-before expectation-after no-backticks first second nested fenced trailing-dot unbalanced; do
  assert_no_file "the '$name' line was not run" "$P/$name.txt" "$P/good.txt"
done
PAGE="$(page "$ROOT/odd-out")"
assert_has_line "the page has the not-run heading" "## Not run, needs a reader" "$PAGE"
assert_has_line "words before the command: shown word for word" '- Only when the harbor database (`harbor9`) is up: `touch words-before.txt`' "$PAGE"
assert_has_line "an expectation after the command: shown word for word" '- `touch expectation-after.txt` prints nothing' "$PAGE"
assert_has_line "no backticks: shown word for word" "- touch no-backticks.txt" "$PAGE"
assert_has_line "two commands on one line: shown word for word" '- `touch first.txt` and then `touch second.txt`' "$PAGE"
assert_has_line "a nested line keeps its parent out of the commands" "  - expect twelve passing" "$PAGE"
assert_has_line "plain words under the heading: shown word for word" "Run these from the tools folder:" "$PAGE"
assert_has_line "a code block under the heading: shown word for word" "touch fenced.txt" "$PAGE"
assert_has_line "text after the note: shown word for word" '- `touch unbalanced.txt` (see step 2) and 3)' "$PAGE"
assert_eq "each not-run line names its chunk" "6 4" "$(grep -c '^From chunk 1:$' <<< "$PAGE") $(grep -c '^From chunk 2:$' <<< "$PAGE")"
assert_contains_literal "the summary counts the not-run lines" "not run, needs a reader: 10" "$OUT"
echo ""

# =====================================================================================
begin_test "a story whose lines all need a reader is nothing to run, and does not fall back"

P="$(new_project allodd)"
package_file "$P" <<'EOF'
{ "scripts": { "lint": "true", "build": "true", "test": "true" } }
EOF
cat > "$ROOT/allodd-story.md" <<'EOF'
# Story: All odd

## Acceptance
- A reader checks it

### Chunk 1: Only

**Run:**
- `true` exits clean
EOF
list "$ROOT/allodd-story.md" "$P"
assert_eq "list exits 3 when every line needs a reader" "3" "$RC"
assert_contains_literal "list says nothing to run" "Nothing to run" "$OUT"
assert_lacks "the project's own checks are not used instead" "run lint" "$OUT"
build "$ROOT/allodd-story.md" "$P" "$ROOT/allodd-out"
assert_eq "build exits 3 when every line needs a reader" "3" "$RC"
assert_has_line "the page still shows the line" '- `true` exits clean' "$(page "$ROOT/allodd-out")"

cat > "$ROOT/emptyrun-story.md" <<'EOF'
# Story: Empty heading

### Chunk 1: Only

**Run:**

**Done When:**
- [ ] Words landed
EOF
list "$ROOT/emptyrun-story.md" "$P"
assert_eq "a Run heading with no line under it counts as no commands: the project's checks are used" \
"1. npm run lint
2. npm run build
3. npm test" "$(commands_of "$OUT")"
echo ""

# =====================================================================================
begin_test "a failing command: FAILED on the page with its last lines, exit 1"

P="$(new_project failing)"
cat > "$ROOT/fail-story.md" <<'EOF'
# Story: Failing

## Acceptance
- It fails loudly

### Chunk 1: Only

**Run:**
- `echo first-ok`
- `echo the-reason-it-broke; exit 7`
- `no-such-program-qzx --flag`
- `echo last-ok`
EOF
build "$ROOT/fail-story.md" "$P" "$ROOT/fail-out"
assert_eq "build exits 1" "1" "$RC"
assert_contains_literal "the summary says some FAILED" "commands: 4 run, some FAILED" "$OUT"
PAGE="$(page "$ROOT/fail-out")"
assert_contains_literal "the page shows FAILED with the exit code" '| 2 | `echo the-reason-it-broke; exit 7` | FAILED (exit 7) |' "$PAGE"
assert_has_line "the page introduces the log tail" "Last lines of command 2:" "$PAGE"
assert_has_line "the page shows the failing output" "the-reason-it-broke" "$PAGE"
assert_contains_literal "a command that does not exist is a failure here" '| 3 | `no-such-program-qzx --flag` | FAILED (exit 127) |' "$PAGE"
assert_contains_literal "a command after a failure still runs" '| 4 | `echo last-ok` | passed |' "$PAGE"
assert_lacks "a passing command gets no log tail" "Last lines of command 1:" "$PAGE"
echo ""

# =====================================================================================
begin_test "commands run exactly as written: quotes, pipes, backslashes, variables, bangs, length"

P="$(new_project "special chars")"
REF="$ROOT/special-ref"; mkdir -p "$REF"
export LANTERN_WORD='from the environment'
CMD1="$(cat <<'EOF'
printf '%s|%s|%s|%s|%s\n' "two  words" 'it'\''s' "back\\slash \$kept" "$LANTERN_WORD" '!bang' | tr a-z A-Z > special.out
EOF
)"
LONG="$(printf '%*s' 5000 '' | tr ' ' 'x')"
CMD2="echo $LONG | wc -c > long.out"
CMD3="$(cat <<'EOF'
! grep -rnE 'plan (note|item)s? [0-9]|\(N[0-9]+\)|\bQ[0-9]+ (§|-) ' README.md 2>/dev/null
EOF
)"
STORY_SP="$ROOT/story with spaces & \$dollar's.md"
{
  echo "# Story: Special"
  echo
  echo "## Acceptance"
  echo "- It runs as written"
  echo
  echo "### Chunk 1: Only"
  echo
  echo "**Run:**"
  printf '%s\n' "- \`$CMD1\`"
  printf '%s\n' "- \`$CMD2\`"
  printf '%s\n' "- \`$CMD3\`"
  printf '%s\n' '- `` echo `echo inner` > tick.out ``'
} > "$STORY_SP"
( cd "$REF" && sh -c "$CMD1" && sh -c "$CMD2" )
OUTDIR="$ROOT/out dir with spaces"
build "$STORY_SP" "$P" "$OUTDIR"
assert_eq "build exits 0 with spaces and a quote in the story, project and out paths" "0" "$RC"
assert_eq "quotes, pipes, backslashes and variables reach the shell unchanged" "$(cat "$REF/special.out")" "$(cat "$P/special.out" 2>/dev/null)"
assert_contains_literal "the variable came from the environment" "FROM THE ENVIRONMENT" "$(cat "$P/special.out" 2>/dev/null)"
assert_eq "a 5000-character command runs whole" "$(cat "$REF/long.out")" "$(cat "$P/long.out" 2>/dev/null)"
assert_eq "a command wrapped in two backticks keeps its own backticks" "inner" "$(cat "$P/tick.out" 2>/dev/null)"
PAGE="$(page "$OUTDIR")"
assert_contains_literal "the page shows the command exactly" "| 1 | \`$CMD1\` | passed |" "$PAGE"
assert_contains_literal "a leading bang and regex backslashes run and pass" "| 3 | \`$CMD3\` | passed |" "$PAGE"
assert_contains_literal 'a command holding backticks is shown inside a longer pair' '| 4 | ``echo `echo inner` > tick.out`` | passed |' "$PAGE"
assert_has_line "the page names the work folder with its space" "Work folder: $P" "$PAGE"
echo ""

# =====================================================================================
begin_test "a command that reads its input gets none, and the rest still run"

P="$(new_project stdin)"
cat > "$ROOT/stdin-story.md" <<'EOF'
# Story: Input

## Acceptance
- Nothing waits

### Chunk 1: Only

**Run:**
- `cat`
- `echo after > after.txt`
EOF
OUT="$(printf 'text-on-standard-input\n' | bash "$CHECK_PACKET" build "$ROOT/stdin-story.md" "$P" "$ROOT/stdin-out" 2>&1)"; RC=$?
assert_eq "build exits 0 with a command that reads input" "0" "$RC"
assert_file_exists "the command after it ran" "$P/after.txt"
assert_eq "the reading command saw no input" "0" "$(wc -c < "$ROOT/stdin-out/command-1.log" 2>/dev/null | tr -d ' ')"
echo ""

# =====================================================================================
begin_test "Acceptance: checkboxes, plain bullets, wrapped and nested lines, other sections left out"

P="$(new_project accept)"
cat > "$ROOT/accept-story.md" <<'EOF'
# Story: Acceptance shapes

## Acceptance Pre-Flight
- [ ] This is a different section and never an item

## Acceptance
- [ ] An open checkbox
- [x] A ticked checkbox
- A plain bullet
- [ ] A wrapped item that runs
      on to a second line
- [ ] A parent item:
  - first nested point
  - second nested point
1. A numbered item

**A label between groups:**

- [ ] The item after the label

### Chunk 1: Only

**Run:**
- `true`

**Done When:**
- [ ] Not an Acceptance item

## Notes
- Not an Acceptance item either
EOF
build "$ROOT/accept-story.md" "$P" "$ROOT/accept-out"
PAGE="$(page "$ROOT/accept-out")"
ITEMS="$(sed -n '/^## Acceptance items$/,$p' <<< "$PAGE")"
assert_has_line "an open checkbox is item 1" "1. An open checkbox" "$ITEMS"
assert_has_line "a ticked checkbox is item 2" "2. A ticked checkbox" "$ITEMS"
assert_has_line "a plain bullet is item 3" "3. A plain bullet" "$ITEMS"
assert_has_line "a wrapped item is joined into one line" "4. A wrapped item that runs on to a second line" "$ITEMS"
assert_has_line "a parent item keeps its number" "5. A parent item:" "$ITEMS"
assert_has_line "nested points stay under their parent" "   - second nested point" "$ITEMS"
assert_has_line "a numbered item is an item" "6. A numbered item" "$ITEMS"
assert_has_line "a label between groups is kept, unnumbered" "**A label between groups:**" "$ITEMS"
assert_has_line "numbering goes on after the label" "7. The item after the label" "$ITEMS"
assert_lacks "the Pre-Flight section is not used" "different section" "$ITEMS"
assert_lacks "the section stops at the first chunk" "Not an Acceptance item" "$ITEMS"
assert_eq "the item count is saved for verify" "7" "$(cat "$ROOT/accept-out/items.count" 2>/dev/null)"
assert_contains_literal "the summary counts the items" "acceptance items: 7" "$OUT"

cat > "$ROOT/noaccept-story.md" <<'EOF'
# Story: No list

### Chunk 1: Only

**Run:**
- `true`
EOF
build "$ROOT/noaccept-story.md" "$P" "$ROOT/noaccept-out"
assert_eq "a story with no Acceptance section still builds" "0" "$RC"
assert_contains_literal "the page says there is no Acceptance section" "The story has no Acceptance section" "$(page "$ROOT/noaccept-out")"
assert_eq "its item count is 0" "0" "$(cat "$ROOT/noaccept-out/items.count" 2>/dev/null)"
echo ""

# =====================================================================================
begin_test "no commands in the story: lint, build and tests from package.json, then extra gates"

P="$(new_project checked)"
STORY="$ROOT/old-story.md"; old_story "$STORY"
mkdir -p "$P/.craft"
printf '%s\n' '---' 'name: checked' 'package_manager: pnpm' '---' > "$P/.craft/project.md"
package_file "$P" <<'EOF'
{
  "scripts": { "lint": "eslint .", "build": "vite build", "test": "vitest", "lint:check": "x", "ts:check": "x" },
  "devDependencies": { "vitest": "^3.0.0" }
}
EOF
gates_file "$P" <<'EOF'
philosophy: pristine
standards:
  visual:
    responsive: true
gates:
  # Built-in gates carry no command here.
  typecheck:
    enabled: true
    blocking: true

  lint:
    enabled: true
    fix_automatically: true
    blocking: true

  format:
    enabled: true
    blocking: true                # a comment after a value
    # a comment line between two keys
    command: "pnpm format:check"
    verified: 2026-03-04

  tests:
    enabled: true
    coverage_threshold: 80

  unstamped:
    enabled: true
    command: "echo never-run-without-a-stamp"

  empty-stamp:
    enabled: true
    command: "echo never-run-with-an-empty-stamp"
    verified:

  build:
    enabled: true
    command: "echo a-built-in-gate-never-runs-its-own-command"
    verified: 2026-03-04

  wording:
    enabled: true
    blocking: true
    command: "! grep -rnE 'plan (note|item)s? [0-9]|\\(N[0-9]+\\)|\\bQ[0-9]+ (§|-) |draft[- ][0-9]|\\.notes/|\\b(ember|quartz)\\b' src docs --include='*.txt' --exclude='keep \"me\".txt' 2>/dev/null"
    # a comment after the command
    verified: 2026-03-05

polish:
  loading_states:
    command: "echo not-a-gate"
    verified: 2026-03-05
EOF
list "$STORY" "$P"
assert_eq "list exits 0" "0" "$RC"
assert_eq "lint, build, tests, then each stamped gate in file order, exactly as written" \
"1. pnpm run lint
2. pnpm run build
3. npx vitest run
4. pnpm format:check
5. ! grep -rnE 'plan (note|item)s? [0-9]|\(N[0-9]+\)|\bQ[0-9]+ (§|-) |draft[- ][0-9]|\.notes/|\b(ember|quartz)\b' src docs --include='*.txt' --exclude='keep \"me\".txt' 2>/dev/null" "$(commands_of "$OUT")"
assert_lacks "a command with no stamp is never listed" "never-run-without-a-stamp" "$OUT"
assert_lacks "a command with an empty stamp is never listed" "never-run-with-an-empty-stamp" "$OUT"
assert_lacks "a built-in gate's own command is never listed" "a-built-in-gate-never-runs" "$OUT"
assert_lacks "a command outside the gates section is never listed" "not-a-gate" "$OUT"
echo ""

# =====================================================================================
begin_test "the same project with gates switched off"

gates_file "$P" <<'EOF'
gates:
  lint:
    enabled: false
  build:
    enabled: False   # any spelling of false
  tests:
    enabled: false
  format:
    enabled: false
    command: "pnpm format:check"
    verified: 2026-03-04
  wording:
    enabled: true
    command: 'echo ''single quoted'''
    verified: "yes"
EOF
list "$STORY" "$P"
assert_eq "switched-off lint, build, tests and gate are gone; the one left on stays" "1. echo 'single quoted'" "$(commands_of "$OUT")"

gates_file "$P" <<'EOF'
gates:
  lint: { enabled: false }
  tests:
    enabled: true
EOF
list "$STORY" "$P"
assert_eq "a gate switched off in one-line form is off too" \
"1. pnpm run build
2. npx vitest run" "$(commands_of "$OUT")"
echo ""

# =====================================================================================
begin_test "older and missing gate files: every built-in check is on"

gates_file "$P" <<'EOF'
# An older shape with no gates section.
philosophy: pristine
validation:
  pre_story:
    - typecheck: true
    - lint: false
    - build: true
checkpoints:
  after_chunk: true
EOF
list "$STORY" "$P"
assert_eq "an older file with no gates section switches nothing off" \
"1. pnpm run lint
2. pnpm run build
3. npx vitest run" "$(commands_of "$OUT")"
rm -f "$P/.craft/quality.yaml"
list "$STORY" "$P"
assert_eq "a missing file switches nothing off" \
"1. pnpm run lint
2. pnpm run build
3. npx vitest run" "$(commands_of "$OUT")"
echo ""

# =====================================================================================
begin_test "which package manager and which test command"

P="$(new_project managers)"
mkdir -p "$P/.craft"
package_file "$P" <<'EOF'
{ "scripts": { "lint": "x", "build:app": "x", "test:unit": "x", "lint:check": "x" } }
EOF
list "$STORY" "$P"
assert_eq "only a script named exactly lint, build or test counts; no lockfile means npm" "1. npm run lint" "$(commands_of "$OUT")"

package_file "$P" <<'EOF'
{ "scripts": { "lint": "x", "test": "x" } }
EOF
touch "$P/package-lock.json"
list "$STORY" "$P"
assert_eq "package-lock.json means npm; a test script alone runs through the manager" \
"1. npm run lint
2. npm test" "$(commands_of "$OUT")"
touch "$P/bun.lockb"
list "$STORY" "$P"
assert_has_line "bun.lockb comes before package-lock.json" "1. bun run lint" "$OUT"
touch "$P/yarn.lock"
list "$STORY" "$P"
assert_has_line "yarn.lock comes before bun.lockb" "1. yarn run lint" "$OUT"
printf '%s\n' '---' 'package_manager: n/a' '---' > "$P/.craft/project.md"
list "$STORY" "$P"
assert_has_line "a project note that names no real manager falls to the lockfile" "1. yarn run lint" "$OUT"
printf '%s\n' '---' 'package_manager: none (jars are checked in; npm per app)' '---' > "$P/.craft/project.md"
list "$STORY" "$P"
assert_has_line "a note that starts with a word that is no manager falls to the lockfile" "1. yarn run lint" "$OUT"
touch "$P/pnpm-lock.yaml"
list "$STORY" "$P"
assert_has_line "pnpm-lock.yaml comes first" "1. pnpm run lint" "$OUT"
printf '%s\n' '---' 'package_manager: "bun"' '---' > "$P/.craft/project.md"
list "$STORY" "$P"
assert_has_line "the project note wins over every lockfile" "1. bun run lint" "$OUT"

touch "$P/jest.config.js"
list "$STORY" "$P"
assert_has_line "a jest config runs the manager's test with watch off" "2. bun test -- --watchAll=false" "$OUT"
touch "$P/vitest.config.ts"
list "$STORY" "$P"
assert_has_line "a vitest config wins over a jest config" "2. npx vitest run" "$OUT"
rm -f "$P/vitest.config.ts" "$P/jest.config.js"
package_file "$P" <<'EOF'
{ "scripts": {}, "dependencies": { "vitest": "1.0.0" } }
EOF
list "$STORY" "$P"
assert_eq "vitest as a dependency is enough" "1. npx vitest run" "$(commands_of "$OUT")"
echo ""

# =====================================================================================
begin_test "nothing to run is its own status, never a pass"

P="$(new_project empty)"
list "$STORY" "$P"
assert_eq "list exits 3 with nothing to run" "3" "$RC"
assert_contains_literal "list says so" "Nothing to run" "$OUT"
build "$STORY" "$P" "$ROOT/empty-out"
assert_eq "build exits 3 with nothing to run" "3" "$RC"
assert_contains_literal "the summary says nothing was checked" "commands: none to run, nothing was checked" "$OUT"
assert_lacks "the summary does not say passed" "passed" "$OUT"
PAGE="$(page "$ROOT/empty-out")"
assert_contains_literal "the page says nothing was run and that it is not a pass" "Nothing was run" "$PAGE"
assert_contains_literal "the page says it is not a pass" "this is not a pass" "$PAGE"
assert_has_line "the page still numbers the Acceptance item" "1. Shelves sort by height" "$PAGE"
assert_file_exists "the tree fingerprint is still written" "$ROOT/empty-out/tree.before"
assert_eq "the item count is still written" "1" "$(cat "$ROOT/empty-out/items.count" 2>/dev/null)"

package_file "$P" <<'EOF'
{ "scripts": { "lint:check": "x", "build:app": "x" } }
EOF
gates_file "$P" <<'EOF'
gates:
  lint:
    enabled: true
  format:
    enabled: true
    command: "echo unstamped"
EOF
list "$STORY" "$P"
assert_eq "scripts with other names and an unstamped gate are still nothing to run" "3" "$RC"
echo ""

# =====================================================================================
begin_test "results of the project's checks: a gate that does not block, a command that cannot start"

P="$(new_project results)"
gates_file "$P" <<'EOF'
gates:
  steady:
    enabled: true
    command: "echo steady-ran >> checks.txt"
    verified: 2026-03-04
  advisory:
    enabled: true
    blocking: false
    command: "echo advisory-says-no; exit 5"
    verified: 2026-03-04
  vanished:
    enabled: true
    blocking: false
    command: "no-such-program-qzx --check"
    verified: 2026-03-04
EOF
list "$STORY" "$P"
assert_contains_literal "list marks the gates that do not block" "A failure of command 2, 3 is shown but does not fail the run." "$OUT"
assert_contains_literal "and says one that cannot start does not fail it either" "If one of them cannot start (exit 127), that is shown and does not fail the run either." "$OUT"
build "$STORY" "$P" "$ROOT/results-out"
assert_eq "build exits 0: nothing that blocks failed" "0" "$RC"
assert_contains_literal "the summary counts the two warnings" "commands: 3 run, none FAILED, 2 shown with a warning" "$OUT"
PAGE="$(page "$ROOT/results-out")"
assert_contains_literal "a failing gate that does not block is shown as such" '| 2 | `echo advisory-says-no; exit 5` | FAILED (exit 5), does not block |' "$PAGE"
assert_has_line "its last lines are still shown" "advisory-says-no" "$PAGE"
assert_contains_literal "a gate that does not block and cannot start is shown, not counted as a failure" '| 3 | `no-such-program-qzx --check` | could not start (exit 127), not counted as a failure |' "$PAGE"
assert_has_line "the page has the last lines of the command that could not start" "Last lines of command 3:" "$PAGE"

gates_file "$P" <<'EOF'
gates:
  steady:
    enabled: true
    command: "echo steady-ran >> checks.txt"
    verified: 2026-03-04
  required:
    enabled: true
    command: "no-such-program-qzx --check"
    verified: 2026-03-04
  inner:
    enabled: true
    command: "sh -c 'no-such-program-qzx --inner'"
    verified: 2026-03-04
EOF
list "$STORY" "$P"
assert_lacks "with every gate blocking, list makes no exception for one that cannot start" "does not fail the run" "$OUT"
build "$STORY" "$P" "$ROOT/results-out"
assert_eq "a blocking gate that cannot start fails the run, though another passed" "1" "$RC"
assert_contains_literal "the summary says some FAILED" "commands: 3 run, some FAILED" "$OUT"
PAGE="$(page "$ROOT/results-out")"
assert_contains_literal "the page names it as a failure that could not start" '| 2 | `no-such-program-qzx --check` | FAILED: could not start (exit 127) |' "$PAGE"
assert_contains_literal "a gate that starts and then hits a missing program fails too" '| 3 | `sh -c '"'"'no-such-program-qzx --inner'"'"'` | FAILED: could not start (exit 127) |' "$PAGE"
assert_has_line "its last lines are on the page" "Last lines of command 2:" "$PAGE"

gates_file "$P" <<'EOF'
gates:
  strict:
    enabled: true
    blocking: true
    command: "echo strict-says-no; exit 6"
    verified: 2026-03-04
EOF
build "$STORY" "$P" "$ROOT/results-out"
assert_eq "a gate that blocks fails the run" "1" "$RC"
assert_contains_literal "it is shown as FAILED" '| 1 | `echo strict-says-no; exit 6` | FAILED (exit 6) |' "$(page "$ROOT/results-out")"
assert_no_file "a second build drops the logs of commands no longer in the list" "$ROOT/results-out/command-3.log" "$ROOT/results-out/command-1.log"

gates_file "$P" <<'EOF'
gates:
  advisory:
    enabled: true
    blocking: false
    command: "echo advisory-says-no; exit 5"
    verified: 2026-03-04
  vanished:
    enabled: true
    blocking: false
    command: "no-such-program-qzx --check"
    verified: 2026-03-04
EOF
build "$STORY" "$P" "$ROOT/results-out"
assert_eq "only a gate that does not block ran, and it failed: nothing was checked" "3" "$RC"
assert_contains_literal "the summary says nothing was checked" "commands: 2 run, none that blocks passed, nothing was checked" "$OUT"
assert_contains_literal "the page says it is not a pass" "Only commands that do not block ran, and none of them passed. Nothing was checked, so this is not a pass." "$(page "$ROOT/results-out")"

# lint passes and build cannot start, through a stand-in package manager
mkdir -p "$ROOT/bin"
cat > "$ROOT/bin/yarn" <<'EOF'
#!/bin/sh
[ "$*" = "run build" ] && exit 127
echo "stand-in yarn $*"
EOF
chmod +x "$ROOT/bin/yarn"
rm -f "$P/.craft/quality.yaml"; touch "$P/yarn.lock"
package_file "$P" <<'EOF'
{ "scripts": { "lint": "x", "build": "x" } }
EOF
OUT="$(PATH="$ROOT/bin:$PATH" bash "$CHECK_PACKET" build "$STORY" "$P" "$ROOT/results-out" 2>&1)"; RC=$?
assert_eq "a build check that cannot start fails the run, though lint passed" "1" "$RC"
assert_contains_literal "the build check that cannot start is a failure on the page" '| 2 | `yarn run build` | FAILED: could not start (exit 127) |' "$(page "$ROOT/results-out")"

package_file "$P" <<'EOF'
{ "scripts": { "build": "x" } }
EOF
OUT="$(PATH="$ROOT/bin:$PATH" bash "$CHECK_PACKET" build "$STORY" "$P" "$ROOT/results-out" 2>&1)"; RC=$?
assert_eq "a lone build check that cannot start fails the run" "1" "$RC"
assert_contains_literal "the summary says some FAILED" "commands: 1 run, some FAILED" "$OUT"

rm -f "$P/package.json"
gates_file "$P" <<'EOF'
gates:
  advisory:
    enabled: true
    blocking: false
    command: "no-such-program-qzx --check"
    verified: 2026-03-04
EOF
OUT="$(PATH="$ROOT/bin:$PATH" bash "$CHECK_PACKET" build "$STORY" "$P" "$ROOT/results-out" 2>&1)"; RC=$?
assert_eq "when only a gate that does not block ran and could not start, the exit is 3, not a pass" "3" "$RC"
assert_contains_literal "the summary says none could start" "commands: 1 listed, none could start, nothing was checked" "$OUT"
assert_contains_literal "the page says nothing was checked" "None of these commands could start" "$(page "$ROOT/results-out")"
echo ""

# =====================================================================================
begin_test "gate commands written other ways: a block, an escape that cannot be read"

P="$(new_project forms)"
gates_file "$P" <<'EOF'
"gates":
  block:
    enabled: true
    command: |
      echo line-one > block.txt
      echo line-two >> block.txt
    verified: 2026-03-04
  hash:
    enabled: true
    command: "echo 'a # inside quotes' > hash.txt"   # and a comment outside them
    verified: 2026-03-04
  broken:
    enabled: true
    command: "echo \q-is-no-escape > broken.txt"
    verified: 2026-03-04
EOF
build "$STORY" "$P" "$ROOT/forms-out"
assert_eq "build exits 0 with commands written other ways" "0" "$RC"
assert_eq "a command written as a block runs every line" "line-one line-two" "$(tr '\n' ' ' < "$P/block.txt" 2>/dev/null | sed 's/ $//')"
assert_eq "a hash inside the quotes is part of the command" "a # inside quotes" "$(cat "$P/hash.txt" 2>/dev/null)"
assert_no_file "a command that cannot be read is not run" "$P/broken.txt" "$P/hash.txt"
PAGE="$(page "$ROOT/forms-out")"
assert_contains_literal "the page says which check was not run" 'The project check named "broken"' "$PAGE"
assert_contains_literal "a command of several lines shows its first line and where the rest is" '| 1 | `echo line-one > block.txt` (and 1 more lines, in command-1.cmd) | passed |' "$PAGE"
echo ""

# =====================================================================================
begin_test "the page and the list never say where the commands came from"

P="$(new_project wording)"
gates_file "$P" <<'EOF'
gates:
  steady:
    enabled: true
    command: "true"
    verified: 2026-03-04
EOF
build "$STORY" "$P" "$ROOT/wording-out"
PAGE="$(no_paths "$(page "$ROOT/wording-out")")"; OUT="$(no_paths "$OUT")"
assert_has_line "a page from the project's checks was written" "# Check packet" "$PAGE"
for word in "quality.yaml" "Run list" "gate" "verified" "validator"; do
  assert_lacks "that page never says '$word'" "$word" "$PAGE"
  assert_lacks "the build summary never says '$word'" "$word" "$OUT"
done
list "$STORY" "$P"; OUT="$(no_paths "$OUT")"
for word in "quality.yaml" "Run list" "gate" "verified"; do
  assert_lacks "the list never says '$word'" "$word" "$OUT"
done
PAGE="$(no_paths "$(page "$ROOT/odd-out")")"
assert_has_line "a page from the story's own commands was written" "# Check packet" "$PAGE"
for word in "quality.yaml" "Run list"; do
  assert_lacks "that page never says '$word' either" "$word" "$PAGE"
done
echo ""

# =====================================================================================
begin_test "a second build runs the same commands again; CHECK_PACKET_REUSE=1 only rewrites the page"

P="$(new_project again)"
cat > "$ROOT/again-story.md" <<'EOF'
# Story: Again

## Acceptance
- It can be fixed

### Chunk 1: Only

**Run:**
- `echo run >> count.txt`
- `test -f fixed.txt`
EOF
build "$ROOT/again-story.md" "$P" "$ROOT/again-out"
assert_eq "the first build fails" "1" "$RC"
touch "$P/fixed.txt"
build "$ROOT/again-story.md" "$P" "$ROOT/again-out"
assert_eq "after the fix the same build passes" "0" "$RC"
assert_eq "every command ran again" "2" "$(wc -l < "$P/count.txt" 2>/dev/null | tr -d ' ')"
OUT="$(CHECK_PACKET_REUSE=1 bash "$CHECK_PACKET" build "$ROOT/again-story.md" "$P" "$ROOT/again-out" 2>&1)"; RC=$?
assert_eq "a reuse build exits with the saved result" "0" "$RC"
assert_eq "a reuse build runs nothing" "2" "$(wc -l < "$P/count.txt" 2>/dev/null | tr -d ' ')"
assert_contains_literal "a reuse build still writes the page" '| 2 | `test -f fixed.txt` | passed |' "$(page "$ROOT/again-out")"
echo ""

# =====================================================================================
begin_test "verify and break still work on a packet built from a story"

OUTDIR="$ROOT/again-out"
( cd "$P" && git add -A && git commit -q -m work ) > /dev/null 2>&1
build "$ROOT/again-story.md" "$P" "$OUTDIR"
cat > "$OUTDIR/results.md" <<'EOF'
Verdict: PASS

| # | Proof | Broke it | Result |
|---|---|---|---|
| 1 | command 2 | red | pass |
| U | none | n/a | pass: ran it |
EOF
run bash "$CHECK_PACKET" verify "$P" "$OUTDIR"
assert_eq "verify passes on a filled results page and an unchanged tree" "0" "$RC"
assert_contains_literal "verify counts the rows from the saved item count" "results: 1 rows and U, all filled" "$OUT"
echo "word-one" > "$P/breakme.txt"
build "$ROOT/again-story.md" "$P" "$OUTDIR"
OUT="$(OLD=word-one NEW=word-two bash "$CHECK_PACKET" break "$P" "$OUTDIR" breakme.txt 'grep -q word-one breakme.txt' 2>&1)"; RC=$?
assert_contains_literal "break runs the proof against the broken file" "proof exit 1" "$OUT"
assert_eq "break puts the file back" "word-one" "$(cat "$P/breakme.txt")"
echo "drift" >> "$P/breakme.txt"
run bash "$CHECK_PACKET" verify "$P" "$OUTDIR"
assert_eq "verify fails when the tree changed after build" "1" "$RC"
assert_contains_literal "verify names the changed tree" "tree: CHANGED" "$OUT"
echo ""

# =====================================================================================
begin_test "bad input stops with exit 2, never 0, 1 or 3"

P="$(new_project badinput)"
run bash "$CHECK_PACKET" list
assert_eq "list with no arguments exits 2" "2" "$RC"
assert_contains_literal "and prints how to call it" "check-packet.sh list <story-file> <project-dir>" "$OUT"
run bash "$CHECK_PACKET" build "$STORY" "$P"
assert_eq "build with a missing argument exits 2" "2" "$RC"
build "$ROOT/no-such-story.md" "$P" "$ROOT/bad-out"
assert_eq "build with a story that is not there exits 2" "2" "$RC"
assert_contains_literal "and says so" "no such story file" "$OUT"
list "$STORY" "$ROOT/no-such-project"
assert_eq "list with a project that is not there exits 2" "2" "$RC"
assert_contains_literal "and names the folder" "no such project folder" "$OUT"
package_file "$P" <<'EOF'
{ "scripts": { "lint": "x" }, this is not json
EOF
list "$STORY" "$P"
assert_eq "a package.json that cannot be read is nothing to run, not a pass" "3" "$RC"
assert_contains_literal "and the list says it could not be read" "package.json could not be read" "$OUT"
rm -f "$P/package.json"
cat > "$ROOT/crash-story.md" <<'EOF'
# Story: Crash

### Chunk 1: Only

**Run:**
- `false`
EOF
mkdir -p "$ROOT/crash-out/packet.md"
build "$ROOT/crash-story.md" "$P" "$ROOT/crash-out"
assert_eq "a page that cannot be written exits 2, not the failing command's 1" "2" "$RC"
assert_contains_literal "and says it could not finish" "STOP: check-packet.sh could not finish" "$OUT"
echo ""

# =====================================================================================
begin_test "a folder that is not a git repository still gets a page and the right exit"

mkdir -p "$ROOT/nogit"
cat > "$ROOT/nogit-story.md" <<'EOF'
# Story: No git

## Acceptance
- It builds

### Chunk 1: Only

**Run:**
- `true`
EOF
OUT="$(GIT_CEILING_DIRECTORIES="$ROOT" bash "$CHECK_PACKET" build "$ROOT/nogit-story.md" "$ROOT/nogit" "$ROOT/nogit-out" 2>&1)"; RC=$?
assert_eq "build exits 0 outside a git repository" "0" "$RC"
assert_has_line "the page says there is no repository" "(not a git repository)" "$(page "$ROOT/nogit-out")"
echo ""

# =====================================================================================
begin_test "the tree fingerprint: a deleted file, a file that cannot be read, no git repository"

cat > "$ROOT/one-story.md" <<'EOF'
# Story: One

## Acceptance
- It holds

### Chunk 1: Only

**Run:**
- `true`
EOF
one_row_pass() { # <out-dir>: a filled results page for the one-item story
  printf '%s\n' 'Verdict: PASS' '' '| # | Proof | Broke it | Result |' '|---|---|---|---|' \
    '| 1 | command 1 | red | pass |' '| U | none | n/a | pass: ran it |' > "$1/results.md"
}
tree_lines() { grep -c '^tree:' <<< "$1"; }

P="$(new_project deleted)"
( cd "$P" && echo a > a.txt && echo b > b.txt && git add a.txt b.txt && git commit -q -m two ) > /dev/null 2>&1
rm "$P/b.txt"
build "$ROOT/one-story.md" "$P" "$ROOT/deleted-out"
assert_eq "build exits 0 with a tracked file deleted and not committed" "0" "$RC"
assert_lacks "build does not say there is no fingerprint when it took one" "no fingerprint" "$OUT"
assert_contains_literal "the fingerprint holds a file that is still there" "  a.txt" "$(cat "$ROOT/deleted-out/tree.before" 2>/dev/null)"
assert_lacks "the fingerprint leaves out the deleted file" "b.txt" "$(cat "$ROOT/deleted-out/tree.before" 2>/dev/null)"
one_row_pass "$ROOT/deleted-out"
run bash "$CHECK_PACKET" verify "$P" "$ROOT/deleted-out"
assert_eq "verify exits 0 with a file that was already deleted before build" "0" "$RC"
assert_has_line "and says the tree is unchanged" "tree: unchanged" "$OUT"
rm "$P/a.txt"
run bash "$CHECK_PACKET" verify "$P" "$ROOT/deleted-out"
assert_eq "a file deleted after build fails verify" "1" "$RC"
assert_has_line "and verify says the tree changed" "tree: CHANGED" "$OUT"
assert_has_line "and names the deleted file" "  a.txt" "$OUT"

P="$(new_project unreadable)"
echo locked > "$P/locked.txt"; chmod 000 "$P/locked.txt"
if [ -r "$P/locked.txt" ]; then
  echo "  (skipped: this user can read a file with no permissions)"
else
  build "$ROOT/one-story.md" "$P" "$ROOT/unreadable-out"
  assert_eq "build exits by its commands when a file cannot be read" "0" "$RC"
  assert_has_line "build says no fingerprint was taken, and the true reason" "tree: no fingerprint taken (a listed file could not be read)" "$OUT"
  assert_no_file "a half-taken fingerprint is not kept" "$ROOT/unreadable-out/tree.before" "$ROOT/unreadable-out/packet.md"
  one_row_pass "$ROOT/unreadable-out"
  run bash "$CHECK_PACKET" verify "$P" "$ROOT/unreadable-out"
  assert_eq "verify fails while the file still cannot be read" "1" "$RC"
  assert_has_line "and says no fingerprint could be compared" "tree: NOT COMPARED (a listed file could not be read, so no fingerprint could be taken)" "$OUT"
  chmod 644 "$P/locked.txt"
  run bash "$CHECK_PACKET" verify "$P" "$ROOT/unreadable-out"
  assert_eq "verify fails when build took no fingerprint" "1" "$RC"
  assert_has_line "and says build took none" "tree: NOT COMPARED (build took no fingerprint of this folder)" "$OUT"
  assert_eq "with one line about the tree" "1" "$(tree_lines "$OUT")"
fi
chmod 644 "$P/locked.txt" 2>/dev/null

mkdir -p "$ROOT/plainfolder"
OUT="$(GIT_CEILING_DIRECTORIES="$ROOT" bash "$CHECK_PACKET" build "$ROOT/one-story.md" "$ROOT/plainfolder" "$ROOT/plainfolder-out" 2>&1)"; RC=$?
assert_has_line "outside a git repository build says so" "tree: no fingerprint taken (not a git repository)" "$OUT"
one_row_pass "$ROOT/plainfolder-out"
OUT="$(GIT_CEILING_DIRECTORIES="$ROOT" bash "$CHECK_PACKET" verify "$ROOT/plainfolder" "$ROOT/plainfolder-out" 2>&1)"; RC=$?
assert_eq "outside a git repository verify exits 1, not git's 128" "1" "$RC"
assert_has_line "and says in one plain line that nothing could be compared" "tree: NOT COMPARED (not a git repository, so no fingerprint could be taken)" "$OUT"
assert_eq "and prints one line about the tree" "1" "$(tree_lines "$OUT")"
assert_lacks "and never git's own error" "fatal" "$OUT"
assert_has_line "and still checks the results page" "results: 1 rows and U, all filled" "$OUT"
echo ""

# =====================================================================================
# Other terminals' lock files appear and vanish in .craft/ while the full run is
# fingerprinted; a file git cannot open stands in for one, without the timing.
begin_test "the fingerprint and the full-run record leave every .craft/ out, in a project that does not ignore it"
P="$(new_project craftout)"
mkdir -p "$P/.craft/cycles/1-c/stories" "$P/apps/api/.craft"
cp "$ROOT/one-story.md" "$P/.craft/cycles/1-c/stories/1-one.md"
echo "pid" > "$P/.craft/.commit-lock.other-story"
echo "pid" > "$P/apps/api/.craft/.commit-lock.api-story"
[ "$(id -u)" = "0" ] || chmod 000 "$P/.craft/.commit-lock.other-story" "$P/apps/api/.craft/.commit-lock.api-story"
build "$P/.craft/cycles/1-c/stories/1-one.md" "$P" "$ROOT/craftout-out"
assert_eq "build exits 0" "0" "$RC"
assert_lacks "build takes its fingerprint, with files in .craft/ that git cannot open" "no fingerprint" "$OUT"
assert_lacks "the fingerprint holds nothing from any .craft/" ".craft" "$(cat "$ROOT/craftout-out/tree.before" 2>/dev/null)"
assert_has_line "the record holds a fingerprint" "fingerprint: taken" "$(head -4 "$P/.craft/.full-run.1-one" 2>/dev/null)"
chmod 644 "$P/.craft/.commit-lock.other-story" "$P/apps/api/.craft/.commit-lock.api-story"
one_row_pass "$ROOT/craftout-out"
run bash "$CHECK_PACKET" verify "$P" "$ROOT/craftout-out"
assert_eq "verify passes: the record written after the fingerprint is not a change" "0" "$RC"
assert_has_line "and says the tree is unchanged" "tree: unchanged" "$OUT"
echo ""

# =====================================================================================
begin_test "verify holds every cited command against the packet's own results"

P="$(new_project cited)"
cat > "$ROOT/cited-story.md" <<'EOF'
# Story: Cited

## Acceptance
- First item
- Second item

### Chunk 1: Only

**Run:**
- `true`
- `echo broke; exit 4`
EOF
build "$ROOT/cited-story.md" "$P" "$ROOT/cited-out"
rows() { # <out-dir> <verdict> <row>...
  local dir="$1" verdict="$2"; shift 2
  { printf '%s\n' "Verdict: $verdict" '' '| # | Proof | Broke it | Result |' '|---|---|---|---|'; printf '%s\n' "$@"; } > "$dir/results.md"
}
verify() { run bash "$CHECK_PACKET" verify "$1" "$2"; }

rows "$ROOT/cited-out" PASS '| 1 | command 9 | red | pass |' '| 2 | command 1 | red | pass |' '| U | none | n/a | pass: ran it |'
verify "$P" "$ROOT/cited-out"
assert_eq "a pass that cites a command the packet does not have fails verify" "1" "$RC"
assert_has_line "and the row and the command are named" "  row 1: command 9 is not in the packet" "$OUT"

rows "$ROOT/cited-out" PASS '| 1 | command 2 | red | pass |' '| 2 | command 1 | red | pass |' '| U | none | n/a | pass: ran it |'
verify "$P" "$ROOT/cited-out"
assert_eq "a pass that cites a command that FAILED fails verify" "1" "$RC"
assert_has_line "and says the command did not pass" "  row 1: command 2 did not pass (exit 4), so a pass cannot rest on it" "$OUT"

rows "$ROOT/cited-out" PASS '| 1 | command 1 | red | pass |' '| 2 | command 2 | red | read: holds |' '| U | none | n/a | pass: ran it |'
verify "$P" "$ROOT/cited-out"
assert_has_line "a read that holds cannot rest on a failed command either" "  row 2: command 2 did not pass (exit 4), so a pass cannot rest on it" "$OUT"

rows "$ROOT/cited-out" PASS '| 1 | command 1 | red | pass |' '| 2 | command 1 | red | pass |' '| U | command 2 | n/a | pass: ran it |'
verify "$P" "$ROOT/cited-out"
assert_has_line "the U row is held to the same rule" "  row U: command 2 did not pass (exit 4), so a pass cannot rest on it" "$OUT"

rows "$ROOT/cited-out" FAIL '| 1 | command 1 | red | pass |' '| 2 | command 2 | red | fail: F1 |' '| U | none | n/a | pass: ran it |'
verify "$P" "$ROOT/cited-out"
assert_eq "a failing row may cite the failed command, and a pass a passed one" "0" "$RC"
assert_has_line "and the results line says all filled" "results: 2 rows and U, all filled" "$OUT"

rows "$ROOT/cited-out" FAIL '| 1 | command 1 | red | pass |' '| 2 | command 7 | red | fail: F1 |' '| U | none | n/a | pass: ran it |'
verify "$P" "$ROOT/cited-out"
assert_has_line "a failing row that cites a command the packet does not have is a problem too" "  row 2: command 7 is not in the packet" "$OUT"

P="$(new_project citedchecks)"
cat > "$ROOT/citedchecks-story.md" <<'EOF'
# Story: Cited checks

## Acceptance
- First item
- Second item
- Third item

### Chunk 1: Words only

**Goal:** Nothing to run here.
EOF
gates_file "$P" <<'EOF'
gates:
  steady:
    command: "true"
    verified: 2026-03-04
  advisory:
    blocking: false
    command: "exit 5"
    verified: 2026-03-04
  vanished:
    blocking: false
    command: "no-such-program-qzx --check"
    verified: 2026-03-04
EOF
( cd "$P" && git add -A && git commit -q -m checks ) > /dev/null 2>&1
build "$ROOT/citedchecks-story.md" "$P" "$ROOT/citedchecks-out"
assert_eq "the packet itself exits 0: nothing that blocks failed" "0" "$RC"
rows "$ROOT/citedchecks-out" PASS '| 1 | command 1 | red | pass |' '| 2 | command 2 | red | pass |' '| 3 | command 3 | red | pass |' '| U | none | n/a | pass: ran it |'
verify "$P" "$ROOT/citedchecks-out"
assert_eq "a pass resting on a command that does not block or could not start fails verify" "1" "$RC"
assert_has_line "a failed command that does not block cannot carry a pass" "  row 2: command 2 did not pass (exit 5), so a pass cannot rest on it" "$OUT"
assert_has_line "a command that could not start cannot carry a pass" "  row 3: command 3 did not pass (exit 127), so a pass cannot rest on it" "$OUT"
assert_lacks "the command that passed is not a problem" "row 1" "$OUT"
echo ""

# =====================================================================================
begin_test "a project check written with an anchor, an alias or a merge key is reported, never run or guessed"

P="$(new_project anchors)"
gates_file "$P" <<'EOF'
gates:
  plain:
    command: "echo plain"
    verified: 1
  anchored: &a
    command: echo anc
    verified: 1
  merged:
    <<: *a
  aliased: *a
  borrowed:
    command: *shared
    verified: 1
  named:
    command: &shared "echo named"
    verified: 1
EOF
UNREAD='is written in a form this script could not read, so nothing was run for it.'
list "$STORY" "$P"
assert_eq "only the check written plainly is a command" "1. echo plain" "$(commands_of "$OUT")"
assert_contains_literal "a check with an anchor on its name is reported" "The project check named \"anchored\" $UNREAD" "$OUT"
assert_contains_literal "a check that takes its body through a merge key is reported" "The project check named \"merged\" $UNREAD" "$OUT"
assert_contains_literal "a check written as an alias is reported" "The project check named \"aliased\" $UNREAD" "$OUT"
assert_contains_literal "a command written as an alias is reported, not run as text" 'The project check named "borrowed" has a command or a stamp this script could not read' "$OUT"
assert_contains_literal "a command written with an anchor is reported, not run as text" 'The project check named "named" has a command or a stamp this script could not read' "$OUT"
build "$STORY" "$P" "$ROOT/anchors-out"
assert_eq "build runs the plain check and exits 0" "0" "$RC"
assert_contains_literal "the page carries the notice" "The project check named \"merged\" $UNREAD" "$(page "$ROOT/anchors-out")"
assert_contains_literal "the summary counts the five notices" "not run, needs a reader: 5" "$OUT"

package_file "$P" <<'EOF'
{ "scripts": { "lint": "x", "build": "x", "test": "x" } }
EOF
gates_file "$P" <<'EOF'
gates:
  lint: &base
    enabled: false
  build:
    <<: *base
  tests:
    enabled: true
EOF
list "$STORY" "$P"
assert_eq "lint and build written that way are not run on a guess; tests still are" "1. npm test" "$(commands_of "$OUT")"
assert_contains_literal "the lint check is reported" "The project check named \"lint\" $UNREAD" "$OUT"
assert_contains_literal "the build check is reported" "The project check named \"build\" $UNREAD" "$OUT"

gates_file "$P" <<'EOF'
gates:
  lint:
    enabled: &off false
  build:
    enabled: *off
  tests:
    enabled: true
  extra:
    enabled: *off
    command: "echo extra-switched-off"
    verified: 1
  soft:
    blocking: *off
    command: "echo soft-or-not"
    verified: 1
EOF
list "$STORY" "$P"
assert_eq "a switch written with an anchor or an alias never runs its check on a guess" "1. npm test" "$(commands_of "$OUT")"
assert_contains_literal "lint with its switch written that way is reported" "The project check named \"lint\" $UNREAD" "$OUT"
assert_contains_literal "build with its switch written that way is reported" "The project check named \"build\" $UNREAD" "$OUT"
assert_contains_literal "a stamped check with its switch written that way is reported" "The project check named \"extra\" $UNREAD" "$OUT"
assert_contains_literal "a stamped check whose blocking is written that way is reported" "The project check named \"soft\" $UNREAD" "$OUT"

gates_file "$P" <<'EOF'
gates: &all
  extra:
    command: "echo extra"
    verified: 1
EOF
list "$STORY" "$P"
assert_eq "a whole section written that way runs nothing" "3" "$RC"
assert_contains_literal "and is reported once" "The project's checks are written in a form this script could not read, so none of them were run." "$OUT"
assert_lacks "and its command is not listed" "echo extra" "$OUT"
echo ""

# =====================================================================================
begin_test "the script holds no raw line-separator character, and still decodes the escapes for them"

RAW="$(python3 -c 'import sys
text = open(sys.argv[1], encoding="utf-8").read()
print(sum(text.count(chr(code)) for code in (0x2028, 0x2029, 0x85)))' "$CHECK_PACKET")"
assert_eq "the script file holds no raw U+2028, U+2029 or U+0085" "0" "$RAW"

P="$(new_project separators)"
gates_file "$P" <<'EOF'
gates:
  separators:
    command: "printf '%s' 'a\Lb\Pc\Nd' > separators.txt"
    verified: 2026-03-04
EOF
build "$STORY" "$P" "$ROOT/separators-out"
assert_eq "build exits 0 with those escapes in a quoted command" "0" "$RC"
assert_eq "a quoted \\L, \\P and \\N reach the command as U+2028, U+2029 and U+0085" \
  "61e280a862e280a963c28564" "$(od -An -tx1 "$P/separators.txt" 2>/dev/null | tr -d ' \n')"
echo ""

# =====================================================================================
begin_test "the story's Full Suite command runs after every chunk's commands, once"

suite_story() { # <path> <chunk command> <full suite command>
  cat > "$1" <<EOF
# Story: Suite

## Acceptance
- [ ] ok

## Full Suite

- \`$3\`

## Chunks

### Chunk 1: First

**Run:**
- \`$2\`

### Chunk 2: Second

**Run:**
- \`echo two >> ran.txt\`
EOF
}

P="$(new_project suitelast)"
suite_story "$ROOT/suite-story.md" 'echo one >> ran.txt' 'echo suite >> ran.txt'
list "$ROOT/suite-story.md" "$P"
assert_eq "the suite is listed last, though its section sits above the chunks" \
"1. echo one >> ran.txt
2. echo two >> ran.txt
3. echo suite >> ran.txt" "$(commands_of "$OUT")"
build "$ROOT/suite-story.md" "$P" "$ROOT/suitelast-out"
assert_eq "build exits 0 when the suite passes too" "0" "$RC"
assert_eq "the suite ran last" "one two suite" "$(tr '\n' ' ' < "$P/ran.txt" 2>/dev/null | sed 's/ $//')"

P="$(new_project suiteonce)"
suite_story "$ROOT/suite-once-story.md" 'echo one >> ran.txt' 'echo one >> ran.txt'
build "$ROOT/suite-once-story.md" "$P" "$ROOT/suiteonce-out"
assert_eq "a command in a Run list and the suite runs once" "one two" "$(tr '\n' ' ' < "$P/ran.txt" 2>/dev/null | sed 's/ $//')"

P="$(new_project suitefails)"
suite_story "$ROOT/suite-fails-story.md" 'echo one >> ran.txt' 'exit 7'
build "$ROOT/suite-fails-story.md" "$P" "$ROOT/suitefails-out"
assert_eq "a failing suite makes build exit 1" "1" "$RC"

# No chunk lists a command: the project's own checks still run, then the suite.
P="$(new_project suiteonly)"
package_file "$P" <<'EOF'
{"scripts": {"lint": "true", "test": "true"}}
EOF
cat > "$ROOT/suite-only-story.md" <<'EOF'
# Story: Words only

## Acceptance
- [ ] ok

## Full Suite

- `npm test`
- `echo suite >> ran.txt`
Run the slow ones by hand as well.

## Chunks

```markdown
## Full Suite

- `echo from-the-example`
```

### Chunk 1: Words

**Done When:**
- [ ] The words are in
EOF
list "$ROOT/suite-only-story.md" "$P"
assert_eq "project checks first, then the suite, a command in both listed once" \
"1. npm run lint
2. npm test
3. echo suite >> ran.txt" "$(commands_of "$OUT")"
assert_has_line "a line that is not a command goes to a reader" "Run the slow ones by hand as well." "$OUT"
assert_lacks "a section inside a code fence adds no command" "from-the-example" "$OUT"
echo ""

# =====================================================================================
begin_test "a Full Suite command fails the run even where the project lets it fail"

P="$(new_project suiteshared)"
cat > "$ROOT/suite-shared-story.md" <<'EOF'
# Story: Shared command

## Acceptance
- [ ] ok

## Full Suite

- `echo suite >> ran.txt; exit 7`
EOF
gates_file "$P" <<'EOF'
gates:
  steady:
    command: "true"
    verified: 2026-03-04
  shared:
    blocking: false
    command: "echo suite >> ran.txt; exit 7"
    verified: 2026-03-04
  advisory:
    blocking: false
    command: "exit 5"
    verified: 2026-03-04
EOF
list "$ROOT/suite-shared-story.md" "$P"
assert_eq "the shared command is listed once, in its place" \
"1. true
2. echo suite >> ran.txt; exit 7
3. exit 5" "$(commands_of "$OUT")"
assert_contains_literal "only the command outside the suite is allowed to fail" "A failure of command 3 is shown but does not fail the run." "$OUT"
build "$ROOT/suite-shared-story.md" "$P" "$ROOT/suiteshared-out"
assert_eq "the failing suite makes build exit 1" "1" "$RC"
PAGE="$(page "$ROOT/suiteshared-out")"
assert_contains_literal "the suite command is a plain failure" '| 2 | `echo suite >> ran.txt; exit 7` | FAILED (exit 7) |' "$PAGE"
assert_contains_literal "the other command still only warns" '| 3 | `exit 5` | FAILED (exit 5), does not block |' "$PAGE"
assert_eq "the shared command ran once" "suite" "$(cat "$P/ran.txt" 2>/dev/null)"

# A suite that names neither of them: both still only warn.
printf '# Story: Shared command\n\n## Full Suite\n\n- `true`\n' > "$ROOT/suite-shared-pass-story.md"
build "$ROOT/suite-shared-pass-story.md" "$P" "$ROOT/suitesharedpass-out"
assert_eq "failing commands outside the suite do not fail the run" "0" "$RC"
assert_contains_literal "they are shown as warnings" "commands: 3 run, none FAILED, 2 shown with a warning" "$OUT"

# =====================================================================================
begin_test "no page written by any test above says where its commands came from"

PAGES=0
for file in "$ROOT"/*/packet.md; do
  [ -f "$file" ] || continue
  name="$(basename "$(dirname "$file")")"
  PAGES=$((PAGES + 1))
  FOUND="$(no_paths "$(cat "$file")" | grep -inE 'quality\.yaml|run list|gate|verified|validator' | head -3)"
  assert_eq "the page in $name names no source" "" "$FOUND"
done
if [ "$PAGES" -ge 15 ]; then ok "at least 15 pages were read"; else no "at least 15 pages were read" "only $PAGES"; fi
echo ""

# --- Summary ---
begin_test "the full run leaves a record, and fresh holds a commit to it"

fresh() { run bash "$CHECK_PACKET" fresh "$1" "$2" "$3"; }
P="$(new_project fresh)"
mkdir -p "$P/.craft"
S="$P/.craft/lantern-shelf.md"; old_story "$S"
record_of() { printf '%s\n' "$P/.craft/.full-run.$(basename "$1" .md)"; } # the story's own full-run record
echo one > "$P/a.txt"; echo two > "$P/sp ace.txt"; printf 'x' > "$P/back\\slash.txt"
mkdir -p "$P/dir"; echo c1 > "$P/dir/child.txt"; ln -s dir "$P/dirlink"
echo target1 > "$P/t1.txt"; echo target2 > "$P/t2.txt"; ln -s t1.txt "$P/link"
(
  mkdir -p "$P/sub" && cd "$P/sub" && git init -q . && git config user.email tester@example.invalid \
    && git config user.name Tester && git config commit.gpgsign false \
    && echo s1 > s.txt && git add s.txt && git commit -q -m s1 \
    && cd "$P" && git add sub && git commit -q -m sub
) > /dev/null 2>&1
build "$S" "$P" "$ROOT/fresh-out"
assert_eq "a story with nothing to run exits 3" "3" "$RC"
assert_lacks "a nested repository and a link to a folder no longer stop the fingerprint" "no fingerprint taken" "$OUT"
REC="$(head -3 "$(record_of "$S")" 2>/dev/null)"
assert_has_line "the record names the story" "story: lantern-shelf" "$REC"
assert_has_line "the record keeps the run's exit" "exit: 3" "$REC"
assert_has_line "the record holds a fingerprint" "fingerprint: taken" "$REC"

M="$P/.craft/.commit-manifest"
printf 'story: lantern-shelf\na.txt\nsp ace.txt\nback\\slash.txt\ndir\nlink\nsub\nnever-existed.txt\n.craft/lantern-shelf.md\n' > "$M"
fresh "$S" "$P" "$M"
assert_eq "fresh passes on files unchanged since the run" "0" "$RC"
echo tick >> "$S"; echo stray > "$P/outside.txt"
fresh "$S" "$P" "$M"
assert_eq ".craft/ files and files outside the manifest never count" "0" "$RC"

echo more >> "$P/a.txt"
fresh "$S" "$P" "$M"
assert_eq "a file edited after the run is refused" "4" "$RC"
assert_has_line "and fresh says why" "refused: changed since the full run:" "$OUT"
assert_has_line "and names the file" "  a.txt" "$OUT"
echo one > "$P/a.txt"
fresh "$S" "$P" "$M"
assert_eq "the same content again passes" "0" "$RC"

ln -sfn t2.txt "$P/link"
fresh "$S" "$P" "$M"
assert_eq "a link pointed elsewhere is refused" "4" "$RC"
assert_has_line "and named" "  link" "$OUT"
ln -sfn t1.txt "$P/link"

echo c2 > "$P/dir/child.txt"
fresh "$S" "$P" "$M"
assert_eq "a changed file inside a listed folder is refused" "4" "$RC"
assert_has_line "and named" "  dir/child.txt" "$OUT"
echo c1 > "$P/dir/child.txt"; echo new > "$P/dir/new.txt"
fresh "$S" "$P" "$M"
assert_eq "a new file inside a listed folder is refused" "4" "$RC"
rm "$P/dir/new.txt"

(cd "$P/sub" && echo s2 > s.txt && git commit -q -am s2) > /dev/null 2>&1
fresh "$S" "$P" "$M"
assert_eq "a submodule moved to another commit is refused" "4" "$RC"
assert_has_line "and named" "  sub" "$OUT"

build "$S" "$P" "$ROOT/fresh-out"
fresh "$S" "$P" "$M"
assert_eq "a new run after the changes covers them" "0" "$RC"

cp "$(record_of "$S")" "$ROOT/fresh-record"
CHECK_PACKET_REUSE=1 build "$S" "$P" "$ROOT/fresh-out"
if cmp -s "$ROOT/fresh-record" "$(record_of "$S")"; then ok "a reuse build, which runs nothing, leaves the record alone"; else no "a reuse build rewrote the record"; fi

sed -i.bak 's/^story: .*/story: another-story/' "$(record_of "$S")"
fresh "$S" "$P" "$M"
assert_eq "a record of another story does not cover this one" "4" "$RC"
assert_has_line "and fresh says so" "refused: no full run of this story on record" "$OUT"
rm -f "$(record_of "$S")" "$(record_of "$S").bak"
fresh "$S" "$P" "$M"
assert_eq "no record is refused" "4" "$RC"

# Two stories built in one project each keep their own record.
S2="$P/.craft/other-shelf.md"; old_story "$S2"
build "$S" "$P" "$ROOT/fresh-out"
cp "$(record_of "$S")" "$ROOT/first-record"
build "$S2" "$P" "$ROOT/fresh2-out"
assert_has_line "the second story's record names it" "story: other-shelf" "$(head -3 "$(record_of "$S2")")"
if cmp -s "$ROOT/first-record" "$(record_of "$S")"; then ok "the second story's build leaves the first story's record alone"; else no "the second story's build rewrote the first story's record"; fi
fresh "$S" "$P" "$M"
assert_eq "the first story's fresh passes after the second story's build" "0" "$RC"
rm -f "$S2" "$(record_of "$S2")"

gates_file "$P" <<'GATES'
gates:
  strict:
    enabled: true
    blocking: true
    command: "exit 6"
    verified: 2026-03-04
GATES
build "$S" "$P" "$ROOT/fresh-out"
assert_has_line "a failed run is recorded as failed" "exit: 1" "$(head -3 "$(record_of "$S")")"
fresh "$S" "$P" "$M"
assert_eq "a failed run covers nothing" "4" "$RC"
assert_has_line "and fresh says so" "refused: the last full run failed" "$OUT"

gates_file "$P" <<'GATES'
gates:
  steady:
    enabled: true
    command: "true"
    verified: 2026-03-04
GATES
build "$S" "$P" "$ROOT/fresh-out"
assert_has_line "a passing run is recorded as passing" "exit: 0" "$(head -3 "$(record_of "$S")")"
fresh "$S" "$P" "$M"
assert_eq "a passing run covers the files" "0" "$RC"

echo locked > "$P/locked.txt"; chmod 000 "$P/locked.txt"
if [ -r "$P/locked.txt" ]; then
  echo "  (skipped: this user can read a file with no permissions)"
else
  build "$S" "$P" "$ROOT/fresh-out"
  assert_has_line "a run that cannot read a file records no fingerprint" "fingerprint: none (git could not read every file)" "$(head -3 "$(record_of "$S")")"
  fresh "$S" "$P" "$M"
  assert_eq "a record with no fingerprint cannot verify anything" "5" "$RC"
  assert_has_line "and fresh says why" "cannot verify: the full run took no fingerprint (git could not read every file)" "$OUT"
fi
chmod 644 "$P/locked.txt" 2>/dev/null
echo ""

# =====================================================================================
# proved: a failed full run whose only failures were wrong tests is finished by
# proving the corrected tests. One project serves the cases; settle puts its files
# and the failed record back between them.
P="$(new_project proved)"
mkdir -p "$P/.craft" "$P/src" "$P/tests" "$P/pkg"
S="$P/.craft/shelf.md"
printf -- '---\nname: shelf\ntitle: "Shelf"\nstatus: active\n---\n\n# Story: Shelf\n\n## Acceptance\n- [ ] ok\n\n## Chunks\n\n### Chunk 1: Ok\n\n**Run:**\n- `sh tests/cart_test.sh`\n' > "$S"
M="$ROOT/proved-list"; printf 'story: shelf\nsrc/cart.ts\ntests/cart_test.sh\n' > "$M"
COUNT="$ROOT/proof-count"  # outside the project, so counting changes no file
COUNTING="echo ran >> '$COUNT'; sh tests/cart_test.sh"
FAILED_REC="$ROOT/proved-failed"

settle() { # the project's files and record as the failed run left them
  echo 'total=2' > "$P/src/cart.ts"
  echo 'latest' > "$P/src/latest.ts"
  echo 'grep -qx total=3 src/cart.ts' > "$P/tests/cart_test.sh"
  echo 'grep -qx total=9 src/cart.ts' > "$P/tests/other_test.sh"
  echo 'exit 1' > "$P/tests/with space test.sh"
  echo 'package cart' > "$P/pkg/cart_test.go"
  echo 'class FooTest {}' > "$P/FooTest.java"
  rm -f "$P/stray.txt" "$P/tests/new_test.sh" "$COUNT"
  [ ! -f "$FAILED_REC" ] || cp "$FAILED_REC" "$(record_of "$S")"
}
correct() { echo 'grep -qx total=2 src/cart.ts # corrected' > "$P/tests/cart_test.sh"; }
correct_other() { echo 'grep -qx total=2 src/cart.ts # also corrected' > "$P/tests/other_test.sh"; }
proved() { run bash "$CHECK_PACKET" proved "$S" "$P" "$@"; }
proofs_run() { if [ -f "$COUNT" ]; then grep -c ran "$COUNT"; else echo 0; fi; }
same_record() { # <desc> <copy the record must still equal, byte for byte>
  if cmp -s "$2" "$(record_of "$S")"; then ok "$1"; else no "$1" "the record differs from $2"; fi
}
recorded_as() { # <old> <new>: the failed record with one piece of it replaced
  python3 -c 'import sys; d = open(sys.argv[1], "rb").read(); open(sys.argv[2], "wb").write(d.replace(sys.argv[3].encode(), sys.argv[4].encode(), 1))' \
    "$FAILED_REC" "$(record_of "$S")" "$1" "$2"
  cp "$(record_of "$S")" "$ROOT/proved-variant"
}
NOT_NAMED="refused: changed since the full run, and not named as a corrected test:"
NOT_CORRECTED="refused: named, but not a file the full run had that was corrected since:"
PROVED_LINE="proved: the corrected tests pass, so the failed full run is finished"

settle
( cd "$P" && git add src tests pkg FooTest.java && git commit -q -m files ) > /dev/null 2>&1
build "$S" "$P" "$ROOT/proved-out"
assert_eq "set up: the full run fails on the wrong test" "1" "$RC"
cp "$(record_of "$S")" "$FAILED_REC"

begin_test "a product file changed since the run stops the proof before it runs"
settle; correct; echo 'total=22' > "$P/src/cart.ts"
proved "$COUNTING" tests/cart_test.sh
assert_eq "exits 4" "4" "$RC"
assert_has_line "says what changed" "$NOT_NAMED" "$OUT"
assert_has_line "names the file" "  src/cart.ts" "$OUT"
assert_eq "the proof never ran" "0" "$(proofs_run)"
same_record "the record is as it was" "$FAILED_REC"

begin_test "a changed file that no commit list names is refused too"
settle; correct; echo stray > "$P/stray.txt"
proved "$COUNTING" tests/cart_test.sh
assert_eq "exits 4" "4" "$RC"
assert_has_line "names the stray file" "  stray.txt" "$OUT"
assert_eq "the proof never ran" "0" "$(proofs_run)"

begin_test "two wrong tests are proved together, and leaving one out is refused"
settle; correct; correct_other
proved "$COUNTING" tests/cart_test.sh
assert_eq "one left out: exits 4" "4" "$RC"
assert_has_line "one left out: it is named" "  tests/other_test.sh" "$OUT"
proved "$COUNTING && sh tests/other_test.sh" ./tests/cart_test.sh tests/other_test.sh
assert_eq "both named, one with a leading ./: exits 0" "0" "$RC"
assert_has_line "and says the run is finished" "$PROVED_LINE" "$OUT"
assert_has_line "the record still says the run failed" "exit: 1" "$(head -5 "$(record_of "$S")")"
assert_has_line "and that it was proved" "proved: yes" "$(head -5 "$(record_of "$S")")"
fresh "$S" "$P" "$M"
assert_eq "fresh accepts it" "0" "$RC"

begin_test "naming a file that was not corrected since the run is refused"
settle; correct
for CASE in "unchanged tests/other_test.sh" "misspelled tests/crat_test.sh"; do
  proved "$COUNTING" tests/cart_test.sh "${CASE#* }"
  assert_eq "[${CASE%% *}] exits 4" "4" "$RC"
  assert_has_line "[${CASE%% *}] says why" "$NOT_CORRECTED" "$OUT"
  assert_has_line "[${CASE%% *}] names it" "  ${CASE#* }" "$OUT"
done
echo 'exit 0' > "$P/tests/new_test.sh"
proved "$COUNTING" tests/cart_test.sh tests/new_test.sh
assert_eq "[added] exits 4" "4" "$RC"
assert_has_line "[added] says why" "$NOT_CORRECTED" "$OUT"
rm "$P/tests/new_test.sh" "$P/tests/other_test.sh"
proved "$COUNTING" tests/cart_test.sh tests/other_test.sh
assert_eq "[deleted] exits 4" "4" "$RC"
assert_has_line "[deleted] says why" "$NOT_CORRECTED" "$OUT"
assert_has_line "[deleted] names it" "  tests/other_test.sh" "$OUT"
assert_eq "no proof ran" "0" "$(proofs_run)"
same_record "the record is as it was" "$FAILED_REC"

begin_test "a file that does not look like a test cannot be named as one"
settle; echo 'the newest' > "$P/src/latest.ts"
proved "$COUNTING" src/latest.ts
assert_eq "src/latest.ts: exits 4" "4" "$RC"
assert_has_line "says why" "refused: not a test file, by its name or folder:" "$OUT"
assert_has_line "names it" "  src/latest.ts" "$OUT"
assert_eq "the proof never ran" "0" "$(proofs_run)"
settle; echo 'package cart // corrected' > "$P/pkg/cart_test.go"; echo 'class FooTest { int corrected; }' > "$P/FooTest.java"
proved true pkg/cart_test.go FooTest.java
assert_eq "pkg/cart_test.go and FooTest.java are accepted" "0" "$RC"

begin_test "a proof that fails leaves the failed run standing"
settle; correct
proved 'seq 1 30; exit 3' tests/cart_test.sh
assert_eq "exits 1" "1" "$RC"
assert_has_line "says so" "proof FAILED (exit 3): the failed full run still stands" "$OUT"
assert_has_line "shows the proof's last lines" "11" "$OUT"
assert_eq "and only the last 20" "" "$(grep -x 10 <<< "$OUT")"
same_record "the record is as it was" "$FAILED_REC"
fresh "$S" "$P" "$M"
assert_eq "fresh still refuses" "4" "$RC"
assert_has_line "because the run failed" "refused: the last full run failed" "$OUT"

begin_test "a proof command that rewrites a file is refused"
settle; correct
proved 'echo "# by the proof" >> tests/cart_test.sh' tests/cart_test.sh
assert_eq "exits 4" "4" "$RC"
assert_has_line "says why" "refused: the proof command changed files:" "$OUT"
assert_has_line "names the file" "  tests/cart_test.sh" "$OUT"
same_record "the record is as it was" "$FAILED_REC"

begin_test "a run that was cut short, took no fingerprint, could not tell what it changed, or left a cut-off record cannot be finished by a proof"
settle; correct
cannot_finish() { # <label> <exit> <fresh's line>: the record is already in place
  proved "$COUNTING" tests/cart_test.sh
  assert_eq "[$1] exits $2" "$2" "$RC"
  assert_has_line "[$1] gives fresh's line" "$3" "$OUT"
  assert_eq "[$1] the proof never ran" "0" "$(proofs_run)"
  same_record "[$1] the record is as it was" "$ROOT/proved-variant"
}
printf 'story: shelf\nexit: running\nfingerprint: none (a full run started and did not finish)\nchanged: no\n' > "$(record_of "$S")"
cp "$(record_of "$S")" "$ROOT/proved-variant"
cannot_finish "cut short" 4 "refused: the last full run did not finish; run it again"
recorded_as "fingerprint: taken" "fingerprint: none (not a git repository)"
cannot_finish "no fingerprint" 5 "cannot verify: the full run took no fingerprint (not a git repository)"
recorded_as "changed: no" "changed: unknown"
cannot_finish "changed unknown" 4 "refused: the last full run could not tell whether it changed the files it checks; run it again"
recorded_as "changed: no" "changed: yes"
cannot_finish "changed with no list" 4 "refused: the last full run changed the files it checks; run it again, so the run checks the files as they are"
recorded_as "end of record" ""
cannot_finish "cut-off record" 4 "refused: the full run record is incomplete; run it again"

begin_test "a passing run, a missing record and another story's record have nothing to prove"
settle; correct
for CODE in 0 3; do
  recorded_as "exit: 1" "exit: $CODE"
  cannot_finish "exit $CODE" 4 "refused: the last full run did not fail, so there is nothing to prove"
done
recorded_as "story: shelf" "story: another-shelf"
cannot_finish "another story" 4 "refused: no full run of this story on record"
rm "$(record_of "$S")"
proved "$COUNTING" tests/cart_test.sh
assert_eq "[missing] exits 4" "4" "$RC"
assert_has_line "[missing] says so" "refused: no full run of this story on record" "$OUT"
assert_eq "[missing] the proof never ran" "0" "$(proofs_run)"

begin_test "fresh with an index file accepts a proved record, and refuses an index that holds other content"
settle; correct
proved "$COUNTING" tests/cart_test.sh
assert_eq "the proof passes" "0" "$RC"
( cd "$P" && GIT_INDEX_FILE="$ROOT/proved.index" git read-tree HEAD && GIT_INDEX_FILE="$ROOT/proved.index" git add -A -- src tests ) > /dev/null 2>&1
run bash "$CHECK_PACKET" fresh "$S" "$P" "$M" "$ROOT/proved.index"
assert_eq "an index holding the proved test passes" "0" "$RC"
echo '# not what was proved' >> "$P/tests/cart_test.sh"
( cd "$P" && GIT_INDEX_FILE="$ROOT/proved.index" git add -- tests/cart_test.sh ) > /dev/null 2>&1
correct
run bash "$CHECK_PACKET" fresh "$S" "$P" "$M" "$ROOT/proved.index"
assert_eq "an index holding other content is refused" "4" "$RC"
assert_has_line "and named" "  tests/cart_test.sh" "$OUT"

begin_test "a full run that starts while the proof is running wins"
settle; correct
printf 'story: shelf\nexit: running\n' > "$ROOT/newer-record"
proved "cp '$ROOT/newer-record' .craft/.full-run.shelf" tests/cart_test.sh
assert_eq "exits 4" "4" "$RC"
assert_has_line "says why" "refused: the full run record changed while the proof ran" "$OUT"
same_record "the newer record is untouched" "$ROOT/newer-record"

begin_test "a new failed run after a proof is refused again"
settle; correct
proved "$COUNTING" tests/cart_test.sh
assert_eq "the proof passes" "0" "$RC"
echo 'grep -qx total=3 src/cart.ts' > "$P/tests/cart_test.sh"
build "$S" "$P" "$ROOT/proved-out"
assert_eq "the new run fails" "1" "$RC"
fresh "$S" "$P" "$M"
assert_eq "fresh refuses it" "4" "$RC"
assert_has_line "because the run failed" "refused: the last full run failed" "$OUT"

begin_test "a blank proof command, or no test file, is a bad call"
settle; correct
for BLANK in "" "   "; do
  proved "$BLANK" tests/cart_test.sh
  assert_eq "[$BLANK] exits 2" "2" "$RC"
  assert_has_line "[$BLANK] says why" "STOP: no proof command given" "$OUT"
done
proved true
assert_eq "no test file: exits 2" "2" "$RC"
assert_has_line "and prints the header, which describes proved" "  check-packet.sh proved <story-file> <project-dir> <proof-command> <test-file>..." "$OUT"

begin_test "a corrected test with spaces in its name is proved"
settle; echo 'exit 0' > "$P/tests/with space test.sh"
proved "sh 'tests/with space test.sh'" "tests/with space test.sh"
assert_eq "exits 0" "0" "$RC"

begin_test "a failed run that rewrote a file the commit lists is still refused after a proof"
P="$(new_project provedrewrite)"
mkdir -p "$P/.craft" "$P/tests"
S="$P/.craft/gen.md"
printf -- '---\nname: gen\ntitle: "Gen"\nstatus: active\n---\n\n# Story: Gen\n\n## Acceptance\n- [ ] ok\n\n## Chunks\n\n### Chunk 1: Ok\n\n**Run:**\n- `echo generated >> gen.txt`\n- `sh tests/gen_test.sh`\n' > "$S"
echo seed > "$P/gen.txt"; echo 'exit 1' > "$P/tests/gen_test.sh"
M="$ROOT/provedrewrite-list"; printf 'story: gen\ngen.txt\ntests/gen_test.sh\n' > "$M"
build "$S" "$P" "$ROOT/provedrewrite-out"
assert_eq "the full run fails" "1" "$RC"
echo 'exit 0 # corrected' > "$P/tests/gen_test.sh"
proved 'sh tests/gen_test.sh' tests/gen_test.sh
assert_eq "the proof passes" "0" "$RC"
fresh "$S" "$P" "$M"
assert_eq "fresh still refuses" "4" "$RC"
assert_has_line "because the run rewrote a listed file" "refused: the last full run changed the files it checks; run it again, so the run checks the files as they are" "$OUT"
assert_has_line "and names it" "  gen.txt" "$OUT"
echo ""

begin_test "a run that changes the files it checks is not a pass the commit can rest on"

P="$(new_project rewrites)"
mkdir -p "$P/.craft"
echo good > "$P/gen.txt"
cat > "$P/check.sh" <<'EOF'
grep -qx good gen.txt || { echo "gen.txt is not good"; exit 1; }
EOF
cat > "$P/gen.sh" <<'EOF'
echo broken > gen.txt
EOF
S="$P/.craft/rewrites.md"
cat > "$S" <<'EOF'
---
name: rewrites
title: "Rewrites"
status: active
---

# Story: Rewrites

## Acceptance
- [ ] gen.txt is good

## Chunks

### Chunk 1: Gen

**Run:**
- `sh check.sh`
- `sh gen.sh`

### Chunk 2: Retest

**Run:**
- `sh check.sh`
EOF
printf 'story: rewrites\ngen.txt\n' > "$P/.craft/.commit-manifest"
build "$S" "$P" "$ROOT/rewrites-out"
assert_eq "every command passed" "0" "$RC"
assert_contains_literal "the record lists the path the run changed" "gen.txt" "$(tr '\0' '\n' < "$(record_of "$S")" | sed -n '/^changed paths$/,$p')"
assert_has_line "the record says so" "changed: yes" "$(head -4 "$(record_of "$S")")"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$P/.craft/.commit-manifest"
assert_eq "fresh refuses a run that changed what it checked" "4" "$RC"
assert_contains_literal "and says to run it again" "refused: the last full run changed the files it checks; run it again" "$OUT"
build "$S" "$P" "$ROOT/rewrites-out"
assert_eq "run again, the check sees the rewritten file and fails" "1" "$RC"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$P/.craft/.commit-manifest"
assert_eq "and a failed run covers nothing" "4" "$RC"
echo good > "$P/gen.txt"; printf 'echo good > gen.txt\n' > "$P/gen.sh"
build "$S" "$P" "$ROOT/rewrites-out"
build "$S" "$P" "$ROOT/rewrites-out"
assert_has_line "a run that writes what is already there changes nothing" "changed: no" "$(head -4 "$(record_of "$S")")"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$P/.craft/.commit-manifest"
assert_eq "and covers the files" "0" "$RC"
echo ""

begin_test "a commit is judged on its own files: only a change to a listed path refuses it"

P="$(new_project ownfiles)"
mkdir -p "$P/.craft" "$P/dir"
echo one > "$P/mine.txt"; echo two > "$P/other.txt"; echo three > "$P/dir/inner.txt"
S="$P/.craft/ownfiles.md"
write_own_story() { # <command>: a story whose only Run command is the given one
  printf -- '---\nname: ownfiles\ntitle: "Own files"\nstatus: active\n---\n\n# Story: Own files\n\n## Acceptance\n- [ ] ok\n\n## Chunks\n\n### Chunk 1: Ok\n\n**Run:**\n- `%s`\n' "$1" > "$S"
}
M="$P/.craft/.commit-manifest"
printf 'story: ownfiles\nmine.txt\ndir\n' > "$M"

write_own_story 'echo changed > other.txt'
build "$S" "$P" "$ROOT/own-out"
assert_has_line "the record says the run changed something" "changed: yes" "$(head -4 "$(record_of "$S")")"
fresh "$S" "$P" "$M"
assert_eq "a run that changed a file the commit does not list does not refuse it" "0" "$RC"
echo two > "$P/other.txt"

write_own_story 'echo rewritten > mine.txt'
build "$S" "$P" "$ROOT/own-out"
fresh "$S" "$P" "$M"
assert_eq "a run that rewrote a listed file is refused" "4" "$RC"
assert_contains_literal "with the old first sentence" "refused: the last full run changed the files it checks; run it again" "$OUT"
assert_has_line "and names the file" "  mine.txt" "$OUT"
echo one > "$P/mine.txt"

write_own_story 'echo new > dir/added.txt'
build "$S" "$P" "$ROOT/own-out"
fresh "$S" "$P" "$M"
assert_eq "a file the run added inside a listed folder is refused" "4" "$RC"
assert_has_line "and named" "  dir/added.txt" "$OUT"
rm -f "$P/dir/added.txt"

write_own_story 'true'
build "$S" "$P" "$ROOT/own-out"
fresh "$S" "$P" "$M"
assert_eq "a run that changed nothing still covers the files" "0" "$RC"
printf 'story: ownfiles\nexit: 0\nfingerprint: taken\nchanged: yes\nend of record\n' > "$(record_of "$S")"
fresh "$S" "$P" "$M"
assert_eq "a record that says changed with no list of paths is refused" "4" "$RC"
assert_contains_literal "and says to run it again" "refused: the last full run changed the files it checks; run it again" "$OUT"
echo ""

# =====================================================================================
# The full-run record leaves every .craft out, so the commit-time check does too:
# a sub-project's tracked .craft file, named on its own or inside a listed folder,
# is never judged, and so never refused forever.
begin_test "at a monorepo top, a commit list that names a sub-project's .craft file is judged without it"
P="$(new_project subcraft)"
mkdir -p "$P/.craft/cycles/1-c/stories" "$P/apps/api/.craft/design" "$P/apps/api/src"
echo "tokens: 1" > "$P/apps/api/.craft/design/tokens.yaml"; echo b > "$P/apps/api/src/b.txt"
( cd "$P" && git add -A && git commit -q -m sub ) > /dev/null 2>&1
S="$P/.craft/cycles/1-c/stories/1-sub.md"; cp "$ROOT/one-story.md" "$S"
echo "tokens: 2" > "$P/apps/api/.craft/design/tokens.yaml"; echo more >> "$P/apps/api/src/b.txt"
M="$ROOT/subcraft-list"
printf 'story: 1-sub\napps/api/src/b.txt\napps/api/.craft/design/tokens.yaml\n' > "$M"
build "$S" "$P" "$ROOT/subcraft-out"
fresh "$S" "$P" "$M"
assert_eq "the commit's files are covered by the run" "0" "$RC"
assert_lacks "and the sub-project's .craft file is never called changed" "tokens.yaml" "$OUT"
printf 'story: 1-sub\napps/api\n' > "$M"
fresh "$S" "$P" "$M"
assert_eq "a listed folder that holds a sub-project's .craft is covered too" "0" "$RC"
echo more >> "$P/apps/api/src/b.txt"
fresh "$S" "$P" "$M"
assert_eq "while a product file in it changed since the run is still refused" "4" "$RC"
assert_has_line "and named" "  apps/api/src/b.txt" "$OUT"
echo ""

begin_test "an earlier pass never outlives a run that starts"

P="$(new_project oldpass)"
mkdir -p "$P/.craft" "$ROOT/oldpass-bin"
echo code > "$P/app.txt"
S="$P/.craft/oldpass.md"
cat > "$S" <<'EOF'
---
name: oldpass
title: "Old pass"
status: active
---

# Story: Old pass

## Acceptance
- [ ] it checks

## Chunks

### Chunk 1: Check

**Run:**
- `checker`
EOF
printf 'story: oldpass\napp.txt\n' > "$P/.craft/.commit-manifest"
printf '#!/bin/sh\necho ok\n' > "$ROOT/oldpass-bin/checker"; chmod +x "$ROOT/oldpass-bin/checker"
OUT="$(PATH="$ROOT/oldpass-bin:$PATH" bash "$CHECK_PACKET" build "$S" "$P" "$ROOT/oldpass-out" 2>&1)"; RC=$?
assert_eq "the first run passes" "0" "$RC"
printf '#!/bin/sh\ncat .craft/.full-run.oldpass > during.txt; echo down >&2; exit 1\n' > "$ROOT/oldpass-bin/checker"
OUT="$(PATH="$ROOT/oldpass-bin:$PATH" bash "$CHECK_PACKET" build "$S" "$P" "$ROOT/oldpass-out" 2>&1)"; RC=$?
assert_has_line "while a run is going, the record says it has not finished" "exit: running" "$(cat "$P/during.txt" 2>/dev/null)"
assert_has_line "after the failed run, the record holds its failure" "exit: 1" "$(head -2 "$(record_of "$S")")"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$P/.craft/.commit-manifest"
assert_eq "the earlier pass no longer covers the files" "4" "$RC"
rm -f "$P/during.txt"
printf '#!/bin/sh\necho ok\n' > "$ROOT/oldpass-bin/checker"
chmod 555 "$P/.craft"
if [ -w "$P/.craft" ]; then
  echo "  (skipped: this user can write a folder with no write permission)"
else
  OUT="$(PATH="$ROOT/oldpass-bin:$PATH" bash "$CHECK_PACKET" build "$S" "$P" "$ROOT/oldpass-out" 2>&1)"; RC=$?
  assert_eq "with .craft/ locked, the record is still written in place" "0" "$RC"
  assert_has_line "and holds the new run" "exit: 0" "$(head -2 "$(record_of "$S")")"
  chmod 755 "$P/.craft"; rm -f "$(record_of "$S")"; chmod 555 "$P/.craft"
  OUT="$(PATH="$ROOT/oldpass-bin:$PATH" bash "$CHECK_PACKET" build "$S" "$P" "$ROOT/oldpass-out" 2>&1)"; RC=$?
  assert_eq "a record that cannot be written at all is a tool error" "2" "$RC"
  assert_contains_literal "and build says so" "STOP: could not write the full-run record" "$OUT"
fi
chmod 755 "$P/.craft"
echo ""

begin_test "a record that cannot be written to the out folder is a tool error, not a failed command"

P="$(new_project nowrite)"
mkdir -p "$P/.craft" "$ROOT/nowrite-bin"
S="$P/.craft/nowrite.md"
printf -- '---\nname: nowrite\ntitle: "No write"\nstatus: active\n---\n\n# Story: No write\n\n## Acceptance\n- [ ] ok\n\n## Chunks\n\n### Chunk 1: Check\n\n**Run:**\n- `checker`\n' > "$S"
printf '#!/bin/sh\nmkdir -p "%s/nowrite-out/record.new"\necho ok\n' "$ROOT" > "$ROOT/nowrite-bin/checker"; chmod +x "$ROOT/nowrite-bin/checker"
OUT="$(PATH="$ROOT/nowrite-bin:$PATH" bash "$CHECK_PACKET" build "$S" "$P" "$ROOT/nowrite-out" 2>&1)"; RC=$?
assert_eq "a record the out folder refuses is a tool error, exit 2" "2" "$RC"
assert_contains_literal "and build says so" "STOP: could not write the full-run record" "$OUT"
echo ""

begin_test "a run that could not see the files before its commands never reads as unchanged"

P="$(new_project unseenbefore)"
mkdir -p "$P/.craft"
echo good > "$P/gen.txt"; echo secret > "$P/locked.txt"; chmod 000 "$P/locked.txt"
printf 'grep -qx good gen.txt || exit 1\n' > "$P/check.sh"
printf 'echo broken > gen.txt\n' > "$P/gen.sh"
S="$P/.craft/unseen.md"
printf -- '---\nname: unseen\ntitle: "Unseen"\nstatus: active\n---\n\n# Story: Unseen\n\n## Acceptance\n- [ ] gen.txt is good\n\n## Chunks\n\n### Chunk 1: Gen\n\n**Run:**\n- `chmod 644 locked.txt`\n- `sh check.sh`\n- `sh gen.sh`\n' > "$S"
printf 'story: unseen\ngen.txt\n' > "$P/.craft/.commit-manifest"
if [ -r "$P/locked.txt" ]; then
  echo "  (skipped: this user can read a file with no permissions)"
else
  build "$S" "$P" "$ROOT/unseen-out"
  assert_has_line "the record cannot say it changed nothing" "changed: unknown" "$(head -4 "$(record_of "$S")")"
  run bash "$CHECK_PACKET" fresh "$S" "$P" "$P/.craft/.commit-manifest"
  assert_eq "fresh refuses it" "4" "$RC"
  assert_contains_literal "and says to run it again" "could not tell whether it changed the files it checks" "$OUT"
fi
chmod 644 "$P/locked.txt" 2>/dev/null
echo ""

begin_test "fresh, called on its own, refuses a manifest line that is not a plain path"

P="$(new_project plainpaths)"
mkdir -p "$P/.craft" "$P/dir"
echo v1 > "$P/dir/a.txt"
S="$P/.craft/plain.md"
printf -- '---\nname: plain\ntitle: "Plain"\nstatus: active\n---\n\n# Story: Plain\n\n## Acceptance\n- [ ] ok\n\n## Chunks\n\n### Chunk 1: Ok\n\n**Run:**\n- `true`\n' > "$S"
build "$S" "$P" "$ROOT/plain-out"
echo edited > "$P/dir/a.txt"
for FORM in 'dir/./a.txt' 'dir//a.txt' 'dir/../dir/a.txt' '/dir/a.txt'; do
  printf 'story: plain\n%s\n' "$FORM" > "$ROOT/plain-manifest"
  run bash "$CHECK_PACKET" fresh "$S" "$P" "$ROOT/plain-manifest"
  assert_eq "[$FORM] is refused, exit 5" "5" "$RC"
done
printf 'story: plain\n./dir/a.txt\n' > "$ROOT/plain-manifest"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$ROOT/plain-manifest"
assert_eq "./dir/a.txt is dir/a.txt, and its edit is caught" "4" "$RC"
echo ""

begin_test "a record cut off before its end is never read as whole"

P="$(new_project cutoff)"
mkdir -p "$P/.craft"
echo a > "$P/a.txt"; echo z > "$P/z.txt"
( cd "$P" && git add . && git commit -qm files ) >/dev/null 2>&1
S="$P/.craft/cutoff.md"
printf -- '---\nname: cutoff\ntitle: "Cutoff"\nstatus: active\n---\n\n# Story: Cutoff\n\n## Acceptance\n- [ ] ok\n\n## Chunks\n\n### Chunk 1: Ok\n\n**Run:**\n- `true`\n' > "$S"
build "$S" "$P" "$ROOT/cutoff-out"
assert_eq "the whole record ends with its end line" "end of record" "$(tail -c 14 "$(record_of "$S")")"
cp "$(record_of "$S")" "$ROOT/cutoff-full"
printf 'story: cutoff\nz.txt\n' > "$ROOT/cutoff-manifest"
python3 -c "
import sys
data = open(sys.argv[1], 'rb').read()
cut = data.index(b'a.txt\0') + len(b'a.txt\0')
open(sys.argv[2], 'wb').write(data[:cut])
" "$ROOT/cutoff-full" "$(record_of "$S")"
rm "$P/z.txt"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$ROOT/cutoff-manifest"
assert_eq "cut before z.txt, then z.txt deleted: refused" "4" "$RC"
assert_contains_literal "because the record is incomplete" "the full run record is incomplete" "$OUT"
cp "$ROOT/cutoff-full" "$(record_of "$S")"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$ROOT/cutoff-manifest"
assert_eq "the whole record still catches the deletion" "4" "$RC"
echo ""

begin_test "fresh never reads an index git cannot read as one with no entry for a deleted file"

P="$(new_project unreadable)"
mkdir -p "$P/.craft"
echo g > "$P/gone.txt"
( cd "$P" && git add . && git commit -qm files ) >/dev/null 2>&1
S="$P/.craft/unreadable.md"
printf -- '---\nname: unreadable\ntitle: "Unreadable"\nstatus: active\n---\n\n# Story: Unreadable\n\n## Acceptance\n- [ ] ok\n\n## Chunks\n\n### Chunk 1: Ok\n\n**Run:**\n- `true`\n' > "$S"
rm "$P/gone.txt"
build "$S" "$P" "$ROOT/unreadable-out"
printf 'story: unreadable\ngone.txt\n' > "$ROOT/unreadable-manifest"
echo garbage > "$ROOT/unreadable.index"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$ROOT/unreadable-manifest" "$ROOT/unreadable.index"
assert_eq "a garbage index handed to fresh is a tool error, exit 2" "2" "$RC"
assert_contains_literal "and fresh says git cannot read it" "STOP: git cannot read the index" "$OUT"
cp "$P/.git/index" "$ROOT/unreadable-good.index"
echo garbage > "$P/.git/index"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$ROOT/unreadable-manifest"
assert_eq "a project index git cannot read is the same tool error" "2" "$RC"
cp "$ROOT/unreadable-good.index" "$P/.git/index"
run bash "$CHECK_PACKET" fresh "$S" "$P" "$ROOT/unreadable-manifest" "$ROOT/unreadable-good.index"
assert_eq "a readable index that still holds the deleted file is refused" "4" "$RC"
( cd "$P" && GIT_INDEX_FILE="$ROOT/unreadable-good.index" git rm --cached -q gone.txt ) >/dev/null 2>&1
run bash "$CHECK_PACKET" fresh "$S" "$P" "$ROOT/unreadable-manifest" "$ROOT/unreadable-good.index"
assert_eq "a readable index that records the deletion passes" "0" "$RC"
echo ""

finish_tests

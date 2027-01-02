#!/bin/bash
# test-story-rules.sh - A story hands the planner and the builder the rules
# its sources bring; a story with no special source hands them nothing.
#
# story-rules.sh is the one place those two agents learn what a story
# carries (a mockup, decisions in its header, planning sources, a Motion
# line), plus two things about the work itself: an empty project and a user
# interface. This file checks what the script does, never how a rule is
# worded:
#   - a story with no source prints nothing, so the common path stays silent;
#   - each source prints its checked facts and only that reader's rules;
#   - each source prints whether or not another one did;
#   - a source that cannot do its job says so, the others still print, and
#     the exit code is 1, so a failed check never looks like "nothing applies";
#   - the planner, the builder and the build launch still reach the script.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

RULES_SCRIPT="$SCRIPTS_DIR/story-rules.sh"
REFS="$PLUGIN_ROOT/commands/references"

echo "=== test-story-rules.sh ==="
echo ""

TEST_DIR=$(create_test_dir)
STORIES="$TEST_DIR/.craft/cycles/1-demo/stories"
mkdir -p "$STORIES" "$TEST_DIR/.craft/mockups/2026-01-02-hero" \
  "$TEST_DIR/.craft/decisions/approved" "$TEST_DIR/.craft/decisions/archive" "$TEST_DIR/.craft/design"
echo "<html></html>" > "$TEST_DIR/.craft/mockups/2026-01-02-hero/mockup.html"
# A project with code in it: the empty-project rules stay out of every test
# below that is about something else.
echo "{}" > "$TEST_DIR/package.json"

printf '%s\n' "---" "type: decision" "status: accepted" "created: 2026-02-01" "---" "# Open ruling" \
  > "$TEST_DIR/.craft/decisions/approved/2026-02-01-open-ruling.md"
printf '%s\n' "---" "type: decision" "status: accepted" "created: 2026-03-01" "disposition: crafted" "---" "# Built ruling" \
  > "$TEST_DIR/.craft/decisions/approved/2026-03-01-built-ruling.md"
printf '%s\n' "---" "type: decision" "status: deprecated" "---" "# Old ruling" \
  > "$TEST_DIR/.craft/decisions/archive/2026-01-01-old-ruling.md"

# write_story <file> <extra frontmatter lines or empty> <body>
write_story() {
  local file="$1" extra="$2" body="$3"
  {
    echo "---"
    echo "name: demo"
    [ -n "$extra" ] && printf '%s\n' "$extra"
    echo "status: planning"
    echo "---"
    echo ""
    echo "# Story: Demo"
    echo ""
    printf '%s\n' "$body"
  } > "$file"
}

TABLE='## Visual Direction

**Element Binding Table**
| Part | Role/State | Token | Value/Source |
|------|------------|-------|--------------|
| hero | surface | primary | mockup `#hero` |
| title | on-surface | TBD | mockup `#hero h1` |
| pulse | resting | - | mockup `#pulse` |

## Chunks

### Chunk 1: Hero

| Part | Role/State | Token | Value/Source |
|------|------------|-------|--------------|
| a row inside the plan | x | y | z |'

# run_rules <story> <role> - sets OUT and RC
run_rules() {
  set +e
  OUT=$(bash "$RULES_SCRIPT" "$1" "$2" 2>&1)
  RC=$?
  set -e
}

# rules_part <rules file> <role> - the text the script should print for that reader
rules_part() {
  awk -v want="## $2" '$0 == want { on = 1; next } /^## / { on = 0 } on' "$REFS/$1" | sed '/./,$!d'
}

# first_rule <rules file> <role> - that part's first bullet, enough to tell the parts apart
first_rule() {
  rules_part "$1" "$2" | grep -m1 '^- '
}

begin_test "a story with no special source prints nothing"
write_story "$STORIES/1-plain.md" "" "## Spark"
run_rules "$STORIES/1-plain.md" planner
assert_eq "exit code is 0" "0" "$RC"
assert_eq "output is empty" "" "$OUT"

begin_test "empty mockup and decisions fields print nothing"
write_story "$STORIES/2-empty.md" "mockup:
decisions: []" "## Spark"
run_rules "$STORIES/2-empty.md" builder
assert_eq "exit code is 0" "0" "$RC"
assert_eq "output is empty for the builder" "" "$OUT"
run_rules "$STORIES/2-empty.md" planner
assert_eq "output is empty for the planner" "" "$OUT"

begin_test "a mockup story gives the planner the mockup file and the planner's rules"
write_story "$STORIES/3-mockup.md" "mockup: 2026-01-02-hero" "## Visual Direction"
run_rules "$STORIES/3-mockup.md" planner
assert_eq "exit code is 0" "0" "$RC"
assert_contains_literal "names the mockup file it found" "- mockup file: $TEST_DIR/.craft/mockups/2026-01-02-hero/mockup.html" "$OUT"
assert_contains "says the story has no binding table" "binding table: none in this story" "$OUT"
assert_contains_literal "carries the planner's part" "$(first_rule mockup-story-rules.md planner)" "$OUT"
assert_not_contains "leaves the builder's part out" "$(first_rule mockup-story-rules.md builder | cut -c1-40)" "$OUT"

begin_test "the same story gives the builder only the builder's rules"
run_rules "$STORIES/3-mockup.md" builder
assert_eq "exit code is 0" "0" "$RC"
assert_contains_literal "carries the builder's part" "$(first_rule mockup-story-rules.md builder)" "$OUT"
assert_not_contains "leaves the planner's part out" "$(first_rule mockup-story-rules.md planner | cut -c1-40)" "$OUT"
assert_not_contains "leaves the binding table to the planner" "binding table" "$OUT"

begin_test "the mockup field may be a path to the record folder, or quoted"
write_story "$STORIES/4-path.md" "mockup: .craft/mockups/2026-01-02-hero" "## Visual Direction"
run_rules "$STORIES/4-path.md" planner
assert_contains_literal "a path resolves to the same mockup file" "- mockup file: $TEST_DIR/.craft/mockups/2026-01-02-hero/mockup.html" "$OUT"
write_story "$STORIES/5-quoted.md" 'mockup: "2026-01-02-hero"' "## Visual Direction"
run_rules "$STORIES/5-quoted.md" planner
assert_contains_literal "a quoted name resolves to the same mockup file" "- mockup file: $TEST_DIR/.craft/mockups/2026-01-02-hero/mockup.html" "$OUT"

begin_test "a mockup whose file is gone is called out, and the mockup rules are held back"
write_story "$STORIES/6-gone.md" "mockup: 2026-09-09-not-there" "## Visual Direction"
run_rules "$STORIES/6-gone.md" builder
assert_eq "exit code is 0" "0" "$RC"
assert_contains "names the missing file" "MOCKUP FILE MISSING: $TEST_DIR/.craft/mockups/2026-09-09-not-there/mockup.html" "$OUT"
assert_contains "tells the builder to stop and report it" "Stop and report this under Not done" "$OUT"
assert_not_contains "holds the builder's rules back" "$(first_rule mockup-story-rules.md builder | cut -c1-40)" "$OUT"
run_rules "$STORIES/6-gone.md" planner
assert_contains "tells the planner to list a blocker" "List this as a Critical Blocker" "$OUT"

begin_test "a mockup story's binding table is counted above the plan only, under either heading"
write_story "$STORIES/7-table.md" "mockup: 2026-01-02-hero" "$TABLE"
run_rules "$STORIES/7-table.md" planner
assert_contains "counts three rows and the TBD row" "binding table: 3 rows, 1 marked TBD" "$OUT"
write_story "$STORIES/8-element.md" "mockup: 2026-01-02-hero" '## Visual Direction

| Element | Mockup selector | Spec |
|---|---|---|
| Dialog | `.dialog` | 460px |
| Title | `.title` | 20px |'
run_rules "$STORIES/8-element.md" planner
assert_contains "a table headed Element counts too" "binding table: 2 rows, 0 marked TBD" "$OUT"
write_story "$STORIES/8b-table-only.md" "" "$TABLE"
run_rules "$STORIES/8b-table-only.md" planner
assert_eq "a binding table alone prints nothing" "" "$OUT"

begin_test "decision records are looked up: open, built, retired and missing"
write_story "$STORIES/9-records.md" "decisions: [2026-02-01-open-ruling, 2026-03-01-built-ruling, 2026-01-01-old-ruling, 2026-04-04-never-written]" "## Spark"
run_rules "$STORIES/9-records.md" planner
assert_eq "exit code is 0" "0" "$RC"
assert_contains_literal "an open record shows its file and date" "- record: $TEST_DIR/.craft/decisions/approved/2026-02-01-open-ruling.md (ruled 2026-02-01)" "$OUT"
assert_contains "a built record is marked frozen" "2026-03-01-built-ruling.md (ruled 2026-03-01; frozen, already built)" "$OUT"
assert_contains "a retired record is called out" "RECORD RETIRED: 2026-01-01-old-ruling" "$OUT"
assert_contains "a missing record is called out" "RECORD NOT FOUND: 2026-04-04-never-written" "$OUT"
assert_contains_literal "carries the decision record rules" "$(first_rule decision-record-story-rules.md planner)" "$OUT"
run_rules "$STORIES/9-records.md" builder
assert_eq "the builder gets nothing for decision records" "" "$OUT"

begin_test "a decisions list written one item per line is read the same way"
write_story "$STORIES/10-records-list.md" "decisions:
  - 2026-02-01-open-ruling
  - 2026-03-01-built-ruling" "## Spark"
run_rules "$STORIES/10-records-list.md" planner
assert_contains "first item found" "2026-02-01-open-ruling.md (ruled 2026-02-01)" "$OUT"
assert_contains "second item found" "2026-03-01-built-ruling.md (ruled 2026-03-01; frozen, already built)" "$OUT"

begin_test "a record named with its folder or its .md ending is still found"
write_story "$STORIES/10a-record-path.md" "decisions: [approved/2026-02-01-open-ruling.md]" "## Spark"
run_rules "$STORIES/10a-record-path.md" planner
assert_contains "the record is found" "2026-02-01-open-ruling.md (ruled 2026-02-01)" "$OUT"
assert_not_contains "and not reported missing" "RECORD NOT FOUND" "$OUT"

begin_test "a decision written out in the header is listed, never looked up as a record"
write_story "$STORIES/10b-written.md" 'decisions:
  - "Both address forms get the field; see Scope"
  - 2026-02-01-open-ruling' "## Spark"
run_rules "$STORIES/10b-written.md" planner
assert_eq "exit code is 0" "0" "$RC"
assert_contains "the sentence is listed whole" "^- Both address forms get the field; see Scope$" "$OUT"
assert_not_contains "no word of it is looked up as a record" "RECORD NOT FOUND" "$OUT"
assert_contains "the record beside it is still looked up" "2026-02-01-open-ruling.md (ruled 2026-02-01)" "$OUT"
assert_contains_literal "carries the rule for written decisions" "$(rules_part decision-record-story-rules.md "planner, decisions written in the header" | grep -m1 '^- ')" "$OUT"

begin_test "a comment after a decisions list is not read as part of a record's name"
write_story "$STORIES/10c-list-comment.md" "decisions: [2026-02-01-open-ruling, 2026-03-01-built-ruling] # both ruled in spring" "## Spark"
run_rules "$STORIES/10c-list-comment.md" planner
assert_contains "the first record is found" "2026-02-01-open-ruling.md (ruled 2026-02-01)" "$OUT"
assert_contains "the last record is found" "2026-03-01-built-ruling.md (ruled 2026-03-01; frozen, already built)" "$OUT"
assert_not_contains "the comment is not listed as a written decision" "both ruled in spring" "$OUT"
write_story "$STORIES/10d-item-comment.md" "decisions:
  - 2026-02-01-open-ruling # the spring one
  - 2026-03-01-built-ruling" "## Spark"
run_rules "$STORIES/10d-item-comment.md" planner
assert_contains "a record with a comment on its own line is found" "2026-02-01-open-ruling.md (ruled 2026-02-01)" "$OUT"
assert_not_contains "that comment is not listed as a written decision" "the spring one" "$OUT"

begin_test "a decisions field that says there are none prints nothing"
for empty_word in none '~' null; do
  write_story "$STORIES/10f-no-decisions.md" "decisions: $empty_word" "## Spark"
  run_rules "$STORIES/10f-no-decisions.md" planner
  assert_eq "exit code is 0 for '$empty_word'" "0" "$RC"
  assert_eq "output is empty for '$empty_word'" "" "$OUT"
done
write_story "$STORIES/10g-none-beside-record.md" "decisions: [none, 2026-02-01-open-ruling]" "## Spark"
run_rules "$STORIES/10g-none-beside-record.md" planner
assert_contains "a record listed beside it is still looked up" "2026-02-01-open-ruling.md (ruled 2026-02-01)" "$OUT"
assert_not_contains "and nothing is reported missing" "RECORD NOT FOUND" "$OUT"

begin_test "a hash mark inside a quoted decision is kept"
write_story "$STORIES/10e-hash-in-sentence.md" 'decisions:
  - "Ship issue #12 first, then the rest"
  - 2026-02-01-open-ruling' "## Spark"
run_rules "$STORIES/10e-hash-in-sentence.md" planner
assert_contains "the sentence is listed whole" "^- Ship issue #12 first, then the rest$" "$OUT"
assert_contains "the record beside it is still looked up" "2026-02-01-open-ruling.md (ruled 2026-02-01)" "$OUT"

begin_test "a Motion line brings the catalog rules, unless a mockup settles the motion"
write_story "$STORIES/11-motion.md" "" '## Visual Direction

**Motion:** card lifts on hover'
run_rules "$STORIES/11-motion.md" planner
assert_contains "falls back to the plugin's catalog when the project has none" "motion catalog: .*templates/craft/design/animations.md" "$OUT"
assert_contains_literal "carries the planner's motion rules" "$(first_rule motion-story-rules.md planner)" "$OUT"
echo "# catalog" > "$TEST_DIR/.craft/design/animations.md"
run_rules "$STORIES/11-motion.md" planner
assert_contains_literal "prefers the project's own catalog" "- motion catalog: $TEST_DIR/.craft/design/animations.md" "$OUT"
run_rules "$STORIES/11-motion.md" builder
assert_contains_literal "carries the builder's motion rules" "$(first_rule motion-story-rules.md builder)" "$OUT"
assert_not_contains "leaves the catalog to the planner" "motion catalog" "$OUT"
write_story "$STORIES/11b-motion-bullet.md" "" '## Visual Direction

- **Motion:** card lifts on hover'
run_rules "$STORIES/11b-motion-bullet.md" planner
assert_contains "a Motion line written as a bullet is found" "motion catalog:" "$OUT"
write_story "$STORIES/11c-motion-note.md" "" '## Visual Direction

**Motion (all GPU-safe):** card lifts on hover'
run_rules "$STORIES/11c-motion-note.md" planner
assert_contains "a Motion label carrying a note is found" "motion catalog:" "$OUT"
write_story "$STORIES/11d-motion-none.md" "" '## Visual Direction

- **Motion:** none, the page is static'
run_rules "$STORIES/11d-motion-none.md" planner
assert_eq "a Motion line that says none prints nothing" "" "$OUT"
write_story "$STORIES/12-motion-mockup.md" "mockup: 2026-01-02-hero" '## Visual Direction

**Motion:** card lifts on hover'
run_rules "$STORIES/12-motion-mockup.md" planner
assert_not_contains "a mockup story gets no catalog rules" "motion catalog" "$OUT"

begin_test "a Motion line with nothing on it brings no rules"
write_story "$STORIES/40-motion-empty.md" "" "## Visual Direction

**Motion:**
"
run_rules "$STORIES/40-motion-empty.md" planner
assert_eq "an empty Motion line prints nothing for the planner" "" "$OUT"
run_rules "$STORIES/40-motion-empty.md" builder
assert_eq "and nothing for the builder" "" "$OUT"
write_story "$STORIES/41-motion-placeholder.md" "" "## Visual Direction

**Motion:** [Animation spec]
"
run_rules "$STORIES/41-motion-placeholder.md" planner
assert_eq "the template's placeholder prints nothing" "" "$OUT"
write_story "$STORIES/42-motion-real.md" "" "## Visual Direction

**Motion:** fade in over 200ms
"
run_rules "$STORIES/42-motion-real.md" planner
assert_contains "a Motion line that says something still brings the rules" "^This story has a Motion line" "$OUT"

begin_test "planning sources bring the citation rules"
write_story "$STORIES/13-concept.md" "source_concept: /plans/concept-08.md" '## Reference Materials

- `/plans/concept-08.md` (`## Locked decisions`)
- `/plans/active.md` (`## Recent state changes`)'
run_rules "$STORIES/13-concept.md" planner
assert_contains "names the planning concept" "written from a planning concept: /plans/concept-08.md" "$OUT"
assert_contains "counts the citations" "Reference Materials: 2 entries" "$OUT"
assert_contains "notes the planning log" "cites a planning log" "$OUT"
assert_contains_literal "carries the citation rules" "$(first_rule citation-story-rules.md planner)" "$OUT"
write_story "$STORIES/14-concept-bare.md" "source_concept: /plans/concept-08.md" "## Spark"
run_rules "$STORIES/14-concept-bare.md" planner
assert_contains "a concept story that cites nothing is called out" "NO REFERENCE MATERIALS" "$OUT"
write_story "$STORIES/15-research.md" "" '## Reference Materials

- `.craft/research/sync/_plan.md` -> "Convergence Points"'
run_rules "$STORIES/15-research.md" planner
assert_contains "a research citation alone is enough" "cites research" "$OUT"
write_story "$STORIES/15b-refs-below-plan.md" "" '## Chunks

### Chunk 1: Thing

## Reference Materials

- `.craft/research/sync/_plan.md` -> "Convergence Points"'
run_rules "$STORIES/15b-refs-below-plan.md" planner
assert_contains "citations that sit below the plan are still seen" "cites research" "$OUT"
write_story "$STORIES/16-plain-refs.md" "" '## Reference Materials

- `src/app.ts:10-20`'
run_rules "$STORIES/16-plain-refs.md" planner
assert_eq "ordinary code citations print nothing" "" "$OUT"

begin_test "the story template's own Reference Materials comment is never read as citations"
TEMPLATE_REFS=$(awk '/^## Reference Materials/ { on = 1 } /^## Chunks/ { on = 0 } on' "$PLUGIN_ROOT/templates/story-full.md")
assert_contains "the template still ships dashed example lines in a comment" "^[[:space:]]*- .*active\.md" "$TEMPLATE_REFS"
write_story "$STORIES/17-template-only.md" "" "$TEMPLATE_REFS"
run_rules "$STORIES/17-template-only.md" planner
assert_eq "a story holding only the template comment prints nothing" "" "$OUT"
write_story "$STORIES/18-template-concept.md" "source_concept: /plans/concept-08.md" "$TEMPLATE_REFS"
run_rules "$STORIES/18-template-concept.md" planner
assert_contains "a concept story holding only the comment is still called out as citing nothing" "NO REFERENCE MATERIALS" "$OUT"
assert_not_contains "and is not said to cite a planning log" "cites a planning log" "$OUT"
write_story "$STORIES/19-template-plus-one.md" "source_concept: /plans/concept-08.md" "$TEMPLATE_REFS
- \`/plans/concept-08.md\` (\`## Locked decisions\`)"
run_rules "$STORIES/19-template-plus-one.md" planner
assert_contains "a real citation under the comment is the only one counted" "Reference Materials: 1 entries" "$OUT"
write_story "$STORIES/19b-one-line-comment.md" "" '## Reference Materials
<!-- - see active.md for how to cite -->
- `src/app.ts:10-20`'
run_rules "$STORIES/19b-one-line-comment.md" planner
assert_eq "a comment on one line is skipped too" "" "$OUT"
write_story "$STORIES/19c-opener-as-text.md" "source_concept: /plans/concept-08.md" '## Reference Materials

- `templates/story-full.md` (the `<!--` marker that opens its instructions)
- `/plans/active.md` (`## Recent state changes`)
- `.craft/research/sync/_plan.md` -> "Convergence Points"'
run_rules "$STORIES/19c-opener-as-text.md" planner
assert_contains "a comment opener written as text hides no citation after it" "Reference Materials: 3 entries" "$OUT"
assert_contains "the planning log after it is still seen" "cites a planning log" "$OUT"
assert_contains "the research after it is still seen" "cites research" "$OUT"
write_story "$STORIES/19d-never-closed.md" "source_concept: /plans/concept-08.md" '## Reference Materials

- `src/app.ts:10-20`
<!-- a note nobody closed
- `/plans/active.md` (`## Recent state changes`)'
run_rules "$STORIES/19d-never-closed.md" planner
assert_contains "a comment that is never closed hides no citation after it" "Reference Materials: 2 entries" "$OUT"
assert_contains "and the planning log after it is still seen" "cites a planning log" "$OUT"

begin_test "an empty project tells the planner to set it up first, and only then"
EMPTY_DIR=$(mktemp -d)
mkdir -p "$EMPTY_DIR/.craft/backlog" "$EMPTY_DIR/.craft/mockups/2026-01-02-hero"
echo "<html></html>" > "$EMPTY_DIR/.craft/mockups/2026-01-02-hero/mockup.html"
echo "# readme" > "$EMPTY_DIR/README.md"
write_story "$EMPTY_DIR/.craft/backlog/a.md" "" "## Spark"
run_rules "$EMPTY_DIR/.craft/backlog/a.md" planner
assert_eq "exit code is 0" "0" "$RC"
assert_contains "says the project has no code" "^This project has no code yet" "$OUT"
assert_contains_literal "carries the empty-project rules" "$(first_rule empty-project-story-rules.md planner)" "$OUT"
run_rules "$EMPTY_DIR/.craft/backlog/a.md" builder
assert_eq "the builder gets nothing for an empty project" "" "$OUT"
write_story "$EMPTY_DIR/.craft/backlog/b.md" "mockup: 2026-01-02-hero" "## Visual Direction"
run_rules "$EMPTY_DIR/.craft/backlog/b.md" planner
assert_not_contains "a mockup story leaves the empty project to the mockup rules" "This project has no code yet" "$OUT"
mkdir "$EMPTY_DIR/src"
run_rules "$EMPTY_DIR/.craft/backlog/a.md" planner
assert_eq "a folder the check does not know means the project is not empty" "" "$OUT"
rm -rf "$EMPTY_DIR"

begin_test "a project inside a larger repository is never called empty"
REPO_DIR=$(mktemp -d)
git -C "$REPO_DIR" init -q
mkdir -p "$REPO_DIR/apps/web/.craft/backlog"
write_story "$REPO_DIR/apps/web/.craft/backlog/a.md" "" "## Spark"
run_rules "$REPO_DIR/apps/web/.craft/backlog/a.md" planner
assert_eq "the planner gets nothing" "" "$OUT"
rm -rf "$REPO_DIR"

begin_test "a user-interface story gives the builder the interface rules"
write_story "$STORIES/18-ui.md" "type: ui" "## Spark"
run_rules "$STORIES/18-ui.md" builder
assert_eq "exit code is 0" "0" "$RC"
assert_contains "says why it counts as a user interface" "^- the story.s type is ui$" "$OUT"
assert_contains_literal "carries the interface rules" "$(first_rule ui-story-rules.md builder)" "$OUT"
run_rules "$STORIES/18-ui.md" planner
assert_eq "the planner gets nothing for the story's type" "" "$OUT"
run_rules "$STORIES/3-mockup.md" builder
assert_contains "a mockup counts as a user interface" "^- the story names a mockup$" "$OUT"
assert_contains_literal "the mockup rules still print beside them" "$(first_rule mockup-story-rules.md builder)" "$OUT"
run_rules "$STORIES/8b-table-only.md" builder
assert_contains "a binding table counts as a user interface" "^- the story has a Visual Direction binding table$" "$OUT"
write_story "$STORIES/19-backend.md" "type: technical" "## Spark"
run_rules "$STORIES/19-backend.md" builder
assert_eq "a story with none of the three prints nothing" "" "$OUT"

# --- The orchestrator's check: a settled look that has not reached the table ---
PLANNED='## Visual Direction

## Chunks

### Chunk 1: The page

**Contracts:**
- Hero [visual-source: mockup `#hero`]'

begin_test "the orchestrator hears nothing about a story with its table, with no settled look, or already planned"
run_rules "$STORIES/1-plain.md" orchestrator
assert_eq "a plain story: exit code is 0" "0" "$RC"
assert_eq "a plain story prints nothing" "" "$OUT"
write_story "$STORIES/20-mockup-table.md" "mockup: 2026-01-02-hero" "$TABLE"
run_rules "$STORIES/20-mockup-table.md" orchestrator
assert_eq "a mockup story that has its table prints nothing" "" "$OUT"
write_story "$STORIES/20-busy.md" "decisions: [2026-02-01-open-ruling]
source_concept: thing" "## Visual Direction

**Motion:** fade in

A confirmation dialog before saving."
run_rules "$STORIES/20-busy.md" orchestrator
assert_eq "the planner's and builder's blocks never print for it" "" "$OUT"
assert_eq "exit code is 0" "0" "$RC"
write_story "$STORIES/20-planned.md" "mockup: 2026-01-02-hero" "$PLANNED"
run_rules "$STORIES/20-planned.md" orchestrator
assert_eq "a planned mockup story with no table prints nothing" "" "$OUT"
write_story "$STORIES/20-done.md" "mockup: 2026-01-02-hero" "## Spark"
perl -pi -e 's/^status: planning$/status: complete/' "$STORIES/20-done.md"
run_rules "$STORIES/20-done.md" orchestrator
assert_eq "a finished mockup story with no table prints nothing" "" "$OUT"
run_rules "$STORIES/20-planned.md" builder
assert_contains "the builder still gets the mockup for a planned story" "^- mockup file: " "$OUT"

begin_test "an unplanned mockup story with no usable table gives the orchestrator the facts and the rules"
write_story "$STORIES/21-mockup-bare.md" "mockup: 2026-01-02-hero" "## Visual Direction

**Vibe:** calm"
run_rules "$STORIES/21-mockup-bare.md" orchestrator
assert_eq "exit code is 0" "0" "$RC"
assert_contains "says the table is missing" "^This story was built from a mockup and has no binding table" "$OUT"
assert_contains "names the mockup file" "^- mockup file: .*/2026-01-02-hero/mockup.html$" "$OUT"
assert_contains "says there is no record beside it" "^- mockup record: none beside the mockup$" "$OUT"
assert_contains "says once that the look is settled" "^Offer this story no visual options" "$OUT"
assert_contains_literal "carries the orchestrator's mockup rules" "$(first_rule settled-look-story-rules.md 'orchestrator, mockup')" "$OUT"
assert_not_contains "never points into the story-creation flow" "story-from-mockup" "$OUT"
run_rules "$STORIES/21-mockup-bare.md" planner
assert_not_contains "the planner never gets the orchestrator's rules" "Offer this story no visual options" "$OUT"
write_story "$STORIES/21-placeholder.md" "mockup: 2026-01-02-hero" '## Visual Direction

| Part | Role/State | Token | Value/Source |
|------|------------|-------|--------------|
| [element] | [role/state] | [token] | [tokens.yaml / mockup / TBD] |'
run_rules "$STORIES/21-placeholder.md" orchestrator
assert_contains "the template placeholder row is not a table" "has no binding table" "$OUT"
run_rules "$STORIES/21-placeholder.md" planner
assert_contains "and the planner is told there is none" "^- binding table: none in this story$" "$OUT"
write_story "$STORIES/21-all-tbd.md" "mockup: 2026-01-02-hero" '## Visual Direction

| Part | Role/State | Token | Value/Source |
|------|------------|-------|--------------|
| hero | surface | TBD | TBD |'
run_rules "$STORIES/21-all-tbd.md" orchestrator
assert_contains "a table whose every row is TBD is not a table" "has no binding table" "$OUT"
write_story "$STORIES/22-mockup-gone.md" "mockup: 2026-09-09-gone" "## Visual Direction"
run_rules "$STORIES/22-mockup-gone.md" orchestrator
assert_contains "a mockup that is gone is called out" "^- MOCKUP FILE MISSING: " "$OUT"
assert_not_contains "and no rules are handed over" "Build the table" "$OUT"

begin_test "a mockup record tells the orchestrator more: the record, the tokens answer, a link from its side"
mkdir -p "$TEST_DIR/.craft/mockups/2026-06-06-panel" "$TEST_DIR/.craft/mockups/2026-06-07-asked"
echo "<html></html>" > "$TEST_DIR/.craft/mockups/2026-06-06-panel/mockup.html"
echo "<html></html>" > "$TEST_DIR/.craft/mockups/2026-06-07-asked/mockup.html"
printf '%s\n' "---" "status: graduated-story" "solidify_outcome:" "graduated_to: .craft/cycles/1-demo/stories/30-linked.md (Chunk 2)" "---" > "$TEST_DIR/.craft/mockups/2026-06-06-panel/record.md"
printf '%s\n' "---" "status: graduated-story" "solidify_outcome: solidified three values" "graduated_to: other-story" "---" > "$TEST_DIR/.craft/mockups/2026-06-07-asked/record.md"
write_story "$STORIES/30-linked.md" "" "## Spark"
run_rules "$STORIES/30-linked.md" orchestrator
assert_contains "a story a mockup record points at is found with no header line" "^- mockup file: .*/2026-06-06-panel/mockup.html$" "$OUT"
assert_contains "the record is named" "^- mockup record: .*/2026-06-06-panel/record.md$" "$OUT"
assert_contains "the missing header line is a stated fact" "^- story header: has no mockup: line" "$OUT"
assert_contains "an unanswered tokens question is a stated fact" "^- tokens: the record shows no answer" "$OUT"
run_rules "$STORIES/30-linked.md" builder
assert_contains "the builder of a story linked only from the record gets the mockup too" "^- mockup file: .*/2026-06-06-panel/mockup.html$" "$OUT"
assert_contains "and is told the header names nothing" "^- story header: has no mockup: line; the mockup's record points at this story" "$OUT"
assert_contains_literal "and gets the builder's mockup rules" "$(first_rule mockup-story-rules.md builder)" "$OUT"
run_rules "$STORIES/30-linked.md" planner
assert_contains_literal "the planner of that story gets the planner's mockup rules" "$(first_rule mockup-story-rules.md planner)" "$OUT"
mkdir -p "$TEST_DIR/.craft/mockups/2026-06-08-stale"
printf '%s\n' "---" "status: graduated-story" "graduated_to: 32-stale-link" "---" > "$TEST_DIR/.craft/mockups/2026-06-08-stale/record.md"
write_story "$STORIES/32-stale-link.md" "" "## Spark"
run_rules "$STORIES/32-stale-link.md" builder
assert_eq "a record whose mockup file is gone never stops a story that does not name it" "" "$OUT"
write_story "$STORIES/33-unlinked.md" "" "## Spark"
run_rules "$STORIES/33-unlinked.md" builder
assert_eq "a story no record points at still prints nothing for the builder" "" "$OUT"
mkdir -p "$TEST_DIR/.craft/mockups/2026-06-09-listed" "$TEST_DIR/.craft/mockups/2026-06-10-bracketed"
echo "<html></html>" > "$TEST_DIR/.craft/mockups/2026-06-09-listed/mockup.html"
echo "<html></html>" > "$TEST_DIR/.craft/mockups/2026-06-10-bracketed/mockup.html"
printf '%s\n' "---" "status: graduated-story" "graduated_to:" "  - someone-else" "  - 34-listed" "---" > "$TEST_DIR/.craft/mockups/2026-06-09-listed/record.md"
printf '%s\n' "---" "status: graduated-story" "graduated_to: [someone-else, 35-bracketed]" "---" > "$TEST_DIR/.craft/mockups/2026-06-10-bracketed/record.md"
write_story "$STORIES/34-listed.md" "" "## Spark"
run_rules "$STORIES/34-listed.md" builder
assert_contains "a record that lists its stories one a line still links the story" "^- mockup file: .*/2026-06-09-listed/mockup.html$" "$OUT"
write_story "$STORIES/35-bracketed.md" "" "## Spark"
run_rules "$STORIES/35-bracketed.md" builder
assert_contains "so does a record that lists them in brackets" "^- mockup file: .*/2026-06-10-bracketed/mockup.html$" "$OUT"
write_story "$STORIES/31-asked.md" "mockup: 2026-06-07-asked" "## Spark"
run_rules "$STORIES/31-asked.md" orchestrator
assert_not_contains "an answered tokens question is not mentioned" "^- tokens:" "$OUT"
write_story "$STORIES/32-other-story-longer.md" "" "## Spark"
run_rules "$STORIES/32-other-story-longer.md" orchestrator
assert_eq "a record pointing at a story with a similar name does not match" "" "$OUT"

begin_test "an unplanned annotate story with no table gives the orchestrator the sheet and the rules"
mkdir -p "$TEST_DIR/.craft/annotations/2026-04-04-hero-polish"
echo "# record" > "$TEST_DIR/.craft/annotations/2026-04-04-hero-polish/record.md"
echo "/* annotate-key 1 */" > "$TEST_DIR/.craft/annotations/2026-04-04-hero-polish/session.css"
write_story "$STORIES/23-annotate-bare.md" "annotate: 2026-04-04-hero-polish" "## Spark"
run_rules "$STORIES/23-annotate-bare.md" orchestrator
assert_eq "exit code is 0" "0" "$RC"
assert_contains "says the table is missing" "^This story was built from an annotate run and has no binding table" "$OUT"
assert_contains "names the sheet the user saw" "^- the changes the user saw on the page: .*/2026-04-04-hero-polish/session.css$" "$OUT"
assert_contains_literal "carries the orchestrator's annotate rules" "$(first_rule settled-look-story-rules.md 'orchestrator, annotate')" "$OUT"
assert_not_contains "never points into the story-creation flow" "story-from-annotate" "$OUT"
write_story "$STORIES/24-annotate-table.md" "annotate: 2026-04-04-hero-polish" "$TABLE"
run_rules "$STORIES/24-annotate-table.md" orchestrator
assert_eq "an annotate story that has its table prints nothing" "" "$OUT"
write_story "$STORIES/25-annotate-gone.md" "annotate: 2026-09-09-gone" "## Spark"
run_rules "$STORIES/25-annotate-gone.md" orchestrator
assert_contains "a run whose files are gone is called out" "^- ANNOTATE RECORD MISSING: " "$OUT"

begin_test "a dial is found from the story's header or from a record that ended in this story, never from prose"
mkdir -p "$TEST_DIR/.craft/dials"
printf '%s\n' "---" "source: dial" "chose: f" "outcome: story" "graduated_to: 9-demo-cycle/stories/26-dial-linked" "---" "let's go B" > "$TEST_DIR/.craft/dials/2026-05-05-warning-on-the-field.md"
printf '%s\n' "---" "source: dial" "chose: b" "outcome: tweak" "graduated_to: tweak-26-dial-linked" "---" > "$TEST_DIR/.craft/dials/2026-05-06-a-tweak.md"
write_story "$STORIES/27-two-dials.md" "dial: 2026-05-05-warning-on-the-field 2026-05-06-a-tweak" "## Spark"
run_rules "$STORIES/27-two-dials.md" orchestrator
assert_contains "a story naming two dials finds the first record" "^- dial record: .*/2026-05-05-warning-on-the-field.md" "$OUT"
assert_contains "and the second" "^- dial record: .*/2026-05-06-a-tweak.md" "$OUT"
assert_not_contains "and reports neither as missing" "DIAL RECORD MISSING" "$OUT"
write_story "$STORIES/26-dial-linked.md" "" "## Spark"
run_rules "$STORIES/26-dial-linked.md" orchestrator
assert_eq "exit code is 0" "0" "$RC"
assert_contains "the record that ended in this story is named with its position" "^- dial record: .*/2026-05-05-warning-on-the-field.md .position chosen: f.$" "$OUT"
assert_not_contains "a dial that ended in a tweak is not" "2026-05-06-a-tweak" "$OUT"
assert_contains_literal "carries the orchestrator's dial rules" "$(first_rule settled-look-story-rules.md 'orchestrator, dial')" "$OUT"
write_story "$STORIES/27-dial-header.md" "dial: .craft/dials/2026-05-06-a-tweak.md" "## Spark"
run_rules "$STORIES/27-dial-header.md" orchestrator
assert_contains "a dial named in the header is found" "^- dial record: .*/2026-05-06-a-tweak.md .position chosen: b.$" "$OUT"
write_story "$STORIES/27-dial-table.md" "dial: .craft/dials/2026-05-06-a-tweak.md" "$TABLE"
run_rules "$STORIES/27-dial-table.md" orchestrator
assert_eq "a dial story that has a table prints nothing" "" "$OUT"
write_story "$STORIES/28-dial-prose.md" "" "## Spark

We looked at .craft/dials/2026-05-06-a-tweak.md and at a dialog, in passing."
run_rules "$STORIES/28-dial-prose.md" orchestrator
assert_eq "a record only mentioned in the story's prose prints nothing" "" "$OUT"

begin_test "every source a story carries prints, each in its own block"
write_story "$STORIES/17-both.md" "mockup: 2026-01-02-hero
decisions: [2026-02-01-open-ruling]" "$TABLE"
run_rules "$STORIES/17-both.md" planner
assert_eq "exit code is 0" "0" "$RC"
assert_contains_literal "the mockup block printed" "$(first_rule mockup-story-rules.md planner)" "$OUT"
assert_contains_literal "the decision record block printed" "$(first_rule decision-record-story-rules.md planner)" "$OUT"

begin_test "one broken source says so, and the others still print"
BROKEN_REFS="$TEST_DIR/refs"
mkdir -p "$BROKEN_REFS"
cp "$REFS"/*-story-rules.md "$BROKEN_REFS/"
rm "$BROKEN_REFS/decision-record-story-rules.md"
set +e
OUT=$(STORY_RULES_DIR="$BROKEN_REFS" bash "$RULES_SCRIPT" "$STORIES/17-both.md" planner 2>&1)
RC=$?
set -e
assert_eq "exit code is 1" "1" "$RC"
assert_contains "the broken source prints the unavailable line" "^STORY RULES UNAVAILABLE: this story carries decision records" "$OUT"
assert_contains_literal "the mockup block still printed" "$(first_rule mockup-story-rules.md planner)" "$OUT"

begin_test "a story that cannot be read never looks like a plain story"
run_rules "$STORIES/does-not-exist.md" planner
assert_eq "exit code is 1" "1" "$RC"
assert_contains "prints the unavailable line" "^STORY RULES UNAVAILABLE: cannot read the story file" "$OUT"

begin_test "an unknown reader is refused out loud"
run_rules "$STORIES/3-mockup.md" reviewer
assert_eq "exit code is 1" "1" "$RC"
assert_contains "prints the unavailable line" "^STORY RULES UNAVAILABLE: the reader must be planner, builder or orchestrator" "$OUT"

begin_test "every rules file the script reads has a part for a reader"
for f in mockup-story-rules.md decision-record-story-rules.md citation-story-rules.md motion-story-rules.md empty-project-story-rules.md; do
  assert_file_contains "$f has a planner part" '^## planner$' "$REFS/$f"
done
assert_file_contains "the mockup rules have a builder part" '^## builder$' "$REFS/mockup-story-rules.md"
assert_file_contains "the motion rules have a builder part" '^## builder$' "$REFS/motion-story-rules.md"
assert_file_contains "the interface rules have a builder part" '^## builder$' "$REFS/ui-story-rules.md"
for part in mockup annotate dial "open mockup"; do
  assert_file_contains "the settled-look rules have an orchestrator part for $part" "^## orchestrator, $part\$" "$REFS/settled-look-story-rules.md"
done
assert_file_contains "the settled-look rules have a maker part" '^## maker, mockup$' "$REFS/settled-look-story-rules.md"

begin_test "the planner, the builder, the orchestrator and the build launch still reach the script"
assert_file_contains "the planner names the script" 'hooks/scripts/story-rules.sh' "$PLUGIN_ROOT/agents/plan-chunks-agent.md"
assert_file_contains "the builder names the script" 'hooks/scripts/story-rules.sh' "$PLUGIN_ROOT/agents/implementer.md"
assert_file_contains "the plan-chunks skill runs the script as the orchestrator" 'hooks/scripts/story-rules.sh.* orchestrator' "$PLUGIN_ROOT/skills/plan-chunks/SKILL.md"
assert_file_contains "the build launch still hands the builder the plugin root as a fallback" 'PLUGIN_ROOT:.*the implementer cannot resolve' "$PLUGIN_ROOT/skills/story-build/SKILL.md"

# --- A mockup for the story is still open, and the story-maker's reader ------
# Each group below gets a project of its own, so one group's records never
# reach another's stories.

# new_project <name> - sets P to a fresh project folder
new_project() {
  P="$TEST_DIR/p-$1"
  mkdir -p "$P/.craft/backlog" "$P/.craft/mockups"
  echo "{}" > "$P/package.json"
}

# named_story <file stem> <name> <extra frontmatter or empty> <body> - sets S
named_story() {
  S="$P/.craft/backlog/$1.md"
  {
    echo "---"
    echo "name: $2"
    [ -n "$3" ] && printf '%s\n' "$3"
    echo "status: planning"
    echo "---"
    echo ""
    echo "# Story: $2"
    echo ""
    printf '%s\n' "$4"
  } > "$S"
}

# mockup_rec <folder> <status> <story> [graduated_to] - a record and its file
mockup_rec() {
  mkdir -p "$P/.craft/mockups/$1"
  echo "<html></html>" > "$P/.craft/mockups/$1/mockup.html"
  printf '%s\n' "---" "name: $1" "status: $2" "graduated_to: ${4:-}" "story: $3" "---" \
    > "$P/.craft/mockups/$1/record.md"
}

OPEN_LINE="A mockup for this story is still open. Follow the rules below. Facts checked first:"
MAKER_LINE="This story's look came from a mockup and is settled. Follow the rules below. Facts checked first:"
NO_OPTIONS="^Offer this story no visual options"
open_fact() { echo "- open mockup: $P/.craft/mockups/$1/record.md ($2)"; }

begin_test "a mockup still being made, one finished and one parked, each naming the story"
new_project states
named_story pricing pricing "" "## Spark"
mockup_rec a converging pricing
mockup_rec b converged pricing
mockup_rec c parked pricing
run_rules "$S" orchestrator
assert_eq "exit code is 0" "0" "$RC"
assert_eq "the block opens with its first line" "$OPEN_LINE" "$(printf '%s\n' "$OUT" | head -1)"
assert_contains_literal "one still being made" "$(open_fact a 'still being made')" "$OUT"
assert_contains_literal "one finished" "$(open_fact b 'finished, not placed')" "$OUT"
assert_contains_literal "one parked" "$(open_fact c 'parked')" "$OUT"
assert_eq "one first line for all three" "1" "$(printf '%s\n' "$OUT" | grep -c -x -F -- "$OPEN_LINE")"
assert_contains_literal "carries the open-mockup rules" "$(rules_part settled-look-story-rules.md 'orchestrator, open mockup' | grep -m1 '^- ' || echo NO-SUCH-PART)" "$OUT"
assert_not_contains "never says to offer no visual options" "$NO_OPTIONS" "$OUT"
assert_not_contains "a name one story has is not called shared" "^- [0-9]* stories are named" "$OUT"

begin_test "a mockup thrown away, or already placed"
new_project closed
named_story pricing pricing "" "## Spark"
mockup_rec a abandoned pricing
mockup_rec b graduated-story pricing
mockup_rec c graduated-tweak pricing
run_rules "$S" orchestrator
assert_eq "exit code is 0" "0" "$RC"
assert_eq "nothing is printed" "" "$OUT"

begin_test "a story with chunks, and one with a filled table"
new_project planned
named_story chunked chunked "" "## Chunks

### Chunk 1: First"
mockup_rec a converging chunked
run_rules "$S" orchestrator
assert_contains_literal "a planned story still hears of the open mockup" "$(open_fact a 'still being made')" "$OUT"
named_story tabled tabled "" "$TABLE"
mockup_rec b converged tabled
run_rules "$S" orchestrator
assert_contains_literal "so does a story with its table filled" "$(open_fact b 'finished, not placed')" "$OUT"

begin_test "a finished story, and a story no record names"
new_project silent
named_story done done-story "" "## Spark"
perl -pi -e 's/^status: planning$/status: complete/' "$S"
mockup_rec a converging done-story
run_rules "$S" orchestrator
assert_eq "a finished story: exit code is 0" "0" "$RC"
assert_eq "a finished story: nothing is printed" "" "$OUT"
named_story lonely lonely "" "## Spark"
mockup_rec b converging ""
mockup_rec c converging "[the story this mockup is for, by its name - empty otherwise]"
mockup_rec d converging lonely-other
run_rules "$S" orchestrator
assert_eq "a story no record names: exit code is 0" "0" "$RC"
assert_eq "a story no record names: nothing is printed" "" "$OUT"

begin_test "a mockup the header already names, whose record wasn't updated yet"
new_project named
named_story pricing pricing "mockup: .craft/mockups/a" "$TABLE"
mockup_rec a converged pricing
run_rules "$S" orchestrator
assert_eq "exit code is 0" "0" "$RC"
assert_eq "it is not reported as open" "" "$OUT"

begin_test "a story with one mockup linked and another open"
new_project both
named_story pricing pricing "mockup: a" "## Spark"
mockup_rec a graduated-story pricing pricing
mockup_rec b converging pricing
run_rules "$S" orchestrator
assert_eq "exit code is 0" "0" "$RC"
assert_contains "the settled block printed" "^This story was built from a mockup and has no binding table" "$OUT"
assert_contains_literal "the open block printed" "$(open_fact b 'still being made')" "$OUT"
assert_not_contains "the linked one is not reported as open" "open mockup: .*/mockups/a/" "$OUT"
assert_eq "no-visual-options is said once" "1" "$(printf '%s\n' "$OUT" | grep -c "$NO_OPTIONS")"
assert_eq "and only the settled block says it" "0" "$(printf '%s\n' "$OUT" | sed -n "/^$OPEN_LINE\$/,\$p" | grep -c "$NO_OPTIONS" || true)"

begin_test "two stories sharing the name"
new_project shared
named_story one twin "" "## Spark"
FIRST="$S"
named_story two twin "" "## Spark"
mockup_rec a converging twin
mockup_rec b parked twin
for story in "$FIRST" "$S"; do
  run_rules "$story" orchestrator
  assert_contains_literal "$(basename "$story") hears of it" "$(open_fact a 'still being made')" "$OUT"
  assert_contains "$(basename "$story") is told the name is shared" '^- 2 stories are named "twin", so this mockup may be for another one$' "$OUT"
done

begin_test "the planner and the builder of that story"
new_project others
named_story pricing pricing "" "## Spark"
mockup_rec a converging pricing
for role in planner builder; do
  run_rules "$S" "$role"
  assert_eq "$role: exit code is 0" "0" "$RC"
  assert_eq "$role: hears nothing about an open mockup" "" "$OUT"
done

begin_test "maker, for a story with no mockup, a finished one, and one with only an open mockup"
new_project quiet
named_story plain plain "" "## Spark"
run_rules "$S" maker
assert_eq "no mockup: exit code is 0" "0" "$RC"
assert_eq "no mockup: nothing is printed" "" "$OUT"
named_story done done-story "mockup: a" "## Spark"
perl -pi -e 's/^status: planning$/status: complete/' "$S"
mockup_rec a graduated-story done-story done
run_rules "$S" maker
assert_eq "finished: exit code is 0" "0" "$RC"
assert_eq "finished: nothing is printed" "" "$OUT"
named_story waiting waiting "" "## Spark"
mockup_rec b converging waiting
run_rules "$S" maker
assert_eq "only an open mockup: exit code is 0" "0" "$RC"
assert_eq "only an open mockup: nothing is printed" "" "$OUT"

# What the templates leave in a section nobody has filled.
UNFILLED='## Content Direction
<!-- Captured during content-spark -->

## Scope
**Included:**
- [What we'"'"'re building]
**Excluded:**
- {{EXCLUDED_1}}

## Dependencies
**Blocked by:** [None, or list]
**Blocks:**
- {{BLOCKS_1}}

## Visual Direction

## Chunks
<!-- Implementation chunks -->

## Acceptance
<!-- Given/When/Then format -->
- [ ] Given {{CONTEXT_1}}, when {{ACTION_1}}, then {{OUTCOME_1}}
[Given/When/Then criteria]

## Notes
An example, not a section of this story:
```
## Content Direction
Words.
### Chunk 1: Example
```'
ALL_MISSING='^- still missing: what goes in it, the alignment check, acceptance, scope, dependencies, a plan$'

begin_test "maker, for a story with a spark and a look"
new_project spark
named_story pricing pricing "mockup: a
alignment: pending" "## Spark
A pricing page."
mockup_rec a graduated-story pricing pricing
run_rules "$S" maker
assert_eq "exit code is 0" "0" "$RC"
assert_eq "the block opens with its first line" "$MAKER_LINE" "$(printf '%s\n' "$OUT" | head -1)"
assert_contains_literal "names the story" "- story: $S" "$OUT"
assert_contains_literal "names the mockup file" "- mockup file: $P/.craft/mockups/a/mockup.html" "$OUT"
assert_contains "lists everything missing, in order" "$ALL_MISSING" "$OUT"
assert_contains_literal "carries the maker's rules" "$(rules_part settled-look-story-rules.md 'maker, mockup' | grep -m1 '^- ' || echo NO-SUCH-PART)" "$OUT"
assert_not_contains "no other block prints" "$NO_OPTIONS" "$OUT"
named_story templated templated "mockup: a" "$UNFILLED"
run_rules "$S" maker
assert_contains "comments, template words and a quoted example are all missing" "$ALL_MISSING" "$OUT"

begin_test "maker, for an untouched story template"
new_project templates
S="$P/.craft/backlog/templated.md"
for T in story-backlog.md story-full.md; do
  awk 'NR == 1 { print; print "mockup: a"; next } { print }' "$PLUGIN_ROOT/templates/$T" > "$S"
  run_rules "$S" maker
  assert_contains "the untouched $T has everything missing" "$ALL_MISSING" "$OUT"
done
# template_from <file> <first line of its sections> <line that ends them>
template_from() {
  FIRST_LINE="$2" END_LINE="$3" awk '$0 == ENVIRON["FIRST_LINE"] { on = 1 } on && $0 == ENVIRON["END_LINE"] { exit } on' "$PLUGIN_ROOT/$1"
}
BLOCK=$(template_from commands/craft-story-new.md '## Scope' '[Any additional context]')
assert_contains "craft-story-new.md has a template to read" '^## Acceptance$' "$BLOCK"
named_story templated templated "mockup: a" "$BLOCK"
run_rules "$S" maker
assert_contains "the untouched template in craft-story-new.md has everything missing" "$ALL_MISSING" "$OUT"
BLOCK=$(template_from commands/references/cycle-design/default-mode.md '## Spark' '```')
assert_contains "default-mode.md has a template to read" '^## Acceptance$' "$BLOCK"
named_story templated templated "mockup: a" "$BLOCK"
run_rules "$S" maker
assert_contains "the untouched template in default-mode.md has everything missing" "$ALL_MISSING" "$OUT"

begin_test "maker, for a fully planned one"
new_project full
named_story pricing pricing "mockup: a
alignment: complete" '## Content Direction
Plain words.

## Scope
**Included:**
- The pricing table

## Dependencies
**Blocked by:** None

## Acceptance
- [ ] Given a visitor, when they open the page, then three plans show

## Chunks

### Chunk 1: Table'
mockup_rec a graduated-story pricing pricing
run_rules "$S" maker
assert_eq "exit code is 0" "0" "$RC"
assert_contains "nothing is missing" '^- still missing: nothing$' "$OUT"
perl -pi -e 's/\n/\r\n/' "$S"
run_rules "$S" maker
assert_contains "Windows line endings change nothing" '^- still missing: nothing.\{0,1\}$' "$OUT"

begin_test "maker, when only the record points at the story"
new_project record
named_story pricing pricing "" "## Spark"
mockup_rec a graduated-story "" pricing
run_rules "$S" maker
assert_eq "exit code is 0" "0" "$RC"
assert_eq "prints the same first line" "$MAKER_LINE" "$(printf '%s\n' "$OUT" | head -1)"
assert_contains_literal "names the mockup file" "- mockup file: $P/.craft/mockups/a/mockup.html" "$OUT"
assert_contains "and what is missing" "$ALL_MISSING" "$OUT"

begin_test "maker, when the mockup file is gone"
new_project gone
named_story pricing pricing "mockup: a" "## Spark"
run_rules "$S" maker
assert_eq "exit code is 0" "0" "$RC"
assert_contains_literal "says the file is missing" "- MOCKUP FILE MISSING: $P/.craft/mockups/a/mockup.html" "$OUT"
assert_contains_literal "and gives the same rules" "$(rules_part settled-look-story-rules.md 'maker, mockup' | grep -m1 '^- ' || echo NO-SUCH-PART)" "$OUT"

begin_test "either part missing from the rules file"
new_project broken
named_story pricing pricing "mockup: a" "## Spark"
mockup_rec a graduated-story pricing pricing
mockup_rec b converging pricing
CUT_REFS="$TEST_DIR/cut-refs"
mkdir -p "$CUT_REFS"
# run_cut <heading to remove> <role>
run_cut() {
  awk -v drop="## $1" '/^## / { skip = ($0 == drop) } !skip' "$REFS/settled-look-story-rules.md" > "$CUT_REFS/settled-look-story-rules.md"
  set +e
  OUT=$(STORY_RULES_DIR="$CUT_REFS" bash "$RULES_SCRIPT" "$S" "$2" 2>&1)
  RC=$?
  set -e
}
run_cut "orchestrator, open mockup" orchestrator
assert_eq "open part missing: exit code is 1" "1" "$RC"
assert_contains "open part missing: says so" "^STORY RULES UNAVAILABLE: .*still open" "$OUT"
assert_contains "open part missing: the settled block still prints" "^This story was built from a mockup and has no binding table" "$OUT"
run_cut "maker, mockup" maker
assert_eq "maker part missing: exit code is 1" "1" "$RC"
assert_contains "maker part missing: says so" "^STORY RULES UNAVAILABLE: .*settled-look-story-rules.md" "$OUT"
run_cut "maker, mockup" orchestrator
assert_eq "maker part missing: the orchestrator is unaffected" "0" "$RC"
LONE="$TEST_DIR/lone-scripts"
mkdir -p "$LONE"
cp "$RULES_SCRIPT" "$LONE/"
set +e
OUT=$(STORY_RULES_DIR="$REFS" bash "$LONE/story-rules.sh" "$S" orchestrator 2>&1)
RC=$?
set -e
assert_eq "lookup script missing: exit code is 1" "1" "$RC"
assert_contains "lookup script missing: says so" "^STORY RULES UNAVAILABLE: .*mockup-story.sh" "$OUT"

begin_test "a record cut off before its header closes"
new_project cutoff
named_story pricing pricing "" "## Spark"
mockup_rec a converging pricing
printf '%s\n' "---" "status: converging" "story: pricing" > "$P/.craft/mockups/a/record.md"
mockup_rec b parked pricing
run_rules "$S" orchestrator
assert_eq "exit code is 0" "0" "$RC"
assert_not_contains "the cut-off record is skipped" "mockups/a/record.md" "$OUT"
assert_contains_literal "the next one is still read" "$(open_fact b 'parked')" "$OUT"
mkdir -p "$P/.craft/mockups/0-dangling"
ln -s "$P/nowhere" "$P/.craft/mockups/0-dangling/record.md"
run_rules "$S" orchestrator
assert_contains_literal "a record link that leads nowhere, read first, hides no other" "$(open_fact b 'parked')" "$OUT"

cleanup_test_dir
finish_tests

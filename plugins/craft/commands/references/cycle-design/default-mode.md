# Default Mode Reference

This is the full creative cycle planning flow. Fires when the user picks "Add stories now" at Step 1b. Brainstorms stories, captures sparks (with optional creative-spark per story), reviews the cycle, and offers planning paths.

The orchestrator command (`commands/craft-cycle-design.md`) defines the routing - this reference contains the full mode flow.

---

`cycle_dir` is the folder of the cycle this flow is designing, and `[cycle]` and `[cycle-name]` below are its folder name. If `cycle_dir` is no longer in view (after a compaction), it is the cycle folder the PLANNING line names.

**Tracker issue check**: read `[cycle_dir]/cycle.yaml`. If it has a non-empty `source_issue`, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/tracker-follow.md` with that cycle's directory and continue only through its `## Continue`. A cycle without a `source_issue` skips this and nothing below changes.

### Step 2: Story Brainstorm

> "Let's map out the stories for this cycle.
>
> What needs to happen to achieve: **[goal]**?"

Help the user decompose the cycle into stories through conversation:
- What are the pieces?
- What's the user journey?
- What are the dependencies?

**Note:** Don't automatically invoke `creative-spark` here. The user usually knows what stories they need — they're decomposing a known feature. Creative exploration happens per-story in Step 3.

**Only invoke `creative-spark`** if the user is genuinely unsure what stories the cycle needs (e.g., "I don't know where to start" or "What would you suggest?").

**Waiting designs (before presenting):** Read `"${CLAUDE_PLUGIN_ROOT}/commands/references/story-from-craft-designs.md"` with the Read tool - never via the Skill tool - and run its `## Search` once. If nothing waits, the list below reads exactly as it would without this step. If a design waits (a mockup that converged or was parked, an annotate run still open), judge each one against the cycle goal and the discussion:

- A design that fits the goal goes into the numbered list as a story candidate with its type tag and a source tag, `*From the <slug> <mockup|annotate run>* (<status word>, waiting)`, after its one-line description. It counts as one deliverable like any other story line.
- A design that does not fit is named once, after the list, on a single line: `Also waiting, not in this goal: <slug> (<kind>, <date>)`. List several as one line, comma-separated.

This adds no question: the save question that closes the list carries it.

Present initial story list with inferred type tags (`ui`, `technical`, or `content`). Infer the type from conversational context — if the story involves visual design, layout, or animation it's `ui`; if it's API routes, data, or infrastructure it's `technical`; if it's copy, tone, or onboarding flow it's `content`.

**Scope check (before presenting):** Before showing the story list, evaluate whether the story count matches the scope complexity. Count the concrete deliverables in the cycle goal and discussion — interactive features, distinct pages/views, API endpoints, data models, content surfaces. Apply these heuristics:

- If deliverables-per-story ratio exceeds ~3, the stories are probably too coarse
- If any single story covers more than one distinct concern (e.g., "build layout AND wire interactions AND add animations"), it should likely split
- If the project has existing completed cycles, compare story count against similar-scope cycles in `.craft/cycles/`

If the scope looks thin, include a **Scope check** note inline with the story list. If the count looks reasonable, present the list without commentary.

**When the check fires:**

> "Based on our discussion, I'm thinking these stories:
>
> 1. **[Story idea 1]** `ui` — [one line]
> 2. **[Story idea 2]** `ui` — [one line]
> 3. **[Story idea 3]** `ui` — [one line] *From the <slug> <mockup|annotate run>* (<status word>, waiting)
>
> **Scope check:** This cycle covers [N deliverables] but only has [M] stories. [Specific concern — e.g., "Story 2 alone covers 5 interactive commands with distinct animations - that could be 8+ chunks. Consider splitting into separate stories per command group."] You can proceed as-is or adjust.
>
> Also waiting, not in this goal: <slug> (<kind>, <date>)
>
> Save these as the sparks?"

**When the check doesn't fire:**

> "Based on our discussion, I'm thinking these stories:
>
> 1. **[Story idea 1]** `ui` — [one line]
> 2. **[Story idea 2]** `technical` — [one line]
> 3. **[Story idea 3]** `ui` — [one line] *From the <slug> <mockup|annotate run>* (<status word>, waiting)
>
> Also waiting, not in this goal: <slug> (<kind>, <date>)
>
> Save these as the sparks?"

What each reply does:

- **A yes** saves the list as it stands: jump to **Step 3-Fast** below.
- **Going through them one at a time** runs every story through Step 3 (per-story flow).
- **Adding, dropping or combining stories** edits the list and shows it again, ending on the same question.
- **A reply that is none of these** gets the same question back, with the list unchanged. Never assume what it means.

Don't proceed until the user confirms the story list is complete.

### Step 2.7: Story-Source Routing (Per Story, Before Step 3 or Step 3-Fast)

**Design-extraction moment.** This runs first, before the `cycle.yaml` read below, so a freeform cycle never skips it. For each story the user kept that carries a source tag from Step 2 (a story tied to a waiting design), the story is produced from that design, not from a fresh spark:

1. Run the `## Pick` of `story-from-craft-designs.md` with that design named (the conversation already named it, so there is no confirm and no question), then its `## Hand-off`. The graduation reference it reads writes the story, pre-filled, and marks the record graduated.
2. Move the written story into this cycle: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/move-story.sh" "<story path the graduation reference reported>" "<this cycle's directory name>"` (the full directory name, for example `<N>-<cycle-name>`).
3. Continue with the next kept story.

A design-tied story skips the planning routing below and the Step 3a-3e / Step 3-Fast template. Handle the kept list in order, so each moved story's number follows the one before it. A candidate the user dropped from the list leaves its record untouched and still waiting; nothing is graduated until its story is written.

**Before doing per-story work in Step 3 or Step 3-Fast**, read `cycle.yaml` to check whether this cycle has `source_concept` set. This cycle is the one being designed - Step 1's `cycle_dir` - not necessarily the cycle being built.

```bash
CYCLE_SOURCE_CONCEPT=$(grep "^source_concept:" "[cycle_dir]/cycle.yaml" | sed 's/^source_concept: //')
```

If `source_concept` is `[]` or empty: this cycle is freeform. Skip the rest of this step and proceed to Step 3 / Step 3-Fast as usual.

If `source_concept` is populated (e.g., `[planning/04-company-onboarding.md]`): the cycle is planning-sourced. For each story being created, apply the **action-moment framing**:

- **Planning-extraction moment** ("I'm producing this story from the planning concept's content"):
  Instead of running default-mode's normal Step 3 spark-capture flow for this story, **Read `story-from-planning.md` (one directory up from this file, in `commands/references/`) and execute its phases** against the cycle's source_concept. The protocol already:
  - Reads the planning concept file
  - Extracts content per the 9-section taxonomy
  - Asks gap-fill AskUserQuestions where planning is silent
  - Writes the story with `source_concept` AND `source_concept_last_updated` frontmatter
  - Forward-links the story back to the planning doc

  **CRITICAL: include the invocation marker** when executing the protocol. State explicitly in your context before running Phase 1:

  > `INVOCATION: cycle-design - planning source already confirmed in cycle.yaml`

  This marker is required for Phase 1's auto-resolve to fire. Without it, Phase 1 falls back to corpus-scan and asks the user to pick a concept (defeating the purpose of capturing the source at cycle creation).

  ⛔ **DO NOT invoke story-from-planning.md via the Skill tool** - Read it via the Read tool and execute its phases inline.

- **Add-a-separate-story moment** ("user asked for an additional story not from the planning"):
  Run Step 3 / Step 3-Fast unchanged. The story gets no `source_concept` field - it's freeform within a planning-sourced cycle. Mixed cycles work natively because each story's moment is independently determined.

**How to distinguish the two moments:** the orchestrator knows based on what just happened in the conversation. Did the user just initiate "walk this concept and produce stories" (planning-extraction) or "we also need a story for X" (add-a-separate-story)? The two are different conversational actions, not subjective scope decisions.

**When ambiguous** - if the orchestrator cannot confidently distinguish the moments using the litmus test "Could a stranger reading the conversation that produced this story tell which moment it was?", ask via AskUserQuestion before writing:

```
question: "Is this story ([title]) sourced from [cycle's planning concept], or separate?"
header: "Source"
options:
  - label: "From [concept name]"
    description: "Treat as planning-extraction - run the From planning protocol"
  - label: "Separate / freeform"
    description: "Treat as add-a-separate-story - normal Step 3 flow, no source_concept"
```

Default toward asking when uncertain - one short question beats wrong-stamping a story's source.

### Step 3-Fast: Batch Save Stories

The brainstorm already produced clear sparks. Write all story files at once using the descriptions from Step 2.

**First run Step 2.7 (Story-Source Routing) per story above** - design-tied stories go through the design-extraction moment, planning-extracted stories go through story-from-planning.md, freeform additions follow the batch flow below.

For each freeform story in the confirmed list:
1. Use the story description from Step 2 as the spark
2. Use the confirmed type tag from Step 2 (`ui`, `technical`, or `content`) — write it into the `type` frontmatter field
3. Extract dependencies from the brainstorm discussion (e.g., "parser feeds editors" → Story 3 blocked by Story 1). If dependencies were discussed, capture them accurately. If a specific story's dependencies weren't discussed, leave the Dependencies section empty for the user to fill later — do NOT default to "none".
4. Write story file to `.craft/cycles/[cycle-name]/stories/[N]-[slug].md` with `status: planning`
5. Use the story template format from Step 3e (no source_concept fields - those are for planning-extracted stories handled by story-from-planning.md)

After writing all files (both planning-extracted via the protocol and freeform via this loop), skip to **Step 5: Cycle Review**.

### Step 3: Capture Each Story (Spark Level Only)

**Cycle planning is high-level.** Capture the spark for each story — detailed planning happens later via `plan-chunks`.

**Before each story:** apply Step 2.7 (Story-Source Routing) above. If the story is tied to a waiting design, run the design-extraction moment and skip Step 3a-3e. If the story is planning-extraction, Read `story-from-planning.md` (one directory up from this file, in `commands/references/`) and execute its phases for that story instead of running Step 3a-3e below. The protocol writes the story file directly (including spark drawn from planning content). For freeform stories, continue with the Step 3 flow below.

**CRITICAL: Questions vs Answers**

Before capturing ANYTHING, distinguish:
- **Question from user:** "What do you recommend?" / "What should this do?" / "Any ideas?" → **ANSWER THE QUESTION FIRST.** Provide recommendations/options. Do NOT capture or lock anything. Wait for user to explicitly confirm.
- **Answer from user:** "Let's do X" / "The spark is Y" / "It should handle Z" → This is input to capture.

**Never lock or save based on a question.** Questions require answers, not actions.

For EACH story in the list:

> "Let's capture **Story 1: [Name]**"

**3a. Choose Your Path (Per Story)**

**If the story has `type: ui`**, prepend a recommendation:

> "This is a visual story — I'd recommend exploring directions before locking in the spark."

Use **AskUserQuestion**:
```
question: "How formed is the idea for [Story Name]?"
header: "Approach"
options:
  - label: "Let's get creative (recommended)"
    description: "Explore visual options, riff on the design together"
  - label: "I know what I want"
    description: "Capture the spark directly"
```

**If the story has `type: technical` or `type: content`**, present the options neutrally (no recommendation, no "(recommended)" suffix):

Use **AskUserQuestion**:
```
question: "How formed is the idea for [Story Name]?"
header: "Approach"
options:
  - label: "Let's get creative"
    description: "Explore options, riff on the design together"
  - label: "I know what I want"
    description: "Capture the spark directly"
```

**If user provides custom text:** Ask a clarifying AskUserQuestion to understand their preferred approach.

**If "I know what I want":**
- Proceed directly to capturing the spark

**For either path, run content-spark first** (if the story spark has been captured).

⛔ **DO NOT analyze content assumptions directly. DO NOT invoke content-spark via the Skill tool (chain break - no return-to-caller).** Instead, Read and execute the logic inline:

```
Read "${CLAUDE_PLUGIN_ROOT}/commands/references/content-spark-inline.md"
Execute the phases described in that file against the current story.
```

**After content-spark logic completes:**
- If "I know what I want" was selected, continue to spark capture (Step 3b).
- If "Let's get creative" was selected, immediately continue to creative-spark below. Do NOT stop or ask the user again - they already chose the creative path.

**Running creative-spark inline:**

⛔ **DO NOT generate creative options from scratch. DO NOT invoke creative-spark via the Skill tool (chain break).** Instead, Read and execute the logic inline:

```
Read "${CLAUDE_PLUGIN_ROOT}/commands/references/creative-spark-inline.md"
Execute the steps described in that file against the current story.
```

The creative-spark reference file reads its own sub-references (output-formats.md, cross-domain-patterns.md, animation-integration.md) from `${CLAUDE_PLUGIN_ROOT}/skills/creative-spark/references/`. After creative-spark logic completes, capture the user's chosen direction as the spark.

**3b. Spark (What & Why)**
> "What's the spark? What problem does it solve?"

Capture 2-3 sentences describing the essence. Be an active partner:
- "Who specifically benefits from this?"
- "What's the 'wow' moment?"
- "Is this a must-have or nice-to-have?"

**3c. Rough Acceptance (Optional)**

If the user wants to capture high-level acceptance criteria:
- User can [action]
- [Behavior] when [condition]

**Note:** Detailed acceptance criteria come during `plan-chunks`, not here.

**3d. Dependencies**

> "Does this depend on other stories? Does anything depend on this?"

**Before writing dependencies, check for file-level overlap with sibling stories already in the cycle.** Read each sibling's spark and do a lightweight scan: what files will this story likely touch? What files will siblings likely touch? If two stories will modify the same files, they MUST declare a dependency - even if they touch different data fields within those files. Shared files means shared risk.

Present any detected overlap to the user:
> "This story and [sibling] both touch [files]. One should depend on the other so plan-chunks orders them correctly. Which goes first?"

**If no sibling overlap detected:** Proceed normally - dependencies may still exist for other reasons.

**If dependencies weren't discussed and no overlap detected:** Leave the Dependencies section empty for the user to fill later - do NOT default to "none". An empty section means "not yet determined." `Blocked by: none` means "I checked and there are no dependencies."

Capture the dependency chain for story ordering.

**3e. Save Story**

Write story file to `.craft/cycles/[cycle-name]/stories/[N]-[slug].md` with `status: planning`.

```markdown
---
name: [slug]
title: "[Title]"
type: [ui/technical/content]
status: planning
priority: [high/medium/low]
created: [date]
updated: [date]
cycle: [cycle-name]
story_number: [N]
decisions: []
alignment: pending
chunks_total: 0
chunks_complete: 0
current_chunk: 0
---

# Story: [Title]

## Spark
[2-3 sentences from discussion]

## Dependencies
**Blocked by:** [stories this depends on]
**Blocks:** [stories that depend on this]

## Content Direction
<!-- Captured during content-spark - assumptions surfaced and resolved -->

## Acceptance
[Rough criteria if captured, otherwise empty for plan-chunks to fill]

## Chunks
<!-- Detailed chunks added via plan-chunks -->
```

The `decisions:` line holds only the approved decision records the user named for this story in the conversation, each as its full dated slug (the record's file name without `.md`): never add a record by tag, by topic, or by judged relevance, and never scan the store for candidates - any record the user did not name is NOT LAW for this story - it is history; write `[]` when the user named none.

**Tracker-sourced cycle:** read `.craft/cycles/[cycle-name]/cycle.yaml` - the cycle this story is written into, which is not necessarily the cycle being built. If it has a non-empty `source_issue`, add a `## Reference Materials` section between `## Content Direction` and `## Acceptance`, built as `${CLAUDE_PLUGIN_ROOT}/commands/references/tracker-intake.md` `## Story citations` describes. The frontmatter keys and the writers' rule above stay as they are.

**Note:** Stories are saved with `status: planning`. They become `status: ready` after `plan-chunks` is run.

### Step 4: Repeat for All Stories

Go through Step 3 for each story. Each story is saved immediately with `status: planning`.

> "Stories captured: 2/5 ✓
>
> Ready for **Story 3: [Name]**?"

**If context compacts:** Read existing story files from `.craft/cycles/[cycle-name]/stories/`, resume with next unwritten story. If `cycle_dir` is no longer in view, it is the cycle folder the PLANNING line names.

### Step 5: Cycle Review

**Print this status line before composing the review:**

> *Compiling the cycle review — this can take 30-90 seconds on complex cycles...*

All stories are now saved. Review the cycle as a whole:

> "**Cycle: [Name]** — Story List
>
> **Goal:** [Goal]
>
> ---
>
> **Story 1: [Name]** — [spark summary]
> **Story 2: [Name]** — [spark summary]
> **Story 3: [Name]** — [spark summary]
>
> **Dependencies:**
> - Story 2 depends on Story 1
> - Story 3 can run parallel
>
> ---
>
> **Total:** [N] stories (all need plan-chunks before implementation)
>
> Is this the right scope and order?"

Use **AskUserQuestion**:
```
question: "Is this the right scope and order?"
header: "Review"
options:
  - label: "Yes, finalize the cycle"
    description: "Lock in the story list — you can still run creative-spark and plan-chunks on each story"
  - label: "Add another story"
    description: "I have more to include"
  - label: "Reorder stories"
    description: "Change the implementation order"
  - label: "Revisit a spark"
    description: "Refine one of the story descriptions"
```

**If user selects "Other" or provides custom text:** Ask a clarifying AskUserQuestion to understand specifically what they want to change before making modifications.

**Note:** Stories have `status: planning`. Run `plan-chunks` on each before starting implementation.

### Step 6: Finalize Cycle

Stories are already saved. Update the cycle metadata created in Step 1 with final details from discussion.

**6a. Cycle structure already exists (created by `create-cycle.sh` in Step 1):**
```
.craft/cycles/[N]-[name]/
├── cycle.yaml          ✓ created in Step 1 — update now with final goals/notes
└── stories/            ← Already populated
    ├── 1-[story].md    ✓ saved in Step 3
    ├── 2-[story].md    ✓ saved in Step 3
    └── ...
```

**Note:** Learnings are project-wide at `.craft/.learnings.yaml`, not per-cycle.

**6b. Update cycle.yaml** — use targeted edits on the existing file (created by `create-cycle.sh` in Step 1). **NEVER rewrite cycle.yaml from scratch** — that causes YAML formatting bugs (null goals, unquoted titles).

Use `sed` for the two fixed fields, status and updated:
```bash
cycle_yaml="[cycle_dir]/cycle.yaml"
sed -i.bak "s/^status:.*/status: ready/" "$cycle_yaml"
sed -i.bak "s/^updated:.*/updated: $(date +%Y-%m-%d)/" "$cycle_yaml"
rm -f "$cycle_yaml.bak"
```

Focus and goals can carry a ticket's own words, so the shell must never read them. Pass them in the call as a here-document: one `focus:` line, then one `goal:` line per goal. Each line is the field name, `: `, then the text exactly as it should read, with no quotes or escapes added (a quote you type becomes part of the text). Leave the `goal:` lines out to keep the existing `- TBD` untouched. The here-document's end marker is `VALUES_` followed by 12 random letters and digits you make up for this call; the same marker opens and closes it, quoted where it opens and alone at the very start of the closing line. The marker is random because ticket text comes from outside this terminal: no line of it can then end the values early and run as a command. The call:
```bash
python3 "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/cycle_values.py" write "[cycle_dir]" - <<'VALUES_[random]'
focus: [focus]
goal: [goal]
VALUES_[random]
```
The writer replaces the whole `focus:` value and the whole `goals:` list and leaves every other line alone. If it prints a refusal, fix the values and run the call again.

For notes, use the Edit tool to replace the existing `notes:` section.

**Goals are outcomes, not story summaries.** Each goal should be a state that will be TRUE when the cycle completes - something you could verify. Good: "Failures feed back into learnings pipeline instead of being discarded." Bad: "Implement failure tracking story." If you find yourself restating story sparks as goals, stop - that's the wrong level.

**Before writing goals, check what exists:** Read the current `goals:` value from cycle.yaml.

- **If goals were discussed this session** (full creation path, Step 1): Write the outcome-oriented goals from that conversation.
- **If goals were NOT discussed** (Detailing Mode, pre-planned stories): Ask the user with AskUserQuestion: "What outcomes should this cycle achieve? (Or I can leave goals as TBD for now.)" Then write their answer, or leave the existing TBD value untouched.
- **Never auto-fill goals by summarizing story sparks.** That produces generic descriptions that add no value to plan-chunks agents. TBD is better than watered-down spark rewrites.

```yaml
goals:
  - [Outcome 1 - what will be true when done]
  - [Outcome 2 - what will be true when done]

notes: |
  [All locked decisions from planning]
```

**IMPORTANT:** Every goal must be a non-empty string. Never leave a trailing `- ` with no value — Craftsman's Zod parser will reject it. If goals are unknown, keep the existing `- TBD` value rather than inventing content.

**Note:** No stories array in cycle.yaml. Stories are discovered by scanning the `stories/` directory.

**6d. Stories already created in Step 3 with `status: planning`.**

Story files look like:

```markdown
---
name: [slug]
title: "[Full title]"
type: [ui/technical/content]
status: planning
priority: [high/medium/low]
created: [date]
cycle: [cycle-name]
story_number: [N]
decisions: []
alignment: pending
chunks_total: 0
chunks_complete: 0
current_chunk: 0
---

# Story: [Title]

## Spark
[2-3 sentence essence from discussion]

## Dependencies
**Blocked by:** [list or "none"]
**Blocks:** [list or "none"]

## Content Direction
<!-- Captured during content-spark - assumptions surfaced and resolved -->

## Visual Direction
<!-- For type: ui stories only - captured during creative-spark -->
**Vibe:** [Name from creative-spark, e.g., "Friendly Energy"]
**Feel:** [2-3 words, e.g., "Clean, warm, approachable"]
**Inspiration:** [Reference sites/patterns]
**Motion:** [Animation approach from creative-spark]

**Element Binding Table** <!-- per-element visual intent; plan-chunks binds rows as [visual-source:] Contracts -->
| Part | Role/State | Token | Value/Source |
|------|------------|-------|--------------|
| [element] | [role/state] | [token] | [tokens.yaml / mockup / TBD] |

<!-- Leave empty for non-UI stories -->

## Wireframe
<!-- For type: ui stories - capture the chosen layout as ASCII art -->
<!-- This preserves the visual context for plan-chunks -->

```
[Paste the chosen wireframe option here]
```

<!-- Leave empty for non-UI stories -->

## Acceptance
<!-- Detailed criteria added via plan-chunks -->

## Chunks
<!-- Detailed chunks added via plan-chunks -->

## Notes
[Any additional context, open questions, references]
```

### Step 7: Visual Cohesion Review (Optional)

Check if the cycle has UI stories that would benefit from a cohesion review:

Use **Grep** with pattern `^type: ui`, path `.craft/cycles/[cycle]/stories/`, glob `*.md`, output_mode `files_with_matches` → count → `ui_stories`.

**If ui_stories > 1:**

> "This cycle has [N] stories with visual direction. Want to review them for cohesion before implementation?"

Use **AskUserQuestion**:
```
question: "Review visual cohesion across stories?"
header: "Design"
options:
  - label: "Yes, let's review"
    description: "Ensure consistent visual language across all UI stories"
  - label: "Skip for now"
    description: "Move forward, review later if needed"
```

**If user provides custom text:** Ask a clarifying AskUserQuestion to understand their intent.

**If "Yes, let's review":**

⛔ **DO NOT review visual cohesion directly. You MUST invoke the skill:**

```
Skill tool:
  skill: "craft:design-vibe"
  args: "[cycle directory path] — Cycle '[cycle name]' has [N] UI stories with visual direction.
  CYCLE: [cycle-dir-name]
  STORY_VIBES: [story1: vibe1, story2: vibe2, ...]
  TOKEN_FILES: [.craft/design/tokens.yaml]"
```

Include the cycle path, which stories have visual direction, and their vibe names. This gives design-vibe targeted context for the cohesion review.

This hands off to `design-vibe` which reviews visual direction across all stories, identifies inconsistencies, and proposes unified design tokens. Do NOT replicate visual cohesion analysis inline.

**If "Skip for now" or no UI stories:**
- Continue to Step 8

### Step 8: Confirm Cycle

[N] is the number of stories that still need a plan (`status: planning`), and they are the only stories this step offers.

Coming from Step 7, the cycle was just finalized:

> "**Cycle: [Name]** created!
>
> - [N] stories captured (all `status: planning`)
> - Stories need `plan-chunks` before implementation
>
> What's next?"

Sent here by the cycle-design dispatch, the cycle was finalized earlier and some of its stories may already be planned, so open with this line instead: "**[Cycle name]**: [N] stories still need a plan." (with N = 1: "1 story still needs a plan.").

Use **AskUserQuestion** (options vary based on story count):

**If N > 1 (multiple stories):** one card, question "What's next?", header "Next step", at most four options in this order:
1. "Plan all [N] stories", always, because a Go run picks it by that label.
2. Each story that still needs a plan, as its own choice named by its number and title, in story order, as many as fit. Picking one starts planning it without asking which story.
3. With room left: "Keep in planning", then "Review visual cohesion".

**If N = 1 (single story):**
```
question: "What's next?"
header: "Next step"
options:
  - label: "Explore a story creatively"
    description: "Run creative-spark on a story to explore design options"
  - label: "Plan a story now"
    description: "Run plan-chunks on a story to make it implementation-ready"
  - label: "Review visual cohesion"
    description: "Run design-vibe to ensure consistent visual language"
  - label: "Keep in planning"
    description: "I'll come back to plan stories later"
```

Leave "Explore a story creatively" off that card when the story's look is already settled: its header has a non-empty `mockup:`, `annotate:` or `dial:` line, its `## Visual Direction` has a filled-in binding table, or its own text names the look to copy. The other three options stand.

**If user selects "Other" or provides custom text:** When it names a story that still needs a plan, such as one left off the card for room, plan that story as if it were picked on the card. Otherwise ask a clarifying AskUserQuestion to understand their intent before proceeding.

**Note:** This step leaves the cycle's status as it is; stories still need planning before the cycle can be implemented.

**If user wants to explore a story creatively:**

⛔ **DO NOT generate creative options directly. You MUST invoke the skill:**

```
Skill tool:
  skill: "craft:creative-spark"
  args: "[story name] — [context from story file]
  STORY: [story-name]
  CYCLE: [cycle-dir-name]
  CYCLE_GOAL: [cycle goal]"
```

This hands off to `creative-spark` which generates options, wireframes, and visual direction. After the user picks a direction, update the story file with the chosen spark and visual direction.

**If user wants to review visual cohesion:**

⛔ **DO NOT review visual cohesion directly. You MUST invoke the skill:**

```
Skill tool:
  skill: "craft:design-vibe"
  args: "[cycle directory path] — Cycle '[cycle name]' has [N] UI stories.
  CYCLE: [cycle-dir-name]
  STORY_VIBES: [story1: vibe1, story2: vibe2, ...]
  TOKEN_FILES: [.craft/design/tokens.yaml]"
```

This hands off to `design-vibe` which reviews visual cohesion. Do NOT replicate this work inline.

**Before planning any story**, check `alignment` in frontmatter. If `alignment: pending`, run the alignment check first. Read `alignment-check.md` (one directory up from this file, in `commands/references/`) and follow the loop for each story before invoking plan-chunks. The alignment check surfaces product questions from codebase investigation - it must complete before chunking begins.

**If user wants to plan all stories:**

⛔ **DO NOT plan chunks directly. You MUST invoke the skill:**

```
Skill tool:
  skill: "craft:plan-chunks"
  args: "DIRECTION_CONFIRMED: true
  MODE: batch
  CYCLE: [cycle-dir-name]
  CYCLE_GOAL: [cycle goal]"
```

This hands off to `plan-chunks` in batch mode, which reads the dependency graph from story files, plans dependency chains sequentially (level by level), and parallelizes independent stories within each level. The skill handles agent orchestration, batch triage, per-story approval, and story file writing. Do NOT replicate any of this inline.

**If user wants to plan a specific story:**

⛔ **DO NOT plan chunks or break down implementation directly. You MUST invoke the skill:**

```
Skill tool:
  skill: "craft:plan-chunks"
  args: "[story file path] — Part of cycle '[cycle name]'.
  DIRECTION_CONFIRMED: true
  STORY: [story-name]
  CYCLE: [cycle-dir-name]
  CYCLE_GOAL: [cycle goal]
  SIBLINGS: [story1, story2, story3]
  DECISIONS: [key decisions from planning discussion]"
```

Include the story path, cycle context, sibling stories, and any relevant discussion context. This gives plan-chunks the full cycle picture for coordination.

This hands off to `plan-chunks` which produces detailed chunk-by-chunk implementation plans. Do NOT replicate planning inline. Story becomes `status: ready` when chunks are complete.

**After plan-chunks returns:** Check if all stories in the cycle are now `status: ready`. If so, clear this terminal's planning record - the cycle is implementation-ready:

Use **Glob** with pattern `.craft/cycles/[cycle]/stories/*.md` → count → `stories_total`.

Use **Grep** with pattern `^status: ready`, path `.craft/cycles/[cycle]/stories/`, glob `*.md`, output_mode `files_with_matches` → count → `stories_ready`.

If `stories_total > 0` and `stories_total == stories_ready`:
```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/planning-cycle.sh" clear "[cycle_dir]"
```
A line starting `planning-cycle:` is only a note: say it and go on, since this flow keeps its own `cycle_dir`.

**If kept for later:**
- Clear this terminal's planning record:
```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/planning-cycle.sh" clear "[cycle_dir]"
```
- The cycle's status stays as it is until activated

---


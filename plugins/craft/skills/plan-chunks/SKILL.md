---
name: plan-chunks
description: This skill should be used when the user asks to "plan chunks", "break this down", "plan the implementation", or when a story has status planning and needs implementation details before building. Required before any story can be implemented. Turns a story into a chunk-by-chunk build plan with file lists, the contracts chunks share, named tests and risks. Supports parallel planning of multiple stories via batch mode.
version: 5.0.0
allowed-tools: ["Read", "Write", "Edit", "Glob", "Grep", "Task", "Skill", "SendMessage", "AskUserQuestion", "Bash(bash \"${CLAUDE_PLUGIN_ROOT}/skills/story-implement/scripts/story-readiness.sh\")"]
---

# Plan Chunks (Orchestrator)

You coordinate planning. The plan-chunks-agent researches the codebase and writes the plan into the story file. Your job: make sure the story is fit to plan, launch the planner, check what it wrote, take the decisions that belong to the user to the user, and mark the story ready when they approve.

The user builds products from these plans and does not read them line by line, so three things matter most: a wrong line in the story never reaches the planner, the user sees every decision that was theirs to make, and nothing reaches implementation that would leave the implementer guessing.

Never start this skill on your own initiative. The user must have asked to plan, through a command, a flow that offered it, or their own words.

## Inputs

Callers may pass labeled fields; use them to skip rediscovery, and work without them when absent:

- `STORY:`, `CYCLE:`, `CYCLE_GOAL:`, `SIBLINGS:` - where the story sits and what is around it
- `APPROACH:`, `KEY_FILES:` - context from an earlier discussion; pass it to the agent as a starting point to check, not as settled fact
- `DECISIONS:` - what the user decided in that discussion; pass it to the agent as the user's decisions, checked the way the story's own Decisions section is and never quietly changed, because only the user can reopen one
- `DEPTH:` - creative / smart / spark; how much triage to do
- `MODE: batch` - plan every planning story in the cycle (see Batch Planning)
- `DIRECTION_CONFIRMED: true` - the caller already confirmed direction with the user

**Project root** is the story file's path up to `/.craft/`. Don't use `$CRAFT_PROJECT_ROOT` for it; in a monorepo it can point at the wrong level.

**Under a Go run** (only when `${CLAUDE_PLUGIN_ROOT}/commands/references/go-run.md` is in force for this conversation): at the start run `python3 "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/go-brief.py" <cycle-dir>`. On `prompts=answer`, every prompt and card here follows go-run.md's `## Known prompts` and `## Planning`, and the implementation hand-offs go to its `## At the stage ceiling`. Any other verdict ends the Go run as go-run.md says, and this skill asks everything as written.

## Which story

Claude Code ran the readiness script, the one `craft:story-implement` reads, as this skill loaded. Its lines follow, and they count unless the call gives a story path, `STORY:` or `MODE: batch`:

!`bash "${CLAUDE_PLUGIN_ROOT}/skills/story-implement/scripts/story-readiness.sh"`

When no line starting `active cycle:` or `readiness:` sits right above, the line did not run: run that same command as an ordinary Bash call first, and use its output.

**Named stories** match a line by its path, its file name with or without `.md` and its number prefix, or its title, the way `craft:story-implement` matches them. A match on a `resume` line is never planned: a build is reading its chunks, and a new plan would change them under it. Say `"[title]" is being built and already has its plan.` and stop. Any other match is the story to plan. A name that matches two or more of those other lines is the one question, offering only those. A name with no line at all gets `"[name]" is not a story I can plan: no story by that name is waiting in a cycle or the backlog.`, except when the list ends with a `not ready: [N] more` line: the story may be one it cut, so first look for its file under `.craft/cycles/` and `.craft/backlog/`, and a file found there is the story to plan.

**Nothing named:** the stories to plan are the `not ready` lines whose need is `needs its chunks planned`, in every open cycle the list shows. A line's cycle is the folder after `.craft/cycles/` in its path.

- One such line is the one answer: plan that story.
- Two or more: ask the one question below. Recommend a story from the cycle this conversation designed or is talking about, else from the first active cycle line's cycle that has one, else from the one cycle all the lines sit in. With none of these, you cannot tell which cycle.
- None: say `Nothing in an open cycle needs its chunks planned.` and stop.

**The one question** is this AskUserQuestion. Each story's label is `Story [N]`, the number its file name starts with, and its description is `Title: ` followed by the story's title; a story whose file name has no number uses its title as the label. When the choices come from more than one cycle, each description ends ` (in [cycle title])`, the title in that cycle's `cycle.yaml`, and two labels that would read the same each add their cycle's number. End the label of your pick with "(Recommended)"; when you cannot tell which cycle, no label says it. Add no reasoning and no "do something else" option. Offer each story, plus `Plan all [N] stories` for each cycle with two or more of them, when that fits in four choices. When it doesn't, offer the story you recommend, `Plan all [N] stories` for its cycle, then that cycle's other stories, up to four choices; when you cannot tell which cycle, offer one `Plan all [N] stories` per cycle instead, at most four, in the list's order. A cycle with only one story to plan gets no `Plan all` choice: offer its story instead. A `Plan all [N] stories` choice's description is its cycle's title, and it runs Batch Planning with `MODE: batch`, `CYCLE: <that cycle's folder>` and `CYCLE_GOAL: <the goal in its cycle.yaml>`.

```json
{"questions": [{"header": "Plan", "multiSelect": false,
  "question": "Which do you want planned?",
  "options": [one object per choice, at most four]}]}
```

A pick on this card is the user's own words asking to plan it: Phase 0.5 does not ask again, and `Plan all [N] stories` runs with `DIRECTION_CONFIRMED: true`.

## The planning stage

The progress band shows the terminal planning a story which planning phase it is in, from a `planning_stage` field in the story's frontmatter. Keep it true, and only through the script, which writes the line atomically so other terminals never read a half-written file:

```bash
"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/planning-stage.sh" [story-file] <stage>
"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/planning-stage.sh" [story-file] clear
```

Stages: `content-check`, `alignment-check`, `direction`, `planner`, `plan-check`, `triage`. Write a stage when its phase begins (never for a skipped phase, again on re-entry). Marking the story ready clears it. Every other way out (the user stops, a story is excluded, an error ends the flow) runs `clear` first, because a leftover stage shows a story nobody is planning. In batch, one call per story.

## Phase 0: Get the story ready

Read the story file. Then run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/story-rules.sh" "<story file>" orchestrator` and follow what it prints before any later phase; no output means nothing applies. A line starting `STORY RULES UNAVAILABLE`, or a non-zero exit, means part of the check could not run: follow whatever did print, tell the user in one line what it said, and plan on. For a story in a cycle, read its `cycle.yaml`; if it has a non-empty `source_issue`, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/tracker-follow.md` with that cycle's directory and continue only through its `## Continue`.

Sibling stories: use `SIBLINGS:` if given; otherwise look at the cycle's other stories and keep the ones that share files, components or terms with this one. Their names, files and decisions go to the agent so it reuses instead of rebuilding. (Details: `${CLAUDE_PLUGIN_ROOT}/skills/plan-chunks/references/research-integration.md`.)

### Phase 0.3: Story check

Before anything else is asked or planned, read the story the way a reviewer reads a pull request, against the code it names. The planner plans what the story says and the builder builds what the plan says, so a wrong line here ships. This is a short read (the story, then the files and lines it cites). It finds problems; it does not solve them. The planner does the research.

Look for three things:

- **Code handed over as the product.** The story tells the builder to ship, copy or port existing code (a trial, a prototype, an earlier version, "as-is", "exactly as it works today") and does not say what that code must handle. Code written to try a look or a flow has only met the inputs its author tried. Whether it survives odd input, its own limits or a restart is unknown until someone asks. One exception: when the story's frontmatter has a non-empty `mockup:`, the line telling the builder to port the mockup's look and motion unchanged is not a finding and is never reworded, because the user approved that look running in their browser. Script in the mockup that handles data still gets this check.
- **Claims about the code that are no longer true.** Something the story calls missing has already landed; a file, function, step or line it cites has moved or gone; callers exist that it does not list.
- **Lines that contradict each other,** where a builder would have to pick one.

Nothing found: say so in one line and go on. Otherwise write stage `content-check` and ask one card per finding, headed `Story check`. Show the story's line, what you found in the code, and the wording you propose. Options: `Fix the story first (Recommended)`, `Plan it as written`, `Stop here`. With three or more findings, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/question-card.md` and put them on one page as its `Three or more at once` says.

- **Fix:** reword only the words that are wrong, and keep everything else in the line. For handed-over code, that means the words that make the old code itself the product: the story keeps saying what the feature must look like and do, keeps citing the old code as the reference for that, and stops saying its code ships unchanged. Do not write what the code must handle; you have not done that research. Record it in a `## Story Check` section instead: the date, the old line, the new line, and the open question for the planner ("what must this code survive that the trial never met?"). For a stale claim, correct the claim and record the old line. For a contradiction the user has to settle, the card asks which line wins.
- **Plan it as written:** change no line. Record each finding in `## Story Check` as an open risk for the planner.
- **Stop here:** clear the stage and stop.

A `STILL OPEN` line in the story holds it, whether or not this check found anything. A story blocked by one that has it waits too: say what it waits on, clear the stage and stop. If the line is the story's own and the user named this story or that question, or it's the only story this run would plan, ask it first, on its own, as `Three or more at once` in `${CLAUDE_PLUGIN_ROOT}/commands/references/question-card.md` says; if the story already has its chunks, apply the answer and go to S-4. If the answer changes what they were built on, tell the user "Your answer changes the plan, so the planner is updating it." and have the planner do it. It's an update, never a redo or a re-plan. Send it the answer as S-2 does for a plan fork, to keep every other answer and report only what changed, then go on from S-2. Otherwise, as in `Plan all`, leave the story out and say what it waits on.

In batch, run it per story before the first launch.

### Phase 0.4: Content direction

(Skip in batch; batch checks it per story in Batch Planning.) If the story has no non-empty `## Content Direction`, write stage `content-check` and ask (AskUserQuestion), headed `Prerequisite`: `Run content-spark first (Recommended)` or `Plan anyway`. To run it, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/content-spark-inline.md` and follow it against this story. Never invoke it through the Skill tool, because a nested skill breaks control flow back to this one.

### Phase 0.45: Alignment

Skip when the frontmatter says `alignment: complete` and the story has an `## Alignment` section. Otherwise write stage `alignment-check`, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/alignment-check.md` and run its loop: it surfaces conflicts with existing code and product questions only the user can answer, records the `## Alignment` section and sets `alignment: complete`. In batch, list the stories that need it and ask whether to run them first or let the agents use their judgment. A story left with a `STILL OPEN` line isn't planned: clear its stage and stop, or in batch, leave it out and plan the others. The judgment choice never covers it.

### Phase 0.46: Visual direction

Only for `type: ui` stories, not in batch, and only when `## Visual Direction` has no filled-in binding table (a row for each part of the wireframe). Skip it when the story's header has a non-empty `mockup:`, `annotate:` or `dial:` line, or the Phase 0 story-rules call printed for this story, because that look is already settled. Skip it too when the story's own text names the look to copy (an existing element or a named pattern, as in "a copy of the create toast"), and say in one line that planning took the look from the story. Write stage `direction` and ask (AskUserQuestion), headed `Prerequisite`: `Riff visual options first (Recommended)` or `Skip - I know what I want`. To riff, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/creative-spark-inline.md` and follow it.

### Phase 0.5: Direction confirmation

Skip when `DIRECTION_CONFIRMED: true`, or when the user's own words in this session asked to plan this story. Otherwise write stage `direction`, show the story title and Spark, and ask (AskUserQuestion): `Plan it`, `Explore creatively first` (clear the stage and stop) or `Adjust the scope` (discuss, update the Spark, ask again). In batch, show all sparks in one table and ask once (AskUserQuestion): `Plan all`, `Review individually` or `Exclude some`.

## S-1: Launch the planner

Write stage `planner` (every launch, including re-launches). Invoke the Task tool with `subagent_type: "craft:plan-chunks-agent"`. The prompt carries:

- The story file's full path, the cycle directory (or `backlog`), and the project root.
- `PLUGIN_ROOT: <resolved ${CLAUDE_PLUGIN_ROOT}>` - the agent cannot resolve that variable itself.
- A FIRST ACTION block when the story names files (Likely Files, `KEY_FILES:`, Scope): one ready-to-run line per relevant directory, resolved, so the agent orients from the map before opening files:
  ```
  **FIRST ACTION - before reading any source file, pull your read plan:**
  "[PLUGIN_ROOT]/scripts/map/map-run.sh" assemble "[dir]" --root "[project root]"
  Each slice line ends in [off=N,lim=M] - issue those ranged Reads. An empty slice means orient that area normally.
  ```
- Sibling context, the cycle goal, and the story's Content Direction text if present.
- `APPROACH:`, `KEY_FILES:` when given, introduced as "starting context to check against the code, not settled fact".
- `DECISIONS:` when given, introduced as "decided by the user: check each against the code as you do the story's own decisions, mark it valid, concern or invalid, and never quietly change one".
- "Keep every Glob, Grep and Read inside the project root."
- "Write the planned story file with Write, keep status: planning, and return only your concerns summary."

## S-2: Check what came back

**A PLAN FORK** means the agent hit a decision that belongs to the user and splits the plan in two. Read `${CLAUDE_PLUGIN_ROOT}/commands/references/question-card.md` and ask it as one card. Send the answer back: SendMessage to the agent's ID if the launch result showed one; otherwise re-launch S-1 with the answer in the prompt. Never guess an address.

**A RESEARCH REQUEST** means a load-bearing outside fact three searches did not settle. If the story already has a `planner door` run line, ask the user on a card what the plan should assume. Otherwise Read `${CLAUDE_PLUGIN_ROOT}/commands/references/research-inline.md` with `QUERY` = the request's Question, `STORY`, `DOOR=planner`; then write stage `alignment-check`, run `${CLAUDE_PLUGIN_ROOT}/commands/references/alignment-check.md` from Step 0 skipping its outside-world step; then re-launch S-1 with the answer in the prompt. A `STILL OPEN` line stops it here, as in Phase 0.45.

**A concerns summary** means the plan is written. Write stage `plan-check` and read the story file. Check that:

1. It has `## Chunks` with at least one `### Chunk N:` heading.
2. `chunks_total` in the frontmatter matches the number of chunks, and there are no more than 7.
3. Every chunk has **Goal**, **Files** (each line `` `path` - create ``, `modify` or `read-only`), **Contracts**, **Test cases**, **Run** and **Done When**. A chunk that changes only docs or prompts needs no Test cases or Run.
4. Every chunk that changes code has a Done When item saying its Run commands pass. A chunk that leaves the project broken until the next one finishes cannot be checked on its own.
5. `## The Pitch` has a sell and a `| Condition | Secured by |` table, every row tagged `verified`, `system-owned` or `unverifiable`.
6. `## Acceptance` lists specific, checkable criteria.
7. For a UI story with a filled-in Visual Direction binding table, every non-`TBD` row is pinned in some chunk's Contracts with a `[visual-source:]` receipt.
8. Every Spark requirement has a home in some chunk. Read the Spark, list what it asks for, and find each one. Every open question in `## Story Check` is answered by a contract or a named test, or sits on a **Not covered** line with its reason.
9. No **Not covered** line leaves out a risk that a file some chunk creates or modifies could guard against, or gives as its reason that another program, script or person will behave. Those are covered by a contract and a named test.

If check 1 fails, the agent did not plan: plan inline yourself, following `${CLAUDE_PLUGIN_ROOT}/agents/plan-chunks-agent.md`, rather than blocking the user. If any other check fails, show the user the numbered failures and ask (AskUserQuestion): `Re-plan with the failure list` (re-launch S-1 with it), `Fix the story file by hand` (clear the stage and stop) or `Go on to triage with the gaps named`. Re-plan is the recommended option until the planner has been re-launched once for failed checks on this story. After that, whichever check fails, the question is still asked and its recommended option is to go on to triage, with each failure still standing printed at the top of triage's settled list, so a run never loops.

## S-3: Triage with the user

Write stage `triage`. Read `${CLAUDE_PLUGIN_ROOT}/commands/references/question-card.md` once; it decides how every card reads. This step decides only which items reach a card. One card per item, never several concerns folded into one "all good?", because a folded list gets approved without being read. Three or more ready at once go on one page, still one card per item (`Three or more at once` in that file).

In order:

1. **Critical Blockers** - one card each. If a blocker means the story cannot be planned, clear the stage, stop and say why.
2. **Flagged Concerns** - low confidence: a card with the agent's pick marked proposed and the alternative. Medium: the same plus "keep the plan as written". High: no card; it goes on the settled list.
3. **Not covered** - every risk the planner named and left out of the plan goes on the settled list by name with its reason, so nothing is dropped unseen. The planner is told to cover any risk a user would see or lose data to; if one of those is on a Not covered line anyway, it gets a card: accept it as it stands (proposed), or stop here and re-plan. Never re-launch the planner from inside triage, because it rewrites the story file and the answers already applied would be lost.
4. **Design Decision Validation** - any `concern` or `invalid` row: one card with what the story decided, what the code showed, the agent's fix (proposed) and the honest cost of keeping the original.
5. **Decisions Made** - by Product-stake: `ask` gets a card whatever the confidence; `mention` goes on the settled list; `silent` stays in the table.
6. **Cycle Impact** - one card per row that isn't "none": split the story or keep it whole; reorder the cycle or keep the order; extra work becomes its own story or stays out.

After each answer, apply its edit to the story file right away and say in one line what changed ("kept as planned" for a no-op), so answers survive a session that dies mid-triage. Edit in place, change only what the answer changes, and never touch `## Reference Materials`. With a page, the edits come after the paste (`Three or more at once`). A question left open is written as `STILL OPEN` instead, as that section says.

Items that reach no card are printed before the first question under `Settled without asking - say which to reopen`. When nothing reaches a card, say "No risks or concerns flagged - plan looks clean." and go straight to approval with the settled list on top.

## S-4: Approve

A story with a `STILL OPEN` line, or blocked by one that has it, is never offered for approval or marked ready: say it waits on that question, clear the stage and stop.

Read the story file fresh and present the plan: total chunks and files, the settled list if it wasn't shown yet, the File Impact table, then each chunk as written. Ask (AskUserQuestion) whether the plan looks complete: `Yes, mark ready` or `Mark ready and start implementing now`.

Either answer: confirm every triage answer landed, then

```bash
"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/update-story-status.sh" [story-file] ready
```

## S-6: Hand off

**Hand-back rule.** If cycle-start, story-new or `craft:story-implement` is anywhere up the current call chain, that flow is waiting to resume: on "start implementing", say `"[title]" is ready, and the build comes next.` and return. Never invoke the coordinator from inside a flow that is waiting on you; it would run twice.

With nothing waiting, a "start implementing" answer hands the story over wherever it is: the coordinator builds a backlog story where it is.
- `Mark ready and start implementing now` invokes the Skill tool with `skill: "craft:story-implement"`, `args: "[story-file-path]"`. Never implement directly.
- `Yes, mark ready` asks (AskUserQuestion): `Yes, implement now` (same Skill invocation, or the hand-back rule), `Plan another story` or `Come back later`.

## Batch Planning (`MODE: batch`)

1. **Find the stories.** List `[cycle]/stories/*.md` with `status: planning`. None: say so and stop. One: plan it as a single story.
2. **Story check and content direction.** Run the Phase 0 story-rules call on each story and follow what it prints. Run the story check on each (Phase 0.3). Then write stage `content-check` per story; if any lack `## Content Direction`, ask once for all of them (AskUserQuestion), with Phase 0.4's two options (run it inline, as in Phase 0.4).
3. **Dependencies decide the order.** Every story needs a `## Dependencies` section with a `**Blocked by:**` line and a `## Likely Files` section; if one is missing, stop and ask (AskUserQuestion): `I'll fill it in`, `Scan Likely Files now` or `Cancel batch`, clearing every stage on cancel. A story that says "Blocked by: None" but shares a modify/create file with another batch story gets one card: which plans first, or truly independent (record that on its Blocked by line so it isn't asked again). Then group stories into levels: level 0 has no blockers in the batch; each later level depends only on earlier ones. A story blocked by one with a `STILL OPEN` line waits with it: leave it out and say what it waits on. A circular pair is excluded and reported.
4. **Levels plan in order, never together.** Planners decide names, IDs, file ownership and formats; a planner that runs before its predecessor's plan exists invents its own versions, and the stories then disagree. Tell the user the levels and a rough time (about 8 minutes per level).
5. **Launch each level.** Write stage `planner` per story. With `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`, spawn teammates (details: `${CLAUDE_PLUGIN_ROOT}/skills/plan-chunks/references/team-planning.md`); otherwise launch Task agents with `run_in_background: true` so each summary is saved to disk and survives compaction, and record each story's output file path. Each prompt carries what S-1 lists, plus the other stories' names, sparks and Likely Files, plus: "Batch mode: nobody can answer a PLAN FORK or a RESEARCH REQUEST during this run. Your instructions for batch mode say what to do instead." Wait for the whole level before launching the next.
6. **Pass contracts forward.** For each story in the next level, read each blocker's finished story file and include its chunks' Goal, Files and Contracts only, with: "This plan comes first. Use its names and shapes, extend it rather than duplicating it, and note anything you need it to add."
7. **Check each plan, one at a time.** Read each output file and story file in turn (stage `plan-check`), run the S-2 checks, and keep only the metadata: chunks, files, concerns, File Impact. Never hold two plans in context. Then compare File Impact tables across stories for shared files, duplicate components and conflicting decisions; each is a triage item.
8. **Failures.** If any story failed, ask (AskUserQuestion): `Retry failed stories` (as single stories), `Skip them for now` or `Retry all` (clear stages accordingly).
9. **Triage.** Read `${CLAUDE_PLUGIN_ROOT}/skills/plan-chunks/references/batch-triage.md` and run it (BT-1 to BT-7). One card per item, grouped by story; approval reads each story file fresh, one story at a time. Three or more items share one page (`Three or more at once` in `question-card.md`); approvals stay in chat, and a story with a `STILL OPEN` line gets none.

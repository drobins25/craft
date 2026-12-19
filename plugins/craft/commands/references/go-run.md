# Go Run (Inline Reference)

This file is read once, by `/craft:cycle-design`'s tracker intake, when the newest Go on a tracker issue says Craft should answer the workflow's own prompts. From then on it governs every prompt in the run: how Craft picks an answer, what still stops, and where the run ends.

**DO NOT invoke this as a skill via the Skill tool.** The parent flow Reads this file and applies it inline. Its only Skill invocation is `craft:craft-cycle-start` at `## At the stage ceiling`.

The reason for all of it: the Go already told Craft how far to go and how to run. Asking the same person the same routine questions again would turn a handed-off task back into a questionnaire. Real decisions stay theirs.

## When a run is a Go run

A Go run starts only when this conversation's brief printed the line `I'll answer Craft's own prompts and stop only for product forks.` A Go found in a paste, or any other verdict, never starts one. The decision comes from the copied Go and nothing else, never from the session's autonomous flag or from the issue's status, because either can be left over from an unrelated run.

Re-derive the verdict from the copied Go at three points:

- right after intake's copy line, once the cycle exists,
- at cycle-start's Go paragraph,
- after compaction (see `## After compaction`).

Each time, run:

```bash
python3 "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/go-brief.py" <cycle-dir>
```

Anything other than `prompts=answer` ends the Go run. Print exactly:

`The copied Go for <KEY> doesn't say to answer Craft's prompts anymore, so I'll bring them to you.`

From then on every prompt is asked as usual, so a newer or changed Go can never leave Craft answering for someone who asked to be consulted.

## Answering a prompt

Check `## What still stops` first. A prompt that is not a stop is answered, never rendered, in this order:

1. Its row in `## Known prompts`. The table wins over any marker, because several prompts on this path list a neutral or misleading first option.
2. The option marked `(Recommended)`, `(recommended)`, or a card's `(proposed)` option `a.`, or the option its own step's prose recommends.
3. The first listed option.

A free-text question is answered with words quoted from the copied issue, or else one sentence drafted from it. Never invent a goal the issue does not support. A prose question with its own row in `## Known prompts` is not free text: it takes the row's answer.

The prompt is not shown. After the answer's effects and writes have landed, print one line so the run stays traceable:

- picker: `Answered '<header, else question text>' with '<label>' (recommended).`
- card: `Answered '<card question>' with 'a. <option title>' (recommended).`
- free text: `Answered '<question>' with '<answer>' (drafted from <KEY>).`
- prose question with a row: `Answered '<question>' with '<row answer>'.`

The line comes after the writes so it never claims something that has not happened.

## What still stops

Each case prints its line as visible text (a plain message to the user, never only in your reasoning), copied word for word, in the same turn and immediately before the prompt or card is rendered. A paraphrase such as "this is a product fork, so I'm pausing" does not count. The prompt is then asked exactly as it would be without a Go, except a can-wait fork under `### Where a fork goes`, which is posted and not asked. After the user answers, the run goes back to answering.

- A product fork prints `This one is a product fork, so it's yours.` When forks are posted to the issue, the lines under `### What the session says` replace this one.
- A shared write (a push, a PR, a tracker or chat post, a shared config change) or a destructive step (deleting stories, files or branches, discarding uncommitted work) prints `This one needs your yes: <what it would change, in a few words>.` A question posted under ## Product forks is the one exception, because the Go's Questions line already says yes to it. The cycle-update post named in `## Known prompts` is the second exception, for the same reason.
- A prompt the Go gives no clear answer to prints `This one has no clear answer from the Go, so it's yours.`
- Going past the stage is stopped by intake's stage check and by `## At the stage ceiling`.

Host tool-permission prompts are never answered or changed: they belong to the person's own settings.

## Product forks

A product fork is a choice only the user can make, where the plan is worse if Craft decides. These are always forks:

- (a) an alignment-check finding that survives that check's Step 2 filter, asked at its Step 3 (`${CLAUDE_PLUGIN_ROOT}/commands/references/alignment-check.md`);
- (b) a planning agent's PLAN FORK;
- (c) any Critical Blocker, including the research type in batch triage;
- (d) any other card or question that passes the same two-part test: only the user can choose, and the plan is worse if Craft decides. That always includes picking among creative directions (a creative-spark, a design-vibe or a mockup pick).

### Where a fork goes

Posting applies only when this is a Go run and `go-brief.py <cycle-dir>` (or, before the cycle exists, the staged go file) prints `questions_line=Questions go to: the issue`. Otherwise forks are asked here, in this session, on their normal card, with the line from `## What still stops` above them, and nothing is posted. Posting to the tracker is a shared write, and the Go's own Questions line is the only permission for it.

### Blocking or can wait

Decide this for every posted fork. The default is that it can wait. The fork test above decides whether Craft asks at all, not whether it blocks, and "the plan is worse if Craft decides" is never by itself a reason to block. A fork blocks only when one of these holds, and the decision names which one:

- it is a Critical Blocker;
- no option is one Craft would defend as `a.`;
- an option goes past the Go's `Scope:` or stage;
- acting on `a.` would itself be a shared write or a destructive step.

Every other fork can wait: post it, print the can-wait line, apply `a.`, and do not ask the card in the session.

### The comment

Post a new top-level comment through whatever tracker tool the host has: never an edit, never a reply. Its body, in order:

1. `## Question from Claude - <topic>`, where the topic is at most 60 characters, has no newline, and is unique among the `## Question from Claude` headings already on the issue.
2. The card from `${CLAUDE_PLUGIN_ROOT}/commands/references/question-card.md`'s `## The card, in order`, from the question line through `**Why:**`, with at most three options and `a.` marked `(proposed)`. The `**Question N of M:**` header is replaced by the heading above.
3. For a fork that can wait: `**If nobody answers:** I go with a and keep working. An answer here is read at the next story start or pickup.` For a blocking fork: `**If nobody answers:** I stay stopped until you answer, here or in the session.`
4. `Answer in a new comment: a letter, "yes" for a, or your own words.`

No line in the body starts with `## Go`, and there are no file paths: the issue is read by people who never open the repo.

### What the session says

- **Can wait:** once the post's own result confirms it, print `Posted a product fork on <KEY>: <topic>. Going with a. <option title> until you answer there.`, then apply `a.` through the prompt's existing answer-time write. An answer that arrives later is input for work not yet done.
- **Blocking:** print `This one is a product fork, so it's yours. It's posted on <KEY> too, and I'm stopped until you answer.`, then ask the card here as usual. After an answer here, post one new top-level comment `Answered in the session (<topic>): <letter>. <option title>.` and continue.
- **A post that is not confirmed:** print `I couldn't post this on <KEY>, so I'm asking here.` and ask here as usual. No retry.

## Known prompts

These prompts sit on the path from pickup to the stage. Each row names where the prompt lives, then what a Go run answers. The cycle gate's question text still prints before its answer, so what gets written is always on screen.

| Where | Prompt | Go answer |
|---|---|---|
| Step 1 goal | free text, when the issue has no quotable goal | the drafted goal |
| Step 1 gate | `Confirm cycle` | `Confirm and proceed` |
| Step 1b | `Depth` | `Add stories now`. If Step 1b's own check would recommend the roadmap, it is a product fork. |
| Step 2 | the story list's closing ask, `Save these as the sparks?` | yes. The list itself still prints. |
| Step 5 | `Review` | `Yes, finalize the cycle` |
| Step 7 | `Design` | `Skip for now` |
| Step 8 | `Next step` | `Plan all [N] stories` when N > 1, `Plan a story now` when N = 1 |
| plan-chunks Phase 0.4, and content-spark in a batch | `Prerequisite` | `Run content-spark first (Recommended)` |
| plan-chunks Phase 0.46 | `Prerequisite` (visual riff) | `Skip - I know what I want` |
| content-spark Phase 1 | `Content`, when the story already has Content Direction | `Keep it` |
| content-spark Phase 4 | assumption prompts | never the first-option fallback: each takes the fork test. A fork stops. A non-fork answers `Yes, that's right` only when the copied issue or its comments support Craft's guess, otherwise it is a fork. |
| Batch triage | alignment-pending card | `Run the alignment check first` |
| S-2 | structural-issues card | `Re-plan with the failure list`, once per story. A second structural failure for the same story stops with `This one has no clear answer from the Go, so it's yours.` |
| S-4 | plan approval | `Yes, mark ready` |
| BT-5 | per-story approval | `Approve`. The batch form answers `Approve all`. |
| S-6 | offer implementation | `Yes, implement now` at a build stage, `Come back later` at plan |
| BT-7 | next steps | `Start implementing` at a build stage, `Done for now` at plan |
| story-implement | the take-over ask for a named story another terminal holds | not answered: it prints `This one has no clear answer from the Go, so it's yours.` |
| story-implement | a question Wright sends up with its pick | the agent's pick, unless `## What still stops` applies |
| story-implement | a stopped story's `Question:` | not answered: it prints `This one has no clear answer from the Go, so it's yours.` |
| story-implement | the end `Question:` that offers a next step, and Wright's `Next:` lines | neither is asked, and nothing they name runs. The `Next:` lines are listed under `Left open:`, and the stage line from `## At the stage ceiling` ends the run. |
| tracker-follow.md card | `Update cycle <N> from <KEY>, keep cycle <N> as it is and plan anyway, or stop here?` | `a. Update cycle <N> from <KEY>`. The diff prints as the log and the save question takes yes. After the write, print `Answered 'Update cycle <N> from <KEY>' with 'a. Update cycle <N> from <KEY>' (recommended).` and the update's `say`. When `go-brief.py <cycle-dir>` prints `questions_line=Questions go to: the issue`, also post one new top-level comment headed `## Update from Claude - cycle <N> follows <KEY>` carrying the diff and `Stories already in cycle <N> are not changed.`, with no file paths and no line starting `## Go`. A confirmed post prints `Posted the update to cycle <N> on <KEY>.`; an unconfirmed one prints `I couldn't post this on <KEY>, so the update is only in this log.` |
| tracker-follow.md | `Plan anyway, or stop here?` | `Plan anyway` |
| cycle-design, after a bug ticket | `What should the story do?` | free text: words quoted from the copied issue, or else one sentence drafted from it |

A prompt in this table that is also a stop class (for example a `Depth` that would recommend the roadmap) follows `## What still stops`, not its row.

## Planning

A triage item that is a product fork is asked on its card as usual. Any other item (the single-story S-3 steps, and batch triage BT-2, BT-3 and BT-4) never becomes a card: its proposed option is applied through the existing answer-time write, then its log line prints. A BT-4 answer still writes both stories. The settled list prints as usual, so the user can see every call that was made for them and reopen any of it.

## At the stage ceiling

The stage comes from intake's stage line and never goes past it.

- **plan:** the run ends after planning. Print exactly `Stage for <KEY> is plan, so I stop after planning: <R> of <N> stories ready.` where `<R>` counts stories marked ready and `<N>` all stories in the cycle. Nothing is implemented.
- **build** and **build and open the PR:** invoke `craft:craft-cycle-start` with args `<cycle-dir-name>`. Cycle-start activates the cycle without its Ready prompts and hands `craft:story-implement` the args `the ready stories in <cycle-dir-name>`, which builds them one at a time in the background. Craft never opens PRs, so the two build stages behave the same inside Craft.

After the coordinator's report on the last story, when its read of the cycle's story statuses finds every story `complete`:

- build prints exactly `Stage for <KEY> is build, so I stop here: every story is built and nothing is pushed.`
- build and open the PR prints exactly `Stage for <KEY> is build and open the PR: every story is built, and Craft doesn't open PRs, so the PR is the next step outside Craft.`

Anything else leaves the coordinator's report standing alone. `craft:craft-cycle-complete` is never invoked: wrapping up a cycle is past the stage.

## After compaction

Compaction drops this file from context. When the reinjected context names a Go on an issue and this conversation was running that Go, re-read this file before the next prompt, then re-derive the verdict as in `## When a run is a Go run`. A conversation that was not running that Go does not adopt it: a later manual session on the same cycle stays interactive.

# All commands

[← Back to the README](https://github.com/drobins25/craft)

You rarely type these. Craft routes plain English to the right one - this table is for when you want to be explicit.

*How `/craft` chooses what to invoke is mapped in [plugins/craft/docs/decision-tree.md](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/decision-tree.md).*

| Command | Purpose |
|---------|---------|
| `/craft` | Main entry point - start here |
| `/craft:status` | Terminal snapshot of progress - cycles, stories, backlog |
| `/craft:dashboard` | Opens the project graph page in your browser - cycles, stories, and every record, all connected |
| `/craft:notebook` | Low-ceremony capture for ideas, todos, and notes (durable project facts). Graduate / mark done conversationally - no subcommands needed for lifecycle. |
| `/craft:decisions` | The Shelf - what's waiting on you, what's ruled and ready, what a story is building, and what's done. Rule on a card, reopen or retire one, or move one to another topic. |
| `/craft:bugs` | File a bug without fixing it - one door for a person mid-conversation or an agent mid-run. Opens with the open pile; closing a bug is a word and one confirmation. See [Bugs](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/bugs-and-quick-fixes.md#bugs). |
| `/craft:riff` | Riff on an idea together - a two-player conversation in small beats, one concept at a time, until it's ready to build. Bare invocation opens from the oldest open notebook idea. |
| `/craft:story-new` | Create story (lands in backlog) |
| `/craft:story-implement` | Build a story in the background, or pick up the one in progress |
| `/craft:story-archive` | Move story back to backlog |
| `/craft:story-delete` | Delete a story |
| `/craft:cycle-design` | Design a cycle (new or existing) |
| `/craft:cycle-start` | Activate a cycle |
| `/craft:cycle-assign` | Move story to cycle |
| `/craft:cycle-complete` | Complete a cycle, trigger reflection |
| `/craft:analyze` | Run QA, UX, Creative, Style, or Walkthrough analysis |
| `/craft:review` | PR-style code review - branch, story, or project audit. `--maze` flag enables perpendicular review via maze-architect. Every run on your own work leaves a record, clean or not, and every finding gets a proposed door; reviewing someone else's PR leaves nothing in your project |
| `/craft:reflect` | Turn what craft learned into your project's own Claude setup. After you approve, it writes conventions to `.claude/CLAUDE.md`, rules, skills and commands under `.claude/`, and automation hooks to `.claude/settings.local.json` |
| `/craft:update-docs` | Re-scan project, update documentation |
| `/craft:docs` | Generate or update docs using the crystallized doc-writer agent (two-pass: brief then generate) |
| `/craft:become` | Crystallize a tool, role, or person into a portable 9-section agent with beliefs and scar tissue |
| `/craft:ask` | Consult a workshop agent - routes your question to the best available mind |
| `/craft:workflow` | Workflow router - dashboard, status, and dispatch to workflow-run or workflow-design. Full format reference: [plugins/craft/docs/workflow-reference.md](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/workflow-reference.md). |
| `/craft:workflow-run` | Run a workflow session - start, continue, next, run-all, batch-create, mark ready |
| `/craft:workflow-design` | Author workflow definitions - create new, edit existing, archive unused |
| `/craft:research` | Ad-hoc research - discover, elaborate, synthesize with ranked branches |
| `/craft:research-verify` | Verify existing research findings against independent primary sources |
| `/craft:adhoc` | Adhoc fix or tweak without story ceremony. Bugs record to `.craft/fixes/`, tweaks to `.craft/tweaks/`. See [Adhoc](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/bugs-and-quick-fixes.md#adhoc). |
| `/craft:artifact` | Puts three or more questions, or a long draft, on one page. Click your answers, add notes, press Copy all answers and paste once |
| `/craft:mockup` | Live HTML mockup funnel - 3 options, converge by reacting, graduate to tweak/story/todo. From a cloud session or your phone, or when you ask, a round comes on a page you answer and paste back |
| `/craft:studio` | See your project's looks live in a room made of its own design, and let the muse in for a page you've never seen. Paste a changed color back and Claude asks before saving it to your tokens |
| `/craft:dial` | Live value calibration in the running app - 2-4 lettered candidates injected on the real page, chosen by eye, nothing written to source |
| `/craft:annotate` | Point at anything on a live tab - each pin you send lands as a live change on the page, the run is kept as a record, and it leaves as a tweak, story or todo. See [Annotate](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/annotate.md). |
| `/craft:init` | One-time project setup. Starts a git repository if the folder has no `.git` of its own, since craft commits each finished story |

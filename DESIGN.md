# Craft - Design Reference

> Architecture reference for `craft`, a Claude Code plugin that turns the CLI into a development harness. README.md covers what craft is and how to use it, this file covers architecture and internals, and CLAUDE.md is the operating contract Claude works under in this repo.

For definitions of cycle, story, chunk, and the workshop concepts, see plugins/craft/docs/glossary-and-help.md. This file assumes that vocabulary.

---

## Plugin Structure

```
plugins/craft/
├── .claude-plugin/
│   └── plugin.json            ← Plugin manifest (name, version)
├── agents/                    ← Isolated-context specialist agents (26 agents)
│   ├── alchemist.md           ← CSS interaction physicist (crystallized)
│   ├── become-researcher.md   ← Psychological material collector for /craft:become
│   ├── conductor.md           ← AI orchestration architect (crystallized)
│   ├── creative-analyzer.md   ← Delight moments, viral potential
│   ├── crystallizer.md        ← Research-to-agent synthesizer (opus model)
│   ├── doc-writer.md          ← Documentation practitioner (crystallized)
│   ├── guide.md               ← Read-only guide to using craft itself
│   ├── implementer.md         ← Builds one chunk
│   ├── maze-architect.md      ← Perpendicular review question generator (haiku)
│   ├── muse.md                ← Emotional job translator (crystallized)
│   ├── plan-chunks-agent.md   ← Autonomous chunk planning per story
│   ├── pr-reviewer-expert.md  ← PR review (crystallized from CodeRabbit)
│   ├── practitioner-reviewer.md ← Practical experience claims challenger
│   ├── product-anthropologist.md ← Human-truth layer for product decisions
│   ├── project-scanner.md     ← Full project analysis for documentation updates
│   ├── qa-analyzer.md         ← Bug hunting via browser inspection
│   ├── researcher.md          ← Research sub-question extractor (haiku)
│   ├── research-synthesizer.md ← Cross-branch synthesis: writes _plan.md + _sources.md (sonnet)
│   ├── riff.md                ← Thinking partner for riffing on an idea
│   ├── smith.md               ← Takes one adhoc fix end to end; reads around the problem first (sonnet)
│   ├── style-analyzer.md      ← Token compliance, pattern consistency
│   ├── tester.md              ← Unit, integration and edge case tests, on request
│   ├── ux-analyzer.md         ← Nielsen heuristics, accessibility
│   ├── verifier.md            ← Adversarial claim checker (primary sources only)
│   ├── walkthrough-analyzer.md ← First-time user simulation (playwright-cli)
│   └── wright.md              ← Builds a story in the background and finishes it with Story Final
├── commands/                  ← Slash command definitions (33 commands)
│   ├── craft.md               ← Main entry point
│   ├── craft-ask.md           ← Consult a workshop agent (intelligent routing)
│   ├── craft-become.md        ← Agent crystallization (4-phase: research→checkpoint→crystallize→save)
│   ├── craft-docs.md          ← Documentation generation (two-pass: brief then generate)
│   ├── craft-init.md
│   ├── craft-dashboard.md     ← Opens the project graph page - rebuilds first, offers a template pull when stale, then opens (distinct from craft-status.md's terminal snapshot)
│   ├── craft-decisions.md     ← /craft:decisions - the Shelf: renders decisions live from decisions-view.sh, writes through decisions-capture.sh and decisions-transition.sh only
│   ├── craft-guide.md         ← /craft:guide - read-only help on how craft works and what your `.craft/` state means
│   ├── craft-annotate.md      ← /craft:annotate - point at anything on your app's page, in any browser; each sent pin lands as a live change through the run's session.css, and the run is filed as a record (user-invoked only; the one flow that waits)
│   ├── craft-dial.md          ← Live value calibration shell (candidates on the running app, in the user's own browser)
│   ├── craft-mockup.md        ← Live mockup funnel shell (diverge→refine→polish, solidify at acceptance); the page opens from disk in the user's own browser, and polish tweaks go over the listener to the session's live.css
│   ├── craft-studio.md        ← /craft:studio - the project's looks live in a room built from its own design; rooms and muse pages are saved, the last room reopens, and a paste goes back into the tokens after a yes
│   ├── craft-notebook.md      ← Low-ceremony capture (ideas/todos/notes); conversational graduate/done
│   ├── craft-bugs.md          ← /craft:bugs - file a bug without fixing it; opens by running the open-pile script as its first step (the one command with allowed-tools), reads commands/references/bugs-record.md
│   ├── craft-riff.md          ← Riff: the game - two-player idea passing in the main loop; bare invocation seeds from the oldest open notebook idea
│   ├── craft-planning.md
│   ├── craft-status.md
│   ├── craft-review.md        ← PR-style review with standard and --maze modes; writes a record per run (commands/references/review-record.md)
│   ├── craft-research.md
│   ├── craft-research-verify.md ← Verify research findings against primary sources
│   ├── craft-cycle-design.md
│   ├── craft-cycle-start.md
│   ├── craft-cycle-assign.md
│   ├── craft-cycle-complete.md
│   ├── craft-story-new.md     ← Runs Likely Files scan; writes ## Likely Files section
│   ├── craft-story-archive.md
│   ├── craft-story-delete.md
│   ├── craft-analyze.md
│   ├── craft-reflect.md
│   ├── craft-update-docs.md
│   ├── craft-workflow.md          ← Workflow router (state read, fast paths, dashboard, dispatch)
│   ├── craft-workflow-run.md      ← Session lifecycle (run/continue/next/run-all/batch/ready)
│   ├── craft-workflow-design.md   ← Definition lifecycle (create/edit/archive)
│   └── references/
│       ├── workflow-formats.md    ← Shared schema reference (frontmatter, stage-file format)
│       ├── browser-check.md       ← What the main conversation does around a browser check: ready and the install offer, the app's address, open, sign-in, the agent's brief, stop, pictures and close
│       ├── annotate-inline.md     ← The annotate flow (find the address, arm or reuse, begin --page through a door, change watch, try then apply per SEND, teardown back to the app's own address, file, exits)
│       ├── annotate-overlay.md    ← The comment-mode overlay source, canonical annotate clear, port stamp, channel protocol
│       ├── dial-inject.md         ← Dial contract (the dial-source page script a dial door loads, its data, the handles, MEASURE/SHOW/LETTER/READ/COMMENTS/CLEAR over annotate-run.sh dial, canonical clear)
│       ├── dial-inline.md         ← The dial flow logic (single source of truth, read inline)
│       ├── let-the-muse-in.md     ← The muse's page for /craft:studio (launch, build, save), read only when someone asks
│       ├── mockup-inline.md       ← The mockup funnel logic (single source of truth, read inline)
│       ├── story-from-craft-designs.md ← Story source: search, list, pick and hand-off for the mockups and annotate runs waiting to be built (read by story-new and cycle-design)
│       ├── story-from-annotate.md ← Story ramp: pre-fill a story from an annotate record (the look carries verbatim, content becomes scope; selector and component are anchors)
│       └── story-from-mockup.md   ← Story ramp: pre-fill a story from a converged mockup (CSS normative)
├── skills/                    ← Orchestrator-context skills (11 skills)
│   ├── artifact/              ← `/craft:artifact`: questions or a big draft on one page to answer and paste back; `references/` holds the look (tokens.css), the document page (document.md), the mockup page (mockup.md, with its ready-made bar and answers) and the Settings piece every question page copies in (settings.html)
│   ├── approve/               ← Scoped write permission gate (AskUserQuestion + printed approval line)
│   ├── content-spark/         ← Surface content assumptions before creative/planning
│   ├── creative-spark/        ← Generate creative options; supports muse/alchemist drivers
│   ├── design-vibe/           ← Visual cohesion review across stories
│   ├── adhoc/                 ← Adhoc fix or tweak; shell + references/{fix,fix-handoff,tweak}.md
│   ├── lock-decision/         ← Formalize approved decisions
│   ├── worktree/              ← A git worktree beside the project for new work; `scripts/make-worktree.sh` makes it and links the real `.craft` in
│   ├── story-implement/       ← `/craft:story-implement`: builds stories in the background through Wright and reports when each is done; `scripts/story-readiness.sh` says which stories can be built
│   ├── story-build/           ← The builder Wright runs (hidden from the slash menu, `user-invocable: false`); `references/` holds story-done.md and story-final.md
│   └── plan-chunks/           ← Batch planning with file-based dependency verification
├── mod/                       ← The progress band, kept apart from every script so none can point into it
│   ├── modules.json           ← Names the module; plugin.json's `hooks` points here
│   ├── register.tsx           ← Hooks module (Claude Code 2.1.287+): the progress band and `/craft-progress`
│   ├── take.ts                ← Reads craft's files and decides what the band shows
│   └── draw.tsx               ← Turns the snapshot into the band's two lines
├── hooks/
│   ├── hooks.json             ← Hook event definitions
│   └── scripts/               ← 45+ bash/python hook scripts
│       ├── annotate-run.sh        ← Single entry seam for the annotation channel (arm / listen / ready / status / wait / clear / announce / begin / open / watch / try / apply / look / style / dial / kind / loader / bake / strip / ensure / sweep / disarm / show; arm --background prepares the session, listen execs the listener so it can run as a Claude Code background command, ready waits for its port, and plain arm keeps the detached launch; open and begin --page open a door for the page's site and the page in the default browser; try shows a change on the hidden copy and pictures it, apply --tried sends it to the user's page, look pictures the hidden copy; style asks the user's page for computed values through the listener; dial asks the dial page a door opened with --flow dial carries, its state kept in the session's dial.json; apply --no-run writes a mockup's live tweaks to the session's live.css, which a baked page fetches at load and on each change and clear empties; show opens a mockup's page file in the default browser)
│       ├── browser-run.sh         ← Opens, tracks and closes craft's own hidden browser for the flows where Claude drives it with playwright-cli (ready / open / signin / hide / stop / close): one saved profile, or a separate one with a copy of its sign-ins when it is held, sign-ins kept across runs, pictures in the run's folder, one record per open browser under ~/.cache/craft/browser/live/
│       ├── browser-gate.sh        ← Keeps the walkthrough to craft's browsers and their pictures, and every caller from writing a craft browser's files outside its run folder (PreToolUse Read|Bash; decision logic in browser-gate.py)
│       ├── annotate-resolve.sh    ← Pin to source: resolve / where - the probe runs in the page at SEND and in its report after an apply; maps the page's matched rules and the component name to project files, honest about bundles, cached per run in resolutions.json
│       ├── annotate-record.sh     ← Files a run as .craft/annotations/<date>-<slug>/ (record.md + session.css), graduates it (story, tweak or todo), closes it (abandoned, files kept) and lists the runs cut short (open + outcome error, read-only); the sweep and the next begin file orphaned runs, and a run begun with --resume carries the old record's pins into its own record and graduates the old one
│       ├── annotate-root.sh       ← Shared folder lookup for the three annotate scripts: --root, then CRAFT_PROJECT_ROOT or the set-up project, then the nearest folder above the current one that already holds the named session or record, so a session armed in a project that never ran init is found without repeating --root; never picks where a new session is made, and commands that name none never walk
│       ├── builder-gate.sh        ← Keeps the background builder behind /craft:story-implement: refuses the builder skill, a Read of its installed file and a shell command naming its installed folder, from any caller that is not a Wright subagent (PreToolUse Skill|Read|Bash; decision logic in builder-gate.py)
│       ├── annotate-external-gate.sh ← External-page pin boundary: holds tool calls outside a closed allowlist while an annotate session is on a page outside the project (PreToolUse), lifted for one turn by a typed message (UserPromptSubmit)
│       ├── annotate-channel.py    ← Per-session capture listener (dynamic port, serves the overlay at /overlay.js, replace-the-set / tombstone, history.jsonl ledger, CORS, per-session code and Host check on every route, socket timeout, SSE stream, client registry); owns the doors (proxy.json), carries sheet jobs, style questions and the hidden copy's moves, and counts a page's report only from the pin's own page and run; a dial door serves the dial page script at /dial.js, keeps the dial in dial.json and puts each dial question to the dial page that last loaded or had a letter clicked
│       └── annotate_proxy.py      ← The door: a local proxy inside the listener that passes one site through untouched (streams, WebSockets, cookies, redirects) and puts the comment sheet's snippet at the top of each page; never logs a request
├── types/
│   └── index.d.ts             ← The band's `$.state` contract, named by plugin.json `types`
├── tsconfig.json              ← Local type-checking against the engine-written `.claude-plugin/types/`
├── templates/                 ← File templates for craft init and scaffolding
│   ├── craft/                 ← .craft/ directory templates
│   │   ├── design/            ← tokens.yaml, components.md, locked.md
│   │   ├── design-cli/        ← CLI-specific design templates
│   │   ├── inspiration/
│   │   ├── project.md
│   │   └── quality.yaml
│   ├── analysis/
│   │   └── pending/           ← Analysis queue templates
│   ├── cycle/
│   │   └── learnings.yaml
│   ├── cycle.yaml
│   ├── planning/
│   ├── request.md
│   ├── story-backlog.md       ← Backlog story template
│   ├── story-full.md          ← Full story template (with chunks)
│   └── story-roadmap.md       ← Roadmap-only story template
├── reference/                 ← Orchestration-critical (injected by hooks, read by skills at runtime)
│   ├── calibration-loop.md    ← Shared technique: boundary elicitation (creative-spark +)
│   ├── cold-start-index.min
│   ├── hunch-settling.md      ← Shared technique: executable-threshold gate (mockup funnel +)
│   └── orchestration-index.min
├── docs/                      ← Human-facing documentation (informational, not auto-loaded)
│   ├── agent-catalog.md
│   ├── ci-branch-protection.md
│   ├── creative-workshop.md
│   ├── decision-tree.md       ← Routing map: every /craft path, as flowcharts
│   ├── design-philosophy.md
│   ├── plan-tdd-enforcement.md
│   ├── research-agentic-research-patterns.md
│   └── workflow-reference.md
└── scripts/                   ← Self-contained toolchains outside hooks/
    ├── map/                   ← Living Map structural generator (Node; seam: map-run.sh)
    └── dashboard/             ← Dashboard graph data builder (python stdlib; seams: dashboard-run.sh builds the graph data, dashboard-page.sh delivers the page template; parse_annotation.py reads annotate records for it; output: .craft/graph/, .craft/dashboard.html)

./
├── scripts/
│   ├── ci/                    ← CI helpers: run-suite-group.sh, annotate-check.sh + annotate-probe.mjs (real-browser annotate check), browser-check.sh + browser-probe.mjs (dashboard page check), check-template-stamp.sh
│   └── check-doc-drift.sh     ← Doc drift check (changelog vs plugin.json, feat push gate)
├── tests/                     ← Bash test suite (30+ bash tests)
│   ├── run-all.sh
│   ├── test_helper.sh
│   ├── fixtures/
│   └── test-*.sh
├── CHANGELOG.md               ← User-facing release notes (notable changes only)
├── CLAUDE.md                  ← Auto-loaded every session
├── DESIGN.md                  ← This file (reference only)
└── README.md                  ← Human-facing docs
```

### Map subsystem boundary (Cycle 10, planned)

The Living Map's structural generator lives in a dedicated top-level `plugins/craft/scripts/map/` - craft's first Node toolchain. It is **self-contained and invoked only via `scripts/map/map-run.sh`**: nothing else in craft sources or imports `scripts/map/` internals (the `/craft:status` renderer, agent cold-start push, and pull-on-demand all go through `map-run.sh` and nowhere else). Distribution is a bundled single-file `runner.js` (esbuild, no shipped `node_modules`) plus committed grammar `.wasm` data assets under `scripts/map/grammars/`; `node_modules/` is gitignored (build-time only) and a maintainer build step regenerates `runner.js`. The map stays in craft core (not a companion plugin), but this single-seam boundary keeps a future extraction a mechanical move rather than a rethink.

---

## Statuses

| Status | Meaning |
|--------|---------|
| `draft` | Just an idea, not planned |
| `planning` | Being designed, decisions captured |
| `ready` | Story file complete, can implement |
| `active` | Currently being implemented |
| `blocked` | Waiting on dependency |
| `complete` | 95% done, tests passing |
| `verified` | Human reviewed & approved |
| `reverted` | Kept for stories that carry it from earlier versions; nothing sets it now |

## Parallelism

### Implementation Parallelism
- Max 2 stories in parallel, use `1a`, `1b` suffix
- Parallel stories must NOT touch same files

### Planning Parallelism
- `plan-chunks` skill supports batch mode: plans all `status: planning` stories in a cycle in parallel
- **Dual-mode orchestration:**
  - Agent teams (primary) - when `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`. Teammates coordinate live (file overlap, dependency awareness)
  - Task subagents (fallback) - isolated agents with post-hoc cohesion check by orchestrator
- Batch size: determined by story dependency graph (topological levels - independent stories plan in parallel, dependent chains plan sequentially)
- Pattern: **skill as orchestrator + agents as workers** - plan-chunks orchestrates, plan-chunks-agent does the heavy lifting per story
- After agents complete → batch triage (BT-1 through BT-7) reviews all plans with user

## Planned Story Format (contracts model)

Chunk specs lock **seams, not interiors**. The planner pins contracts: anything that has to come out one particular way, whether two pieces of code must agree on it (names, signatures, shapes, routes) or a user would see it (wording, order, limits). Each contract carries its source in a few words (`checked: <what was read>`, `new`, `from Chunk N`, or `locked: <pattern>`); a visual binding ends in a `[visual-source: ...]` receipt. The implementer owns function bodies and test bodies. Code appears in a plan only when the exact code is the decision.

A planned story carries these planning artifacts (format reference: `skills/plan-chunks/references/chunk-format-guide.md`):

- **`## The Pitch`** - why the plan delivers the Spark, plus a conditions table of what it depends on that could be false, each row tagged `verified` / `system-owned` / `unverifiable - becomes Chunk N's first test`.
- **`## Acceptance`** - specific, checkable criteria about what the user gets.
- **`## Full Suite`** - the command that runs the whole test suite, when there is one; the check packet runs it last, unless a chunk already lists the same command.
- **`## Chunks`** - the fewest chunks that each build and pass their own tests. Each has Goal, Files, Contracts, Test cases (named for the behavior they prove), Run (the commands the builder runs and quotes) and Done When, and may have Not covered (a risk left open on purpose, with its reason) and Approach.

For `type=ui` stories, per-element visual intent lives as an **Element Binding Table** in `## Visual Direction` (the source of truth); each chunk binds the rows it builds as Contract lines carrying a `[visual-source:]` receipt. Visual token assignment is a seam, not an interior - two implementers can assign different valid tokens to the same element, so it is pinned in Contracts rather than left to the implementer. Verification is two-tier: a plan-time enumerating gate (every non-`TBD` row is bound by some chunk) plus a project-local rendered-fidelity Done-When check.

Two escape valves keep the autonomy honest: the planner may stop mid-flight only for a **PLAN FORK** (a user-owned question whose answers produce two different plans) or a **RESEARCH REQUEST** (a load-bearing outside fact three searches did not settle; the orchestrator researches it inline, re-runs alignment and re-launches the planner), and before alignment the orchestrator researches any outside premise the project does not hold (`commands/references/research-inline.md`); the implementer stops on **CONTRACT MISMATCH** (reality contradicts a receipted contract - the report is a deliverable, the orchestrator amends the plan, never the implementer). Lower-stakes decisions are made in flight and triaged by **product-stake** (silent / mention / ask, judged against a perfectionist product owner) rather than confidence alone.

## Workflow Formats

*Full format reference: [plugins/craft/docs/workflow-reference.md](plugins/craft/docs/workflow-reference.md).*

The workflow command supports two formats detected by checking for a `stages/` directory.


**stages-v1** - `definition.md` is a routing table; each stage is a self-contained file in `stages/`. Sessions get an `artifacts/` directory for cross-stage handoff. Stage files declare `consumes:` (artifact paths from prior stages) and `produces:` (output path). This is the preferred format for workflows with 6+ stages or substantial per-stage documentation.

Artifact handoff replaces relying on conversation memory across compaction boundaries. Stage 5 can reliably read Stage 1's output by declaring it in `consumes:` - the orchestrator reads the artifact file at dispatch time regardless of whether the original context is still present.

See `plugins/craft/docs/workflow-reference.md` for the full format spec and examples.

---

## Human Checkpoints

- If ANYTHING weird → NO assumptions, ask human
- State snapshot before every chunk; at story completion, one commit staged from the file manifest (files outside it are never swept in)
- Trust by default, verify when uncertain

---

## Phases Detail

### Creative Phase

Write access restricted to `.craft/` and `.claude/`. Used for story creation, design, planning, and locking decisions - no source-code edits.

**Included skills:** content-spark, creative-spark, design-vibe, lock-decision, plan-chunks, adhoc, approve, story-implement, story-build, worktree, artifact
**Included agents:** plan-chunks-agent, project-scanner, muse, riff, alchemist, conductor, doc-writer, product-anthropologist, pr-reviewer-expert, maze-architect, researcher, research-synthesizer, verifier, practitioner-reviewer, become-researcher, crystallizer, guide
**Included commands:** craft, craft:init, craft:cycle-design, craft:cycle-start, craft:cycle-complete, craft:cycle-assign, craft:story-new, craft:story-archive, craft:story-delete, craft:status, craft:update-docs, craft:docs, craft:review, craft:become, craft:ask, craft:workflow, craft:workflow-run, craft:workflow-design, craft:research, craft:research-verify, craft:adhoc, craft:mockup, craft:studio, craft:dial, craft:annotate, craft:bugs, craft:dashboard, craft:decisions, craft:guide, craft:notebook, craft:planning, craft:reflect, craft:riff

### Implement Phase

Full write access, gated by the session's own gate file, `.craft/.gate/<session id>`.

**Allowed tools:** Read, Write, Edit, Glob, Grep, Bash, Task
**Included agents:** implementer; wright, launched by story-implement to run the story-build skill in the background
**Included commands:** craft:story-implement

### Analysis Phase

Triggered by `/craft:analyze` after a cycle ships. No restricted write scope - runs in the active session context.

**Included agents:** qa-analyzer, ux-analyzer, creative-analyzer, style-analyzer, walkthrough-analyzer
**Included commands:** craft:analyze, craft:review

---

## Hooks Detail

All hooks defined in `hooks/hooks.json`. Scripts in `hooks/scripts/`.

### SessionStart
- **`session-start.sh`** (once) - Summarizes the open cycles, names the worktrees this session made (`make-worktree.sh` saves them in the session's folder), sets status line, loads context, and runs the annotate sweep

### SessionEnd
- **`session-end.sh`** - Removes the ending session's gate file and its own `.craft/.session/<session id>/` folder, so a session that ends does not leave them behind. A crashed session's folder stays, gitignored and read by no other session, until that session is resumed and ends. A crashed session's file stays until that session is resumed and ends, or until another session takes over its story or workflow, which removes that line from it (and the file, when nothing else is on it). Does the least it can inside the hook's short time budget and always exits 0.

### PreToolUse (Write|Edit)
- **`write-gate.sh`** - Not a hook: the one script that opens, closes and reports a session's gate file (a story's gate opens in the project the terminal is in, and checking, claiming, taking over and closing it also read the story's project and every project folder above it), called by stories, adhoc, approve, workflow sessions, and the reflect, rule pass, become, research and docs flows. Line 1 of `.craft/.gate/<session id>` names the holder; line 2 exists only under a story and keeps the holder the story replaced, or a workflow opened while the story held the gate, so that holder holds the gate again when the story closes. A story another session holds is taken over only on the user's yes, asked before its build is launched, and continuing a workflow still asks. A takeover (`open ... --take-over`) also removes that story or workflow from the other session's file, the one place a session edits another's file.
- **`check-write-permission.py`** - Enforces write permission gating. Checks for active story/cycle context, whether the writing session holds a gate file (`.craft/.gate/<session id>`, opened and closed only through `write-gate.sh`; a workflow session's writes pass on the gate of the session that holds it), and allowed paths. Also denies the Write tool on an existing `.craft/design/tokens.yaml` (merge target - redirects to `merge-tokens.py`; Edit and creation stay allowed). Uses hardcoded logic (no external config file).
- **`check-craft-vocab.py`** - Denies writes whose code comments carry craft planning citations ("Chunk 3", "Story 4", tokens.yaml key paths). Off switch: `VOCAB_GATE=false` in the written file's project `.global-state`. Also a CLI: `--scan <files>` reports leaks for validation sweeps, checking only the lines each file adds against the last commit and falling back to the whole file when git cannot tell; `--scan --all` reads whole files. A comma-joined argument is split into paths; a path it cannot read (and git does not show deleted) is printed as not scanned, and the scan fails when it could read none of its files.
- **`merge-tokens.py`** - Not a hook: a CLI invoked by craft-init's token phases. The sole writer for merges into an existing tokens.yaml - `report` mode emits a mechanical per-key CONFLICT/NEW/SAME diff for the token AUQs; `merge` mode does a line-surgical keyed union (snapshot, self-verify, restore-on-violation). Lives here beside the hook that enforces it.

### PreToolUse (Bash)
- **`push-gate.sh`** - Denies a `git push` while the outgoing range holds a secret-shaped path. Never grants approval: a clean push falls through to the user's own permission flow.

### PreToolUse (Skill, Read, Bash)
- **`builder-gate.sh`** - Deny-only gate that keeps the background builder (`skills/story-build`) behind `/craft:story-implement`. Refuses a Skill call for `craft:story-build` (or a bare `story-build` when the person has no skill of their own by that name), a Read of the plugin's own `skills/story-build/SKILL.md` (matched by `os.path.samefile`, so symlinks, `..` and case variants are caught and a working-tree copy is not), and a Bash command that names the installed `skills/story-build` folder (absolute, real, `~/`, `$HOME/`, `${HOME}/`, `${CLAUDE_PLUGIN_ROOT}` or `$CLAUDE_PLUGIN_ROOT` form, with the variable's closing quote before the slash allowed, any case, repeated slashes, and the folder ending at `& < > `, a backtick or `}` as well as a space, quote or `;`), from every caller except a Wright subagent (`agent_type` `craft:wright` with a non-empty `agent_id`). The refusal points the user to `/craft:story-implement`. It also refuses a Skill call for `craft:story-implement` (or bare `story-implement`) from a Wright subagent, so a missed rename fails loudly instead of launching a second build inside Wright. Never answers allow or ask. Costs one shell `read` and a pattern match when the call mentions neither `story-build` nor `story-implement`; python3 never starts then. A call that mentions `story-build` and cannot be checked (python3 missing, program failed, input not a JSON object) is held with exit 2; a call that mentions only `story-implement` passes unchecked then, so the refusal of the coordinator inside Wright is lost while the gate cannot run. It stops accidental bypass, not a determined user. Not caught: a wildcard path, a `cd` then a relative read, a copy or symlink made first, the Grep and Glob tools and other filesystem tools, and hooks.json edited by hand. A Wright subagent launched by hand passes.

### PreToolUse (Read, Bash)
- **`browser-gate.sh`** - Deny-only gate for craft's browser. A `craft:walkthrough-analyzer` call may Read only inside the run folder of a browser with a live record under `~/.cache/craft/browser/live/`, and may run only literal `playwright-cli` commands, joined by `&&`, on such a browser (no opening, closing, attaching, sign-in files, installs or other browsers' data, and no `goto` or `tab-new` to a `file:` address). For every caller, a command that tells a craft browser to write a file outside its run folder is refused, with the folder named. Never answers allow or ask. Starts python3 only when the input mentions the walkthrough or `playwright-cli`; when it cannot check, a walkthrough call is held (exit 2) and every other call passes.

### PreToolUse (all tools)
- **`annotate-external-gate.sh pre-tool`** - Deny-only boundary for annotate sessions on a page outside the project. While `annotate-run.sh` has marked a session external (`external.json` plus a pointer in `~/.cache/craft/annotate-boundary/` keyed by the conversation's pid, found by walking the hook's ancestors), every tool call outside a closed allowlist is denied, unless the user typed a message this turn (see `annotate-external-gate.sh prompt` below). The allowlist: `ToolSearch`, `TaskOutput` and `TaskStop`; `Read` of an absolute path inside the plugin; `Read` of a `.png` inside the `looks/` folder of one of the owner's own sessions, or of a `.png` or `.yml` inside the run folder of a browser with a live record under `~/.cache/craft/browser/live/`, after links are followed; `Bash` or `Monitor` running exactly `bash <plugin>/hooks/scripts/annotate-run.sh <verb>` with one of `arm`, `listen`, `ready`, `status`, `ensure`, `begin` (without `--page`, which opens a page), `watch`, `wait`, `try`, `apply`, `look`, `style`, `loader`, `kind` or `announce`, or `annotate-resolve.sh where`, or `browser-run.sh` with `ready`, `stop`, `close`, or `open --url` when at least one of the owner's sessions is marked outside and every marked one records exactly that one address as the `page` in its `external.json` (a marker whose page cannot be read makes it wait; a session can be marked with any address without a yes, and an address with anything added would send it to the site), on one line with arguments holding no shell syntax beyond words and double quotes (one quoted heredoc may follow), and any `--root` or `--owner-pid` naming the owner's own session project or the owner's own pid; and `playwright-cli screenshot` or `snapshot` on a `cb` browser with a live record, alone on the line, taking at most one element ref, `--full-page`, and a `--filename` inside that browser's run folder. Every other `playwright-cli` command (`eval`, `run-code` and `goto` included), `browser-run.sh signin` and `hide`, `annotate-run.sh open`, every `dial` command and every browser tool from an MCP server wait for the typed message. The deny message says the call waits for the user's yes, with one exception: a command that runs one of these scripts with an allowed verb and is held only by how it is typed (the path starts with `~`, `$HOME` or an unbraced `$CLAUDE_PLUGIN_ROOT`, is relative or holds `..`, `bash` is missing, or something else is on the line) is still denied, and the message gives the start of the form that runs. Never answers allow or ask. If the process list cannot be read while any conversation's boundary is live, the call cannot be matched to its owner and is held; any other error while checking a call also holds it. A pointer 12 hours past its last refresh, or whose session folder is gone, is removed with a visible message. Costs one bash glob per call when no boundary exists. Calls from subagents abstain.

### PostToolUseFailure
- **`handle-tool-failure.py`** (async) - Logs tool failures to the cycle's `.failures` file

### UserPromptSubmit
- **`inject-craft-context.sh`** - Finds the project and prints the routing index and the plugin root line into every prompt, or the cold-start index outside a set-up project. One more line follows when the user chose always or never for question pages, a single word in `~/.config/craft/question-pages`. It prints no project state
- **`annotate-external-gate.sh prompt`** - Lifts the external-page boundary for one turn when the user types a message: records that turn's `prompt_id`, and a tool call is lifted only when its own `prompt_id` matches. Prompts that open with a task notification or another session's message, or carry an `EXTERNAL ADDED` / `EXTERNAL EDITED` line, never lift and remove any lift. Prints nothing. `annotate-run.sh` also removes the lift before it prints or sends any external pin, so a pin never rides an earlier yes.

### Stop
- **`gate-open-warning.sh`** - At every stop, says when this session's write gate is open: always for anything but a story, and for a story only once its build has stopped. Prints nothing while a story is being built

### Hooks module
`mod/register.tsx`, listed under `modules` in `mod/modules.json` (which `plugin.json` names under `hooks`), runs on Claude Code 2.1.287 and later; older versions skip it and the rest of craft is unaffected (the ready row's button needs 2.1.295). It draws one progress band above the prompt with two views, planning and building, and registers one command. The module is split three ways along the I/O line: `register.tsx` wires the hooks and holds the session state, `take.ts` reads craft's files and decides what the band shows, and `draw.tsx` turns that into the two lines.

- **`session.start`** - Reads craft's state and starts a three-second refresh and a frame timer for the sheen; a non-interactive run (`-p` or the SDK) has nothing to draw on, so it reads nothing and starts no timer
- **`command.run` for `craft-progress`** - Hides or shows the whole band, in either view
- **`ui.render` for `AbovePrompt`** - Draws the planning view or the building view; it yields only to a survey (a question card does not hide it)
- **`turn.start` / `turn.complete`** - A new main-loop turn clears a question card an aborted turn left open; a subagent's turns only forward
- **`tool.call`** - A question card up in this session adds `waiting on you` and freezes the sheen; a call to the stage script (`planning-stage.sh`) names the story this session is planning

Both views read `✶ <View> Story N · <state> · <title>` with the second line indented under the view word. The building view draws one ball per chunk of the story being built (a green ring on the chunk in progress, a filled green ball once it passes) and the state `building` while chunks are being built, `validating` once every chunk in the story file is built and the story is not complete, `complete` once it is, or `stopped` (with a still sheen) after story implement stops the build. The building view draws only in the terminal whose own write gate file (`.craft/.gate/<session id>`, the id from the engine's `$.session.id()`) names the story, matched by its path ending; any other terminal draws no build row and shows what it would with no build running, and the band never lists the gate folder or reads another session's gate file. A session that crashed and resumes under the same id reads `building` until the build continues. It names no agent. The planning view draws one ball per step of the six-step planning flow, `step k of 6`, the minutes since the stage first appeared and `next: <step>`; with several stories this session is planning it reads `Planning N stories`. Precedence: the story this session is planning, then this session's own build (building, validating or stopped), then this session's ready row, then the story this session finished (its complete row), then nothing. A terminal shows only its own work: another terminal's planning or build never draws here.

The planning view reads the `planning_stage` field in story frontmatter, which plan-chunks writes at each phase through `planning-stage.sh` and clears when planning ends or stops by a path the flow handles (a killed session leaves it until the story's status changes), so the story file itself says where its planning stands and nothing is added to the state files. The band shows it only in the terminal planning the story: the stories this session's own calls to `planning-stage.sh` named, kept in session memory, so a restarted Claude starts with none. A story on that list that reads ready with no planning step left draws a still `ready to implement` row in this terminal alone, writing nothing to disk. The row follows its story and nothing else: it stays while another story becomes the cycle's current one, goes when its story's file stops reading ready (the build began), and shows the lowest story number when several on the list read ready; a story another session planned never gets one here. While this terminal builds, the band shows the build and the row for the next story returns when that build is finished. The row's state text is a button that turns the band into a two-line chooser: the row's own story first, then the ready stories beside it (its cycle's, or the backlog's). Choosing one asks for confirmation; start re-checks the story and the slot, then puts `/craft:story-implement` with the story's `.craft/` path in the prompt box for the user to run with Enter. The band runs no command itself (the directory refuses a mod that does). Text already in the box stays: the command goes on its own line after it, and a box that already holds that command is left as it is. The row reads `ready to implement` and stays pressable while another story is the cycle's current one; a press then opens the chooser with line 1 saying `Story N is building`, or `Story N is stopped` when the cycle's stop note names that story, and nothing starts.

The sheen is a two-letter highlight sweeping the view word, 12 frames at 5 a second. It follows the story, not the conversation: it keeps moving while the story builds in background agents, and freezes while a card is up and on the `ready to implement` and `complete` rows. `progress_band_motion: false` in `.craft/settings.yaml` stops all movement; an absent key means on and craft never writes it.

The band reads `.craft/.global-state`, story files' frontmatter and `.craft/settings.yaml`, and writes nothing of craft's: the hidden flag, the list of stories this session planned, the chooser and the snapshot live only in session memory. Its value shapes are typed in `types/index.d.ts`.

### Utility Scripts (called by hooks or commands)
| Script | Purpose |
|--------|---------|
| `create-cycle.sh` | Scaffold a new cycle directory, numbered one above the highest in use, under the project's cycle lock so two terminals never share a number |
| `create-story.sh` | Create story file from template |
| `resolve-go.py` | Read a copied tracker issue's comments, find the newest Go, print the stage it grants (plan, build, build and open the PR, or hold) and the first line to show |
| `go-brief.py` | Read a copied Go, or a tracker cycle's newest copy, into the pickup brief and whether Craft answers its own prompts |
| `cycle-stage.sh` | Read-only: say whether a cycle may be implemented from its recorded stage; a cycle with no issue or no recorded stage may, build stages may, plan, hold and any empty or unknown stage stop |
| `find-issue-cycle.py` | Find the planning, ready or active cycle a tracker issue already has |
| `snapshot-delta.py` | Copy only the comments and issue text new since the last copy into a tracker cycle's context |
| `record-go.py` | Re-resolve the newest Go from that copy and update the cycle's stage record |
| `follow-issue.py` | Tell a planning flow whether a tracker cycle still matches its issue (`commands/references/tracker-follow.md`): `check` records a rewritten title or description in the cycle, and `keep` or `update` answer the card, mark the context README's issue copies `(current)` or `(superseded)`, and clear the record |
| `question-answers.py` | List which questions Craft posted on the issue now have answers |
| `delete-story.sh` | Remove a story file |
| `move-story.sh` | Move story between backlog and cycle; refuses to move a backlog story into a cycle while it is being built |
| `whats-next.sh` | Whether a cycle being planned and planned backlog stories compete, and the facts for /craft's "What next?" card: the cycle, the newest stories with their dates, the rest counted, and which was touched most recently |
| `open-cycles.sh` | Every cycle that is not complete: its group (open, every story done, planned), its story counts and the date it was last touched. Sourced, it gives the rows story readiness and session start read; run, it prints the list a card shows above itself, then one line per cycle |
| `story-dates.sh` | Sourced: the date a story or cycle file carries (`updated:`, else `created:`) and how Craft shows it ("today", "Dec 14") |
| `story-cycle.sh` | Sourced: the one answer to which cycle a story is in (its folder is `stories`, under `cycles/<cycle>`), or none for a backlog story; and where its build records live (its cycle folder, or the backlog, where a backlog story is built) |
| `place-story.sh` | Make a cycle named after a backlog story and move the story there ("Create new cycle"); it places nothing on its own, since a backlog story is built where it is |
| `start-cycle.sh` | Mark the cycle active (cycle.yaml); several cycles can be active. `--for-story` skips the dashboard refresh |
| `start-story.sh` | Take and record the story's start snapshot, then set the story active and enable writes in the project the terminal is in (creating `.global-state` in a project never set up, so its gate is on), for a story in a cycle or in the backlog, where it is built; marks a not-yet-active cycle active; refuses a story already active, and moves nothing when the snapshot cannot be taken or recorded |
| `complete-chunk.sh` | Close chunk N of a named story in one step: checks the story, the chunk and the gate, takes the chunk's snapshot, then ticks its Done When boxes (with the open-box list), sets the counters and records the event; refuses with nothing moved on a wrong story or N, and a repeat close is idempotent |
| `complete-story.sh` | Mark story complete, disable writes. With a build's manifest it first asks `check-packet.sh fresh`, and refuses (exit 4 or 5, nothing changed) when the last full run does not cover the files to commit. Craft's runtime files (`.global-state`, `.pinned-project`, commit and cycle locks, anything under `.gate/`, `.session/` or `.intake/`, a cycle's `.state`) and build logs (`.events`, and the `.usage` logs older versions wrote) never go in the commit; once the commit is made, the story's own event log is deleted |
| `complete-cycle.sh` | Mark the named cycle complete |
| `start-workflow-session.sh` | Initialize a workflow session directory and state |
| `complete-workflow-session.sh` | Mark a workflow session complete |
| `complete-workflow-stage.sh` | Advance workflow to the next stage |
| `get-latest-cycle.sh` | Resolve the most recent cycle directory path (`--status=` filters by cycle status) |
| `update-global-state.sh` | Update .global-state key-value pairs |
| `fix-checks.sh` | The checks an adhoc fix passes before it is committed: a snapshot of the working tree before the fix, then its undecided readers, its hits marked wrong, the files it changed that it did not declare, a record not yet validated, and files the user had already staged |
| `story-snapshot.sh` | Name moments of a story's build and show which product files changed between two of them: one snapshot as each chunk closes, read back by story name so no id is carried around. Leaves every `.craft/` under the project root out on purpose, its own and any sub-project's |
| `craft-out.sh` | Sourced by `fix-checks.sh`, `story-snapshot.sh`, `complete-chunk.sh` and `check-packet.sh`: the one definition of what a snapshot, every comparison of two snapshots and Story Final's fingerprint leave out, which is every `.craft/` under the project root, its own and any sub-project's, never read, whether or not the project ignores it |
| `check-packet.sh` | Run a finished story's commands and write one page of their results (Story Final runs `build`): the commands come from the story's Run lists, or from the project's lint, build, test and verified gate commands when the story has none, then the story's Full Suite command when it has one, and the page holds each command's result, what changed and the story's Acceptance items, numbered; `list` prints the commands without running them, and `break` and `verify` check a reader's results against that page; every `build` that ran its commands leaves `.craft/.full-run.<story name>` (the story, the exit, what git would stage and which paths the run changed), and `fresh` checks a commit manifest against it; `proved` lets corrected tests finish a failed run when nothing else changed since, and `fresh` accepts that record |
| `update-story-status.sh` | Change story status in frontmatter; clears the story's planning stage on ready, active and complete |
| `planning-stage.sh` | Write, rewrite or clear a story's `planning_stage` frontmatter field, the one line the progress band's planning view reads |
| `build-stopped.sh` | Set or clear a story's `build_stopped` frontmatter field: a build that stops while its session holds the story sets it, a resume clears it, and the progress band's building view reads it as `stopped` |
| `story-field.sh` | Sourced by `planning-stage.sh`, `build-stopped.sh`, `update-story-status.sh` and `start-story.sh`: the one writer of a story's own frontmatter field, atomic (its temp file sits in the ignored `.craft/.gate` folder, so an interrupted write leaves nothing a commit picks up), with no write when nothing changes and a refusal for a story with no closed frontmatter block or under no `.craft` folder |
| `session-story.sh` | The one shell lookup of this session's story: the story file line 1 of this session's write gate names (line 1 read directly, the way `write-gate.sh holder` reads it, under every root a gate can sit in a monorepo), with its cycle from its path and its chunk numbers from its own file. Hooks source it with the session id from their input; prompts run it. `--for-mockup <record.md>` answers which story a mockup's look can go into: the one the record names, unless it is missing, shares its name, is finished or is held by another session (`story-held.sh`), each said in one `note:` line; a record that names none gets this session's active story, unless the record is parked. Under the path, a `linked:` line for each other look that story already carries |
| `mockup-story.sh` | Sourced: the one lookup of which story a mockup's record names. Reads a record's header, finds stories by their `name:` (by file name only when no story has that `name:`) in the backlog and every cycle, and builds the `--for-mockup` answer. `session-story.sh` sources it only in that mode, so the hooks that source `session-story.sh` start nothing more |
| `session-dir.sh` | Sourced: one folder per terminal, `.craft/.session/<session id>/`, for what belongs to that terminal only. Makes it (the first one seeds an ignore file). Only its own session reads it or removes it, at session end; a crashed session's folder stays |
| `story-rules.sh` | Print the extra rules a story's sources bring, for the planner or the builder. Each source a story carries (a mockup, decisions in its header, planning sources, a Motion line) gets the facts checked about it and that reader's part of the source's `*-story-rules.md` file. The same script tells the planner when the project is empty and gives the builder the interface rules on a user-interface story. The plan-chunks skill runs it as a third reader before planning, and hears about a story whose look was settled in a mockup, an annotate run or a dial and whose binding table is missing, and about a mockup naming the story that has not been placed yet. A fourth reader, whoever is writing a story, hears only when its look came from a mockup: that the look is settled and what the story still needs. A story with none of these prints nothing |
| `options-page.sh` | Writes the page Creative Spark's options go on, from the frame in `skills/creative-spark/references/options-page.html` with the artifact skill's `tokens.css` and Settings read in when the page is made, so its buttons, words and pasted answer are the same every time. `new` writes it under `.craft/artifacts/` and says whether the project has saved colors (nothing is written when question pages are set to never); `round` empties it for three new options at the same link; `check` names what is missing before it is shown; `story` reads a pasted answer and names the story its page was made for |
| `find-workshop.sh` | Locate the project for the folder the terminal is in. Also owns the shared before-init lookup (`craft_before_init_root`: the set-up project, then the git top level, then the current folder) |
| `story-root.sh` | A story's full path and its project root, for a build that may run from another folder (a repository's top, for a story in a project beneath it). A relative path is looked up only in this terminal's project, never by climbing past it; start-story and complete-story resolve one through it. A story whose frontmatter names a worktree (`worktree:`, written by start-story) is answered with its path and project inside that worktree, or refused when that worktree is not there with the same `.craft` |
| `count-requests.sh` | Count pending items in requests queue |
| `process-request.sh` | Route a request to a story or cycle |
| `read-events.sh` | Read from the event log |
| `append-event.sh` | Append an entry to the event log |
| `aggregate-failures.py` | Aggregate failure records for triage |
| `backlog-waiting.sh` | Count or list the backlog's waiting stories: every backlog story but complete and superseded ones, which stay where they were built |
| `failure-patterns.sh` | List every cycle's and the backlog's aggregated failure patterns for /craft:reflect, and clear the ones it processed |
| `gate-signals.sh` | Fingerprint the project's stack signals and report recorded decisions about them |
| `check-polish.sh` | Check polish requirements |
| `self-critique.sh` | Self-critique against locked patterns |
| `generate-project-md.sh` | Generate project.md from scan |
| `setup-craft.sh` | Initial .craft/ directory setup |
| `track-usage.sh` | Track usage metrics |

---

## .craft/ Directory Structure (Complete)

```
project-root/
├── .craft/
│   ├── backlog/               ← Stories not yet in a cycle
│   │   └── story-name.md
│   ├── cycles/                ← Time-boxed work containers
│   │   └── 1-auth/
│   │       ├── cycle.yaml     ← Cycle metadata (name, goal, dates, optional source_concept)
│   │       ├── context/           ← Verbatim tracker snapshot, only on tracker-sourced cycles
│   │       ├── .failures      ← Tool failures, collected for /craft:reflect
│   │       ├── .learnings.yaml ← Cycle learnings for reflection
│   │       └── stories/
│   │           └── 1-story-name.md
│   ├── checkpoints/           ← Contract mismatch reports (one per stopped chunk)
│   ├── fixes/                 ← Adhoc fix records (created by /craft:adhoc, bug path)
│   │   └── fix-name.md        ← category, root cause, solution, lesson
│   ├── tweaks/                ← Tweak records (created by /craft:adhoc, open until accepted)
│   │   └── tweak-name.md      ← surface, kind, attempts, verbatim reactions
│   ├── analysis/              ← Persistent analysis findings
│   │   ├── pending/           ← Findings queue (survives sessions)
│   │   │   ├── ux.yaml
│   │   │   ├── creative.yaml
│   │   │   └── style.yaml
│   │   ├── screenshots/
│   │   └── reports/
│   ├── inspiration/           ← Reference library for the Creative Phase
│   │   ├── screenshots/
│   │   ├── sites.md
│   │   └── patterns.md
│   ├── notebook/              ← Low-ceremony capture (created by /craft:notebook)
│   │   ├── ideas/             ← Half-formed thoughts; graduated ideas stay in place with flag
│   │   │   └── YYYY-MM-DD-slug.md
│   │   ├── todos/             ← Concrete actions
│   │   │   ├── YYYY-MM-DD-slug.md
│   │   │   └── done/          ← Archive for completed todos
│   │   │       └── YYYY-MM-DD-slug.md
│   │   └── notes/             ← Durable project facts; no lifecycle, recalled by facet
│   │       └── YYYY-MM-DD-slug.md
│   ├── bugs/                  ← Open bug records (created by /craft:bugs)
│   │   ├── YYYY-MM-DD-slug.md
│   │   └── closed/            ← Fixed or won't-fix bugs
│   │       └── YYYY-MM-DD-slug.md
│   ├── reviews/               ← Review records (created by /craft:review, one per run, clean or not)
│   │   └── YYYY-MM-DD-slug.md
│   ├── design/                ← Design system (enforced)
│   │   ├── tokens.yaml        ← Design tokens
│   │   ├── components.md      ← Component patterns
│   │   ├── locked.md          ← Approved patterns (enforced)
│   │   ├── animations.md      ← Animation patterns
│   │   └── .confidence-signals.yaml ← Scan signals: token confidence (use_count, file_count, consistency_score, recency) + total_files (drives init's first-move recommendation)
│   ├── workflows/             ← Reusable multi-step workflows
│   │   └── {workflow-slug}/
│   │       ├── definition.md  ← Routing table for stages
│   │       ├── stages/        ← Per-stage self-contained briefs (stages-v1 format only)
│   │       └── sessions/      ← Per-run instances with progress + artifacts
│   ├── requests/              ← External feature requests
│   │   └── processed/         ← Requests routed to stories or cycles
│   ├── docs/                  ← Documentation briefs (created by /craft:docs)
│   │   └── brief.md
│   ├── research/              ← Ad-hoc research folders (created by /craft:research)
│   │   └── {topic-slug}/
│   │       ├── _plan.md
│   │       ├── 01-branch.md
│   │       └── verification-{slug}.md
│   ├── artifacts/studio/      ← Saved studio rooms and muse pages, one dated page each (created by /craft:studio)
│   ├── mockups/               ← Mockup artifacts (created by /craft:mockup)
│   │   └── {date}-{slug}/
│   │       ├── mockup.html    ← The living page (replaced per round)
│   │       ├── record.md      ← Durable anchor: status, reactions, polish ledger, materials, backlinks
│   │       ├── assets/        ← Orchestrator-fetched fonts/icons (inlined into the page; travels with the folder)
│   │       └── rounds/        ← Archived outgoing rounds (never rendered)
│   ├── annotations/           ← Annotate records (created by /craft:annotate): <date>-<slug>/ with record.md + session.css; live session folders sit beside them and are swept
│   ├── dials/                 ← Dial session records (created by /craft:dial, born closed - no lifecycle)
│   ├── artifacts/             ← Pages made by /craft:artifact, named by date and topic
│   ├── decisions/             ← Decision records (created by /craft:decisions)
│   │   ├── YYYY-MM-DD-slug.md ← Pending: waiting on a ruling
│   │   ├── approved/          ← Ruled decisions (law); claimed and shipped ones stay here
│   │   └── archive/           ← Declined or retired decisions
│   ├── project.md             ← Project DNA
│   ├── quality.yaml           ← Quality gates
│   ├── settings.yaml          ← Craft settings
│   └── .global-state          ← Global config
└── src/
```

Projects that gitignore `.craft/` get local-only persistence for everything under it - stories, records, mockups alike. That is the existing craft convention (state is per-machine unless the project chooses to track it), not a gap in any one feature.

When the mockup builder needs material it can't fake (a real typeface, a specific icon set), the orchestrator fetches the asset files from pinned open-license sources (Google Fonts; the jsDelivr CDN mirror of the official Lucide/Phosphor/Heroicons packages) into the mockup's `assets/` folder and wires them into the page - the builder designs with the real material, the page still makes zero requests at load, and the project itself is never touched. Graduation forwards the material's identity (recorded in record.md `## Materials`), never the inlined bytes.

### .global-state Fields

```
DEFAULT_MODE="creative"
BACKLOG_COUNT="10"
CYCLE_STATUS=""
```

Key fields:
- The write gate is not a `.global-state` field: each session holds its own file, `.craft/.gate/<session id>`, written only through `write-gate.sh`. No file means closed.
- Neither is the story being built: each session's story is the one line 1 of its own gate file names (`session-story.sh`), and a story's progress is its own `chunks_complete` and `chunks_total`.
- Nor is the workflow a session runs: it is the one its own gate file names, on line 1, or on line 2 when the workflow opened while a story held the gate (`session_workflow` in `session-story.sh`).
- `CYCLE_STATUS` - current state of that cycle.

### cycle.yaml Schema

```yaml
name: cycle-slug
title: 'Cycle NN: Display Title'
status: planning | ready | active | complete
created: YYYY-MM-DD
updated: YYYY-MM-DD
target: 'One-line description of what ships'
focus: Primary focus area
source_concept: [planning/concept-a.md, planning/concept-b.md]   # may be empty []

goals:
  - Outcome 1
  - Outcome 2
```

Craft's scripts write `title` and `target` (`create-cycle.sh`), and `focus` and `goals` once they hold ticket text (`cycle_values.py`), as one single-quoted line each with every `'` doubled. Older double-quoted or plain values still read.

**`source_concept`** - YAML flow list of planning doc paths (relative to project root) this cycle is sourced from. Empty list `[]` means the cycle is freeform (no planning source). When populated, cycle-design routes story-creation moments to the From planning protocol (`commands/references/story-from-planning.md`) so each planning-extracted story's spark draws from the planning content. Stories added during the add-a-separate-story moment within a planning-sourced cycle remain freeform and get no `source_concept` of their own. Captured at cycle creation via `create-cycle.sh`'s 5th positional arg, gated behind the Step 1 verbatim-quote rule + AskUserQuestion safety gate.

**`source_issue`, `authorized_stage`, `go_author`, `go_date`** - Present only on tracker-sourced cycles, as one-line single-quoted keys directly after `source_concept`. A cycle created without an issue has none of them, and a cycle for an issue that had no Go has only `source_issue`. Written by `create-cycle.sh`'s 6th to 9th positional args (issue key, stage, Go author, Go date); the stage and what follows it are left out when the issue had no Go. `authorized_stage` is `plan`, `build` or `build and open the PR`; a hold Go creates no cycle. Both build stages require `go_author` and `go_date`. `go_author` and `go_date` are the tracker's record of the Go that granted the stage and are never rewritten by lifecycle scripts. Only a refresh (`record-go.py`) updates the three, and only when it finds a newer Go: a Go on a cycle that had none adds them, and an unreadable newest Go narrows the stage to `plan`. The issue's status never grants or limits work; only the newest Go does. `cycle-stage.sh` reads them before implementation starts: no `source_issue` or no `authorized_stage` key means implement (an issue with no Go works as before), build stages implement, and `plan`, `hold`, or an empty or unknown stage stop.

**`context/`** - Created by tracker intake (`commands/references/tracker-intake.md`) when a cycle starts from an issue key or URL. Holds the issue and every comment copied verbatim, the Go comment when one exists, and a README naming the source. Stories written into the cycle cite these files by absolute path so planning starts from what was decided. Each refresh (`commands/references/tracker-refresh.md`) adds dated files with only the comments and issue text that are new, and earlier copies are never changed. A follow (`follow-issue.py`) also marks each issue copy's README row ` (current)` or ` (superseded)`; the copy files themselves are never changed.

---

## Planning Alignment

Concepts in `.craft/planning/` (managed by `/craft:planning`) have an alignment walkthrough that resolves a concept's strategic sub-decisions before stories get created. The architecture has three load-bearing parts:

**Confirmed list.** The orchestrator's speculative working list of sub-decisions for a concept is a numbered list stated in the conversation - session-scoped, allowed to die. The model walks one item at a time and never bundles several into one AskUserQuestion - the prompt enforces this, not the structure. Re-derivation on session resume is correct behavior; not loss.

**Three completion destinations.** Every sub-decision terminates in exactly one place: `## Locked decisions` (conversational resolution + explicit lock-confirmation ask - the orchestrator must ask "Want me to lock this as X?" before writing), `pending_decisions[]` frontmatter (user deferred - returns to the confirmed list next session), or `## Open questions` with owner annotation (blocked on someone else - doesn't auto-nag).

**Step 9 destination-coverage gate (intra-session).** Before story creation runs, the gate checks that every item on the concept's confirmed list landed in one of the three destinations. An item with no entry blocks story creation and routes back to alignment with the unaccounted items named. Cross-session integrity is handled by the immediate-write rule (Locked entries hit disk at the moment of resolution), not by the gate.

The depth ceiling is prose-enforced: planning is for strategic decisions (the ones that shape which stories come out of the concept), not implementation detail. If candidate extraction returns more than ~10 items, the orchestrator reframes some as story-new / plan-chunks work and defers them.

---

## Notebook Lifecycle

The notebook (`/craft:notebook`, `.craft/notebook/`) is a capture surface for ideas, todos, and notes that sit below the backlog. State transitions are conversational, not subcommand-driven:

- **Ideas** start in `ideas/YYYY-MM-DD-slug.md`. When an idea matures into story-shape, the user signals graduation; the orchestrator routes to `/craft:story-new` with the idea pre-filled and flags the idea in place (it stays, marked as graduated, for traceability).
- **Todos** start in `todos/YYYY-MM-DD-slug.md`. When done, the orchestrator confirms via AskUserQuestion (always - asymmetric failure visibility for the destructive action) and moves the file to `todos/done/`. Todos also graduate: when a todo becomes a story, the graduation closes it - `notebook-done.sh <file> <story-slug>` moves it to `todos/done/` with `graduated_to` recording the story that owns the tracking now. The graduate accept is the single consent for both effects (the offer names both); no separate done-AUQ fires on that path. The `graduated_to` ref is generic (story slug, tweak record, fix record) - only the story path is wired today.
- **Notes** start in `notes/YYYY-MM-DD-slug.md` and have NO lifecycle - they never graduate and never get "done." A note is a durable, project/team-local fact whose value is future recall (paragraph 1 = the distilled timeless fact, paragraph 2 = provenance). Each carries a `facet` (`infrastructure | tooling | ownership | process | convention | gotcha`) that keys WHEN it resurfaces. Recall is hybrid: `session-start.sh` injects a one-line-per-note index every session (via `notebook-notes-index.sh`), and the full body is read on demand when the current work matches the facet/topic. Staleness is handled the Claude-memory way - dated filenames + the always-loaded index + "as of {date}" recall framing - not a TTL.
- **Deferral markers** in conversation ("later", "side note", "don't forget", "for next time", etc.) trigger an inline mention of `/craft:notebook` as a closing line. On accept the orchestrator captures silently with session context. No subcommands.

The lifecycle deliberately keeps every state fast: capture is one line, graduate is one prompt (for a todo, that one prompt also closes it), done is one AUQ, and a note is captured silently on an accepted inline offer. Power-user subcommand syntax is explicitly rejected in favor of conversational verbs. Claude offers notes proactively only above a high durability bar (no built-in/vague expiry), mirroring the high-bar-for-Claude / low-bar-for-user discipline of the deferral-marker offer.

## Decision Records

`/craft:decisions` keeps a product ruling in one place before it has a cycle, a story, or a name, so nothing gets decided twice. The command renders the Shelf live from `.craft/decisions/` through `decisions-list.sh` and `decisions-view.sh` and never from memory. Every write to a record goes through two scripts: `decisions-capture.sh` creates a record or reopens one, and `decisions-transition.sh` is the only way a record changes state. A record is never written by hand. The one other edit the command makes is after a retire: it removes the slug from the `decisions:` line of any claiming story still in planning or ready.

Where a record sits is its state. A pending record is in the root of `.craft/decisions/`. Approving it moves it to `approved/` as `status: accepted`, and declining it moves it to `archive/` as `status: declined`. Retiring ruled law also lands in `archive/`, as `deprecated`. The room and the status are written in the same step so they cannot disagree. The ruling itself is the user's typed answer, kept verbatim under `## Approval`, and the answer is passed on stdin so the user's words never sit on a command line.

The Shelf's `○` unclaimed and `●` claimed are not stored. `decisions-list.sh` derives them by scanning story files: a record is claimed while a story that is not complete carries its slug in the story's `decisions:` frontmatter. `✓` done is the one stored disposition: `crafted`, stamped by the `craft` transition when `complete-story.sh` finishes a story that carries the decision. Once crafted, a record is frozen: reopening or retiring it is refused, and the way to change your mind is a new decision. Reopening law requires a fresh approval line, reopening a pending record is a quiet reshape, and the archive is never reopened.

A story carries only the decisions the user names for it. The planner and the alignment check read them as the frame the story fills in, so a question a ruling already answered is not asked again. Retagging moves records between topics without touching their room or status.

## Bug Records

`/craft:bugs` files a bug without fixing it, for a person mid-conversation or an agent mid-run. A bug found during a long test pass cannot be fixed on the spot because the run's own state depends on the code staying still, so the record has to hold enough to reproduce the bug from scratch. One file per bug lives in `.craft/bugs/` as `YYYY-MM-DD-slug.md`; the first line names the symptom in the user's terms, never a suspected cause, and the slug follows it. Seven fields are required at filing (symptom line, `found_during`, Expected, Actual, Consequences, Blocks my next step, Reproduce) and `bugs-capture.sh` refuses a record missing any of them. There is no severity field; the Consequences section is what a reader ranks the pile by.

There are two rooms. The open folder holds what is still broken, and closing a bug (`bugs-close.sh`, after one confirmation, or with none when an adhoc fix closes the bug it was started from) moves it to `closed/` with a stamped close time and a Log line, so "what is still open" never costs a read of every record that ever existed. Status is `fixed` or `wont-fix`; the verdict (`bug`, `unspecified`, `spec-gap`, `not-reproducible`) records whether it was ever a bug and stays blank until triaged. The command opens by running `bugs-list.sh --summary` as its first step, `session-start.sh` injects the same `Bugs: N open` header every session, and the dashboard reads both rooms as a `bug` type.

Three trigger tiers decide how the command is reached, mirroring the notebook. Naming it ("file a bug", "log a bug", "bug ticket") is the invocation: it runs with what the session has, no offer and no question. A deferral word plus a defect ("don't let me forget, the save button is broken"), or a bare defect named while a story or chunk is in progress, earns one ignorable inline offer naming `/craft:bugs`, because dropping active work to chase a side sighting is what the feature exists to prevent; nothing is filed until the user says yes. A bare defect in an idle session routes to `/craft:adhoc` as before. Nothing guesses from vocabulary beyond those three signals.

The analyzers feed the same pile. QA findings, and the walkthrough's blocks-ship and looks-wrong findings, file as bug records instead of queueing (UX, Creative, and Style still queue, and the walkthrough's feels-off and nitpick findings go to the UX queue), and a finding that repeats an open bug raises its `hits` count through `bugs-hit.sh` instead of filing a duplicate. The cycle-complete walkthrough files bugs and never fixes them; bug then `/craft:adhoc` is the fix path.

---

## Riff: skill and agent

Riff exists as a **skill** and an **agent** that serve different rooms.

- **The riff skill** (`commands/craft-riff.md`) is a main-loop game for two players, and the file is written for both readers - user and Claude. An idea too hot to hold alone gets passed in small beats (one concept a beat, full strength) until it's ready; the session ends at a mutual hand-stack that fires the build, and a riff that fizzles just sets the idea down - no ceremony, the notebook catches anything worth keeping warm. At the stack, Claude banks a positives-only riff memory to `.craft/riff/notes/` - the legacy layer that lets the next session's Claude walk in knowing how this table plays. No agent dispatch, no AskUserQuestion - the session never leaves the main loop. Bare `/craft:riff` opens from the oldest open notebook idea (via `notebook-list.sh ideas`), reconnecting it to what has changed since capture; with a topic, riff addresses that topic directly and the seeding never fires.
- **The agent** (`agents/riff.md`) is the crystallized deep-consultation partner, reached via `/craft:ask` and direct Agent invocation. The skill never invokes it - `agents/riff.md` stays canonical for the riffing craft it documents. Skills and agents are separate registries, so the `craft:riff` skill and `craft:riff` agent coexist without collision.

The skill mirrors the notebook trigger discipline: bounded triggers, silence as the default, and at most one inline offer per turn so riff never stacks nudges on notebook / creative-spark / design-vibe. The self-catch (a turn about to say a lot at once on an undecided direction - 2+ questions is the clearest tell, but a wall of options or analysis counts the same) is emitted by the orchestration index - the layer that assembles every turn - as one trailing ignorable offer line, never AskUserQuestion; on accept, riff is invoked visibly.

Two standalone techniques distilled from the agent's craft live on in `reference/`. The **calibration loop** (`reference/calibration-loop.md`) is a reusable boundary-elicitation technique (the "optometrist flip test") that converts a tacit "I know it when I see it" into an encodable rule; creative-spark consumes it, and content-spark, design-vibe, and lock-decision can point to it too. **Hunch settling** (`reference/hunch-settling.md`) distills the throw/pull craft into an executable-threshold gate for reaction-driven revision loops: would two different builders make the same first move from this brief? Its first consumer is the mockup funnel (`commands/references/mockup-inline.md`), which Reads it inline and settles a below-threshold reaction conversationally before briefing the alchemist - chain-safe because it runs in the main loop with no agent spawn and no Skill-tool call. Both files distill; `agents/riff.md` stays canonical.

---

## Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│  ENTRY: /craft or just start talking                            │
│  → Creates story → Assign to cycle or backlog                   │
└─────────────────────────────────────────────────────────────────┘
         │                                    │
    BACKLOG ──assign──▶ CYCLE ──▶ CREATIVE PHASE
                                      │
                               IMPLEMENT PHASE (background)
                                      │
                               ANALYSIS PHASE (post-cycle)
                                      │
                               Back to Backlog / Cycle
```

---

## Testing

Bash test suite in `tests/`. Run all tests:

```bash
./tests/run-all.sh
```

Individual tests follow the pattern `test-{script-name}.sh` and test the corresponding hook script. Tests use `test_helper.sh` for shared setup/teardown and fixtures from `tests/fixtures/`.

---

*For decision trees, orchestration routing, design philosophy and TDD enforcement patterns, see `docs/` - the human-facing documentation. `reference/` holds only what the harness loads at runtime: the index files injected by hooks and the technique files skills read inline.*

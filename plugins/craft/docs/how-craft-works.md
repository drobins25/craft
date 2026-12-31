# How Craft works

[← Back to the README](https://github.com/drobins25/craft)

## Core Principles

1. **Quality is Pristine by Default** - Stripe, Linear, Vercel level. Not "good enough."
2. **Nothing Happens Without Approval** - Claude advises, you decide.
3. **Claude Always Offers Suggestions with Reasoning** - Not just options, recommendations.
4. **Perfection Gets Locked** - Approved patterns become enforced standards.
5. **Quality Only Evolves Upward** - Can add requirements, never remove.
6. **Claude Self-Critiques Before Complete** - Compares against your standards.
7. **The Harness Evolves** - Gets smarter with every cycle.

## How craft work flows

> A kitchen has prep, line, and pass - three stations, same kitchen, different work as the dish comes together.

### Creative Phase
*The prep station.*

Story creation, design, planning, and locking decisions. Write access restricted to `.craft/` (no source-code edits) - the harness is in creative [**mode**](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/glossary-and-help.md#mode). Active skills: content-spark, creative-spark, design-vibe, lock-decision, plan-chunks.

### Implement Phase
*The line.*

Autonomous execution against a ready story. The implementer builds each chunk; at the end the whole story is checked, and what fails is fixed there. Full write access, gated by the active story.

### Analysis Phase
*Tasting after service.*

Post-cycle review triggered by `/craft:analyze`. Five analyzer agents (QA, UX, Creative, Style, Walkthrough) scan what shipped to surface bugs, friction, missed opportunities, and design drift. QA findings and the walkthrough's `blocks-ship` and `looks-wrong` findings file as [bug records](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/bugs-and-quick-fixes.md#bugs); `feels-off` and `nitpick` findings queue for UX review.

## How `/craft` routes

`/craft` is not a menu. It reads your project's state and picks the next action. The same command does different things depending on what's already in flight.

```mermaid
flowchart LR
  S[".global-state"] --> C["/craft reads it"]
  C -->|story in progress| R["Resume the story"]
  C -->|cycle being planned| P["Continue planning"]
  C -->|cycle ready, no story| I["Pick a story to implement"]
  C -->|backlog only / nothing| N["Create story or cycle"]
```

For the complete routing map across every command - fast paths, state recovery, request gates, the works - see [plugins/craft/docs/decision-tree.md](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/decision-tree.md).

State is the input. There are no flags, no subcommand picker. Whatever is true on disk determines the route.

## Skills

| Skill | Phase | Purpose |
|-------|-------|---------|
| `content-spark` | Creative | Surface content assumptions, capture content direction |
| `creative-spark` | Creative | Generate creative options and ideas. Supports Creative Driver step (Step 1.5) with muse/alchemist interrogators |
| `design-vibe` | Creative | Visual cohesion review across stories |
| `lock-decision` | Creative | Formalize approved decisions |
| `plan-chunks` | Creative | Transform stories into implementation plans. Supports parallel batch mode with file-based dependency verification |
| `adhoc` | Any | Adhoc fix or tweak without story ceremony. Classifies bug vs tweak: fixes gate on root-cause confidence, tweaks on visual fit - your reaction closes them |
| `approve` | Any | Request scoped write permission from the user. Opens the write gate only after explicit AskUserQuestion approval |
| `worktree` | Any | New work gets its own folder and branch beside your project, with `.craft` right there. Say "worktree", and the folder you are in is left alone |
| `artifact` | Any | Puts three or more questions, or a long draft, on one page. Click your answers, add notes, press Copy all answers and paste once |

## Agents

26 agents across five categories. See `plugins/craft/docs/agent-catalog.md` for full descriptions, model assignments, and when to use each.

**Core Workflow** - run inside the implementation pipeline

| Agent | Role |
|-------|------|
| `implementer` | Builds one chunk |
| `tester` | Unit, integration and edge case tests, when you ask for them |
| `smith` | Takes one adhoc fix end to end, reading the code around the problem first |
| `plan-chunks-agent` | Autonomous chunk planning per story - used in batch mode |
| `project-scanner` | Full project analysis for documentation updates |
| `wright` | Wright, the master builder: the one person on a small team who is architect, engineer and UX designer at once, and who carries a whole product end to end in any language or stack. |

**Analysis** - inspect the live app post-cycle

| Agent | Role |
|-------|------|
| `qa-analyzer` | Finds bugs using browser inspection |
| `ux-analyzer` | Nielsen heuristics, accessibility, mental models |
| `creative-analyzer` | Delight moments, viral potential |
| `style-analyzer` | Token compliance, pattern consistency |
| `walkthrough-analyzer` | First-time user simulation - clicks everything, tests every state |

**Review and Research** - code review, research, verification

| Agent | Role |
|-------|------|
| `pr-reviewer-expert` | PR review crystallized from CodeRabbit - reads locked.md before any opinion |
| `maze-architect` | Generates perpendicular review questions from a diff with zero intent context (haiku) |
| `researcher` | Investigates one research sub-question, writes branch file to disk |
| `research-synthesizer` | Reads all research branch files, writes the ranked synthesis (_plan.md) and citation index (_sources.md) |
| `verifier` | Adversarial claim checker - tries to disprove findings using primary sources |
| `practitioner-reviewer` | Challenges verified claims from practical experience |

**Crystallized Experts** - consult via `/craft:ask`

| Agent | Role |
|-------|------|
| `muse` | Emotional job translator - finds why anyone will care before exploring how to build |
| `riff` | Creative riff partner - reads the room and throws, pulls, or builds on your idea; never lectures. Reached via `/craft:ask` and direct consultation; the `/craft:riff` command is a separate main-loop conversation and never invokes it. |
| `alchemist` | CSS interaction physicist - sees the browser as a physics engine |
| `conductor` | AI orchestration architect - knows which patterns hold under real conditions |
| `doc-writer` | Documentation diagnostician - crystallized from Stripe/Linear-quality practitioners |
| `product-anthropologist` | Human-truth layer - diagnoses whether a product solves a real problem |
| `crystallizer` | Psychological synthesizer that distills research into agent personas (opus model) |
| `become-researcher` | Psychological material collector for `/craft:become` - gathers beliefs, not facts |

**Guide** - understand and use craft itself

| Agent | Role |
|-------|------|
| `guide` | Read-only help agent - explains how craft works and diagnoses your `.craft/` setup; the craft analog of Claude Code's docs agent. Auto-triggers, or reach it via `/craft:guide` |

## Living Map

Craft's agents start already knowing your code. The Living Map is a structural map of your codebase that agents and `/craft:status` read, so they don't re-read the same files every run. You never set it up.

- **Faster starts, fewer tokens.** A real parser pulls out files, symbols and signatures, so agents spend their tokens on your work, not on rediscovering your code.
- **Built on demand.** It maps a folder the first time an agent needs it. Huge repos are never indexed up front.
- **Always fresh.** Edit a file or switch branches and the next read picks up the change.
- **Says less before it guesses.** If the parser isn't sure about a name, that file is mapped as a plain file instead. `/craft:status` shows how many files are mapped that way.
- **Local only.** It runs on your machine with no network calls, using `rg` to list files and git to read your current commit, and keeps the map in `.craft/map/`.
- **Off with one line.** Set `map: enabled: false` in `.craft/settings.yaml` and agents read your code directly.

The parsers ship inside craft as WebAssembly: web-tree-sitter 0.24.7 and the grammars from tree-sitter-wasms 0.1.13 (C#, Java, JavaScript, Python, TypeScript, TSX), bundled into a prebuilt `runner.js`. More in [the map reference](https://github.com/drobins25/craft/blob/main/plugins/craft/commands/references/map.md).

## Quality Gates

Two kinds of gates run on every story - the ones a script can verify, and the ones an agent has to look at.

### Automated gates

At the end of every story, Story Final proves its Acceptance items and finishes anything left. Its last step runs the automated gates once, as the last thing before the story completes:

**The story's own commands.** The Run commands its chunks list. For a story planned without them, the project's lint, build and tests and its verified checks. Then the full test suite, when the plan names one.

A failure is fixed on the spot and the full run goes again, unless the only thing wrong was a test: then the corrected test is proved on its own, and the report says so. If it fails a second time the build stops and keeps the work. A check that cannot start fails like any other, unless you set it not to block.

### Beyond npm: verified command gates

The built-ins auto-detect npm-shaped projects. For everything else, .NET, Go, Python, Rust, Java, Ruby, Elixir, Deno, Make, monorepos, craft never guesses. It measures what it can see and says what it can't.

- **No build asks about gates.** `/craft:status` lists the toolchains no gate measures, and a gate you add by hand in `.craft/quality.yaml` measures one.
- **Declined stays visible.** A waived toolchain shows in `/craft:status` as your choice, never as an accident. To measure it later, add a gate for it by hand in `.craft/quality.yaml`.
- **Only verified commands run.** The result lands in `quality.yaml` with a `verified:` date. A command without the stamp is inert. Write and verify one by hand and it's honored the same way.

One thing worth knowing: `quality.yaml` commands run in your shell, so treat a cloned `.craft/` the way you treat package.json scripts.

### Reviewer-enforced polish

These can't be unit-tested - they need an agent reading the UI like a person. Three analyzers run post-cycle via `/craft:analyze`:

- **`ux-analyzer`** - loading states (skeletons, not spinners), error handling and recovery, empty states, keyboard navigation, and WCAG 2.1 AA accessibility. Evaluates against Nielsen's heuristics.
- **`style-analyzer`** - design token compliance (colors, spacing, type scale), responsive consistency, and animation styling. Catches drift from `tokens.yaml` and `locked.md`.
- **`walkthrough-analyzer`** - first-time-user simulation: clicks every element, checks console and network for errors, presses each keyboard binding, captures mobile/tablet/desktop screenshots, and verifies the live experience matches the design intent. It restarts your dev server first, and never stops an app that runs from another folder.

The end-of-story check confirms code health. The analyzers confirm the experience. Both run; neither replaces the other.

## Hooks

Craft uses 7 hook events to manage state, enforce permissions, and track progress:

- **SessionStart** - Load context, set status line
- **SubagentStart** - When Wright starts, give its local memory folder (`.claude/agent-memory-local/craft-wright/`) its own ignore file, so git never commits Wright's notes
- **PreToolUse** - Gate writes by the session's own write gate (`.craft/.gate/<session id>`; `.craft/`, `.claude/` and `dev_mode` pass), keep craft's planning references, like "Chunk 3" or `cycle.yaml`, out of your code comments wherever craft is installed (in a craft project, say "turn off the citation guard" to turn it off), run the push gate on Bash, keep the walkthrough to craft's browser and its pictures, and hold tool calls outside a short allowlist while an annotate session is on a page outside the project
- **PostToolUseFailure** - While a story is being built, log each tool failure, with its full error text, to the cycle's `.craft/` folder, so `/craft:reflect` can turn repeated mistakes into project rules. The log stays on your machine.
- **UserPromptSubmit** - Give Claude craft's routing on each prompt: the routing index in a craft project, or, in a folder you haven't set up, a short note on what craft can already do there (mockups, dials, the notebook, the guide, research), and lift the annotate outside-page hold for one turn when you type a message
- **Stop** - Warn at a stop while this session's write gate is open: for anything but a story, or for a story whose build has stopped
- **SessionEnd** - Remove the ending session's write gate

## Directory Structure

After initialization, your project will have:

```
.craft/
├── backlog/              # Stories waiting to be worked
├── cycles/               # Time-boxed work containers
│   └── 1-auth/
│       ├── cycle.yaml
│       └── stories/
├── checkpoints/          # Contract mismatch reports (one per stopped chunk)
├── fixes/                # Adhoc fix records (created by /craft:adhoc, bug path)
├── tweaks/               # Tweak records (created by /craft:adhoc, open until accepted)
├── bugs/                 # Open bug records (created by /craft:bugs)
│   └── closed/           # Fixed or won't-fix bugs
├── analysis/             # Persistent analysis findings
│   ├── pending/          # Findings queues (survive sessions)
│   └── screenshots/      # Browser check pictures you asked to keep (ignored by git)
├── inspiration/          # Reference library
├── design/
│   ├── tokens.yaml       # Design tokens (enforced)
│   ├── components.md     # Component patterns
│   ├── locked.md         # Approved patterns (enforced)
│   └── .confidence-signals.yaml  # Scan signals: token confidence + total_files (init's kickoff menu reads it)
├── workflows/            # Reusable multi-step workflows
│   └── {workflow-name}/
│       ├── definition.md # Routing table for stages
│       ├── stages/       # Per-stage briefs (stages-v1 format only)
│       └── sessions/     # Per-run instances with progress + artifacts
├── requests/             # External feature requests
│   └── processed/        # Requests routed to stories or cycles
├── docs/                 # Documentation briefs (created by /craft:docs)
├── research/             # Ad-hoc research folders (created by /craft:research)
├── mockups/              # Mockup artifacts (created by /craft:mockup): [date]-[slug]/ with mockup.html + record.md
├── artifacts/studio/     # Studio rooms and muse pages (created by /craft:studio), one dated page each
├── dials/                # Dial session records (created by /craft:dial, born closed - no lifecycle)
├── annotations/          # Annotate records (created by /craft:annotate): [date]-[slug]/ with record.md + session.css
├── notebook/             # Ideas, todos, and notes (created by /craft:notebook)
├── decisions/            # Decision records (created by /craft:decisions)
├── project.md            # Project DNA
├── quality.yaml          # Quality gates
├── settings.yaml         # Craft settings
└── .global-state         # Current state
```

## Testing

```bash
./tests/run-all.sh
```

30+ bash tests covering hook scripts, state management, and lifecycle operations.

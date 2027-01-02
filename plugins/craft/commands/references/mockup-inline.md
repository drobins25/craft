# Mockup Funnel (reference - read inline by the craft:mockup shell)

<!-- DO NOT SIMPLIFY THIS SCHEMA. Mockup records anchor agent recovery, graduation
     backlinks, and status surfacing. Every frontmatter field below is read by name
     somewhere (status, craft:status; agent_session, recovery; graduated_to, ramps).
     muse_session records a completed one-shot muse spawn - it is NEVER a re-anchor
     target; recovery re-anchors against agent_session only.
     Verbatim reactions are the convergence history - paraphrasing destroys them.
     One sanctioned exception: a labeled `Settled:` sub-line beneath a verbatim
     reaction (see the settle gate) - explicitly derived, marked as derived, and
     never replacing or rewording the verbatim line above it.
     ## Materials is read by the graduation ramps (story-from-mockup and the
     tweak port) and by recovery - the material's identity ports onward, never
     the inlined bytes. -->

A converged mockup is design truth the user approved in their browser. This flow gets there through three rounds of real reactions - diverge, refine, polish - then solidifies new design values to tokens.yaml BEFORE any destination artifact exists, so every downstream gate (binding contracts, plan-chunks, style-analyzer) enforces the mockup because the bible already agrees with it. The shell has already parsed the subject and run the open-mockup check - this file owns everything else.

**At most three taste AskUserQuestion calls exist in this flow: vibe (Brief - not rendered on the muse path, where the built spread is the checkpoint), solidify (acceptance), destination (fork). One first-run pre-flight AUQ (Setup - Step 1) may precede them, on a project's first-ever mockup only.** Round picks and reactions are conversational text - a widget between the user and their taste kills the funnel. The taste budget is at most three, permanently: pre-flight is logistics, not taste, and deletes itself once a mockup record exists; nothing else may add a widget to this flow.

**A round on a page.** The exception to the live flow: when the user asks for a round on a page, or you can't show them the mockup where they are (a cloud session, or they said they're on their phone), read `${CLAUDE_PLUGIN_ROOT}/skills/artifact/SKILL.md` and then its `references/mockup.md`, and show the round that way. Read them, never invoke the skill. At their own computer, unasked, never. Everything below still holds except what needs a page connected to this computer: on such a round start no listener, pin watch or bake, and skip `ensure`, announce, `show` and live tweaks. One already running is left alone, and a later round at the computer is live again.

All writes live under the project's own `.craft/` (cold path: `<cold root>/.craft/` - see Step 1) - the write gate never opens for a mockup.

## Step 1: Brief

**Cold-start determination - runs FIRST, before anything is created.** Ask whether this project is onboarded, using find-workshop.sh's exact semantic: `CRAFT_PROJECT_ROOT` is set, OR a walk-up from PWD finds `.craft/.global-state` or `.craft/project.md`.

- **Warm (a craft root resolves):** everything below runs exactly as written - the cold-start machinery does not exist on this path.
- **Cold (no root resolves):** run one cheap visual-file check - a Glob pass over `.tsx .jsx .vue .svelte .css .scss .sass .less`, excluding `.craft/`, `node_modules`, `.git`, `dist`, `build`, `.next`. Never invoke the project-scanner for this.
  - **Zero visual files -> route to `/craft:init`.** No confirmation AskUserQuestion (invoking the command is consent - the same rule /craft itself uses to route to init) and no auto-resume: the funnel STOPS here and init takes over. The user re-invokes `/craft:mockup` after init completes. If they already gave rich mockup detail before the gate, capture it to the notebook AFTER init exists (notebook needs a resolvable root) - never at the gate itself.
  - **Visual files present -> the cold path.** Run `bash -c 'source "$1" >/dev/null 2>&1; craft_before_init_root' _ "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/find-workshop.sh"` once and hold the folder it prints as `<cold root>`. Every mockup write lives under `<cold root>/.craft/`, created on demand - only the subdirectories the mockup itself needs. The cold path NEVER writes `.craft/.global-state` or `.craft/project.md`: their absence is craft's "not yet onboarded" signal, and writing either would silently kill the init offer. Run the funnel below reading `${CRAFT_PROJECT_ROOT:-.}` as `<cold root>`.

**Pre-flight copy rules (locked).** The pre-flight question below is transcribed copy - never re-voiced, never "improved". No pre-flight string may contain "guess" or "guessing": the alchemist reads real code on both paths (the never-fabricate rule below - "no default palette ever reaches a brief"), and guess-language is the generic-AI framing this funnel is not. Never escalate: this is one honest ask, all options stay first-class permanently, and no future pass may add urgency, warn harder about what is "lost", re-order or re-weight options, or otherwise tune this beat to drive init adoption. The one sanctioned weight is the "(Recommended)" marker on "Init first" - owner-locked copy (2026-07-17), not a later escalation; no pass may remove it. Init is never pitched as a feature list, and "Go from what's on disk" is never written as the lesser option - for someone whose shipped code already is what they want, it is the right call.

**Pre-flight (first mockup only) - Setup.** One conditional question that teaches what the funnel never says out loud: init is a design session this mockup could grow from. It gates on one check - `.craft/mockups/` holds no `*/record.md`, resolved against the funnel's own root (`<cold root>` on the cold path, `${CRAFT_PROJECT_ROOT:-.}` warm), never PWD-relative and never the shell's Step 2 idiom, which resolves before `<cold root>` is looked up. The `mkdir` + `record.md` write below is what deletes it: a project that has mocked before never sees it, and an answered-and-entered run is never re-asked.

**Setup** - fires on the cold path's visual-files-present branch only (the zero-visual-files branch above keeps its hard route to `/craft:init` - nothing on disk to go from, no question to ask), and only while the record check above is empty:

```
question: "Craft hasn't met your taste yet. Init can run a short design session - sites you love, colors from one, type from another - and this mockup grows from whatever it learns. Or build from the code you already have."
header: "Setup"
options:
  - label: "Init first (Recommended)"
    description: "The full session - pull colors from one site, type from another, riff until it's right. The mockup grows out of that."
  - label: "Go from what's on disk"
    description: "Reads your actual code, no reference brought in. Fast, and still real - just working from what you've already made, not what you're chasing next."
```

**If "Init first":** the funnel STOPS here and `/craft:init` takes over, under the zero-visual-files branch's exact rules: no confirmation AskUserQuestion (invoking the command is consent), no auto-resume - the user re-invokes `/craft:mockup` after init completes - and any rich mockup detail already given is captured to the notebook AFTER init exists, never at the gate itself. This exit happens BEFORE the record is created, so a user who returns still-cold (init never ran) is offered Setup again - deliberately: a still-cold return means they changed their mind, and the re-ask is the only door back to "Go from what's on disk". No marker is ever written on this exit.

**If "Go from what's on disk":** continue - the funnel below proceeds as written.

**Forbidden locations - both paths, no exceptions:** mockup artifacts never go to `.scratch/`, the session scratchpad, `/tmp`, or any other improvised location. If `.craft/mockups/` does not exist, CREATE it at the anchor above - a missing `.craft/` is never license to divert; diverting is a broken run, not a judgment call.

Create the artifact folder and record first - it is the durable anchor for everything after:

```bash
mkdir -p "${CRAFT_PROJECT_ROOT:-.}/.craft/mockups/$(date +%Y-%m-%d)-[slug]/rounds"
```

On the cold path the anchor is explicit - same folder shape, rooted at `<cold root>`:

```bash
mkdir -p "<cold root>/.craft/mockups/$(date +%Y-%m-%d)-[slug]/rounds"
```

Write `record.md` in the mockup folder:

```markdown
---
name: [YYYY-MM-DD-slug]
status: converging
created: [YYYY-MM-DD]
project: [project name]
agent_session: [filled when the alchemist spawns]
muse_session: [filled at muse spawn when the muse path runs - a completed one-shot artifact, NEVER a re-anchor target; "" if no agentId; empty when the muse never ran]
solidify_outcome: [filled at the solidify beat]
graduated_to: [filled at graduation - Step 6 says when for each destination]
origin: [origin tweak name when launched from a taste-pass todo - empty otherwise]
story: [the story this mockup is for, by its name - empty otherwise]
---

## Brief
[vibe answer - or full muse briefing (all 3 directions) when the muse path ran - constraints loaded, mobile verdict]

## Reactions
[verbatim, per round - filled as rounds close]

## New Values
[used-as-is / broken old->new / net-new - tracked as rounds introduce them]

## Polish Ledger
[currently-unsettled live tweaks ONLY - self-pruning, normally empty
 outside an active polish loop; each line: key + target selector + exact CSS]

## Materials
[orchestrator-fetched material ONLY - normally empty; one line per fetch:
 what (typeface family/weights or icon set), source, which round/direction]
```

**`project`:** the project name from `.craft/project.md` when it exists; when it is absent (cold path, or a warm quick-setup project that never writes project.md), use the basename of the resolved root.

**`origin`:** stamp this at record creation when the mockup was launched from a taste-pass todo - set it to the origin tweak the todo points at (the todo's `source: "[[origin-tweak]]"` carries it into the launch context). Empty for any mockup started directly. This single stamp is what lets a taste-pass outcome trace home through BOTH graduation ramps below, however far the final design diverges from the seed.

**story:** stamp this at record creation when the mockup was started from Creative Spark's options page: hand the paste, on a quoted heredoc, to `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/options-page.sh" story` and write the name it prints after `STORY`, never one from memory. A `NOTE` line leaves it empty: say that line. At record creation `graduated_to` stays empty, and nothing goes into that story until the user picks "Use it in".

Then assemble the brief:

1. **Load the constraints** - `.craft/design/tokens.yaml` and `.craft/design/locked.md` (which carries any design-vibe soul statement). These are think-with, not bible: deliberate breaks are licensed, announced when crossed, and tracked toward `## New Values` for the solidify beat. **When either file is absent (the cold path), there are simply no constraints to load** - assemble the brief from the vibe beat's outcome (when the muse path ran, the full muse briefing verbatim - all 3 directions; otherwise the vibe answer) and the alchemist's own reading of the surrounding code. Never fabricate constraints or import template values; no default palette ever reaches a brief.
2. **Detect mobile - never ask.** Breakpoints in tokens.yaml, media queries in existing components, project.md signals. When detected, every option in every round ships a mobile layout, and verification covers both viewports.
3. **The vibe question** - the flow's first AskUserQuestion. **The design-empty fork runs first (the automatic door):** Step 1's brief-loading already established whether each constraint file exists. If NEITHER `.craft/design/tokens.yaml` NOR `.craft/design/locked.md` exists, the vibe question below does NOT render - with no design constraints on disk, the emotional job is the only compass the brief has. Read `${CLAUDE_PLUGIN_ROOT}/commands/references/mockup-muse-path.md` and follow it: its three directions build directly as the Diverge round - no vibe question renders. This determination reuses the file-presence facts from step 1; do not re-scan. When a paste from Creative Spark's page started this mockup, the muse's Subject also carries what was off and the directions to stay away from, each with its sentence from that page. If either file exists and the paste has words after "What was off:", those words are the vibe answer and the question does not render; "(blank)" is not an answer. Otherwise, if either file exists, the vibe question renders as written - the muse option stays unmarked, listed last, after the inferred directions:

```
question: "What should this feel like? Name a vibe, an inspiration, a mood - it seeds how different the three options dare to be."
header: "Vibe"
options:
  - label: "[2-3 vibe directions inferred from the subject + session context]"
    description: "[one line each]"
  - label: "Let the muse drive"
    description: "The muse finds the emotional job and authors three directions - they build as the round, you steer by reacting"
```

**If "Let the muse drive" (the chosen door):** Read `${CLAUDE_PLUGIN_ROOT}/commands/references/mockup-muse-path.md` and follow it. The muse briefs and its three directions build directly - no second widget; the user sees and steers the muse's work; silent brief enrichment is not a path. The widget pick is the ONLY way into the muse path on a warm project: never infer muse intent from the invocation wording or session context.

Write the brief into `## Brief` - the vibe answer (or, when the muse path ran, the full muse briefing with all 3 directions), the constraints, the mobile verdict, and, when a paste started this mockup, what was off, as typed, and its "Stay away from:" line, with each option's own sentence from the options page after its name, because the alchemist never sees that page. `## Brief` is the single source of truth for the alchemist: Step 2 passes this section whole, so anything not written here never reaches the builder.

## Step 2: The Alchemist (spawned once)

Spawn the alchemist ONCE via the Agent tool (`subagent_type: "craft:alchemist"`), passing: the contents of record.md `## Brief` pasted whole and verbatim - never summarized, never re-authored - plus the mockup folder path, the living-page rules below, and the round protocol. Write its agent id to record.md `agent_session` immediately. Every subsequent round is a SendMessage to that same agent - never a fresh spawn per round.

**Recovery (designed, not hoped):** if the agent dies or the session breaks mid-funnel, re-anchor a fresh agent from record.md (brief, reactions so far, `## New Values`, any pending `## Polish Ledger` lines, and `## Materials` - what was already fetched is never re-fetched or re-disclosed) + the current mockup.html - NEVER from transcript continuity alone. Update `agent_session` to the new id. Recovery re-anchors against `agent_session` ONLY - `muse_session` records a completed one-shot muse spawn and is NEVER a re-anchor target; recovery reads it as a no-op. This is why the record is written before anything else exists.

**The living page:** the mockup is ONE page - `mockup.html`. Each round REPLACES its content, so the page only ever shows the current decision: all options at Diverge, the pick's variations at Refine, the finalist at Polish. Before each round transition, the outgoing round is archived to `rounds/round-N.html` with the proof sheet stripped from the copy (kept for resurrection, never rendered or linked); nothing else lives in `rounds/` - verification screenshots are scratch artifacts, kept out of the mockup folder entirely. The new round is then EDITED into the living page, never rewritten from scratch. Presentation adapts to scope: component-scale options stack in real surrounding context (scroll to compare); page-scale options each fill the viewport. Every option container carries `data-name` (the option's short name), and of page-scale options all but the first carry `hidden` (a lone option never does). Craft adds the bar that switches between those, so nobody writes a switcher, and a script that has to know what is showing listens for `craft-option` on `document` (its `detail` is `a`, `b` or `c` for the option showing, or `mockup` or `answer`, and it ignores any value that names no option). There is no bar with one option or after acceptance, so that script also draws whatever isn't `hidden` when it loads. Every option is ISOLATED: its markup lives in its own container (`#option-a` / `#option-b` / `#option-c`) and every CSS selector it owns is scoped under that container's id - zero shared selectors between options beyond one common reset block. That reset block holds `[hidden]{display:none !important}`. Unscoped styles bleeding across options is a broken build, not a style choice. Options render at REAL scale - never thumbnails, never zoomed-out previews, never shrunk to fit side-by-side. Replay buttons and the round label stay flat gray scaffolding, kept out of the top of the page: visually distinct dev chrome, never part of the design, never ported. The bar Craft adds is chrome too, like the comment sheet - never design, never ported.

**Verification is orchestrator-owned.** The alchemist builds and self-reports; reports never count as verification. After every handoff, the orchestrator runs the page check: it loads the page in craft's own hidden browser and verifies in TEXT - console errors listed, one `eval` assertion pass (expected sections/ids present, body has height, option count matches the brief) - before pointing the user at it.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" open --fresh --url 'file://<mockup folder>/mockup.html'
playwright-cli console error -s=<BROWSER>
playwright-cli eval '() => ({ height: document.body.scrollHeight, ids: [...document.querySelectorAll("[id]")].map(el => el.id) })' -s=<BROWSER>
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" close --name <BROWSER>
```

On the cold path `open` takes `--root "<cold root>"` too. The folder is absolute, with a `%`, `#` or `?` in it written `%25`, `%23`, `%3F`, and a `'` written `'\''`. When `console` prints a link to a file, Read that file in `SHOTS`. For phone sizes, `playwright-cli resize 390 844 -s=<BROWSER>` before the `eval`. Always `close` before the registry read or announce below: the check's browser holds the baked page's stream, so it would count as a connected page and the user's own browser would never be opened. When `open` prints `NONE - <reason>`, or a command is refused (`playwright-cli was not allowed to run`), say `browser check skipped: <reason>` once in the session, close whatever opened, and show the page anyway. This check is the only browser step in this flow that Claude drives; the user reviews in their own browser. Screenshots are NOT the verification medium: the user's own screen is the display, and pixels are reserved for what they can't see - phone sizes, unattended sessions (no visible browser) - or their explicit request (including disambiguating a reaction the DOM can't resolve from words). Take one with `playwright-cli screenshot --filename="<SHOTS>/check.png" -s=<BROWSER>` before the `close`.

**Tool requests (material the alchemist can't fake).** The alchemist's report may carry lines beginning with the exact marker `Tool request:` - naming a typeface (family + weights) or an icon set, and why the faked version would distort this round's reaction. No marker, no flow: skip everything below and proceed as always. When present, the orchestrator fetches the asset files itself - the alchemist never touches the network - and only ever from the pinned sources: Google Fonts for typefaces; for icons, the jsDelivr CDN mirror of the official Lucide, Phosphor, or Heroicons packages (`cdn.jsdelivr.net/npm/lucide-static/icons/<name>.svg` and the Phosphor/Heroicons npm equivalents - the same files the official repos publish, served from an origin built for repeated fetches). Never loop per-file over raw.githubusercontent.com - GitHub throttles rapid sequential raw fetches and the round grinds to a crawl. No other origin is ever fetched from - never hunt the web for font or icon files. Fetched files land in the mockup folder's `assets/` subdirectory, beside mockup.html - inside the mockup's `.craft/` write scope on both warm and cold paths - and fetch intermediates (raw source CSS, temp files) live in `assets/` too, never the mockup root. The orchestrator then wires the material into the page itself: injecting the base64 `@font-face` (or SVG markup) directly into mockup.html and leading the relevant display stacks with the new family is byte-plumbing, not design, and doing it fetch-side spares the alchemist tens of KB of base64 in its context. The next brief simply names the family now available; the alchemist designs with it. The page still makes zero requests at load and still works when the folder moves.

**The fetch is silent, disclosed, and bounded.** No AskUserQuestion and no conversational ask - the taste budget stays at most three, and a fetch into the mockup's own folder is logistics, not taste. Disclose it in one line when the round is presented ("fetched Inter from Google Fonts for direction B") and log one line per fetch in record.md `## Materials` (what, source, which round/direction asked). A request for anything that is not a typeface or icon set is declined in one plain line and the alchemist improvises - charts, animation, and engines stay hand-built, where the constraint does real work. Offline, a wholly failed fetch, or a licensed face that no open source carries degrades silently: the round proceeds on the alchemist's substitute exactly as before, with one honest line where it matters ("Söhne is licensed - using a tuned system stack") - never an error state, never a dead round. Silent degradation covers the whole-fetch failure only - a partial icon fetch is not silent. When one name in a set 404s, first check whether the set renamed it (icon sets deprecate names - Lucide's per-icon JSON metadata lists old names under `aliases`); a found rename self-heals and the fetch proceeds under the current name. Only a genuinely unknown name reaches the user, folded into the same disclosure line ("Lucide has no 'more-horizontal' - renamed to 'ellipsis'; fetched 17/18") - never a quiet count that ends short.

### The proof sheet (every round write)

Read `${CLAUDE_PLUGIN_ROOT}/commands/references/annotate-overlay.md` ONCE per mockup session and hold it - this flow uses its `## Starting the listener` section; the bake command carries the rest. Every round page carries the comment-mode sheet, so the user can point at the page and the page can reload itself when the next round lands. The sheet is chrome: it is NOT a ledger line, never a settled change, and never written into the page as design. Arming is a substep - it never adds a widget.

**Arm lazily, at the first round shown.** Start the listener as `## Starting the listener` in `annotate-overlay.md` says - that section is the only text that starts one - with `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" arm --background --root "<project root>"` (the cold path passes `<cold root>`); the port it settles on is the `SESSION <id> PORT <port>` line. Hold both for this mockup and reuse them for every later round. When a free id is already held (an annotate run or a dial still open keeps its own), `status --session "<id>"` reads it back (add `--root "<cold root>"` on the cold path), and a `no such session: <id>` answer means drop the held id and arm a new session. A dead listener is restarted by the read beat's `ensure`, never by hand, and a restarted listener can change the port: re-bake the current page with the new one (the bake command below, with `--same-version`). The page stays a file:// page - nothing here serves it over HTTP.

**Stand by for SEND.** Right after the listener is up at the first round shown - before the page is first opened or announced, so the first SEND cannot beat it - start the pin watch ONCE, under the Monitor tool:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" watch --session "<id>" --no-run
```

On the cold path add `--root "<cold root>"`. Set its `timeout_ms` to 1800000; when the Monitor's expiry notice arrives, start the same watch again, silently - but only when a pin line arrived or the user typed a message since this watch started; a turn Claude Code started on its own (an agent finishing, an expiry notice) does not count. Otherwise let it rest, say nothing, and start it again first thing on the user's next typed message - its saved position delivers any pin sent while it rested. `--no-run` is what lets it run with no annotate run - never run `begin` in a mockup. Every SEND arrives as a notification, so the user never has to type to be heard, and the pins are already in the chat - never open a file to read them. Where the Monitor tool is not available, run the same command with `--once` as a background Bash command (`run_in_background` set to true) and launch it again after acting on each wake.

- `ADDED <ts> #<n> "<text>" at "<selector>" near "<nearText>" source ...` and `EDITED ...`: one pin, delivered once. It becomes part of the round's reaction: quote its `text` as the user's exact words (the selector and `nearText` say where it points), write it verbatim to `## Reactions`, and pass it through the settle gate exactly as a spoken reaction does. The `source` field reads "not probed" here; ignore it.
- `UNDONE <ts> no change on the page`: the user withdrew a sent pin. Strike what it asked from the round and give it one line in your reply. If a live tweak of yours answers it, under its own key or inside another pin's block, take its part out of that block and apply it again (or `--drop` a key that holds nothing else), and delete its ledger line.
- The number after `send` at the end of a pin line says which words you read; `--done` below writes it `<ts>@<n>`.
- A SEND of pins already delivered prints nothing, so it never wakes the flow.
- `UNREACHABLE`: the listener died. Run the read beat's `ensure` now. A restarted listener leaves the running watch alone.

The watch runs until the live loop ends: acceptance and abandon stop it (below), and it is never started again for this mockup.

**Name what you dealt with.** A new version of the page answers every pin you had read, and clears it, even one that arrived while the round was being built and that the round does not answer: **Bake at round write** says what to do then. Without one, after the receipts, one command names every pin you answered in chat, every pin fixed under another pin's key, every CSS tweak's pin (a tweak's key is its ledger line, never the pin) and every pin whose tried change got `NO RECEIPT` or `UNMEASURED`, each with the number after `send` on the line you answered: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" apply --session "<id>" --done "<ts>@<n>" --done "<ts>@<n>"` (add `--root "<cold root>"` on the cold path). A pin you say cannot be shown live but will carry into the story counts too. Never name a pin whose change printed `FAILED`, or one you have not acted on.

**Bake at round write.** After each alchemist handoff and before verification loads the page, the orchestrator bakes the sheet in with one command - it never writes the overlay itself: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" bake --session "<id>" --file "<mockup folder>/mockup.html" --same-version` (add `--root` on the cold path). The command installs one `<script id="ca-overlay">` element immediately before `</body>` - the port stamp, the baked flag, the session code, the version and the last send it answers first (`window.__craftAnnotatePort`, `window.__craftAnnotateBaked = true;`, `window.__craftAnnotateCode`, `window.__craftAnnotateVersion` and `window.__craftAnnotateThrough`), then the overlay - replaces an existing `ca-overlay` element rather than adding a second, and prints `BAKED <path> PORT <port>`. It never contacts the listener, so a re-bake works right after a restart. A page with two or more option containers, or one still marked `hidden`, also gets the option bar, one `<script id="craft-bar">` element right before the sheet, even when the session has no port. `--same-version` keeps the page's version (a page with none gets one); a bake without it makes a new version, which clears as answered every pin sent up to the send it was baked through; a later one stays on the page as Sent. So the version is decided at the announce: right before the round's `announce` (or the `show` that opens the page), when the round answers every pin still waiting, bake once more without `--same-version`, with `--through <n>`, the number after `send` on the last pin line you read (`0` when you have read none). When one arrived that the round does not answer, do not: announce, and name with `--done <ts>@<n>` only the pins the round answered. The baked flag is what makes the page hold one stream open to the session's listener. Comment still starts off, so review stays opt-in per page even though the sheet is always aboard. The alchemist never touches, moves, or deletes the element, or the bar's: say so in the living-page rules it is handed. Archived `rounds/*.html` copies are stripped of it as they are written: run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" strip --file "<archived copy>"` on each.

**Reload, never reopen.** The user reviews in a tab of their own default browser, opened once by `show` below; the page check's browser is never that one, and is closed before this read. After the round is verified, read the registry through the run script:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" status --session "<id>"
```

On the cold path add `--root "<cold root>"`. It prints one line, `SESSION <id> PORT <port> PID <pid> CLIENTS <n>`; read the word after `CLIENTS`, a count, or `unreachable` when the listener does not answer.

- **`CLIENTS <n>` with n >= 1:** a page is connected. Run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" announce --session "<id>"` (on the cold path add `--root "<cold root>"`) and the page reloads itself. The flow never opens a browser while a page is connected.
- **`CLIENTS 0`, or `CLIENTS unreachable`:** no page is listening. If the listener did not answer, run the read beat's `ensure` first, then open the page once in the user's default browser with `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" show --file "<mockup folder>/mockup.html"`. It prints nothing; when the user says no page appeared, give them the file's path to open themselves.
- **The pre-check is never trusted alone.** The registry prunes a closed tab only when a write to it fails, so a closed tab can still read `clients >= 1`. The authority is the `delivered` count that `announce` prints: `delivered == 0` means the page is gone, so open the page on the spot. No round's reload is ever silently lost.

Announce fires when the round is written, after the bake and the verification, and when a Polish change the user kept is written into the file (below) - never at SEND. A reload keeps every live tweak still in the ledger, because the page fetches them from the listener again.

**The read beat.** At the top of every live-loop beat - each user turn from the first round shown until Save - first run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" ensure --session "<id>"` (add `--root "<cold root>"` on the cold path). `OK PORT <port>`: go on. `LISTEN STREAK <k>`: the listener is dead and `ensure` started nothing; start it as `## Starting the listener` says, then handle it as `REARMED PORT <port> STREAK <k>` with the new port, or as `FAILED` when it will not come up. `REARMED PORT <port> STREAK <k>`: the listener was restarted on a new port; re-bake the current page with the bake command above and `--same-version`, then let the reload rules below decide announce or open (a page streaming to the dead port reads as `CLIENTS 0` on the new listener, so it is opened once). At `STREAK 1` say nothing. At `STREAK 2` or more, tell the user, in your own words, that the listener dropped and was restarted, and that if SEND does nothing they should reload the page, where their pins are saved. On `FAILED` or `GONE`, tell them that pins can't be received right now, and that the ones already made stay saved on the page until it is back. The streak is the number `ensure` prints - never count restarts yourself, and say nothing else about the listener. The read beat never reads the channel: pins arrive only through the watch above, so a SEND is never acted on twice.

### The settle gate (every reaction, silent)

Before ANY reaction becomes an alchemist brief, silently classify it against the executable threshold: can the one-line brief be written using only the user's words - a target and a direction? The technique lives in `${CLAUDE_PLUGIN_ROOT}/reference/hunch-settling.md` - Read it ONCE per mockup session (or after recovery) and hold it; never re-Read per reaction.

- **Above threshold** (target + direction in their words, a named donor like "B with C's cards", or explicit delegation - "just try something"): proceed full-blast exactly as today. A clear reaction is never settled, slowed, or second-guessed. Polish micro-injections never classify at all - try/see/discard in seconds IS the settle mechanism there.
- **Below threshold** (a hunch - verdict without target, a hedged attribution, conflicting pulls, a comparative with no axis, an energy drop): settle BEFORE briefing. Throw/pull conversationally in the main loop per the reference - throw a concrete interpretation, let them correct it, brief only once the direction is in their words. The gate is invisible: never announce, name, or explain it mid-funnel - the user just gets a natural throw.
- **No escalation, ever:** never spawn the riff agent and never invoke a skill via the Skill tool from inside the funnel (chain break - control never returns). If throw/pull won't settle it, say so plainly and suggest parking the mockup or riffing separately via /craft:riff.
- **Recording:** the verbatim reaction is written exactly as spoken. When a settle ran, append ONE labeled derived sub-line beneath it - `Settled: [direction]` - append, never replace; the verbatim line above stays untouched (the schema comment's sanctioned exception).

The gate covers Diverge and Refine reactions and Polish structural rebriefs - the three points below where a reaction becomes a brief.

## Step 3: Diverge (Round 1)

Brief the alchemist: 3 genuinely different options - stances, not variations - each embedded in real surface context, seeded by the vibe answer as the divergence axis; when the muse path ran, the muse's 3 authored directions build one-to-one as A/B/C (they are already in `## Brief` - no re-diverge). **Diverge is the licensed-to-break round.** Each option names its stance/metaphor up front; at most ONE option may stay inside the project's current design language, and at least one must go further than the brief dared. Tokens and locks discipline Refine and Polish - the user's pick and the solidify beat are where boldness gets domesticated, never here. Three safe layouts in the current palette is a failed round. Verify, show the user, collect the reaction **conversationally** - which one pulls, what's wrong with the others, hybrids welcome.

Every reaction passes the settle gate above before it becomes the next round's brief. Write the verbatim reaction to `## Reactions`. If the user's pick is already final-grade ("that's exactly it, don't touch it"), Refine and Polish may be skipped - acceptance still runs Step 5's beats.

## Step 4: Refine (Round 2)

The pick becomes the base; brief the alchemist with variations of it. Hybrids are legal briefs ("B with C's cards"). **Options are Refine's default shape - converging to one is never inferred.** The round comes back as variations of the base unless the user explicitly asked for a single build. When a reaction hints at one direction in any way ("just build C as the full page"), confirm before briefing - one conversational line, asked as if you're not certain ("One converged take this round, or options again?") - never an AskUserQuestion, never a silent assumption. A scope expansion ("do the whole page, starting with C") is not a convergence request; a new user who gets one page where options should be doesn't know to ask where the rest went. Same mechanics: archive the outgoing round, then EDIT the living page toward the new round - never a from-scratch rewrite; the surrounding context and base CSS that didn't change are not regenerated - then verify, show, collect the reaction conversationally, record verbatim - the settle gate applies here exactly as in Diverge.

**Mid-round lock crossings (any round):** when a direction crosses a locked.md decision, say ONE ignorable line - "that crosses the [X] lock; trying it anyway - we'll settle the lock if this is what you accept" - and proceed. No question, no AUQ, no locked.md write mid-round. The lock settles once, at the solidify beat.

## Step 5: Polish (Round 3) - the live loop

The finalist iterates until explicit acceptance. This round runs differently: the ORCHESTRATOR drives micro-adjustments live over the listener - try/see/discard in seconds, the user watches the change land in the page open in their own browser and reacts, next adjustment. No per-injection screenshots - the user's screen is the display; pixels only for viewports they can't see or on request. The alchemist re-enters only for structural work (new sections, choreography), which follows the same archive-then-edit discipline as any round. A structural rebrief starts from a reaction too: record it verbatim to `## Reactions` first, pass it through the settle gate, then brief the alchemist - micro-injections stay outside the gate entirely.

**Tell the user ONCE when the loop starts**, in your own words: the changes are live on the page only until they keep them, and a refresh is fine - the changes stay.

**A live tweak** is one keyed CSS block, the key naming its ledger line (letters, digits, dash, underscore), sent on a quoted heredoc so the quotes in its CSS arrive as written:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" apply --session "<id>" --no-run <<'CSS'
/* annotate-key <key> */
<selector> { <property>: <value>; }
CSS
```

On the cold path add `--root "<cold root>"`. It writes the block to the session's mockup sheet, the open page fetches it, and the command prints what that page measured: an `APPLIED <page>` block with one line per rule. `FAILED <key> <selector> matched nothing`, or a count that does not fit what the user asked for, is a tweak that did not land: tell the user it is not done and try again with a better selector. `NO RECEIPT <key> <reason>` means no mockup page is open: the tweak is saved and shows when the page is back, so tell the user it was sent but not confirmed, with the reason, and give no numbers. `UNMEASURED <key>` means the page measured no rule of the block, as with a block for another window size: when that is what was asked, say so and name its pin with `--done`; otherwise fix the block.

**The ledger discipline (never conversation memory):**
- **Tweak** -> append one line to record.md `## Polish Ledger`: its key, the target selector and the exact CSS, then send it as above. One key per ledger line.
- **User keeps it** -> write it into mockup.html (one write per settled change - the file never churns through failed attempts), then drop its key with `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" apply --session "<id>" --no-run --drop <key> < /dev/null`, then `announce` (the reload rules above), and delete the ledger line
- **User discards it** -> drop its key the same way, delete the line, nothing written
- **A change that is not CSS** (markup, text, a new element) -> written into mockup.html and announced; it never goes in the ledger. When it answers a sent pin, decide the version before the announce as **Bake at round write** says
- **Recovery in a new session** -> the new session's sheet starts empty, so send every line still in the ledger again, from the record

**Acceptance is explicit** - "that's it", "done", "ship it". Typed criticism loops another adjustment. On acceptance: first stop the pin watch (TaskStop on its Monitor, or on the background `--once` command where that is what runs), then strip the sheet - run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" strip --file "<mockup folder>/mockup.html"` on mockup.html and on every `rounds/*.html` (it removes the whole `<script id="ca-overlay">` element and the `<script id="craft-bar">` one and prints `STRIPPED <n>`; 0 is success). Take `hidden` off the accepted option and put it on any others still in the file, because without the bar only the one without it shows. A reset block that lacks `[hidden]{display:none !important}` gets it now, or a styled option shows anyway. Then write any remaining settled state into mockup.html, run `announce` so the open tab reloads clean (no clear is ever sent to the tab by hand), and post the tombstone with `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" clear --session "<id>"` (on the cold path add `--root "<cold root>"`), which also empties the mockup sheet so the next mockup starts clean. A converged mockup.html never ships with chrome in it, and the solidify scan below must read design values only. Confirm the ledger is empty, record the verbatim acceptance in `## Reactions`, and proceed immediately to the solidify beat - it fires BEFORE the destination choice, always.

### The solidify beat (one AskUserQuestion)

Re-derive the payload from the FINAL accepted page - never from memory of the rounds: scan mockup.html's design values against tokens.yaml (new values, overridden values) and collect any locks crossed en route that the finalist still breaks. Update `## New Values` to match. (On "Solidify" against an EXISTING tokens.yaml, write the accepted values with targeted Edits on the specific keys - never a whole-file Write; the write-permission hook denies Write on an existing tokens.yaml so unnamed keys and provenance comments survive.) Include only the questions with pending payload, in ONE AskUserQuestion:

```
question (if new/changed values): "This mockup introduced [values] - solidify to tokens.yaml?"
header: "Solidify"
options:
  - label: "Solidify"
    description: "Written now with provenance: '# Locked: [date] - from mockup [slug]'"
  - label: "Keep mockup-local"
    description: "tokens.yaml untouched; a story built from this will surface these as known drift"

question (if a crossed lock is unsettled): "The accepted mockup crosses the [X] lock - settle it?"
header: "Lock"
options:
  - label: "Update the lock"
    description: "Alter/remove [X] in locked.md to match - explicit yes, per the inline lock-edit rules"
  - label: "Conform the mockup"
    description: "Rework the finalist to respect the lock as written, then re-accept"
```

**When tokens.yaml does not exist (the cold path):** every design value in the accepted page is new by definition - the solidify question still fires. On "Solidify", CREATE `.craft/design/tokens.yaml` containing ONLY the accepted values, each placed under the template's section and key path (`colors.*`, `spacing.scale.N`, `radius.*`, `typography.*`, ... - the schema in `templates/craft/design/tokens.yaml`; a net-new value goes under its proper section with a new key, never flat at top level), each carrying the same provenance comment. "Keep mockup-local" leaves NO file. These key paths are the contract a later `/craft:init` merges into - the keys ARE the contract, the comments are decoration.

Lock edits follow the tweak flow's inline lock-edit rules (skills/adhoc/references/tweak.md): explicit yes only, edited in place in locked.md's existing format, at most ONE lock write per mockup, and no third door - a mockup never closes in a lock-breaking state. Write the outcome to `solidify_outcome` (a decline is recorded there too - values stay mockup-local, no silent drift). No payload -> skip the beat entirely, nothing asked.

Set `status: converged`.

## Step 6: Choose Destination (the flow's last act)

The third AskUserQuestion:

```
question: "The mockup is converged and saved. Where does it go?"
header: "Destination"
options:
  - label: "Tweak it in now"
    description: "Hand to craft:adhoc - direction is pre-settled, this is a port"
  - label: "Make it a story"
    description: "story-new's craft designs source pre-fills the story from this record"
  - label: "Park it"
    description: "A notebook todo holds the pointer; pick it up whenever"
```

When `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/session-story.sh" --for-mockup "<record.md>"`, run after the record is converged, prints a story file, the card adds a fourth option as its first, because a mockup made in the middle of a story is almost always for that story. Say any "note:" line it prints to the user. [story title] is the title in that story's header:

```
  - label: "Use it in [story title]"
    description: "The story takes this look - any chunks still to build carry it over"
```

For Tweak and Park the fork records the graduation: it writes both backlinks - record.md `graduated_to:` + the destination artifact's `mockup:` field - and updates `status` (`graduated-tweak` / `parked`). For Story it writes no link or status, because no story exists yet; story-from-mockup.md marks the record once it has written the story file. Then the fork ends, and the destination flow (adhoc, story-new, notebook) runs as its own thread:

- **Tweak:** the handoff brief states "direction pre-settled, converged mockup at [path]" so adhoc's classification doesn't re-open exploration. When the record carries an `origin`, the brief ALSO forwards it ("grew from [origin]") so the ported tweak can stamp its `grew_from` - the read side that keeps lineage alive on the tweak ramp. When `## Materials` is non-empty, the brief forwards the materials spec too: the direction uses real material the port must acquire through the project's idiom, never by porting the inlined base64.
- **Into that story:** the one destination that does not hand off to a thread of its own. Read `${CLAUDE_PLUGIN_ROOT}/commands/references/mockup-into-story.md` inline with the Read tool (never via the Skill tool) and follow it with this record and the story file that call printed. It writes the links in its own order, adds the look to the story, and then carries on from where the user was.
- **Story:** story-new's craft designs source (commands/references/story-from-mockup.md) does the pre-fill. The mockup's CSS is NORMATIVE there - ported, never reinterpreted. It also reads `## Materials` and forwards the material spec into the produced story.
- **Park:** capture a notebook todo naming the mockup path, its record and, when the record has one, its story, and saying how to get back: ask Claude to pick up the mockup, and it asks where it goes (Step 6 of the mockup flow). Pickup = todo done, then re-enter this destination choice against the parked record. Graduating a long-parked mockup first re-verifies the target surface still exists as mocked - structural drift is surfaced before porting.

**Cold path (project not onboarded):** all three destinations stay available. Say ONE ignorable line before the destination question resolves into action - "Heads-up: /craft:init hasn't run here, so this lands in the project's .craft/ and gets picked up by the harness once init wires it in" - plain prose, never an extra AskUserQuestion, said once. When invoking notebook-capture.sh or create-story.sh, pass the funnel's root explicitly as a command-scoped env var - `CRAFT_PROJECT_ROOT="<cold root>" ...` - so their root resolution never guesses. The Tweak destination needs the same anchoring by a different route: the handoff to adhoc is a skill session, not a single script call, and on the cold path no session-persistent `CRAFT_PROJECT_ROOT` exists for its later bash commands to fall back on. Include the resolved root in the handoff brief ("cold project, root: [<cold root>]") and instruct adhoc to prefix `CRAFT_PROJECT_ROOT="<cold root>"` on every bash command it runs for this invocation - otherwise its bare `${CRAFT_PROJECT_ROOT:-.}` expansions resolve to whatever directory it happens to run from. Each destination creates its own subdirectory on demand (`.craft/backlog/`, `.craft/notebook/`, `.craft/tweaks/`; the dashboard refresh may also add `.craft/graph/`) - still no `.global-state`, no `project.md`, no scaffold. A later `/craft:init` discovers these artifacts; it never deletes them.

No choice ("Choose destination" pending) leaves the record converged and the choice open - never nag. An explicit drop ("abandon it") sets `status: abandoned`, after the same watch stop, strip commands, announce, and tombstone as acceptance. A mockup left open by an earlier session has no watch, listener or session id in hand: for it, run only the strip commands on its mockup.html and rounds/*.html, then set the status - skip the watch stop, announce and tombstone. Abandoned mockups stay on disk; cleanup is manual.

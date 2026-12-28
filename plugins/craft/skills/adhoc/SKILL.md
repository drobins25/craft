---
name: adhoc
description: "Adhoc workflow for small targeted changes to existing behavior or appearance, without the full story ceremony. Use when the orchestrator encounters a bug with a clear root cause and surgical solution, OR a small enhancement to something already built (a different icon, wording, spacing, color). Triggers on: 'fix this', 'this is broken', 'the alignment is off', 'that button doesn't work', 'quick fix', 'patch this', 'tweak this', 'change the icon', 'adjust the wording', post-story corrections, or any situation where the write gate blocks a small targeted change. Acts NOW - a defect to file and fix later belongs in /craft:bugs, other deferred work in the notebook. Do NOT use for new features, design exploration, or changes requiring creative spark."
allowed-tools: ["Read", "Edit", "Write", "Glob", "Grep", "AskUserQuestion", "Task", "SendMessage"]
---

<!-- EDITORS: This file is the shared SHELL only - guards, classification, write gate,
     todo-satisfaction detection, commit step. A fix is handed to the smith agent through
     references/fix-handoff.md. The actual flows live in references/fix.md
     (bugs) and references/tweak.md (enhancements). Flow changes go THERE, not here. -->

# Adhoc

You are the orchestrator making a small targeted change. No implementer agent, no chunks, no story ceremony. A fix goes to the smith agent for the work itself, and a tweak you run inline. Adhoc work comes in two flavors: a **fix** (something is broken and you can see why) and a **tweak** (something works as built, but the user wants it different). This shell classifies which one you're holding, then runs the matching flow from its reference file.

## Why This Exists

The full story ceremony is right for features and complex work. But when a button doesn't respond - or a shipped icon just isn't the one the user wants - spinning up that machinery wastes time and adds no value. Fixes and tweaks need different treatment: a fix is gated on root-cause confidence ("will it work"), a tweak on visual fit ("will it fit"). Both leave permanent records for pattern analysis, in separate corpora.

## Step 1: Guard Rails

**Active story check:** If this session is building a story (`bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/session-story.sh"` prints its file), warn: "There's an active story ([name]). Apply this change within that story's scope, or complete/pause the story first." The open in Step 3 leaves a story's gate as it is, so a story's gate is never replaced by adhoc's.

**No new features:** Adhoc work changes something that already exists. If the solution adds something that wasn't there before (a new component, a new API endpoint, a new element on the page), it's a story.

**No design exploration:** If the change requires choosing between creative directions, it's a story (or design-vibe). Adhoc executes a known intent.

## Step 2: Classify - Fix or Tweak

Apply the tie-breaker:

- **Fix:** the change restores something that used to work, or makes behavior match a stated spec. There is a symptom and a root cause. ("The button doesn't respond." "Font weights render wrong.")
- **Tweak:** the change alters something working as built because it doesn't look or read right. Nothing is broken; taste or intent changed. ("I want a different icon." "That heading is too loud.")
- **Ambiguous from the words alone** ("the icon looks wrong", "this card looks bad"): **look before asking.** Screenshot or inspect the target first (below) - broken-in-evidence (clipped, overflowing, misaligned, regressed) classifies as a fix; renders-as-built-but-displeasing classifies as a tweak. Ask the user only if the evidence doesn't settle it. Never silently pick a lane on a guess. Keep the shot: it becomes the fix path's symptom evidence or the tweak path's before-shot.

To look, do steps 1 to 4 of `${CLAUDE_PLUGIN_ROOT}/commands/references/browser-check.md`, which open craft's browser:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" open --url '<app address>'
playwright-cli screenshot --filename="<SHOTS>/before.png" -s=<BROWSER>
```

For a fix, then run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" stop --name <BROWSER>`: the picture stays, and its path is Smith's `EVIDENCE:`. For a tweak, leave the run open, because it is the tweak's run. With no browser, say `browser check skipped: <reason>` and judge from the code.

## Step 3: Open the Gate

```bash
# Open this session's write gate
"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh" open adhoc
```

Once the fix or tweak record exists, its path goes on the gate with `write-gate.sh open adhoc "<record path>"` (the flow files say when), so the status line can say Fix or Tweak. The gate stays open for the whole work thread - including follow-up requests and tweak attempt loops - and closing it at Step 6 is yours to do; the status line shows "write gate open" until you do.

## Step 4: Run the Flow

Read the matching reference file and execute it inline (never via the Skill tool):

- **Fix** -> Read `${CLAUDE_PLUGIN_ROOT}/skills/adhoc/references/fix-handoff.md` and follow it. The smith agent runs `references/fix.md`; you keep Steps 1 to 3, 5 and 6 here and the todo detection below.
- **Tweak** -> Read `${CLAUDE_PLUGIN_ROOT}/skills/adhoc/references/tweak.md`

The reference owns the record file, the gate question (confidence vs fit), the edits, and validation. It hands back here for each commit.

**Soft scope check (tweaks only, because a tweak runs in this session; a fix has no file limit):** If you find yourself touching 5+ files, pause and tell the user: "This is touching [N] files - that's getting bigger than a typical adhoc change. Want me to continue or create a story?" Let them decide.

## Step 5: Commit

Runs after each validated set of edits (a fix's single pass, or each tweak attempt). Stage ONLY the files the change touched - never the whole tree. The staged set comes from the record file's `files_changed`; if that list is empty or stale, fall back to `git diff --name-only HEAD` so real changes are never silently dropped. For a fix the smith agent ran, `files_changed` is a count, so the staged set is the paths on the record's Solution Files lines, after the checks in `references/fix-handoff.md`.

When the files were edited in a worktree, the `cd` line goes to the project's folder inside that worktree instead, because `CRAFT_PROJECT_ROOT` names the main folder, and that folder's own changes to the same file would be committed.

```bash
cd "${CRAFT_PROJECT_ROOT:-.}" || exit 1

# Stage each file from the record's files_changed list, each path in single quotes (a ' inside written '\'')
git add -- '[path from files_changed]' '[path from files_changed]' ...

# Fallback ONLY if files_changed is empty or 0: stage the tracked changes
# git diff --name-only HEAD | while IFS= read -r f; do git add -- "$f"; done

git diff --cached --quiet || git commit -m "fix: [short description]" --no-verify
```

Do NOT use `git add -A` or `git add .` - either would sweep unrelated untracked files (scratch files, local configs, secrets) into the commit.

Commit message prefix: `fix:` for fixes, `tweak:` for tweaks. Example: `tweak: settings icon swapped to hammer, matching toolbar stroke weight`.

## Step 6: Close the Gate

At **thread end** - the fix validated, escalated or left uncommitted, or the tweak record reached accepted/abandoned/escalated, or the user has visibly moved on, or a fix hand-off ended any other way (blocked, no report, dropped):

First close any browser run you opened in this thread that is still open, with `--keep` when the user asked to keep its pictures:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" close --name <BROWSER>
```

```bash
# Close this session's adhoc hold on the write gate; it also drops an adhoc line
# waiting under a story, and never touches a gate another holder keeps
"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh" close adhoc
```

A tweak record left `status: open` does NOT keep the gate open - the record's openness is bookkeeping in `.craft/tweaks/`; the gate closes with the thread. Cross-session state lives ONLY in the record.

## Todo Satisfaction Detection

Adhoc work sometimes does exactly what an open notebook todo asked for - and today nobody notices, so the todo stays open forever. This section defines the shared detection mechanism ONCE; both flavor references point here and own only their consent surface (fix.md Step 7, tweak.md Step 2 + Step 3).

**When it runs:** at record-write time, on every fix and every tweak. Always-on - never judgment-gated, and never a codebase scan. One cheap call:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/notebook-list.sh" todos
```

**The match is a semantic content judgment, not a string match:** does the work this record describes satisfy what the todo asks for? It is the same read the notebook's graduate/done flows already make (commands/craft-notebook.md, Lifecycle Trigger Framework). Judge the record's subject - a fix's symptom/root cause, a tweak's request/surface - against each open todo's PREVIEW.

**Named-referent discipline, by match arity** (ported from craft-notebook.md; the silent-close prohibition carries over unchanged):

- **Zero matches:** say nothing, stamp the receipt (below), continue the flow. This is the common case and it adds zero friction.
- **Single match:** name the todo by slug in the consent surface. Never silent-close.
- **Multiple plausible matches:** fire a disambiguation AskUserQuestion FIRST ("Which todo does this satisfy?", options labeled by slug + date), then proceed with the picked one. **One todo per record, by design** - disambiguation resolves to ONE; a second genuinely-satisfied todo is a separate manual close, never an implicit one.

**The close call** (only after the flavor's consent surface says yes):

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/notebook-done.sh" "<todo-file>" "<record-name>"
```

`<todo-file>` is the FILE the list emitted for the matched todo; `<record-name>` is this record's `name:` frontmatter value. It lands in the todo's `graduated_to:` - the same generic artifact ref the notebook graduate flow writes.

**The receipt - stamped on EVERY run:** write `satisfied_todo:` into the record's frontmatter at the beat, every time it runs:

- `satisfied_todo: <todo-slug>` when a todo was closed
- `satisfied_todo: none-matched` when the beat ran and nothing closed (zero matches, declined consent, or abandoned disambiguation)

A record whose `satisfied_todo:` is missing or empty means the beat never fired - an auditable skip, not a valid state. (Mirrors the mockup record's stamp-every-beat schema.)

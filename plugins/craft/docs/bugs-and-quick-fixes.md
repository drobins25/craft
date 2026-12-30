# Bugs and quick fixes

[← Back to the README](https://github.com/drobins25/craft)

## Bugs

A bug record is something broken that you are not fixing right now, written so a session with none of today's context can reproduce it, fix it, and prove it fixed.

```
/craft:bugs                                      # bare: the open pile
/craft:bugs save button does nothing on Safari   # file one
```

Bare, it shows every open bug, newest first, with a marker on any that blocks someone's next step. With words, it files what you describe. If the conversation already holds a defect, a bare call files that one instead.

- **Four filers.** You: "log a bug", or a yes to craft's one ignorable offer when you defer something broken mid-story. An agent mid-run, which can't fix what it finds without disturbing the run. And `/craft:analyze`: QA and walkthrough findings file as bugs. A QA finding the analyzer couldn't verify is named in the report and not filed. Walkthrough taste notes queue for UX review instead. And `/craft:review`: after a review, each finding gets a proposed home and you answer in a word.
- **Never summoned.** Filing never pulls you out of what you were doing. The one question craft may ask is "What's broken?", and only when nothing in the conversation says. Then one line: filed, and where.
- **Seven required fields.** The symptom in your words as the first line, never the guessed cause. Then where it turned up, expected, actual (only what was observed), consequences (what you rank the pile by; there is no severity field), whether it blocks your next step and why, and numbered steps to reproduce from a named starting state. Craft refuses a record missing one; a field the filer can't know says "unknown" and why.
- **A Done when, if you can write it.** The check that proves it fixed, written now, before the cause is known. Optional.
- **Repeats hit, they don't refile.** The same bug seen again bumps the open record's count and logs where it recurred. A bug that keeps hitting is a pattern and usually outranks the queue. A closed bug that comes back files new.
- **Closing is one confirmation.** Say it's fixed, won't be fixed, or should close. Craft matches your words to one open bug, asks which if several fit, confirms once, and moves it to `closed/`. A reason you give becomes the verdict: "that's intended" and "can't make it happen again" are both kept outcomes. Craft never argues with a close and never reopens.
- **Judgment calls need a human eye.** A bug where the code was right but the model drew, chose, or phrased the wrong thing is never closed as fixed on an agent's word.

They live in `.craft/bugs/`, named `<date>-<slug>.md`, with `closed/` for the done ones. The folder is the truth for open versus closed, and bugs show on the `/craft:dashboard` graph. [`/craft:adhoc`](#adhoc) fixes something now; [`/craft:notebook`](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/notebook-and-decisions.md#notebook) holds ideas and todos.

### What it looks like

> "Place Order does nothing with one item in the cart - log a bug." *Mid-story. One line: filed, and where. The story carries on.*
> A week later, `/craft:bugs` - *the pile, newest first, the blocker marked.*
> "The checkout one is fixed." *Craft names it, you say yes, it moves to `closed/`.*

*What shipped in 2.8.0: [CHANGELOG](https://github.com/drobins25/craft/blob/main/CHANGELOG.md#280---2026-10-04).*

### QA that opens a browser and files the bugs

Point it at the thing you want tested:

```
/craft:analyze qa
```

Name the scope in your own words - a story, the current cycle, a few pages, the whole app - and craft confirms it before anything runs.

- **It drives a real browser.** Navigating, clicking, filling forms, watching the console - in your running app, not a code guess, and out of sight. No app running, or no browser to run it in? It reviews the code instead and says so. See [Claude Tries It Before You Do](https://github.com/drobins25/craft#-claude-tries-it-before-you-do).
- **Confirmed and likely findings file as bugs.** Each one lands in `/craft:bugs`, checked against the open pile first: a repeat adds a sighting to the bug you already have, not a duplicate.
- **What it couldn't verify stays out of the pile.** "Needs verification" findings are named in the report, not filed.

(Run `/craft:analyze` bare to choose between QA, UX, Creative, Style, Walkthrough, or all of them.)

From there the fix path is the one above: `/craft:bugs` shows the pile, `/craft:adhoc` fixes.

## Adhoc

Adhoc is a small change to something that already exists, made now, without the story ceremony.

```
/craft:adhoc the settings button does nothing on Safari
/craft:adhoc swap the settings icon for something more like a hammer
```

Craft sorts every request into one of two flavors and runs the matching path:

- **A fix.** Something is broken: a symptom and a root cause. Craft investigates, writes the root cause down, and before editing lists every claim the fix depends on, each backed by something it actually ran or read. A claim the evidence contradicts stops the edit and offers a story. A yes applies the fix and checks the symptom is gone, on the page where you can see it, not just in the build.
- **A tweak.** It works as built, you want it different. The gate is fit: craft looks at the element's neighbors, matches their visual family, and checks your tokens and locks before it edits. A real design question, several plausible directions and no clear fit, isn't edited. Craft says so and suggests a mockup first.
- **"The icon looks wrong" could be either.** Craft looks before it asks. Clipped or misaligned is a fix. Renders as built but displeasing is a tweak.
- **Only your reaction closes a tweak.** Each attempt ends with "How does it look?" Your answer is recorded word for word. "Not quite" is the brief for the next attempt. Passing tests never close one.
- **Everything leaves a record.** Fixes in `.craft/fixes/`, with the workflow lesson if you say there was one, read by `/craft:reflect`'s rule pass. Tweaks in `.craft/tweaks/`, counted toward the taste pass that spreads a loved look to other surfaces.
- **It closes todos, never silently.** If the change does what an open notebook todo asked, craft names the todo and asks before closing it.
- **It stays small.** Around five files, craft stops and asks whether to make it a story. Each validated fix and each tweak attempt is committed with only the files it touched, prefixed `fix:` or `tweak:`. Like a story's commit, only these skip git hooks (`--no-verify`).

Not for new features or for choosing between creative directions; adding something that wasn't there is a story. Mid-story, craft warns first. [`/craft:bugs`](#bugs) records something broken to fix later.

### What it looks like

> "The settings button does nothing on Safari." *Craft finds the root cause, backs every claim the fix rests on with something it ran or read, fixes it, and confirms the click works. One commit.*
>
> "Swap the settings icon for a hammer." *The first try is committed. You say "the stroke's too thin." The second try lands.*
>
> "That's it." *The record closes as accepted, with both reactions in your words.*

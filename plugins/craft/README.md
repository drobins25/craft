<div align="center">

# Craft

**Stop Vibing. Start Crafting.**

[![version](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdrobins25%2Fcraft%2Fmain%2Fplugins%2Fcraft%2F.claude-plugin%2Fplugin.json&query=%24.version&label=version&color=blue)](https://github.com/drobins25/craft/blob/main/CHANGELOG.md)
![license](https://img.shields.io/badge/license-MIT-green)
![status](https://img.shields.io/badge/status-actively%20developed-brightgreen)
![requires](https://img.shields.io/badge/requires-Claude%20Code%202.1%2B-orange)
[![Listed on ClaudePluginHub](https://www.claudepluginhub.com/badge/drobins25-craft-plugins-craft)](https://www.claudepluginhub.com/plugins/drobins25-craft-plugins-craft?ref=badge)

**[Install](#install)** · [Getting Started](#getting-started) · [Commands](#commands) · [How it works](#how-craft-work-flows) · [What's New](https://github.com/drobins25/craft/blob/main/CHANGELOG.md)

### Point at your running app. Watch it change.

Nothing touches your code until you like what you see.

<img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/annotate-circle-demo.webp" alt="Four pins on a hand-drawn homepage mockup, with annotate's round button in the bottom right corner. Each one zooms in as a comment is typed and sent to Claude, then pulls back as the page changes and the pin gets its check: the sketched sticky notes become taped paper, the Orders card catches a streak of light, evening falls into a starry indigo night, and the headline lights up as white neon." width="720">

<sub><code>/craft:annotate</code> on a real page, sped up. No file changes while you point.</sub>

</div>

| [`/craft:annotate`](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/annotate.md) | [`/craft:mockup`](#the-mockup-funnel) | [`/craft:dial`](#the-mockup-funnel) |
|---|---|---|
| Your app opens in your own browser with the comment sheet on. Each pin lands as a live change while you watch. | Every round of options arrives with the comment sheet aboard. Pin what you'd change, and the next round reloads in place. | Say you want to point, and the comment sheet joins the A, B, C, D panel. Each pin knows which letter was on screen. |

Craft is a Claude Code plugin that asks you the product questions and works out the technical ones. Features get planned, built, and tested, with your codebase read-only until you approve the work. Point at a live page to change it. The calls you make - decisions, design tokens, the tweaks you loved - carry into every build after.

Claude's Write and Edit tools stay gated until you open a channel: a planned story, an investigated fix, a live tweak, or an approved one-off. Shell commands aren't gated - the gate covers Claude's file tools, not the terminal.

### Install in about a minute

From your terminal:

```
claude plugin marketplace add drobins25/craft
claude plugin install craft@craft
```

Or inside Claude Code:

```
/plugin marketplace add drobins25/craft
/plugin install craft@craft
```

Then start a new Claude Code session and run `/craft` - [full install notes](#install).

## Key Features

Seven highlights from a much larger plugin - [all commands](#commands).

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-lock-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-lock-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Write Gate

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/gate-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/gate-wide.svg" width="100%" alt="Claude Code tries to edit package.json and craft answers: BLOCKED: No active story. Use Skill(craft:adhoc) or Skill(craft:craft-story-new)."></picture>

Your code stays read-only until you approve the work. Claude never edits behind your back.

> Only projects you've initialized with craft are gated. Craft's own files and anything outside the project are never blocked. A worktree that shares the project's `.craft` is part of the project.

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-check-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-check-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Every Question on One Artifact

**Making the calls is the fun part.**

Does the whole room light up on a jackpot? Do the coins pour out or count up? How big does the pot get? Craft puts your story's questions on one artifact, so you see the whole idea before you answer the first one. Take them in any order, change your mind, and send everything back in one paste.

<img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/artifact-1-page.png" width="400" alt="The top of an artifact named The jackpot: three questions. 3 questions need you: The big moment, The payout, and The size of the pot, all open."> <img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/artifact-2-pick.png" width="400" alt="Question 1 of 3, on a lilac card: When someone hits the jackpot, does the whole game room light up, or only their machine? The option Craft proposed, The whole room, is picked.">

- **See every call at once.** Three or more questions about a story land together, with Craft's pick marked on each.
- **Click what you love.** Want every pick? Go with all picks says yes to all of them.

<img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/artifact-3-spark.png" width="400" alt="A page asking: What stands in the middle of the casino? Three drawings sit side by side: The Prize Wheel, marked My pick, The Carousel Bar, and Win the Car, a pink convertible on a turntable. Below them is a button, None of these, let's mock it up. Under Or say it your way, someone typed: The carousel, with the pink car on top."> <img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/artifact-4-settings.png" width="400" alt="Question 3 of 3, on an aqua card, left blank: the jackpot keeps growing, or starts fresh every night. Below it, Settings is open: When do questions come on a page? Always, Three or more, or Never. Three or more is picked, and it says: One or two questions stay in chat. By the Copy all answers button: Copied, with 1 left open. Paste it in our chat.">

- **Say it your way.** Type your own idea and it goes into your story.
- **Pick when pages show up.** Open Settings under the last question. Always puts even one question on a page. Three or more keeps one or two in chat. Never keeps them all in chat. Craft remembers your choice in every project.
- **Sleep on the big ones.** Leave a question blank and it stays open. The story waits for you.
- **Big drafts work the same way.** Approve the sections you love and leave a note on the rest. Only the ones you noted change.

> Ask for a page any time with `/craft:artifact`. No artifacts in your Claude Code? The same page opens in your browser.

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-doc-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-doc-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Decision Memory

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/decisions-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/decisions-wide.svg" width="100%" alt="A craft decision card: Homepage hero is a WebGL field inspired by bioluminescent plankton. 50k GPU particles glow where the cursor moves; scroll lets them settle behind the headline. One lazy-loaded canvas; reduced motion gets a still frame."></picture>

Name rulings in `/craft:decisions` and list them on a story.

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-heart-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-heart-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Taste Engine

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/taste-lap-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/taste-lap-wide.svg" width="100%" alt="Craft says: That's 3 loved tweaks now - want a victory lap? You say yes. Craft lists the surfaces that could wear the riveted brass: the Balance and Bet plates, and the Big win! screen. You say both. Craft says: Start with the first one in /craft:mockup? Or 'trust you, go' and I'll march the whole family."></picture>

- **Your taste becomes the system.** Accept a mockup, or share a site you love, and craft turns everything you approved, down to how it moves, into design tokens. You never write or manage them.
- **Every build checks it first, automatically.** Each tweak and story reads your tokens before it changes a thing. A new value joins only when you say yes.
- **It grows on its own.** After about three loved tweaks, craft offers a victory lap: other screens that could wear the same look.

That's the taste engine - a style that grows with your product.

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-bug-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-bug-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> QA That Files Its Own Bugs

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/qa-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/qa-wide.svg" width="100%" alt="A craft bug record: The hero headline is hard to read where the particles glow brightest. Expected the headline to stay readable; where the particles cluster behind it, the white headline fades into the glow."></picture>

Run `/craft:analyze qa` - no setup; what it finds lands in `/craft:bugs`.

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-cursor-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-cursor-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Claude Tries It Before You Do

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/browser-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/browser-wide.svg" width="100%" alt="Two things at once. Your screen: you say 'Now the receipt page' and Craft is building it: receipt layout and order total done, print button in progress, email a copy still to come. Hidden browser, signed in, open on an Orders page at localhost:3000/orders: a cursor clicks Ship for Maya and her order shows Shipped, then clicks Ship for Ines and nothing happens. A line runs back to your screen, where Craft says: Found a bug in Orders. Ship does nothing for Ines."></picture>

**Stop being the first one to click it.**

- **It uses your real app.** Claude clicks the buttons, fills the forms and tells you what broke.
- **You never see it happen.** The browser is hidden, so nothing covers your work.
- **Sign in once.** After that, every session's checks start signed in.

Two worktrees running? Craft checks yours and leaves the other one alone.

Every step, sign-in to pictures: [plugins/craft/docs/browser-checks.md](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/browser-checks.md).

> Runs on [`playwright-cli`](https://www.npmjs.com/package/@playwright/cli). Craft offers to install it when a check needs it, or do it yourself: `npm install -g @playwright/cli@latest`

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-branch-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-branch-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Build Features in Parallel

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/worktree-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/worktree-wide.svg" width="100%" alt="One Craft at the top holds your cycles, stories, mockups and decisions, with a line running down to each of three folders. Folder my-app, on branch main: your changes, untouched. Folder my-app-worktrees/dark-mode, on branch dark-mode: you said &quot;Dark mode, in a worktree&quot;, and 3 of 4 steps are built. Folder my-app-worktrees/checkout, on branch checkout: you said &quot;Checkout, in a worktree&quot;, and 1 of 4 steps is built."></picture>

**Why wait your turn?**

- **Say "craft worktree."** Dark mode takes off in its own folder and branch, and your half-done work stays put.
- **Open a second session.** Start checkout while dark mode is still building.
- **Nothing crosses wires.** Each session knows its own worktree and its own write gate.

Works great with Claude Code Projects and threads.

> Works in any git project with a `.craft` folder.

**Craft steals your best ideas back.** You say "that's it!" after working through a tweak, and craft remembers. It waits, then brings that same taste back on a completely different feature - elevated. Keep going, and you'll catch yourself asking, "how did I do this?"

![Craft building its own repo page live - a terminal conversation on the left drives an adhoc tweak, while on the right the Craft Open Source interface assembles itself in response.](https://raw.githubusercontent.com/drobins25/craft/assets/craft-caught-in-the-act.gif)

*Craft building its own repo page, [live](https://darinbuilds.com).*

> [!TIP]
> **Don't want to read any of this?** You don't have to.
>
> Just say it to craft, in your own words:
>
> > *"How can the craft guide agent help me solve this?"*
>
> The read-only `guide` agent auto-triggers on questions like that and answers from craft's actual source, not vibes. No command to memorize - though `/craft:guide` is there if you want to reach it on purpose.

## What you can do, and when

**Ask for a slot machine. End up with a game room.**

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/when-first-hour-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/when-first-hour-wide.svg" width="100%" alt="First hour: you say Mock up a slot machine, pick B from three mockups, and Craft builds it. Go ahead, spin."></picture>

- **First hour: pick one and play it.** Choose from three live mockups, and Craft builds your pick.

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/when-week-two-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/when-week-two-wide.svg" width="100%" alt="Week two: you ask for a Craft cycle for adding more slot machines. Three slots and a wheel are in, and a claw is being built."></picture>

- **Week two: hand over a batch.** Plan a few features as one cycle. Craft builds them one by one while you keep working.

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/when-month-one-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/when-month-one-wide.svg" width="100%" alt="Month one: you ask for the coolest Craft notebook idea, Craft says your game room, you say Build it, and Craft says: Good morning. I built your game room overnight. What do you think?"></picture>

- **Month one: go for the big one.** Pick an idea from your notebook and plan the cycle with Craft. Then let that cycle build overnight.

The more you say, the more it feels like yours.

## Built with Craft

Craft has shipped real, public products across different domains - click through and see working software:

- **[darinbuilds.com](https://darinbuilds.com)** - an immersive single-page portfolio and marketing site (Next.js, GSAP scroll), built across 30+ craft cycles.
- **[throve.fit](https://throve.fit)** - a structured daily coaching app: week-view programming, curated workouts with real coach's notes, exercise alternatives, and completion tracking.
- **[hirecalling.jobs](https://hirecalling.jobs)** - client work: a hiring platform where every job application triggers a verified, live-tracked donation to a nonprofit. Job searching that gives back.
- **[wodspark.com](https://wodspark.com)** - where craft started: a free on-demand workout generator - pick a focus, equipment, and duration, and it builds a workout instantly.

Two of these are fitness apps, and they're genuinely different products - an instant generator versus a structured coaching tool. One is paid client work, shipped for someone else's business. That's the point: the same harness shipped range, not one idea four times.

## What makes Craft different

**Agents that argue from conviction, not a system prompt.** Craft's `conductor` knows harnesses; craft's `muse` knows products. Ask either one:

Craft's `conductor` is the AI-harness expert craft itself is built under. Ask it whether telling Claude "don't touch prod" actually protects you:

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/agent-conductor-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/agent-conductor-wide.svg" width="100%" alt="craft's conductor: You can, and it'll work about 95% of the time - which means it's guaranteed to fail on the exact run you can least afford it to. Instructions are guidance, not enforcement; a rule in your CLAUDE.md is a request the model can starve out under context pressure. If breaking this would actually hurt you, that's not a prompt - that's a hook. Exit code 2 blocks. A sentence just hopes."></picture>

That's not a system prompt. It's a crystallized practitioner, made with `/craft:become`.

And not just for code. Here's craft's `muse`, on the slot machine you'll meet in the Mockup Funnel below:

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/agent-muse-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/agent-muse-wide.svg" width="100%" alt="You ask: Would anyone tell a friend about our Brassworks slot machine? muse answered: Yes, but only the people who try it. The riveted brass frame, the pressure-gauge wilds and the odometer ticking up are a story you can tell in one breath. &quot;It's a slot machine built like a steam engine.&quot; Nobody will mention the page itself. They'll mention the moment two gauges link and the needle slams home. That's the screenshot worth sending."></picture>

Same machinery, different domain. Point `/craft:become` at the expertise you wish were in the room.

## The Mockup Funnel

Describe the purpose, not the pixels. `/craft:mockup` asks what the page is for and how it should feel, then answers with three live pages you choose from by eye.

> "Can we create a craft mockup of a slot machine page?"

**Three real directions, built around what you're after.** Pick `Let the muse drive` and craft's `muse` digs out the feeling under your ask, then writes three directions to deliver it.

For this slot machine, the `muse` named the feeling: "I'm holding my breath on the last reel, and what lands feels earned."

The `alchemist` builds all three as live pages in your browser, at real scale, in context. One may play it safe. At least one goes further than you asked.

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/mockup-abc-phone.png"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/mockup-abc-wide.png" width="100%" alt="One craft mockup round, three options side by side: A Lanternfall, B Brassworks (picked), C Poster Parade."></picture>

**Point at what's off.** Pin a note right on the page, "Thicker brass on this frame, with bigger rivets", and the fix lands while you watch.

<img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/mockup-circle-pin.png" width="100%" alt="A craft comment pin on the reel frame of the Brassworks option, with the note &quot;Thicker brass on this frame, with bigger rivets&quot; typed into the comment box above Cancel and Save.">

Hybrids are fair game: "B with C's cards."

A feeling counts too. "Close, but something's off" is a feeling, and craft riffs the fuzzy reaction into a sharp direction with you before anything is rebuilt.

**Your pick becomes the spec.** "B is the one." Accept it and its values land in your design tokens, so every story built after it is held to what you approved in the browser.

Or tweak it in now, grow it into a story with its CSS ported as-is, or park it for later.

Smaller calls get smaller doors.

`/craft:adhoc` makes a two-minute tweak in place ("gradient glow on the Start button, maybe?").

`/craft:dial` drops A, B, C, D into your running app until one stops bugging you, with nothing written to source.

You stop describing what you want and point at it.

## Annotate

And when the page is already in front of you, you don't describe anything. You point.

> `/craft:annotate`

Craft opens your page in your own browser, at an address it gives you, with a comment sheet on it. Safari, Chrome or any other browser works.

**1. Turn on Comment.**

<img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/annotate-circle-1-comment.png" width="100%" alt="The Craft Annotate window open beside its round button on a live page, with a cursor on the Comment switch, turned on.">

**2. Click the thing and say what you want.** Your note is kept word for word.

<img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/annotate-circle-2-pin.png" width="100%" alt="A pin on the Paytable button with the note &quot;Make Paytable a riveted brass plate, like the controls&quot; typed into the comment box.">

**3. Press Send to Claude.**

<img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/annotate-circle-3-send.png" width="100%" alt="A cursor clicking Send to Claude beside the round button; both show a count of 1.">

**4. The change lands on the page while you watch.** Nothing in your project is written.

<img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/annotate-circle-4-before-after.png" width="100%" alt="Before and after: the plain Paytable button becomes a dark plate with a brass border and two rivets, and its pin has a check.">

What makes it more than a comment box:

- **Try ideas with nothing at stake.** Every pin is live on the page, and nothing in your code changes until you say so.
- **It tells you what actually happened.** Craft measures the page after each pin and tells you what it now shows. When a later pin covers an earlier one, it says so: "This replaced two earlier changes."
- **The run goes to code once, cleaned up.** When you're happy, the final look lands as one tweak or story. Layers you overrode are dropped, and text you added with CSS becomes real markup.
- **One habit everywhere.** The same comment sheet rides inside every mockup round and the dial panel.
- **Nothing gets lost.** A run cut short is offered back next time.
- **Outside pages are untrusted.** On a page that isn't local, craft treats pins as page content, says so once, and asks before anything beyond a visual change.

The step-by-step guide is [plugins/craft/docs/annotate.md](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/annotate.md).

<a id="the-notebook"></a>

## The Notebook: project memory across sessions

The best idea often shows up mid-story, while you're working on something else. The notebook keeps it without breaking your flow.

**1. Say it in passing.** Mid-story, say "create a notebook todo" (or idea, or note) and keep going.

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/notebook-capture-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/notebook-capture-wide.svg" width="100%" alt="You say: Create a notebook todo: add the slot page's spin animation to the home screen. Craft says: Captured todo."></picture>

It's filed with what you were working on, so it comes back already knowing where it came from.

**2. Facts come back when they matter.** Notes are the things you'd otherwise re-explain. Create one once, and craft keeps it in view every session and brings it up when the work it's about comes around.

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/notebook-notes-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/notebook-notes-wide.svg" width="100%" alt="You say: Create a notebook note: post in #deploys on Slack before testing a feature branch. Craft says: Noted. Next session, when you start testing a feature branch, craft says: Before we start: your notebook note says to post in #deploys on Slack first."></picture>

**3. Todos close themselves.** When a tweak or fix does what a todo asked, accepting the work closes the todo too.

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/notebook-close-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/notebook-close-wide.svg" width="100%" alt="Craft says: The home screen now spins in with the slot page's animation. How does it look? Accepting also closes todo add-the-slot-pages-spin-animation-to-the-home-screen. You say: Love it."></picture>

What else it does:

- **More than memory.** Claude's memory keeps facts. The notebook keeps the work moving: ideas turn into stories, todos close when the work is done, and every entry is dated.
- **Three kinds of entry.** Ideas that may grow into stories, todos that need doing, and notes worth recalling.
- **Temporal by design.** Every entry is dated, so craft knows what was true when, and reads an old note as "as of" its date instead of as gospel.
- **Ideas graduate.** An idea or todo becomes a story on your word, and the entry remembers where it went.
- **Bugs have their own home.** A defect goes to `/craft:bugs`, with how to reproduce it and when it's done.
- **Craft adds some itself.** After a few tweaks you loved, it files todos for other surfaces that could share that taste.

Capture syntax, lifecycle, and where files live: [Notebook](#notebook), below.

## Dashboard

![Craft's dashboard rendering a real project as a living galaxy - records cluster into colored regions with glowing heat behind them, finished work cooled to quiet grey, observation cards quoting the project's own history with arrows into the sky, the whole thing swirling into place and settling still.](https://raw.githubusercontent.com/drobins25/craft/assets/craft-galaxy.gif)

**Not a demo - this ships with the plugin.** Run `/craft:dashboard` and it's your own project in here: every story, fix, riff, and idea you've worked through, linked and alive. Your second brain, filling itself in while you build.

## Why we built it this way

Most agent frameworks treat the model as fixed and harden the harness around it: prompt scaffolding, retry logic, validation chains, every guardrail imaginable. Craft makes the opposite bet. Claude keeps getting smarter; we build around the capability curve instead of fighting it. The harness checkpoints for safety, not for control.

Craft is built with craft. This plugin and the projects shipped with it went through the same cycles, the same locked decisions, the same checkpoints you'll use. Craft does docs the way craft does code.

*The longer story - four months of craft building craft - is in ["I built Craft for myself. Now it's running me"](https://darinbuilds.com/writing/i-built-craft).*

**Creativity as default. Smart execution follows.**

## How Craft compares

Most tools in this space are a different shape than Craft. Here's the lay of the land:

| Tool | What it is | Reach for it when |
|------|-----------|-------------------|
| CrewAI, LangGraph, claude-flow | SDKs - you write the code that assembles agents and wires up orchestration | You want to build an agent system from parts |
| OpenHands, Aider | Standalone agents that bring their own runtime to drive your repo | You want an agent that owns the terminal |
| Cursor | An AI-native editor | You want AI woven into where you type |
| Agent OS | A tool-agnostic spec layer you drop into any assistant | You want portable specs across tools |
| **Craft** | **A plugin inside Claude Code that paves the workflow and gates the writes - changes land only through channels you open** | **You want agent speed without handing over custody of your codebase** |

Craft doesn't compete with LangGraph at the SDK layer - it adds creative ideation, locked decisions, checkpointed execution, and crystallized expert agents on top of the Claude Code session you already have.

**Closer to home:** the comparison people actually ask about is other Claude Code workflow plugins - Superpowers, or spec-driven tools like Kiro. The honest answer: the planning discipline overlaps. Plan first, implement against the plan, review after - several tools deliver that loop, and it's good discipline wherever you get it.

What the others don't have is the part that compounds across sessions:

- **A workshop for your own expert agents** (`/craft:become`) - minds that argue from scar tissue, not a system prompt.
- **A mockup funnel whose accepted designs solidify into enforced tokens** - the taste you approved, enforced from then on.
- **A notebook that records what you loved** - votes for what "good" means in your project.

And a harness that doesn't just work with you, it pries at you - pulling the creativity out of your head and onto the page. Every time that works, it pries further: what you loved last session is where the next one starts. A bare Claude session can do any one of these things once, then forgets the moment it ends. Craft keeps the record and enforces it - which is why week four feels nothing like day one. None of it is frontend-only: the same loop ships legacy C# as comfortably as greenfield Next.js.

## How Craft fits with what you already use

Craft is a Claude Code plugin - it runs inside `claude` CLI sessions and adds opinionated workflow on top. What that means in practice:

- **Your editor stays.** Cursor, VS Code, JetBrains, a bare terminal - whatever you write code in is untouched. Craft doesn't replace it.
- **Other Claude Code plugins coexist.** Craft layers on; it doesn't take over the session.
- **Your existing prompts still work.** Craft replaces the ad-hoc planning and validation prompts you've been hand-rolling - but only if you adopt the full loop.
- **No Claude Code, no Craft.** It's a layer on Claude Code, not a standalone tool. If you're not using Claude Code, this isn't for you.

## Core Principles

1. **Quality is Pristine by Default** - Stripe, Linear, Vercel level. Not "good enough."
2. **Nothing Happens Without Approval** - Claude advises, you decide.
3. **Claude Always Offers Suggestions with Reasoning** - Not just options, recommendations.
4. **Perfection Gets Locked** - Approved patterns become enforced standards.
5. **Quality Only Evolves Upward** - Can add requirements, never remove.
6. **Claude Self-Critiques Before Complete** - Compares against your standards.
7. **The Harness Evolves** - Gets smarter with every cycle.

## Install

> Requires Claude Code 2.1 or later. Tested on macOS and Linux; on Windows, WSL is recommended (native + Git Bash should work but is untested).
>
> The progress band above the prompt and its `/craft-progress` toggle need Claude Code 2.1.287 or later (the ready row's button needs 2.1.295); everything else in craft works on 2.1.
>
> The progress band never runs a command for you: when you press start on a ready story in its chooser, it puts `/craft:story-implement` for that story in your prompt box, and you press Enter to run it. Its `/craft-progress` command shows or hides the band.

Two commands from your terminal, then launch Claude Code - about a minute, start to finish.

```
claude plugin marketplace add drobins25/craft
claude plugin install craft@craft
```

The first command registers the **craft** marketplace by cloning this repo to `~/.claude/plugins/marketplaces/craft/`. The second installs the plugin from it.

Then start Claude Code - the plugin loads on launch. (Already in a session? Run `/reload-plugins` instead.)

Verify it worked:

```
/craft
```

You should see the Craft entry-point prompt. If you don't, run `/plugin` and check that the **craft** marketplace (drobins25/craft) is listed with the plugin installed.

One thing to expect once craft is enabled: Claude starts hinting when a craft feature fits the moment - most visibly at session start, when a story or cycle completes, and when you make small tweaks and fixes. Say "don't let me forget..." mid-session and the orchestrator offers to drop it in your notebook - one ignorable line, never a popup. You don't need to memorize the command table below; the harness surfaces the right door.

### Updating craft

Craft keeps itself current. Once a day, shortly after a session starts, it runs in the background the same command you could run yourself:

```
claude plugin update craft@craft
```

The new version loads in your next session. The first time this runs you see a one-line notice; after that it is silent unless a new version landed. Nothing about you or your project is sent anywhere: the only network call is a `git fetch` of this repository, and the only files touched are craft's own under `~/.claude/plugins/`.

To turn self-update off, use any one of these:

- `CRAFT_AUTO_UPDATE=0` in your environment
- a marker file at `~/.claude/plugins/data/craft-craft/no-auto-update`, for launches that do not load your shell profile
- Claude Code's own `DISABLE_AUTOUPDATER` or `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`

With it off, run the command above to update by hand.

**Test and debugging variables.** Craft's tests use these. All are unset by default and stay on your machine.

- `CRAFT_ANNOTATE_BOUNDARY_DIR` - moves annotate's marker files
- `CRAFT_ANNOTATE_GATE_LOG` - logs each annotate check, with the start of your prompt, to a file you name
- `CRAFT_BROWSER_HOME` - moves craft's browser folder (`~/.cache/craft/browser`): the saved profile, sign-ins and the records of open browsers
- `CRAFT_SELF_UPDATE_INTERVAL` - seconds between update checks
- `CRAFT_SELF_UPDATE_SYNC` - runs self-update in the foreground

### One setting worth knowing about

In `/craft:mockup`, craft brings the alchemist back after each of your reactions. Claude Code keeps a subagent's context cached for 5 minutes, so if you take longer than that to react, the alchemist's whole context is sent again. If you often sit with a mockup that long, you can stretch the cache to an hour in `~/.claude/settings.json` (Claude Code 2.1.242+):

```json
{ "subagentPromptCacheTtl": "1h" }
```

It's a tradeoff, not a free win. An hour-long cache costs more to write than a 5-minute one, so if you rarely pause for more than five minutes, the default is usually cheaper.

## Getting Started

### New project or existing?

Both paths start with `/craft:init` - and it's much more than scaffolding. Where you're starting decides what it does:

**Empty folder, brand-new project.** This is by far the funnest route in craft. Full setup walks you through:

- **Your intent, in your words.** Two short questions about what you're building, then craft's muse distills them into the project's Emotional Core - the job, the killer moment, the share trigger. Every cycle you plan later reads it.
- **Design pulled from inspiration.** Name the sites you admire and craft opens each one in a hidden browser (or, without `playwright-cli`, fetches the page) and extracts what you point at - colors from one site, typography from another, spacing from a third - then assembles them into one design language with a name ("Linear's restraint meets Stripe's confidence"). Can't name one? Craft suggests live, verified reference sites from what you told it about your project - deliberately different directions, starting points to react against. You riff in plain words - "more warmth," "less corporate" - until it feels right. Lock it, and those tokens are enforced from then on.

It ends with a real first move, not a blank prompt: **mock up a screen**, **describe a feature**, or take it from here. On a blank canvas craft recommends the mockup - three live options in your browser before a line of code, and the one that clicks becomes your first story.

**Existing project.** `/craft:init` scans your code instead of asking about it: project type, stack, conventions, and the visual patterns already in your files. A mature codebase gets its consistent patterns extracted and locked; an early one isn't guessed at - craft defers tokens and learns your visual language from what you build next. Then start small - ask Claude:

> "Can we redesign this section of my page using a craft mockup?"

or ship one targeted fix through `/craft:adhoc`. You'll see the whole loop without restructuring anything.

*Curious how `/craft` decides what to invoke? See the [decision tree](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/decision-tree.md).*

### Capture an idea

```
/craft:story-new
```

This captures a focused unit of work - we call it a [**story**](#story) - and lands it in the backlog until you're ready to work on it. A story owns one outcome end-to-end: spark, design decisions, implementation plan, validation.

### Plan and start a batch

```
/craft:cycle-design    # design a batch of work and its stories
/craft:cycle-start     # activate the batch for implementation
```

A [**cycle**](#cycle) is a batch of related stories you ship together. Design it first (which stories, in what order), then activate it.

**Planning-sourced cycles.** If `.craft/planning/` holds concept or initiative docs, `cycle-design` detects them. Name one in conversation before you invoke, and craft confirms it, records the source on the cycle, and draws each story's spark from the planning content. Cycles without a planning source work as before.

**Planning alignment (`/craft:planning`).** A concept's strategic sub-decisions get settled before it becomes stories, one at a time, in conversation. Each lands in one of three places:

- **Locked** only after craft asks "Want me to lock this as: [its read]?" and you say yes.
- **Deferred** to `pending_decisions` in the concept's frontmatter, back next session.
- **Blocked** into `## Open questions` with the owner named. It never nags you.

A coverage gate at story creation stops if any decision closed without landing in one of the three. Planning stays strategic: implementation detail waits for story-new and plan-chunks.

### Work straight from Jira, Linear, or whatever your team uses

```
grab ticket ABC-123 from Linear
```

Point craft at a ticket in Jira, Linear, or whatever tool your team uses, and it plans from the whole thread, reading the ticket and every comment. Add a Go comment and craft takes the work from there, inside the limits the Go sets:

```
## Go - build (Sam, March 3, 2027)
Scope: the settings page only
Workflow prompts: answer them yourself.
Questions and decisions: comments on this issue
```

- **The header sets how far craft goes:** `plan`, `build`, `build and open the PR`, or `hold`. Craft opens by naming whose Go it's following and when.
- **`Scope` keeps it on target.** Craft works inside it.
- **`Workflow prompts` decides who answers craft's routine questions:** craft itself (`answer them yourself`) or you (`bring them to me`). Real product decisions always come to a person.
- **`Questions and decisions` turns the ticket into the conversation.** With `comments on this issue`, craft posts each product decision to the ticket as a comment and keeps building: if it can wait, craft goes with its proposed option and picks up your team's answer at the next story or the next time you hand it the ticket; if it can't, craft pauses for an answer. You can always answer right in your session too.
- **Pushing stays yours.** Craft never pushes or opens a PR on its own, and anything shared or destructive still waits for your yes.
- **No Go, no handoff.** Without one, craft plans from the ticket and asks you every prompt, like any other cycle.

### Implement

```
/craft:story-implement
```

This builds the story in the background while you keep working. Craft flows through four beats: a creative pass to flesh the idea out, [**chunk**](#chunk) planning (each chunk is an implementable unit, closed with a snapshot of what it changed), building the chunks, and a final check of the whole story. The builder settles what the story and the code settle, and you're asked only when something needs your call. When the story is done, Craft tells you what you can do now and offers one next step.

## Commands

You rarely type these. Craft routes plain English to the right one - this table is for when you want to be explicit.

*How `/craft` chooses what to invoke is mapped in [plugins/craft/docs/decision-tree.md](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/decision-tree.md).*

| Command | Purpose |
|---------|---------|
| `/craft` | Main entry point - start here |
| `/craft:status` | Terminal snapshot of progress - cycles, stories, backlog |
| `/craft:dashboard` | Opens the project graph page in your browser - cycles, stories, and every record, all connected |
| `/craft:notebook` | Low-ceremony capture for ideas, todos, and notes (durable project facts). Graduate / mark done conversationally - no subcommands needed for lifecycle. |
| `/craft:decisions` | The Shelf - what's waiting on you, what's ruled and ready, what a story is building, and what's done. Rule on a card, reopen or retire one, or move one to another topic. |
| `/craft:bugs` | File a bug without fixing it - one door for a person mid-conversation or an agent mid-run. Opens with the open pile; closing a bug is a word and one confirmation. See [Bugs](#bugs). |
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
| `/craft:adhoc` | Adhoc fix or tweak without story ceremony. Bugs record to `.craft/fixes/`, tweaks to `.craft/tweaks/`. See [Adhoc](#adhoc). |
| `/craft:artifact` | Puts three or more questions, or a long draft, on one page. Click your answers, add notes, press Copy all answers and paste once |
| `/craft:mockup` | Live HTML mockup funnel - 3 options, converge by reacting, graduate to tweak/story/todo |
| `/craft:studio` | See your project's looks live in a room made of its own design, and let the muse in for a page you've never seen. Paste a changed color back and Claude asks before saving it to your tokens |
| `/craft:dial` | Live value calibration in the running app - 2-4 lettered candidates injected on the real page, chosen by eye, nothing written to source |
| `/craft:annotate` | Point at anything on a live tab - each pin you send lands as a live change on the page, the run is kept as a record, and it leaves as a tweak, story or todo. See [Annotate](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/annotate.md). |
| `/craft:init` | One-time project setup. Starts a git repository if the folder has no `.git` of its own, since craft commits each finished story |

## Notebook

The notebook is the upstream of craft's compounding system: thoughts that aren't story-shaped yet, caught before they get lost or forced into stories too early. You never type a lifecycle command. You say what you want:

> **You:** "Turn the compounding kb idea into a story."
>
> **Claude:** "Graduate 'compounding kb idea' to a story? I'll run /craft:craft-story-new with it as the spark."
>
> **You:** "Yes."

> **You:** "I took care of the verifier todo."
>
> **Claude:** "Mark 'rename verifier error wording' as done?"

Capture is one line, typed or spoken:

```
/craft:notebook idea "compounding kb for decisions #architecture"
/craft:notebook todo "rename verifier error wording"
/craft:notebook note "project deploys on Vercel"
/craft:notebook                              # bare: list view
```

After your text, one question, "Anything to add for future-you, or skip?", and one Enter dismisses it. A `#tag` anywhere in the text moves into frontmatter and shows in the list.

- **Idea.** Half-formed, wants to mature into a story or get pruned. Graduated ideas stay in place with `graduated_to` pointing at the story.
- **Todo.** A concrete action. Done ones move to `todos/done/`. Graduating a todo to a story also closes it, and the one yes covers both.
- **Note.** A durable project fact, "project deploys on Vercel", kept for recall, not action. Notes never graduate and are never done. Each carries a facet (infrastructure, tooling, ownership, process, convention, gotcha) that decides when it resurfaces.
- **Done always confirms first,** because the file moves out of view. Passing mentions never mark anything done.
- **Craft offers, you decide.** On "later", "don't let me forget" or "side note", one ignorable line: "Worth dropping in /craft:notebook? I'd tag it #verifier #cycle-9. Otherwise I'll continue." Yes captures silently with the conversation as context.
- **Notes come back as "as of".** Every session loads a one-line index of your notes, and craft reads the full note when the work matches. A recalled note is true as of its date: verify before acting.

Entries link. `graduated_to` can point at a story, fix, tweak or dial, and a `source` written as `[[slug]]` points back at the record that spawned the entry. `/craft:dashboard` resolves them into one graph.

## Decisions

Already decided what a feature should do, but Claude Code keeps asking again?

- **The Shelf keeps the ruling.** `/craft:decisions` holds every decision by where it stands: pending with you, ruled and unclaimed, claimed by a story, or done.
- **A story carries only the decisions you name for it.** Its planner reads them first, so the plan starts from what you already ruled - even one from three sessions ago.
- **Locked decisions always ask.** Waiving one takes your yes, every time - a planning check, not a write-blocking hook.

```
/craft:decisions              # bare → the Shelf
/craft:decisions homescreen   # one topic's decisions
```

### The Shelf

Every decision, grouped by topic, each marked by where it stands:

- `?` **pending** - waiting on you.
- `○` **unclaimed** - ruled, ready for a story to pick up.
- `●` **claimed** - a story is building it.
- `✓` **done** - a story shipped it.

Name a decision and you get its card: the question, the options, and what it would become. Answer with one letter - approve, keep pending, or decline - or just say what to change and the card is redrawn. Declined decisions go to the archive with your words and are never proposed again.

Say "save this as a decision" mid-conversation and craft draws a fresh card. Once that card is ruled or put away, the desk closes. A "go with that" later on is just conversation.

### How decisions reach a story

A story carries only the decisions you name for it. Say "put the blue hero decision on this story" and it's written in. Claude never attaches one because it looked relevant. A decision you didn't name is history for that story, not law.

When the story is planned, the planner reads its decisions first and treats them as the frame the story fills in. The alignment check gets them too, so it won't ask you something a ruling already answered.

### Changing your mind

Name a ruled decision and say what changed. Craft shows exactly what would change before it writes anything. You can also retire a decision to the archive, or move decisions to another topic in plain words ("move the guides ones to wright").

Once a shipped story has built a decision, it's frozen. The record is the history of why the code looks the way it does. Change your mind and craft drafts a new decision with your changes instead of rewriting the old one.

### The finish line

When a story ships, every decision it carries turns `✓` on the Shelf. The Shelf stays a live picture of what you've ruled and what's real.

### What it looks like

> "Save that as a decision - the homescreen hero is blue."
> *The card is drawn. You type `a`. It's on the Shelf, ruled.*
> "Start a homescreen story with the blue hero decision on it."
> *The story is born knowing the hero is blue. When it ships, the decision turns ✓.*

*What shipped in 2.7.0: [CHANGELOG](https://github.com/drobins25/craft/blob/main/CHANGELOG.md#270---2026-10-03).*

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

They live in `.craft/bugs/`, named `<date>-<slug>.md`, with `closed/` for the done ones. The folder is the truth for open versus closed, and bugs show on the `/craft:dashboard` graph. [`/craft:adhoc`](#adhoc) fixes something now; [`/craft:notebook`](#notebook) holds ideas and todos.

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

- **It drives a real browser.** Navigating, clicking, filling forms, watching the console - in your running app, not a code guess, and out of sight. No app running, or no browser to run it in? It reviews the code instead and says so. See [Claude Tries It Before You Do](#-claude-tries-it-before-you-do).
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

## How craft work flows

> A kitchen has prep, line, and pass - three stations, same kitchen, different work as the dish comes together.

### Creative Phase
*The prep station.*

Story creation, design, planning, and locking decisions. Write access restricted to `.craft/` (no source-code edits) - the harness is in creative [**mode**](#mode). Active skills: content-spark, creative-spark, design-vibe, lock-decision, plan-chunks.

### Implement Phase
*The line.*

Autonomous execution against a ready story. The implementer builds each chunk; at the end the whole story is checked, and what fails is fixed there. Full write access, gated by the active story.

### Analysis Phase
*Tasting after service.*

Post-cycle review triggered by `/craft:analyze`. Five analyzer agents (QA, UX, Creative, Style, Walkthrough) scan what shipped to surface bugs, friction, missed opportunities, and design drift. QA findings and the walkthrough's `blocks-ship` and `looks-wrong` findings file as [bug records](#bugs); `feels-off` and `nitpick` findings queue for UX review.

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

## Hooks

Craft uses 7 hook events to manage state, enforce permissions, and track progress:

- **SessionStart** - Load context, set status line
- **SubagentStart** - When Wright starts, give its local memory folder (`.claude/agent-memory-local/craft-wright/`) its own ignore file, so git never commits Wright's notes
- **PreToolUse** - Gate writes by the session's own write gate (`.craft/.gate/<session id>`; `.craft/`, `.claude/` and `dev_mode` pass), keep craft's planning references, like "Chunk 3" or `cycle.yaml`, out of your code comments wherever craft is installed (in a craft project, say "turn off the citation guard" to turn it off), run the push gate on Bash, keep the walkthrough to craft's browser and its pictures, and hold tool calls outside a short allowlist while an annotate session is on a page outside the project
- **PostToolUseFailure** - While a story is being built, log each tool failure, with its full error text, to the cycle's `.craft/` folder, so `/craft:reflect` can turn repeated mistakes into project rules. The log stays on your machine.
- **UserPromptSubmit** - Give Claude craft's routing on each prompt: the routing index in a craft project, or, in a folder you haven't set up, a short note on what craft can already do there (mockups, dials, the notebook, the guide, research), and lift the annotate outside-page hold for one turn when you type a message
- **Stop** - Warn at a stop while this session's write gate is open: for anything but a story, or for a story whose build has stopped
- **SessionEnd** - Remove the ending session's write gate

## Quality Gates

Two kinds of gates run on every story - the ones a script can verify, and the ones an agent has to look at.

### Automated gates

At the end of every story, Story Final proves its Acceptance items and finishes anything left. Its last step runs the automated gates once, as the last thing before the story completes:

**The story's own commands.** The Run commands its chunks list. For a story planned without them, the project's lint, build and tests and its verified checks. Then the full test suite, when the plan names one.

A failure is fixed on the spot and the full run goes again. If it fails a second time the build stops and keeps the work. A check that cannot start fails like any other, unless you set it not to block.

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

## A note on the vocabulary

We considered renaming chunk, spark, lock, and mode to more familiar words. We kept them because each term encodes meaning that generic words lose:

- **chunk** is "implementable unit, closed with a snapshot of what it changed," not just "task."
- **spark** is "creative seed before research," not just "idea."
- **lock** is "approved and enforced," not just "decided."
- **mode** is "what the harness allows you to do right now," not just "state."

Generic words flatten the opinion. The Glossary at the bottom of this README makes the choice navigable.

## Testing

```bash
./tests/run-all.sh
```

30+ bash tests covering hook scripts, state management, and lifecycle operations.

## Glossary

A reference view of craft's named terms. Each one encodes meaning a generic word loses.

### cycle
A batch of related stories shipped together. Has its own state, learnings, and completion ritual.

### story
A focused unit of work that owns one outcome. Has a spark, design decisions, an implementation plan, and a completion state.

### chunk
An implementable unit inside a story. Each chunk is closed with a snapshot of what it changed, and a stopped story picks up where it stopped through `/craft:story-implement`. The git commit happens once, at story completion. Only that commit skips git hooks (`--no-verify`), so a hook can't block or change it mid-flow. Your own commits, and your hooks, work as normal.

### spark
The creative seed of a story before it's been researched or planned. Captured first; everything else expands outward from it.

### lock
A decision that's been approved and is now enforced (by the plan and the implementer, by analyzers, or by hooks). Locked decisions can be referenced; they can't be silently reversed.

### mode
The harness's current operating context (permission/state model). Determines what writes are allowed, which agents run, and how transitions are gated. Distinct from **phase** below: mode is about what the system is configured to do right now, not which stage of a story you're in.

### phase
The macro stage of a story or cycle. Creative Phase flows into Implement Phase flows into Analysis Phase.

### notebook
Low-ceremony capture below the backlog for ideas (half-formed thoughts that may mature into stories) and todos (concrete actions). Lifecycle is conversational: graduate to a story when ready, mark done when complete - no subcommands. Lives in `.craft/notebook/`.

### adhoc
A small targeted change to shipped work, without story ceremony - via `/craft:adhoc`. Two flavors: a fix (something is broken; gated on root-cause confidence, recorded in `.craft/fixes/`) and a tweak (works as built but you want it different; gated on visual fit, recorded in `.craft/tweaks/` and open until you accept it).

## Quick fixes

**Too many permission prompts?**
Switch the session to auto mode (Shift+Tab until the status line says auto). Claude Code reviews each action for you, and craft's script calls run without a prompt. On Claude Code 2.1.283 or later, auto mode is already the default, so most sessions start there.

Prefer to stay in Manual mode? Run `/fewer-permission-prompts` - it builds an allowlist from the commands you actually run instead of approving everything.

## Contributing

See [CONTRIBUTING.md](https://github.com/drobins25/craft/blob/main/CONTRIBUTING.md) for the contribution workflow.

## License

[MIT](LICENSE)

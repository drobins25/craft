<div align="center">

# Craft

**Stop Vibing. Start Crafting.**

[![version](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fdrobins25%2Fcraft%2Fmain%2Fplugins%2Fcraft%2F.claude-plugin%2Fplugin.json&query=%24.version&label=version&color=blue)](https://github.com/drobins25/craft/blob/main/CHANGELOG.md)
![license](https://img.shields.io/badge/license-MIT-green)
![status](https://img.shields.io/badge/status-actively%20developed-brightgreen)
![requires](https://img.shields.io/badge/requires-Claude%20Code%202.1%2B-orange)
[![Listed on ClaudePluginHub](https://www.claudepluginhub.com/badge/drobins25-craft-plugins-craft)](https://www.claudepluginhub.com/plugins/drobins25-craft-plugins-craft?ref=badge)

**[Install](#install-in-about-a-minute)** · [Getting Started](#getting-started) · [Commands](#commands) · [How it works](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/how-craft-works.md) · [What's New](https://github.com/drobins25/craft/blob/main/CHANGELOG.md)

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

Then start a new Claude Code session and run `/craft` - [full install notes](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/install-and-update.md).

## Key Features

Seven highlights from a much larger plugin - [all commands](#commands).

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-lock-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-lock-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Write Gate

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/gate-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/gate-wide.svg" width="100%" alt="Claude Code tries to edit package.json and craft answers: BLOCKED: No active story. Use Skill(craft:adhoc) or Skill(craft:craft-story-new)."></picture>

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

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/decisions-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/decisions-wide.svg" width="100%" alt="A craft decision card: Homepage hero is a WebGL field inspired by bioluminescent plankton. 50k GPU particles glow where the cursor moves; scroll lets them settle behind the headline. One lazy-loaded canvas; reduced motion gets a still frame."></picture>

Name rulings in `/craft:decisions` and list them on a story.

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-heart-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-heart-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Taste Engine

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/taste-lap-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/taste-lap-wide.svg" width="100%" alt="Craft says: That's 3 loved tweaks now - want a victory lap? You say yes. Craft lists the surfaces that could wear the riveted brass: the Balance and Bet plates, and the Big win! screen. You say both. Craft says: Start with the first one in /craft:mockup? Or 'trust you, go' and I'll march the whole family."></picture>

- **Your taste becomes the system.** Accept a mockup, or share a site you love, and craft turns everything you approved, down to how it moves, into design tokens. You never write or manage them.
- **Every build checks it first, automatically.** Each tweak and story reads your tokens before it changes a thing. A new value joins only when you say yes.
- **It grows on its own.** After about three loved tweaks, craft offers a victory lap: other screens that could wear the same look.

That's the taste engine - a style that grows with your product.

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-bug-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-bug-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> QA That Files Its Own Bugs

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/qa-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/qa-wide.svg" width="100%" alt="A craft bug record: The hero headline is hard to read where the particles glow brightest. Expected the headline to stay readable; where the particles cluster behind it, the white headline fades into the glow."></picture>

Run `/craft:analyze qa` - no setup; what it finds lands in `/craft:bugs`.

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-cursor-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-cursor-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Claude Tries It Before You Do

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/browser-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/browser-wide.svg" width="100%" alt="Two things at once. Your screen: you say 'Now the receipt page' and Craft is building it: receipt layout and order total done, print button in progress, email a copy still to come. Hidden browser, signed in, open on an Orders page at localhost:3000/orders: a cursor clicks Ship for Maya and her order shows Shipped, then clicks Ship for Ines and nothing happens. A line runs back to your screen, where Craft says: Found a bug in Orders. Ship does nothing for Ines."></picture>

**Stop being the first one to click it.**

- **It uses your real app.** Claude clicks the buttons, fills the forms and tells you what broke.
- **You never see it happen.** The browser is hidden, so nothing covers your work.
- **Sign in once.** After that, every session's checks start signed in.

Two worktrees running? Craft checks yours and leaves the other one alone.

Every step, sign-in to pictures: [plugins/craft/docs/browser-checks.md](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/browser-checks.md).

> Runs on [`playwright-cli`](https://www.npmjs.com/package/@playwright/cli). Craft offers to install it when a check needs it, or do it yourself: `npm install -g @playwright/cli@latest`

### <picture><source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-branch-dark.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/icon-branch-light.svg" width="28" height="28" align="absmiddle" alt=""></picture> Build Features in Parallel

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/worktree-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/worktree-wide.svg" width="100%" alt="One Craft at the top holds your cycles, stories, mockups and decisions, with a line running down to each of three folders. Folder my-app, on branch main: your changes, untouched. Folder my-app-worktrees/dark-mode, on branch dark-mode: you said &quot;Dark mode, in a worktree&quot;, and 3 of 4 steps are built. Folder my-app-worktrees/checkout, on branch checkout: you said &quot;Checkout, in a worktree&quot;, and 1 of 4 steps is built."></picture>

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

<sub><b>First hour:</b></sub>

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/when-first-hour-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/when-first-hour-wide.svg" width="100%" alt="First hour: you say Mock up a slot machine, the mockup skill fires on its own, you pick B from three mockups, and Craft builds it. Go ahead, spin."></picture>

- **Pick one and play it.** Choose from three live mockups, and Craft builds your pick.

<sub><b>Week two:</b></sub>

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/when-week-two-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/when-week-two-wide.svg" width="100%" alt="Week two: you ask for a Craft cycle for adding more slot machines, and the cycle design skill fires on its own. Three slots and a wheel are in, and a claw is being built."></picture>

- **Hand over a batch.** Plan a few features as one cycle. Craft builds them one by one while you keep working.

<sub><b>Month one:</b></sub>

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/when-month-one-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/when-month-one-wide.svg" width="100%" alt="Month one: you ask for the coolest Craft notebook idea, the notebook skill fires on its own, Craft says your game room, you say Build it, and Craft says: Good morning. I built your game room overnight. What do you think?"></picture>

- **Go for the big one.** Pick an idea from your notebook and plan the cycle with Craft. Then let that cycle build overnight.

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

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/agent-conductor-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/agent-conductor-wide.svg" width="100%" alt="craft's conductor: You can, and it'll work about 95% of the time - which means it's guaranteed to fail on the exact run you can least afford it to. Instructions are guidance, not enforcement; a rule in your CLAUDE.md is a request the model can starve out under context pressure. If breaking this would actually hurt you, that's not a prompt - that's a hook. Exit code 2 blocks. A sentence just hopes."></picture>

That's not a system prompt. It's a crystallized practitioner, made with `/craft:become`.

And not just for code. Here's craft's `muse`, on the slot machine you'll meet in the Mockup Funnel below:

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/agent-muse-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/agent-muse-wide.svg" width="100%" alt="You ask: Would anyone tell a friend about our Brassworks slot machine? muse answered: Yes, but only the people who try it. The riveted brass frame, the pressure-gauge wilds and the odometer ticking up are a story you can tell in one breath. &quot;It's a slot machine built like a steam engine.&quot; Nobody will mention the page itself. They'll mention the moment two gauges link and the needle slams home. That's the screenshot worth sending."></picture>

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

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/notebook-capture-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/notebook-capture-wide.svg" width="100%" alt="You say: Create a notebook todo: add the slot page's spin animation to the home screen. The notebook skill fires on its own, asks if you want to add details, and Craft says: Captured todo."></picture>

It's filed with what you were working on, so it comes back already knowing where it came from.

**2. Facts come back when they matter.** Notes are the things you'd otherwise re-explain. Create one once, and craft keeps it in view every session and brings it up when the work it's about comes around.

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/notebook-notes-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/notebook-notes-wide.svg" width="100%" alt="You say: Create a notebook note: post in #deploys on Slack before testing a feature branch. The notebook skill fires on its own, and Craft says: Noted. Next session, when you start testing a feature branch, craft says: Before we start: your notebook note says to post in #deploys on Slack first."></picture>

**3. Todos close themselves.** When a tweak or fix does what a todo asked, accepting the work closes the todo too.

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/notebook-close-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/notebook-close-wide.svg" width="100%" alt="Craft says: The home screen now spins in with the slot page's animation. How does it look? Accepting also closes todo add-the-slot-pages-spin-animation-to-the-home-screen. You say: Love it."></picture>

What else it does:

- **More than memory.** Claude's memory keeps facts. The notebook keeps the work moving: ideas turn into stories, todos close when the work is done, and every entry is dated.
- **Three kinds of entry.** Ideas that may grow into stories, todos that need doing, and notes worth recalling.
- **Temporal by design.** Every entry is dated, so craft knows what was true when, and reads an old note as "as of" its date instead of as gospel.
- **Ideas graduate.** An idea or todo becomes a story on your word, and the entry remembers where it went.
- **Bugs have their own home.** A defect goes to `/craft:bugs`, with how to reproduce it and when it's done.
- **Craft adds some itself.** After a few tweaks you loved, it files todos for other surfaces that could share that taste.

Capture syntax, lifecycle, and where files live: [Notebook](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/notebook-and-decisions.md#notebook).

## Dashboard

![Craft's dashboard rendering a real project as a living galaxy - records cluster into colored regions with glowing heat behind them, finished work cooled to quiet grey, observation cards quoting the project's own history with arrows into the sky, the whole thing swirling into place and settling still.](https://raw.githubusercontent.com/drobins25/craft/assets/craft-galaxy.gif)

**Not a demo - this ships with the plugin.** Run `/craft:dashboard` and it's your own project in here: every story, fix, riff, and idea you've worked through, linked and alive. Your second brain, filling itself in while you build.

## Getting Started

**Just say what you want. Craft takes it from there.**

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/steps-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/steps-wide.svg" width="100%" alt="Three steps. Say it: Create a craft story for a daily free spin, and Craft asks whether a free spin can win the jackpot. Say yes to the plan. Go see it: a slot machine page says Your free spin is ready."></picture>

There's no right way in. Start with whatever you've got:

- **A page that's bugging you.** *"Annotate this page."*
- **A picture in your head.** *"Mock up a slot machine."*
- **Half an idea.** *"Riff with me on a daily free spin."*
- **A ticket.** *"Grab SLOT-42 from Jira."*
- **One small thing.** *"Swap the Spin button's arrow for a lever."*

When it's ready to build, it becomes a [**story**](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/glossary-and-help.md#story). Say yes to the plan, and Wright builds it in the background while you keep talking.

<div align="center">

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/build-phone.svg" width="100%"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/build-wide.svg" width="57.2%" alt="You say: Build the card story. The story-implement skill fires on its own, and Craft builds it in the background while you riff on the footer. Then it says: Done, The Build it card is built and committed. You can now see the card live on your page. Wright fixed one thing on the way: the button covered the headline on a phone."></picture><picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/wright.webp" width="100%"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/wright.webp" width="42.7%" alt="Wright checks its own work on a phone. The button covers the last word of the headline, so Wright says: Buttons overlapped on a phone. The button moves down, Wright says Fixed, and the card goes live."></picture>

<sub>Wright checks its own work on a phone.</sub>

</div>

## Work straight from a ticket

**Your team writes the ticket. Craft builds it.**

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/ticket-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/ticket-wide.svg" width="100%" alt="A Jira ticket, SLOT-42, Daily free spin, in progress, with a description and what done means. In Claude Code you say: Grab SLOT-42 from Jira. Craft reads the ticket, writes the story, and shows the plan for your yes."></picture>

<sub>What your team wrote, and what you see.</sub>

- **Jira, Linear, or whatever your team uses.** Just name the ticket.
- **Nothing to copy over.** Craft reads the whole ticket and plans from it.
- **Pushing stays yours.** Craft never pushes on its own.

[More on working from a ticket](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/working-from-a-ticket.md)

## Hand over the whole batch

**Plan it once. Go do something else.**

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/batch-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/getting-started/batch-wide.svg" width="100%" alt="You say: Build the game room cycle. The story-implement skill fires on its own. One after another, a wheel, a claw and a pinball machine get built, checked by Wright and committed, and land in the game room beside the slot."></picture>

- **Plan a few stories as one [cycle](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/glossary-and-help.md#cycle).** You make the calls and say yes to each plan.
- **Then it goes round.** A builder builds one, Wright checks it, it gets committed, and the next one starts.
- **It stops when it needs you.**

## Why we built it this way

Most agent frameworks treat the model as fixed and harden the harness around it: prompt scaffolding, retry logic, validation chains, every guardrail imaginable. Craft makes the opposite bet. Claude keeps getting smarter; we build around the capability curve instead of fighting it. The harness checkpoints for safety, not for control.

Craft is built with craft. This plugin and the projects shipped with it went through the same cycles, the same locked decisions, the same checkpoints you'll use. Craft does docs the way craft does code.

*The longer story - four months of craft building craft - is in ["I built Craft for myself. Now it's running me"](https://darinbuilds.com/writing/i-built-craft).*

**Creativity as default. Smart execution follows.**

### What the others don't have

- **A workshop for your own expert agents** (`/craft:become`) - minds that argue from scar tissue, not a system prompt.
- **A mockup funnel whose accepted designs solidify into enforced tokens** - the taste you approved, enforced from then on.
- **A notebook that records what you loved** - votes for what "good" means in your project.

[How Craft compares](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/how-craft-compares.md)

## Commands

You rarely type these. Say it in your own words, and the right skill fires on its own. You'll see it happen.

### Hand it over and keep going

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/build-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/build-wide.svg" width="100%" alt="You say: Build the jackpot story. The story-implement skill fires on its own. Craft builds it in the background, then says: Done, Jackpot celebration is built and committed. You can now land three sevens and watch the whole machine light up, or tap anywhere to skip to your winnings."></picture>

**You get your afternoon back.** Craft builds the whole story in the background, checks it, and comes back with what you can do now. It only stops you when it needs your call.

`/craft:story-new` · `/craft:cycle-design` · `/craft:story-implement` · [all commands](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/commands.md)

### Nudge it until it's right

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/tweak-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/tweak-wide.svg" width="100%" alt="You say: Swap the Spin button's arrow for a lever. The adhoc skill fires on its own, and Craft asks how the new lever looks. You say: Not quite, the handle is too thin. Craft makes the handle thicker. You say: Love it."></picture>

**"Not quite" is all the brief it needs.** Say what's off, and the next try is on your screen. Nothing closes until you like it.

`/craft:adhoc` · `/craft:mockup` · `/craft:dial` · `/craft:annotate` · [how quick fixes work](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/bugs-and-quick-fixes.md)

### Spot it, say it, move on

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/bugs-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/bugs-wide.svg" width="100%" alt="You say: The coin sound plays twice on Safari, log a bug. The bugs skill fires on its own, and Craft says: Filed. Back to the jackpot story."></picture>

**A bug never derails what you're doing.** Say "log a bug" and it's written down well enough to fix next week. Or send `/craft:analyze qa` to go find them for you.

`/craft:bugs` · `/craft:analyze` · `/craft:review` · [how bugs work](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/bugs-and-quick-fixes.md)

### Decide it once

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/shelf-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/shelf-wide.svg" width="100%" alt="You say: Show me our Craft decisions. The decisions skill fires on its own and shows the Decision Shelf: free spin resets at midnight is pending, sound stays off until you turn it on is unclaimed, and three sevens light the whole machine is claimed."></picture>

**Your calls stick.** Every ruling waits on the Shelf. Name one on a story, and the plan starts from what you already decided.

`/craft:decisions` · `/craft:notebook` · `/craft:reflect` · [how the notebook and decisions work](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/notebook-and-decisions.md)

### Ask someone who'd know

<picture><source media="(max-width: 600px)" srcset="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/ask-phone.svg"><img src="https://raw.githubusercontent.com/drobins25/craft/assets/readme/terminals/ask-wide.svg" width="100%" alt="You say: Ask a Craft agent: will anyone come back for a daily free spin? The ask skill fires on its own, Craft says this sounds like a muse question, and asks who you want to hear from: muse, product-anthropologist or both."></picture>

**There's a whole workshop in here.** Ask anything, and Craft tells you who should answer it and why. They'll disagree with you when you're wrong.

`/craft:ask` · `/craft:riff` · `/craft:research` · `/craft:become` · [meet the agents](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/agent-catalog.md)

## Go deeper

The rest of the good stuff, one click away.

- **[All commands](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/commands.md)** - every command and what it's for.
- **[Setup and planning](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/setup-and-planning.md)** - new project or existing, and how an idea becomes a plan.
- **[Working from a ticket](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/working-from-a-ticket.md)** - Jira, Linear, and letting your team answer on the ticket.
- **[Notebook and decisions](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/notebook-and-decisions.md)** - where your ideas wait, and how a ruling reaches a story.
- **[Bugs and quick fixes](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/bugs-and-quick-fixes.md)** - what goes in a bug record, and how a small change stays small.
- **[How Craft works](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/how-craft-works.md)** - the agents, the write gate, the quality checks and what's in your `.craft` folder.
- **[How Craft compares](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/how-craft-compares.md)** - other tools, and how it fits with what you already use.
- **[Install and update](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/install-and-update.md)** - full notes, settings and Windows.
- **[Glossary and help](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/glossary-and-help.md)** - cycle, story, chunk, spark. Plus what to do about too many permission prompts.

## Contributing

See [CONTRIBUTING.md](https://github.com/drobins25/craft/blob/main/CONTRIBUTING.md) for the contribution workflow.

## License

[MIT](https://github.com/drobins25/craft/blob/main/LICENSE)

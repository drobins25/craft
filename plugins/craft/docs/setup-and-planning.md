# Setup and planning

[← Back to the README](https://github.com/drobins25/craft)

## New project or existing?

Both paths start with `/craft:init` - and it's much more than scaffolding. Where you're starting decides what it does:

**Empty folder, brand-new project.** This is by far the funnest route in craft. Full setup walks you through:

- **Your intent, in your words.** Two short questions about what you're building, then craft's muse distills them into the project's Emotional Core - the job, the killer moment, the share trigger. Every cycle you plan later reads it.
- **Design pulled from inspiration.** Name the sites you admire and craft opens each one in a hidden browser (or, without `playwright-cli`, fetches the page) and extracts what you point at - colors from one site, typography from another, spacing from a third - then assembles them into one design language with a name ("Linear's restraint meets Stripe's confidence"). Can't name one? Craft suggests live, verified reference sites from what you told it about your project - deliberately different directions, starting points to react against. You riff in plain words - "more warmth," "less corporate" - until it feels right. Lock it, and those tokens are enforced from then on.

It ends with a real first move, not a blank prompt: **mock up a screen**, **describe a feature**, or take it from here. On a blank canvas craft recommends the mockup - three live options in your browser before a line of code, and the one that clicks becomes your first story.

**Existing project.** `/craft:init` scans your code instead of asking about it: project type, stack, conventions, and the visual patterns already in your files. A mature codebase gets its consistent patterns extracted and locked; an early one isn't guessed at - craft defers tokens and learns your visual language from what you build next. Then start small - ask Claude:

> "Can we redesign this section of my page using a craft mockup?"

or ship one targeted fix through `/craft:adhoc`. You'll see the whole loop without restructuring anything.

*Curious how `/craft` decides what to invoke? See the [decision tree](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/decision-tree.md).*

## Capture an idea

```
/craft:story-new
```

This captures a focused unit of work - we call it a [**story**](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/glossary-and-help.md#story) - and lands it in the backlog until you're ready to work on it. A story owns one outcome end-to-end: spark, design decisions, implementation plan, validation.

## Plan and start a batch

```
/craft:cycle-design    # design a batch of work and its stories
/craft:cycle-start     # activate the batch for implementation
```

A [**cycle**](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/glossary-and-help.md#cycle) is a batch of related stories you ship together. Design it first (which stories, in what order), then activate it.

**Planning-sourced cycles.** If `.craft/planning/` holds concept or initiative docs, `cycle-design` detects them. Name one in conversation before you invoke, and craft confirms it, records the source on the cycle, and draws each story's spark from the planning content. Cycles without a planning source work as before.

**Planning alignment (`/craft:planning`).** A concept's strategic sub-decisions get settled before it becomes stories, one at a time, in conversation. Each lands in one of three places:

- **Locked** only after craft asks "Want me to lock this as: [its read]?" and you say yes.
- **Deferred** to `pending_decisions` in the concept's frontmatter, back next session.
- **Blocked** into `## Open questions` with the owner named. It never nags you.

A coverage gate at story creation stops if any decision closed without landing in one of the three. Planning stays strategic: implementation detail waits for story-new and plan-chunks.

## Implement

```
/craft:story-implement
```

This builds the story in the background while you keep working. Craft flows through four beats: a creative pass to flesh the idea out, [**chunk**](https://github.com/drobins25/craft/blob/main/plugins/craft/docs/glossary-and-help.md#chunk) planning (each chunk is an implementable unit, closed with a snapshot of what it changed), building the chunks, and a final check of the whole story. The builder settles what the story and the code settle, and you're asked only when something needs your call. When the story is done, Craft tells you what you can do now and offers one next step.

# Notebook and decisions

[← Back to the README](https://github.com/drobins25/craft)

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

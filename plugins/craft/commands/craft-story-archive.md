---
name: story-archive
description: "Move a story from a cycle back to the backlog."
argument-hint: "[story-name]"
aliases:
  - story-backlog
  - story-unassign
---

# Story Archive

Move a story out of a cycle and back to the backlog. Use when a story isn't ready, got deprioritized, or needs more design work.

## Flow

### Step 1: Select Story

If no story specified, run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/open-cycles.sh"` and, for each `row open` line in its order, Glob `.craft/cycles/<folder>/stories/*.md` and keep the stories whose `status:` is not `complete`.

> "Which story do you want to archive to backlog?"
>
> **[Cycle title]:**
> - [Story 1] — ready, 4 chunks
> - [Story 2] — active, chunk 2/3
>
> **[Next cycle title]:**
> - [Story 3] — planning

Use **AskUserQuestion** with at most four stories, those of the cycle this conversation is working in first, then in the list's order:
```
question: "Which story?"
header: "Archive"
options:
  - label: "[Story 1]"
  - label: "[Story 2]"
  - label: "[Story 3]"
```

### Step 2: Confirm

> "Archive **[Story Name]** to backlog?"
>
> This will:
> - Remove it from cycle [X]
> - Reset status to `ready`
> - Preserve all chunks and decisions

Use **AskUserQuestion**:
```
question: "Confirm archive?"
options:
  - label: "Yes, archive it"
    description: "Move to backlog, can reassign later"
  - label: "Cancel"
    description: "Keep in cycle"
```

### Step 3: Execute

```bash
"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/move-story.sh" ".craft/cycles/[cycle]/stories/[story].md" backlog
```

When the script exits 1, nothing moved (a story another session holds prints its held line and the take-over line): say what it printed and stop, without Step 4.

### Step 4: Confirm

> "**[Story Name]** archived to backlog.
>
> It's at `.craft/backlog/[story-name].md` — reassign anytime with `/craft:cycle-assign`."

## Quick Usage

```bash
/craft:story-archive [story-name]
```

Skips selection if story name provided.

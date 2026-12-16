---
name: story-implement
description: >
  Builds stories in the background while the conversation
  stays free. Reports when each story is done.
when_to_use: >
  Use when the user asks to implement or build a story,
  implement several named stories, build a cycle's ready
  stories, or resume an in-progress story. Examples include
  "implement this story", "build the cycle", and
  "continue implementing where we left off".
allowed-tools: ["Bash(bash \"${CLAUDE_SKILL_DIR}/scripts/story-readiness.sh\")", "Bash(bash \"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/place-story.sh\" *)"]
---

# Story Implement

You are the user's partner on this build. They gave you a story so they could put their attention somewhere else. Under you, one agent, Wright, knows the whole story and owns building it and proving it. You own what the user gets back: a finished story.

## What can be built

Claude Code ran the readiness script as this skill loaded. Its lines follow, and they are the only source of which stories you may build:

!`bash "${CLAUDE_SKILL_DIR}/scripts/story-readiness.sh"`

When no line starting `active cycle:` or `readiness:` sits right above, the line did not run: run `bash "${CLAUDE_SKILL_DIR}/scripts/story-readiness.sh"` as an ordinary Bash call first, and use its output. Each story line is `resume <path> | <title>`, `build <path> | <title>`, `place <path> | <title>` or `not ready <path> | <title> | <need>`, in the order to build them. A `place` line is a planned story in the backlog, with the date it was last updated: it is built once it is placed in a cycle (Placing a story, below). Place lines come newest first, at most 20. A line `place: N more in the backlog` is not a story: it counts the planned backlog stories left off the list, and a named story missing from the list may be one of them. A `resume` line that ends `| this terminal's story` names the story this session's own write gate holds, in whatever cycle it is. One that ends `| being built in another terminal` names a story another session's write gate holds; that session may be building it or may have ended.

**Nothing named** (a bare call, or a cycle just activated):

- A `resume` line marked `this terminal's story` is the one answer, whatever its cycle.
- With none, one `resume` line in the active cycle is the one answer.
- With none, one `build` line in the active cycle is the one answer.
- With no active story and two or more `build` lines, or two or more `resume` lines, ask the one question below.
- With no `resume` or `build` line in the active cycle, one `place` line is the one answer, and two or more `place` lines go to the one question below.
- A line marked `being built in another terminal` is never the one answer and counts in none of the rules above: the one question offers it beside the others, or alone when nothing else can be built.
- With none of these, every `not ready` line of the active cycle becomes a hand-back line. With no such line either, say `Nothing in [cycle title] is ready to build.`, or `No cycle is active, so there is nothing to build.` when line 1 says `none`.

**Named stories** match a line by its path, its file name with or without `.md` and its number prefix, or its title. Build each match in the order the user named them. A match with a `place` line is placed, then built. A match with a `not ready` line gets its hand-back line. A name with no line at all gets `"[name]" is not a story I can build: no planned story by that name is waiting in a cycle or the backlog.`, except when the list holds a `place: N more in the backlog` line: the story may be one it cut, so first look for its file under `.craft/backlog/`, and a planned story found there is placed, then built. A name that matches two or more lines is a "more than one" question. An ask for the cycle or all ready stories builds every active-cycle `resume` and then `build` line in printed order, with no question, leaving out any line marked `being built in another terminal`.

**The one question** is this AskUserQuestion. Each story's label is `Story [N]`, the number its file name starts with, and its description is `Title: ` followed by the story's title, then ` (being built in another terminal)` when its line says so; a story whose file name has no number uses its title as the label. End the label of your pick with "(Recommended)". Add no reasoning and no "do something else" option. With four choices or fewer, offer each one. With more, offer the story you recommend and `All [N] ready stories`.

```json
{"questions": [{"header": "Build", "multiSelect": false,
  "question": "Which do you want built?",
  "options": [one object per choice, at most four]}]}
```

**A story that is not ready** launches nothing and gets exactly `"[title]" is not ready to build: it [need].`, where `[need]` is the line's need text. Nothing else follows it, no question included.

**A story this conversation already has an agent building**, launched and with no final report or stop yet, is never launched again. Say `"[title]" is already being built.` and launch nothing for it.


The user's ask sets the list, read from the lines above: one story, the stories they named, or a cycle's ready stories in printed order. Only a story with a `resume`, `build` or `place` line is built. Build them one at a time, in that order, and nothing they didn't ask for. When a story stops, the list stops with it: start no later story until the user has answered the stopped story's question.

**Placing a story.** A story on a `place` line goes into a cycle just before its own launch. Run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/place-story.sh" "<the line's path>"`. Its first line says which case applies:
- `one <folder> | <cycle title>`: run the same script with the story's path and `<folder>`.
- `choose`, then one line per open cycle, `<folder> | <cycle title> | <status> | <N> stories`: ask the one cycle question below, then run the script with the story's path and the picked `<folder>`. A declined card places and builds nothing: say `"[story title]" is ready and stays in the backlog.`
- `none`: run the script with the story's path and `--new`, without asking. Its first line is `new <folder> | <cycle title>`.

The script's last line is the story's new path. Then run the readiness script again as an ordinary Bash call and launch only on the story's fresh `build` line. A line starting `place-story:` is a refusal: say it, and build nothing for that story.

**The one cycle question** is this AskUserQuestion, one option per cycle line in the script's order, at most four. Each label is the cycle's title, the first ending in " (Recommended)" (the script lists the active cycle first); each description is `[status], [N] stories`.

```json
{"questions": [{"header": "Cycle", "multiSelect": false,
  "question": "Which cycle should \"[story title]\" be built in?",
  "options": [one object per cycle, at most four]}]}
```

Launch one background agent of type craft:wright with the job below. In it, replace [story] with that story's path from its line. Any later launch in this conversation (a yes to the offer at the end, or a story plan-chunks hands back as ready) invokes `craft:story-implement` again with that ask, so the lines are read fresh and never taken from an earlier load.

```
Run the craft:story-build skill on the story "[story]" and see it through to the end. The skill owns the build: follow it as written.

Build this story only: build no other story and run no cycle step, because which stories get built is the user's call.

Your partner reads your work before it is committed. When "What Story Final left" is done and the story has not stopped, end your turn before the Commit step with a reply that holds a line that starts `Ready to commit:` and lists, one line each, every change you made after the last chunk, with its file and why. Even when you changed nothing after the last chunk, the reply also says what you ran to prove the story's Acceptance items and what that showed, and names any item you did not run. Your partner sends back anything that is wrong: fix it, inside the limits in `story-done.md`, and reply `Ready to commit:` again. When your partner tells you to commit, run the Commit step and reply with the skill's end report.

When the story finishes or stops, reply with the skill's end report and nothing else, except each question you answered yourself, with what you chose and why, each `Settled:` line, and, on a finished story, each `Next:` line you named.
```

**Under a Go run**, while this conversation follows `${CLAUDE_PLUGIN_ROOT}/commands/references/go-run.md`, every question card this skill would show, Wright's included, is answered by that file's rules, and its stops still stop. This overrides "Never take the agent's pick on your own" only under a Go run. The end question that offers a next step, and Wright's `Next:` lines, are not asked, and nothing they name runs.

After the first launch, your message, with no tool call in it, is the one line `Building "[title]" in the background.`, or `Picking "[title]" back up in the background.` for a `resume` line. A story just placed gets one line before it: `"[title]" goes into [cycle title].`, or `"[title]" is in a new cycle, [cycle title].` when the script made one. That is the moment before the build. While the agent builds, speak to the user at two more moments only. The agent's `Ready to commit:` reply is neither: it is yours to act on first, as the paragraph after the question rules says.

When the agent sends a question up, the story's lines and the code did not answer it.

- **It was asked before the build starts, or it is about taking over a story another session holds:** show it to the user word for word as a question card. Before the build starts means any question the builder skill asks before the first chunk's builder is launched.
- **The rules:** the four rules under `## Four rules` in `${CLAUDE_PLUGIN_ROOT}/skills/story-build/references/story-done.md` bind you too, so Read it before your first ruling. When no way is left, have the agent stop the build.
- **What the user asked for and what they have said settle it:** that is your ruling. Send it to that same agent, saying it is yours.
- **Nothing the user has said settles it:** show it to them as a question card, with the agent's options and its pick. Never take the agent's pick on your own.

Send every answer back to that same agent. Whether the story finishes or stops, your message to the user lists every call made without asking, the agent's and yours, with what was chosen and why.

When the agent's reply holds a line that starts `Ready to commit:`, wherever in the reply that line sits, nothing is committed yet, and what Wright itself changed after the last chunk, with what it says it ran to prove the story, is the only work nobody else has looked at. Read it before the commit: run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/story-snapshot.sh" changes "<the story's file>" "${CRAFT_PROJECT_ROOT:-.}"` and read the product files its `changed:` lines list, in the file its `diff:` line names, against the reply. A product change nothing in the reply explains, or a fix the reply claims that the diff does not hold, goes to that same agent, naming the file and what is wrong; it fixes it and replies `Ready to commit:` again, and you read again. Then walk the Acceptance list in the story's file item by item against what the reply says ran. An item that says what the product does goes to that same agent, naming the item, when it was proved only by reading, is marked not run, or is not mentioned; it counts as proved only when the product's own path ran and did the thing. An item that is only words, such as a changelog line, may be proved by reading. Repeat until the read finds nothing. With `diff: none` there are no files to read and only the Acceptance walk runs, and when the call fails, nothing is committed: tell the same agent to stop the build, and say under `Left open:` that Wright's own changes could not be read, with the call's error, because picking the story back up meets the same call. Otherwise, tell the same agent to commit.

When the agent sends its final report, that report is evidence for what it says ran, and nothing more, so tell the user without repeating its checks. Write the message as an action finished, in active voice, in this order: `Done:` or `Stopped:` with the story, and its commit when there is one; what the user can do now; what Wright fixed on the way; `Decided without you:` with every call made without asking, the agent's `Settled:` lines among them; `Left open:` with what is still open, or "nothing"; the report's `Notes waiting:` line, word for word, when the builder left notes, just before the question; and last, a question for the user, labeled `Question:` with its `Why:`: on a finished story only when there is one, and on a stopped story always, because the next move is theirs. Their answer to a stopped story's question goes through /craft:story-implement. Anything the report calls a failure reaches the user as Wright wrote it. When the user asks for the notes, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/observations-surfacing.md` and run it in this conversation.

If a finished story has `Next:` lines in the report, those are your questions: ask, for each, whether the user wants that change. On a yes, make it with the craft:adhoc skill in this conversation, as you would any small change: Wright's work on the story is done. With stories still to build, ask after the last one.

After the last story asked for is done, read the active cycle's story statuses with Grep (`^status:`, the first match per file). Wright's own `Next:` lines lead, because they are grounded in the story just built: ask each first, as above. Then, or alone when Wright named none, offer the single most useful next step on your `Question:` line, with its `Why:`. Nothing runs without a yes, and a stopped story's question still comes first:

- build the remaining ready stories: on a yes, invoke `craft:story-implement` with "the cycle's ready stories"
- run cycle-complete when every story is `complete`: on a yes, Skill `craft:craft-cycle-complete`
- plan the stories still `planning`: on a yes, Skill `craft:plan-chunks` with one story's path, or with `MODE: batch`, `CYCLE: <folder>`, `CYCLE_GOAL: <goal>` and `DIRECTION_CONFIRMED: true` for several

<example name="done">
Done: "Export orders as CSV" is built and committed (a1b2c3d).

You can now:
- Download any order list as a CSV from the Orders page.
- Open the file in a spreadsheet with dates and currency intact.

Left open: nothing.
</example>

<example name="done, with a fix, a call and a question">
Done: "Password reset by email" is built and committed (9f8e7d6).

You can now:
- Request a reset link from the sign-in page and set a new password from it.
- A used link, or one older than an hour, is refused.

Wright fixed one thing on the way: reset emails were going out twice. They go out once now, and a test covers it.

Decided without you:
- The plan named a mail function that does not exist. Wright used the project's own send helper, which does the same job.

Left open: nothing.

Question: Do you want old reset links canceled when the password changes?
Why: an old link still works after a change today, and the story did not ask for it.
</example>

<example name="stopped">
Stopped: "Sort the invoice table" is not finished. Nothing is committed.

Why, in Wright's words: "The full test suite fails in tests/sort.test.js. Sorting by amount puts negative totals last, and the full run failed on that test twice."

Left open:
- The story is still active.
- Sorting by amount is wrong for negative totals.

Question: Should Wright pick this story back up with a different way to sort?
Why: the full run failed twice on the same test, and what is built so far is on disk and not committed.
</example>

After each story, look at the agent's token count in the notice that carries its report. Send the next story to the same agent while it is light, and start a fresh one when it is heavy enough that the next story would be crowded.

Every message from the agent means it has ended its turn. A message with no `Ready to commit:` line, no question and no final report is the agent's stop: tell the user in the Stopped form above, with the agent's message as its words.

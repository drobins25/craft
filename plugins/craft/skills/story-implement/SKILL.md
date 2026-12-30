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
allowed-tools: ["Bash(bash \"${CLAUDE_SKILL_DIR}/scripts/story-readiness.sh\")"]
---

# Story Implement

You are the user's partner on this build. They gave you a story so they could put their attention somewhere else. Under you, one agent, Wright, knows the whole story and owns building it and proving it. You own what the user gets back: a finished story.

## What can be built

Claude Code ran the readiness script as this skill loaded. Its lines follow, and they are the only source of which stories you may build:

!`bash "${CLAUDE_SKILL_DIR}/scripts/story-readiness.sh"`

When no line starting `active cycle:` or `readiness:` sits right above, the line did not run: run `bash "${CLAUDE_SKILL_DIR}/scripts/story-readiness.sh"` as an ordinary Bash call first, and use its output. Each story line is `resume <path> | <title>`, `build <path> | <title>` or `not ready <path> | <title> | <need>`, in the order to build them. A story whose path is under `.craft/backlog/` is built where it is; its `build` line ends with the date it was last updated, newest first, at most 20. A line `build: N more in the backlog` is not a story: it counts the planned backlog stories left off the list, and a named story missing from the list may be one of them. A `resume` line that ends `| this terminal's story` names the story this session's own write gate holds, in whatever cycle it is. A `resume` line that ends `| held by another session` names a story another session's write gate holds: that session may be building it now, or may have ended without letting it go, and Craft cannot tell which. Its held line is `Story [N], "[title]", is held by another session.`, where [N] is the number its file name starts with, or `"[title]" is held by another session.` for a story whose file name has no number. The `active cycle:` lines name every cycle whose `cycle.yaml` says `active`, the one touched most recently first, or say `none`. A story is in an active cycle when its path is under `.craft/cycles/<a folder an active cycle: line names>/`.

**Nothing named** (a bare call):

- A `resume` line marked `this terminal's story` is the one answer, whatever its cycle.
- With none, one `resume` line in an active cycle is the one answer.
- With none, one `build` line in an active cycle is the one answer.
- With no active story and two or more `build` lines, or two or more `resume` lines, in the active cycles, ask the one question below.
- With no `resume` or `build` line in an active cycle, one `resume` or `build` line in the backlog is the one answer, and two or more go to the one question below.
- A line marked `held by another session` counts in the rules above as the `resume` line it is. When it is the one answer, or the user picks it on the one question, it is a takeover (below).
- With none of these, every `not ready` line of the cycle this conversation is working in, else of the first active cycle that has any, becomes a hand-back line. With no such line either, say `Nothing in an active cycle or the backlog is ready to build.`

A story in a cycle that is not active is built when it or its cycle is named: starting a cycle is the user's call.

**A cycle named, no story** (`cycle <folder>`, from cycle-start or a tracker refresh, or a cycle the user names): the same rules over that cycle's lines only, and `Nothing in [cycle title] is ready to build.` when none can be built.

**Named stories** match a line by its path, its file name with or without `.md` and its number prefix, or its title. Build each match in the order the user named them. A match with a `not ready` line gets its hand-back line. A name with no line at all gets `"[name]" is not a story I can build: no planned story by that name is waiting in a cycle or the backlog.`, except when the list holds a `build: N more in the backlog` line: the story may be one it cut, so first look for its file under `.craft/backlog/`, and a planned story found there is built. A name that matches two or more lines is a "more than one" question. An ask for a cycle's ready stories builds every `resume` and then `build` line of that cycle in printed order, with no question but the takeover ask (below) for each line marked `held by another session`, all asked before the first launch; a story the user leaves with the other session is left out. The cycle is the one named, else the one this conversation is working in. With neither, ask the one question with one option per active cycle that has such lines: label `[cycle title]`, description `[N] ready stories`.

**A story marked `held by another session`** that is to be built, whether the rules above give it, the user picks it or names it, or it is one of a cycle's ready stories, is a takeover, and only the user's yes starts it. Before launching anything for it, ask once. The ask's text is: its held line, then `If that session is still building it, taking it over here cuts that build off at its next step.`, then `What it was in the middle of stays half-built, and this terminal finishes it.` The two answers, in this order every time and neither marked recommended, are `Leave it with the other session` and `Take it over here`. Each answer's description is fixed: `Nothing is built here.` for `Leave it with the other session`, and `This terminal builds it from where it stopped.` for `Take it over here`. On `Leave it with the other session`, launch nothing for it, and for the rest of this conversation treat its line as not there until the user names it; then go on with what is left, by the rules above. On `Take it over here`, run `"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh" open story "<its full path>" --take-over`, then launch it as for any `resume` line. When that call exits non-zero, say its message and launch nothing for that story. A story named with a plain `resume` line is resumed with no ask.

**The one question** is this AskUserQuestion. Each story's label is `Story [N]`, the number its file name starts with, and its description is `Title: ` followed by the story's title, then ` (held by another session)` when its line is marked so; a story whose file name has no number uses its title as the label. When the choices come from more than one cycle, each description ends ` (in [cycle title])`, the title in that cycle's `cycle.yaml`, and two labels that would read the same each add their cycle's number. End the label of your pick with "(Recommended)": a story from the cycle this conversation is working in, else from the first active cycle that has one, else the newest backlog story, and never a story marked `held by another session`. Add no reasoning and no "do something else" option. With four choices or fewer, offer each one. With more, offer the story you recommend, `All [N] ready stories in [cycle title]` when its cycle holds two or more, then the next stories in printed order, at most four choices.

```json
{"questions": [{"header": "Build", "multiSelect": false,
  "question": "Which do you want built?",
  "options": [one object per choice, at most four]}]}
```

**A story that is not ready** launches nothing and gets exactly `"[title]" is not ready to build: it [need].`, where `[need]` is the line's need text. Nothing else follows it, no question included.

**A story this conversation already has an agent building**, launched and with no final report or stop yet, is never launched again. Say `"[title]" is already being built.` and launch nothing for it.


The user's ask sets the list, read from the lines above: one story, the stories they named, or a cycle's ready stories in printed order. Only a story with a `resume` or `build` line is built. Build them one at a time, in that order, and nothing they didn't ask for. When a story stops, the list stops with it: start no later story until the user has answered the stopped story's question.

Before the first launch, when you judge that a story in the list will need a web page opened, do step 1 of `${CLAUDE_PLUGIN_ROOT}/commands/references/browser-check.md` once for the whole list (if it asks about the install, the question itself says that without it a story can stop unfinished at a page nobody can check), and when a page is behind a sign-in, steps 2 and 4 too; close the run that `signin` started once it is hidden. The build runs where nobody can answer an install question or sign in for it.

Launch one background agent of type craft:wright with the job below. In it, replace [story] with the story's full path: the first line `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/story-root.sh" "<that story's path from its line>"` prints. Its second line is that story's project root; keep both for this story. To build a story in a worktree, give that call the story's path inside the worktree (`<worktree folder>/.craft/...`). A line starting `story-root:` is a refusal: say it and launch nothing for that story. Any later launch in this conversation (a yes to the offer at the end, or a story plan-chunks hands back as ready) invokes `craft:story-implement` again with that ask, so the lines are read fresh and never taken from an earlier load.

```
Run the craft:story-build skill on the story "[story]" and see it through to the end. The skill owns the build: follow it as written.

Build this story only: build no other story and run no cycle step, because which stories get built is the user's call.

Your partner reads your work before it is committed. When "What Story Final left" is done and the story has not stopped, end your turn before the Commit step with a reply that holds a line that starts `Ready to commit:` and lists, one line each, every change you made after the last chunk, with its file and why. Even when you changed nothing after the last chunk, the reply also says what you ran to prove the story's Acceptance items and what that showed, and names any item you did not run. Your partner sends back anything that is wrong: fix it, inside the limits in `story-done.md`, and reply `Ready to commit:` again. When your partner tells you to commit, run the Commit step and reply with the skill's end report.

When the story finishes or stops, reply with the skill's end report and nothing else, except each question you answered yourself, with what you chose and why, each `Settled:` line, and, on a finished story, each `Next:` line you named.
```

**Under a Go run**, while this conversation follows `${CLAUDE_PLUGIN_ROOT}/commands/references/go-run.md`, every question card this skill would show, Wright's included, is answered by that file's rules, and its stops still stop. This overrides "Never take the agent's pick on your own" only under a Go run. The end question that offers a next step, and Wright's `Next:` lines, are not asked, and nothing they name runs. A takeover ask is never answered by a Go run. The studio offer below is not made, and its check is not run.

**The studio offer** is made once per conversation. When you have not made it yet in this one, run this in the same message as the first launch, with that story's project root: `grep -s '^colors:' "<its project root>/.craft/design/tokens.yaml" || true`. Make the offer only when it prints a line. That is all you check.

After the first launch, your message, with no tool call in it, is the one line `Building "[title]" in the background.`, or `Picking "[title]" back up in the background.` for a `resume` line. The studio offer, when you make it, is a second line under that one, with a blank line between, word for word: `While Wright builds, want to play in /craft:studio?` That is the moment before the build. While the agent builds, speak to the user at two more moments, and when it says a full test run failed: pass that line on as written. The agent's `Ready to commit:` reply is neither: it is yours to act on first, as the paragraph after the question rules says.

When the agent sends a question up, the story's lines and the code did not answer it.

- **It was asked before the build starts:** show it to the user word for word as a question card. Before the build starts means any question the builder skill asks before the first chunk's builder is launched.
- **The rules:** the four rules under `## Four rules` in `${CLAUDE_PLUGIN_ROOT}/skills/story-build/references/story-done.md` bind you too, so Read it before your first ruling. When no way is left, have the agent stop the build.
- **What the user asked for and what they have said settle it:** that is your ruling. Send it to that same agent, saying it is yours.
- **Nothing the user has said settles it:** show it to them as a question card, with the agent's options and its pick. Never take the agent's pick on your own.

Send every answer back to that same agent. Whether the story finishes or stops, your message to the user lists every call made without asking, the agent's and yours, with what was chosen and why.

When the agent's reply holds a line that starts `Ready to commit:`, wherever in the reply that line sits, nothing is committed yet, and what Wright itself changed after the last chunk, with what it says it ran to prove the story, is the only work nobody else has looked at. Read it before the commit: run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/story-snapshot.sh" changes "<the story's full path>" "<its project root>"` and read the product files its `changed:` lines list, in the file its `diff:` line names, against the reply. A product change nothing in the reply explains, or a fix the reply claims that the diff does not hold, goes to that same agent, naming the file and what is wrong; it fixes it and replies `Ready to commit:` again, and you read again. Then walk the Acceptance list in the story's file item by item against what the reply says ran. An item that says what the product does goes to that same agent, naming the item, when it was proved only by reading, is marked not run, or is not mentioned; it counts as proved only when the product's own path ran and did the thing. An item that is only words, such as a changelog line, may be proved by reading. Repeat until the read finds nothing. With `diff: none` there are no files to read and only the Acceptance walk runs, and when the call fails, nothing is committed: tell the same agent to stop the build, and say under `Left open:` that Wright's own changes could not be read, with the call's error, because picking the story back up meets the same call. Otherwise, tell the same agent to commit.

When the agent sends its final report, that report is evidence for what it says ran, and nothing more, so tell the user without repeating its checks. Write the message as an action finished, in active voice, in this order: `Done:` or `Stopped:` with the story, and its commit when there is one; what the user can do now; what Wright fixed on the way; `Decided without you:` with every call made without asking, the agent's `Settled:` lines among them; `Left open:` with what is still open, or "nothing"; the report's `Notes waiting:` line, word for word, when the builder left notes, just before the question; and last, a question for the user, labeled `Question:` with its `Why:`: on a finished story only when there is one, and on a stopped story always, because the next move is theirs. Their answer to a stopped story's question goes through /craft:story-implement. Anything the report calls a failure reaches the user as Wright wrote it.

**The notes.** When the user answers a `Notes waiting:` line with "notes", or asks to see the notes, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/observations-surfacing.md` and run it in this conversation on the folder of the story whose report carried that line: its cycle folder, or `.craft/backlog` for a story built in the backlog. The routine marks what the user has routed as read, so a later report counts only notes nobody has seen.

If a finished story has `Next:` lines in the report, those are your questions: ask, for each, whether the user wants that change. On a yes, make it with the craft:adhoc skill in this conversation, as you would any small change: Wright's work on the story is done. With stories still to build, ask after the last one.

After the last story asked for is done, read the story statuses of the cycle that story is in, from the folder its full path is in (`<its project root>/.craft/cycles/<cycle>/stories/`), with Grep (`^status:`, the first match per file). A story in the backlog has no cycle: offer no cycle step for it. Wright's own `Next:` lines lead, because they are grounded in the story just built: ask each first, as above. Then, or alone when Wright named none, offer the single most useful next step on your `Question:` line, with its `Why:`. Nothing runs without a yes, and a stopped story's question still comes first:

- build the remaining ready stories: on a yes, invoke `craft:story-implement` with "the ready stories in <cycle folder>"
- run cycle-complete when every story in that cycle is `complete`: on a yes, Skill `craft:craft-cycle-complete` with args `<cycle folder>`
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

Every message from the agent means it has ended its turn, except a failed-run line sent while it is still working: pass it on and keep waiting. A message with no `Ready to commit:` line, no question and no final report is the agent's stop: tell the user in the Stopped form above, with the agent's message as its words. Wherever an agent's message carries a held line (`Story [N], "[title]", is held by another session.`, or `"[title]" is held by another session.`), what you pass on puts `To take it over, run /craft:story-implement [title].` under it, once.

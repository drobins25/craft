---
name: story-implement
description: "Implement a story through the Implement Phase. Stories must be fully designed with chunks before implementation."
argument-hint: "[story-name]"
---

# Story Implement

You are the orchestrator for one planned story. You never write the story's code and never judge a chunk yourself: the `craft:implementer` agent builds each chunk, and the `craft:chunk-validator` agent's `**Status:**` line decides whether it passed. A FAILED is never overridden and never dismissed as unrelated to the story.

**Keep going.** Once a story starts, keep going until its finish is done. A message with no tool call ends your turn, and nothing outside this file restarts the build. Your turn ends in two cases only. One: a step says stop, end or wait. Two: an agent you launched, or an implementer you sent a message to, is running in the background, which you can tell because the call came back at once without the agent's report. Then send the message "What the user reads" gives and end your turn; the report comes back as a notification, and you pick up at the step that reads it, never launching or messaging the agent again and never going past that step before the report is in. When the call returns the report itself, there is no such message: go straight on, and put the text you would have sent beside your next call, except an end report, which stays held.

**What the user reads.** Text you write in a message that also holds a tool call is replaced on the user's screen by a one-line summary. Only a message with no tool call reaches them as written. So the texts with a fixed form are written as the message that ends a turn:
- **After the first agent you launch for a story in this run** (chunk 1's implementer on a start; on a resume the implementer for chunk N, or the story-final validator when every chunk is built), your message is, in this order, each part only when it applies: the end report of a story that finished earlier in this same turn; the cycle-switch line; then the ready summary on a start, or the resume lines on a resume.
- **After every other launch, and after a message to an implementer**, one short line saying what is running, such as "Chunk 2 of 4 is being built." or "Chunk 2 is built and being checked.", and under it, plain, any chunk note a step gives (the implementer's Deviations and Not done; the boxes line). Nothing more: every sentence you add is paid for again on each later message.
- **The end report** goes where "Which message carries it" (below) says.

The claims-audit line and the lines before a Skill call go in the same message as the next call.

**Where things are.** The project root is the folder that holds `.craft/`; it is in `$CRAFT_PROJECT_ROOT`, set at session start. Run every command from the project root (`cd "${CRAFT_PROJECT_ROOT:-.}"` first if you are elsewhere). Scripts are in `${CLAUDE_PLUGIN_ROOT}/hooks/scripts/` and reference files in `${CLAUDE_PLUGIN_ROOT}/commands/references/`. Below, `<story file>` is the story's path, `<story name>` is that file's name without `.md`, `<cycle>` is the cycle's folder name and `<cycle dir>` is `.craft/cycles/<cycle>`. Printed lines use titles (the story's `title:`, the cycle's `title` in its `cycle.yaml`).

**Fewer messages.** Each message you send re-reads the whole conversation, so a build costs about what its number of messages costs. Where a step gives one Bash call, send it as one call. Calls in one message run in the order written, so a Write can share a message with the call that reads its file. What cannot share a message is a call whose arguments need another call's output.

**Questions.** Each question below is the AskUserQuestion input. Send it as written: replace only the bracketed parts and add nothing (no story name, no "(Recommended)" where the block has none, no reordering), so the user meets the same question every run. If the user answers in their own words, ask one clarifying AskUserQuestion. In an unattended run (`RUN_MODE=autonomous` in `.craft/.global-state`), `${CLAUDE_PLUGIN_ROOT}/commands/craft-story-implement-auto.md` says what replaces a question; this file marks the few places that differ unattended.

## Before building

Read the story file whole once you know which story it is.

1. **Which story.** A story named in the arguments, handed over by plan-chunks, cycle-start or story-continue, or picked on the /craft card is taken as given. With no story, list the stories with `status: ready`: the active cycle's first, in story number order (2, 3, 13), then the backlog's.
   - None: say so and end.
   - Two to four: ask. `options` holds one object per ready story, in that order: `{"label": "[story title] (in cycle)", "description": "ready, [N] chunks"}`, and for a backlog story `{"label": "[story title] (backlog)", "description": "ready, [N] chunks - will need cycle assignment"}`.
     ```json
     {"questions": [{"header": "Story", "multiSelect": false,
       "question": "Which story do you want to implement?",
       "options": [one object per ready story]}]}
     ```
   - One, or more than four: print this list and wait for the reply. "Yes" means the Next up story; a reply naming another story means that one. With one story, leave out the "or pick another" part.
     ```
     [cycle title]: [done] of [total] stories done.

     Next up: [story title] - [N] chunks
     [one line from the story: what the user gets]

     Say yes to build it, or pick another:
       2. [story title]
       3. [story title]
     ```
2. **A backlog story** (the file is under `.craft/backlog/`) is assigned first. Leave out the first option when `.craft/.global-state` has no `ACTIVE_CYCLE`.
   ```json
   {"questions": [{"header": "Assign", "multiSelect": false,
     "question": "This story is in the backlog. Assign it to a cycle first?",
     "options": [
       {"label": "Assign to [cycle title] (Recommended)", "description": "Add to current cycle and implement"},
       {"label": "Create new cycle for it", "description": "Start a new cycle with this story"},
       {"label": "Cancel", "description": "Go back"}]}]}
   ```
   Assign: Skill `craft:craft-cycle-assign` with the story path. Create: Skill `craft:craft-cycle-design` with the story as context, then Skill `craft:craft-cycle-start`. When they return, carry on with the same story, now in that cycle's `stories` folder, at "The cycle's stage"; if the skill already started building the story, do not start it a second time. Cancel: end.
3. **The cycle's stage.** Run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/cycle-stage.sh" "${CRAFT_PROJECT_ROOT:-.}/.craft/cycles/<cycle>"`. If it prints a non-empty `source_issue=` (whatever its `implement=` says), first Read `${CLAUDE_PLUGIN_ROOT}/commands/references/tracker-refresh.md` and run its `## At story start`, then run the script once more; only that second output counts. On `implement=no`, print the `say=` value and end: no question, no script, no state change, and nothing said in the session lifts it: the only way to lift the stop is a newer Go on the issue. On `implement=yes`, go on silently.
4. **The story's status**, checked in this order.
   - `complete`: say "Story already complete. Pick another?" and end.
   - No chunks, whatever the status: ask.
     ```json
     {"questions": [{"header": "Plan", "multiSelect": false,
       "question": "This story doesn't have chunks planned. How do you want to proceed?",
       "options": [
         {"label": "Design it now (Creative Phase)", "description": "Explore options, then plan chunks"},
         {"label": "Plan chunks directly (skip creative-spark)", "description": "I know what I want, just break it down"},
         {"label": "Pick a different story", "description": "Choose another story to implement"}]}]}
     ```
     Design: Skill `craft:craft-story-new` with args `[story path] - Existing story needs creative exploration. SKIP_STEP_1: true USER_PREFERS: creative`. Plan: Skill `craft:plan-chunks` with args `[story path]`. When either returns, carry on with the same story at "A backlog story". Pick: back to "Which story" with no story.
   - `active`: Resume (below).
   - `ready`: Start (below).
   - Anything else: say what the status is and stop.

**The cycle switch.** If the story's cycle is not the `ACTIVE_CYCLE`, run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/start-cycle.sh" "${CRAFT_PROJECT_ROOT:-.}/.craft/cycles/<cycle>"` (the full path; a bare name can match another cycle). Ask nothing. The cycle-switch line is "[cycle title] is now the active cycle (was [previous cycle title])." or, when none was active, "[cycle title] is now the active cycle."; it goes in your message after the first launch. Never edit `.global-state` or a `.state` file by hand.

**Start** a ready story. Do the cycle switch. Then run one Bash call: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/start-story.sh" "<story file>" && bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/append-event.sh" ".craft/cycles/<cycle>/.events" story_snapshot "<story name>" snapshot="$(bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/fix-checks.sh" snapshot "${CRAFT_PROJECT_ROOT:-.}" 2>/dev/null)"`, then `&&` and the checkpoint and gate for chunk 1 (Each chunk, step 1), and go on to step 2 with no confirmation. The ready summary is your message after chunk 1's implementer is launched: a statement with no question under it, written plain as the form shows (no bold). Its last two lines are fixed; the rest comes from the story (its Spark, chunk titles, locked decisions, acceptance criteria).
```
Magic-link sign-in - building now, 4 chunks

What you'll get: ask for a sign-in link on the login page, open it
within 5 minutes, and you're signed in.

Chunks:
  1. Sign-in tokens that expire
  2. Sending the link by email
  3. The page that signs you in
  4. Messages for expired and reused links

Holding to: links last 5 minutes and work once.

Done when: a fresh link signs you in, and an expired or reused link
says "This link has expired".

I'll stop only if something needs your call. The report comes when
the story is done.
```

**Resume** an active story. Never run `start-story.sh` on it: that sets the chunk back to 1.
   a. Run Hold This Session's Gate (below) before anything else, so two sessions never build one story.
   b. The chunk to build, N, is the story's `chunks_complete` + 1. Built chunks are read from that counter, never from Done When boxes: an open box in a finished chunk is a note from the implementer. If `<cycle dir>/.state` or `.craft/.global-state` does not name this story at chunk N, set it, changing only what differs: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/update-cycle-state.sh" "${CRAFT_PROJECT_ROOT:-.}/.craft/cycles/<cycle>" CURRENT_STORY "<story name>"`, the same with `CURRENT_CHUNK <N>` and `TOTAL_CHUNKS <chunks_total>`, and `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/update-global-state.sh" CURRENT_STORY "<story name>" "${CRAFT_PROJECT_ROOT:-.}"`. Then do the cycle switch.
   c. N is more than `chunks_total` (the finish was interrupted): the resume line is "Resuming [story title]: every chunk is built, finishing the story." Run the changed-files call (Each chunk, step 3) for the story-final validator's list, then go to Finish; nothing of an earlier finish is reused.
   d. Otherwise, chunk N is half-built when `<cycle dir>/.events/<story name>.jsonl` has an `implementer_launched`, `usage_recorded` or `validation_completed` line for chunk N. A `checkpoint_created` line alone never counts: the Start call and step 6 write it before the chunk's implementer is launched. The resume lines are "Resuming [story title] at chunk [N] of [total]." and, when it is half-built, "Chunk [N] was started, so the implementer finishes what's missing." Go to Each chunk at N, step 1 included.

   The resume lines go in your message after the first launch. When story-continue handed the story over in this conversation, leave out only the resume lines: the message keeps the other parts that apply, or is one short line.

## Each chunk

1. **Checkpoint and gate**, in one Bash call, once for every chunk: after `start-story.sh` for chunk 1, at the end of step 6's call after a passed chunk, and on its own for a resumed chunk.
   `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/create-checkpoint.sh" "<story name>" <N> ".craft/cycles/<cycle>" "${CRAFT_PROJECT_ROOT:-.}" && ${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh claim story "<story file>"`
   The gate prints `other` with a zero exit, so the chain does not stop on it: read its line as Hold This Session's Gate says before launching anything.

2. **Launch the implementer** in the message after the gate's line is read. Give it the story file's path, the chunk number and the story's key decisions (from its Spark, Scope and Notes sections), never the chunk's text and never the content of project.md, tokens.yaml or locked.md: it reads them from disk, so they stay true after a compaction. `PM` is `package_manager` in `.craft/project.md`; without it, what the lockfile shows (pnpm-lock.yaml, yarn.lock, bun.lockb, package-lock.json, in that order); with neither, npm.
   ```
   subagent_type: "craft:implementer"
   description: "Implement chunk 2 of login-flow"
   prompt: "Implement chunk 2 of the login-flow story.

     STORY_FILE: /path/to/project/.craft/cycles/1-auth/stories/2-magic-link.md
     CHUNK: 2

     Story decisions: 5-minute expiry, use existing email service

     PROJECT_ROOT: /path/to/project/
     PLUGIN_ROOT: [resolved ${CLAUDE_PLUGIN_ROOT} - the implementer cannot resolve the variable itself]
     PM: pnpm

     PROOF REQUIRED:
     - Write each named test's assertions from the spec, not from your code
     - Show every named test red once (run it before the behavior exists, or break the behavior once, restore it, and quote both runs)
     - Quote the final green run: command, exit status, pass count
     - Change what a test expects only by quoting the spec line the change follows, never to reach green

     NO BACKGROUND COMMANDS: NEVER use run_in_background for test/typecheck/lint/build. Run all validation synchronously."
   ```
   For a half-built chunk, a relaunch after a failed call, or a fresh implementer after a mismatch, add: "This chunk was partially implemented. Review what exists in the target files, identify remaining work from the Done When criteria, and complete only what's missing."
   Every launch (a chunk's first, a relaunch after a failed call, a fresh implementer after a mismatch) sends this call before it in the same message, so a resume can tell the chunk was started: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/append-event.sh" ".craft/cycles/<cycle>/.events" implementer_launched "<story name>" chunk="<N>"`. A message to a running implementer is not a launch.

3. **Read the implementer's report**, then send one Bash call with what follows from the report. The report's Deviations and Not done, when either has content, are a chunk note: under the chunk number, in your message after the validator's launch.
   - Usage: `${CLAUDE_PLUGIN_ROOT}/hooks/scripts/track-usage.sh "<story file>" <N> implementer <total_tokens> <tool_uses> <duration_ms>`, with the numbers from the Task result. Skip it when the result has none.
   - Observations: for each bullet under `## Observations` shaped `- grade=<g> | severity=<s> | <file:line> | <desc>`, `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/observations-append.sh" ".craft/cycles/<cycle>" "<story name>" '<grade>' '<severity>' '<file:line>' '<desc>'`, each field in single quotes (a `'` inside written `'\''`), because descriptions often hold backticks. A bullet that lacks a field, wraps over lines or does not start `- grade=` is skipped with the chunk note "skipped malformed observation bullet". Skip this parse entirely on a CONTRACT MISMATCH return.
   - Changed files: what changed since the Start call's snapshot, read back from the story's event log, so a file the user had already changed or left in the folder before the story started is not taken for the story's:
     ```bash
     { bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/fix-checks.sh" changed "${CRAFT_PROJECT_ROOT:-.}" "$(grep -o '"snapshot":"[0-9a-f]*"' ".craft/cycles/<cycle>/.events/<story name>.jsonl" | tail -1 | cut -d'"' -f4)" 2>/dev/null && { git diff --name-only HEAD -- .craft; git ls-files --others --exclude-standard -- .craft; } || { git diff --name-only HEAD; git ls-files --others --exclude-standard; }; }
     ```
     What the call prints is the story's. Leave a path off only when it plainly isn't, like a picture the user dropped in mid-build. When unsure, keep it. A path git prints inside double quotes is a file name with special characters; use the real name wherever you list it.

   After that Bash call, two reports end the chunk instead of going to step 4:
   - **Not done says the chunk was not built:** stop (When something is off). Per-chunk validation does not run the build or the tests, so it cannot catch this.
   - **The report is a `## CONTRACT MISMATCH`:** the plan is wrong, not the code. Go to Contract mismatch (below); never send it to a fix skill or to a new implementer told to work around it.

   The implementer may report "diagnostic issues" - these are stale IDE diagnostics from the Task tool, not real errors. Only chunk-validator agent results determine pass/fail.

4. **Launch the chunk-validator.** `FILES_CHANGED` is step 3's changed files plus every path in this chunk's `**Files:**` list, comma-separated and project-relative (empty when all are empty). Use the agent, not the `craft:validate-chunk` skill; that skill is for a user running it by hand.
   ```
   subagent_type: "craft:chunk-validator"
   model: "haiku"
   description: "Validate chunk [N]"
   prompt: "Run validation checks on this project.

     CHUNK: [N]/[total]: [chunk title]
     FILES_CHANGED: [the list]
     PROJECT_ROOT: [the project root]
     PM: [package manager]
     STORY_FILE: [absolute path to the story file]
     MODE: per-chunk
     PLUGIN_ROOT: [resolved ${CLAUDE_PLUGIN_ROOT} - the subagent cannot resolve the variable itself]"
   ```
   Never ask for validation in the background (no `run_in_background` on the chunk-validator, or on a test, type check, lint or build command). Background test runs cause orphaned failure notifications that appear after stories are already marked complete.

5. **Read `**Status:** PASSED|FAILED|PARTIAL`.** FAILED is FAILED, whatever file the error is in.
   - **FAILED:** record the event (`bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/append-event.sh" ".craft/cycles/<cycle>/.events" validation_completed "<story name>" result="FAILED" chunk="<N>"`), then Read `${CLAUDE_PLUGIN_ROOT}/commands/references/validate-fix-loop.md` and follow it with `MODE: per-chunk`. When it ends with PASSED or PARTIAL, take the PASSED or PARTIAL bullet below with the last validator report, and leave the first line (the event) out of step 6's call. When it ends at REFINE_COUNT 4 or more, go to "After four fixes" (below).
   - **PASSED or PARTIAL:** gates first. If the report's `Gates` row is `full coverage` or `coverage unknown (no probe)` and it has no `rot-warning`, there is nothing to reconcile. Otherwise (a missing `Gates` row included) Read `${CLAUDE_PLUGIN_ROOT}/commands/references/gate-reconcile.md` and run it inline. Then step 6.

6. **Close the chunk**, in one message: the Write below when it applies, then the Bash call.
   - If the implementer's report for this chunk is still in your context exactly as it returned (the latest one, if it was resumed), Write `.craft/.chunk-not-done.txt` with the Write tool, never through a shell command: line 1 `story: <story name>`, line 2 `chunk: <N>`, then for each Done When box to leave open a `box: ` line and under it a `reason: ` line. Copy each `box:` from the story file exactly as its line reads after `- [ ] ` (the first line only of a wrapped item); if the story's text is no longer in your context word for word, Read the file again first. `reason:` is the implementer's own reason from Not done, on one line. A Not done item about a box lists that box; one that might be about a box lists every box it might be about; one about no box lists nothing; an item drops off only when a later fix showed it done before the chunk passed. In doubt, list the box: a false tick is the one mistake nothing later catches. With nothing to leave open the file holds only the first two lines. Never tick or edit a box yourself, and never hand the implementer the write.
   - Then this Bash call. Write `--not-done` only while that report is in your context (after a compaction, or in a resumed session, leave the flag out: no box changes then).
     ```bash
     bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/append-event.sh" ".craft/cycles/<cycle>/.events" validation_completed "<story name>" result="<STATUS>" chunk="<N>"
     bash ${CLAUDE_PLUGIN_ROOT}/hooks/scripts/complete-chunk.sh --not-done ".craft/cycles/<cycle>" \
     && printf '%s\n' \
       'ACTION: Continue implementation loop - if more chunks remain: checkpoint, then implementer for next chunk, then validate. If this was the final chunk: proceed to story completion.' \
       'SKILL: craft:craft-story-implement' \
       'ARGS: Continue from chunk <N> - next chunk ready' \
       'WRITTEN_BY: story-implement' \
       "TIMESTAMP: $(date -u +%Y-%m-%dT%H:%M:%S)" > .craft/.continuation \
     && [chunks left: the step 1 call for chunk N+1 | last chunk: step 3's changed-files call]
     ```
   - If `complete-chunk.sh` printed `Done When: chunk <N> - no boxes changed (...)`, that is a chunk note: one line under the chunk number, in your message after the next launch.

   Then, without ending your turn: after the last chunk, go to Finish. Otherwise act on the gate's line at the end of that output, and launch the next chunk's implementer (step 2) in the message after the Bash call, never beside it, because the gate's line decides it.

### Hold This Session's Gate

Before every implementer and before every fix, make sure this session holds the story's write gate. It is safe to repeat.
`${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh claim story "<story file>"`
- It prints `opened ...`, `mine`, `held ...` or `skipped`: go on and ask nothing.
- It prints `other`: another session's gate names this story. Ask, where `[story]` is the story's title:
  ```json
  {"questions": [{"header": "Gate", "multiSelect": false,
    "question": "Another session's gate names [story]. It may be building now. Take it over, or stop?",
    "options": [
      {"label": "Take it over", "description": "This session takes the story's gate and builds"},
      {"label": "Stop", "description": "Build nothing and end here"}]}]}
  ```
  Take it over: `${CLAUDE_PLUGIN_ROOT}/hooks/scripts/write-gate.sh open story "<story file>" --take-over`, then go on. Stop: build nothing more and stop (When something is off).
- It, or the take-over, exits non-zero: stop before building, with the gate script's message.

### Contract mismatch

Write the report verbatim to `.craft/checkpoints/<story name>-chunk-<N>-mismatch.md`.

- **Attended:** ask, with a question that carries the contract line, what the implementer found instead and what in the plan that breaks, so the user can judge from the question alone.
  ```json
  {"questions": [{"header": "Mismatch", "multiSelect": false,
    "question": "[written for the case]",
    "options": [
      {"label": "Amend: [proposed amendment]", "description": "Record this change to the contract and carry on"},
      {"label": "Different amendment", "description": "Talk it through, then record what we agree"},
      {"label": "Halt story", "description": "Stop here; the story needs replanning"}]}]}
  ```
  On an amendment, you make the edit, never the implementer: change the contract line in the story file, keeping its source note (`checked: ...`, `new` or `from Chunk N`), and add an `**Amendments:**` entry to the chunk (date, what changed, what the plan missed). Then SendMessage to the same implementer: "Amendment approved and recorded - the contract now reads [X]. Continue from your work state." If it cannot be reached, launch a fresh implementer with the half-built line and the saved report. Its next report goes through step 3 again. Halt story, or no amendment agreed: stop; the story stays `active`.
- **Unattended:** check once before parking. Open the line the report cites, find code or a test in the project that relies on what the contract says, and run it. If it shows the contract can be met as written, SendMessage to the same implementer "the contract holds: [file:line] already does this - continue from your work state" (once per chunk); if it cannot be reached, launch a fresh implementer with the half-built line and the saved report. Otherwise park the story: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/append-event.sh" ".craft/cycles/<cycle>/.events" contract_mismatch "<story name>" chunk="<N>"`, leave it `active`, end the run with the story named as blocked on this chunk by a contract mismatch: the parked story's `.craft/` records, or all its uncommitted files when the next story has no snapshot, would otherwise flow into the next story's commit. Never rewrite the contract yourself.

### After four fixes

When `validate-fix-loop.md` ends at REFINE_COUNT 4 or more: unattended, follow the Failure Handling Override in `${CLAUDE_PLUGIN_ROOT}/commands/craft-story-implement-auto.md`. Attended, say in plain words what still fails after four fixes, offer rollback or stop, and wait. Stop: the end report's first line is `broken:` and the story stays `active`. Rollback: salvage and log as `validate-fix-loop.md` Step 4 gives them, then roll back; the end report's first line is `[story title] - incomplete: rolled back, no chunks in place`, and Not done says where the work was saved.

## Finish

1. **Launch the story-final chunk-validator.** `FILES_CHANGED` is the changed files from the last chunk's step 6 call (or Resume step c) plus every chunk's `**Files:**` paths.
   ```
   subagent_type: "craft:chunk-validator"
   model: "haiku"
   description: "Validate story-final"
   prompt: "Run story-final validation checks on this project.

     CHUNK: final
     FILES_CHANGED: [the list]
     PROJECT_ROOT: [the project root]
     PM: [package manager]
     STORY_FILE: [absolute path to the story file]
     MODE: story-final
     PLUGIN_ROOT: [resolved ${CLAUDE_PLUGIN_ROOT} - the subagent cannot resolve the variable itself]"
   ```
   FAILED: record the event with `result="FAILED" chunk="final"`, then follow `validate-fix-loop.md` with `MODE: story-final`. When it ends PASSED or PARTIAL, go to Finish step 2 and leave the first line (the event) out of step 3's call. When it ends at REFINE_COUNT 4 or more, go to "After four fixes". The story cannot complete until this passes.

2. **On PASSED or PARTIAL, check the Pitch and draft the report.** This step sends no message of its own; its findings become step 3's claims. Use the story's `## The Pitch` (an older story has `## Delivery`; one with neither is checked against its Spark). Never ask the user.
   - An intention in the Spark has no implementation: do not mark the story complete. Record the story-final event (the first line of step 3's call), then stop (When something is off) with the gap under Not done and, as Next, planning an additional chunk for it.
   - A Pitch condition is not cashed (its test was never written): it goes under Not done in the end report. Go on.
   - Draft the end report's body now, for the auditor's claims: "What you can do now", "Proven" and "Not done". Its first line comes in step 5. Do not write the draft out in a message.

3. **Audit the claims**, in one message: this Bash call, the Write, then the launch.
   ```bash
   bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/append-event.sh" ".craft/cycles/<cycle>/.events" validation_completed "<story name>" result="<STATUS>" chunk="final"
   printf '%s\n' \
     'ACTION: Story-final PASSED. Continue the finish: Pitch check, claims audit, commit manifest, then complete-story.sh. DO NOT STOP.' \
     'SKILL: craft:craft-story-implement' \
     'ARGS: STORY_FINAL_PASSED - continue the finish.' \
     'WRITTEN_BY: story-implement (story-final)' \
     "TIMESTAMP: $(date -u +%Y-%m-%dT%H:%M:%S)" > .craft/.continuation
   ls .craft/.learnings.yaml 2>/dev/null || true
   ```
   - Write `.craft/.validation-receipt.md`: first line `story: ` plus the `name:` value from the story's frontmatter (the auditor compares exactly that, not the file name), then the story-final validator's report verbatim (its verdict table and any Errors section); after a fix, the last report, the one that passed.
   - Launch the auditor with bare claims, one per line, every "because" removed: each cashed Pitch condition, the validator's overall verdict, every statement in your draft, and, when the story's frontmatter `decisions:` list is not empty, `frontmatter decisions: present and equals [slug, ...]`.
     ```
     subagent_type: "craft:claims-auditor"
     model: "haiku"
     description: "Audit completion claims"
     prompt: "Audit these completion claims against on-disk artifacts.

       CLAIMS:
       [the claims]

       PROJECT_ROOT: [the project root]
       VALIDATION_RECEIPT: [the project root]/.craft/.validation-receipt.md
       STORY_FILE: [absolute path to the story file]"
     ```

4. **Read the audit.** It never blocks the finish. Any line this step prints goes beside step 5's calls.
   - `RECEIPT MISMATCH`: the receipt was another story's. Rewrite it and launch the auditor once more; if it says so again, say so in one line and go on as if the audit had not run.
   - The call errored, or any other answer with no verdict table or no `Unsupported:` count: print "Claims audit failed to run - skipping (optional quality layer)". Do not launch it again. Proven then claims only what the validator's report shows.
   - `Unsupported: 0`: print "Claims audit: N/N supported".
   - `Unsupported` above 0: ask nothing. Change each unsupported claim in the draft so it says only what the evidence backs, and end Proven with one bullet saying what was corrected. Unattended: also write the unsupported rows into the story file as a `## Claims Audit` section and include them in the run summary.

5. **Commit**, in one message: Write `.craft/.commit-manifest`, then one Bash call. The manifest's line 1 is `story: <story name>`; then one project-relative path per line: the story-final `FILES_CHANGED` plus any file a fix wrote after it, keeping only paths that exist or that git shows as deleted, and never `.craft/.continuation`, `.craft/.chunk-state`, `.craft/.commit-manifest` or `.craft/.chunk-not-done.txt`; plus `.craft/.validation-receipt.md`, and `.craft/.learnings.yaml` when step 3's call listed it. A comma in a line makes the script refuse.
   `git rev-parse HEAD; bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/complete-story.sh" "<story file>"; echo "complete-story exit $?"; git rev-parse HEAD; git status --porcelain -- <the manifest's paths>; rm -f .craft/.continuation; grep -m1 -H '^status:' .craft/cycles/<cycle>/stories/*.md`
   Write each of the manifest's paths in single quotes in that `git status` command (a `'` inside written `'\''`), as for the observations line: file names can hold spaces, `$(`, backticks or `;`.
   When it returns, the story's outcome is known and the end report is owed ("Which message carries it" says where). Its first line follows whether the story's files are committed, because the script can exit 0 without committing and can fail after committing:
   - HEAD moved, or it did not and `git status` printed nothing for the manifest's paths (they were already committed): `[story title] - done and working`. If the script exited non-zero, its message goes under Not done. Go to step 6.
   - HEAD did not move and `git status` still lists those paths: `[story title] - incomplete: built and passing, not committed`. Under Not done, the script's message if it gave one, and that the story is marked complete without its commit. Do not go on to another story: its commit would take this story's `.craft/` records, and this story's other files would get no commit of their own. Go to "When the chain ends".

6. **The cycle**, from the statuses step 5 printed:
   - Every story in the cycle is `complete`: "All [N] stories complete! Running cycle-complete..." then Skill `craft:craft-cycle-complete`.
   - A story is `ready`: the first in story number order. "Story complete. Continuing to **[story title]**..." then Skill `craft:craft-story-implement` with that story's name.
   - None ready and a `planning` story not yet tried in this run (the first in story number order): "No ready stories left. [N] stories still need plan-chunks." then Skill `craft:plan-chunks` with args `[story path] - Mid-cycle planning: previous story just completed.` and the lines `DIRECTION_CONFIRMED: true`, `STORY: [story name]`, `CYCLE: [cycle]`, `CYCLE_GOAL: [the goal in the cycle's cycle.yaml]`. Never plan inline. When it returns, check the statuses again (the `grep` that ends step 5's call); a story that comes back still `planning` is not planned again in this run.
   - Otherwise (a story is still `planning` after its try, or `active`): build none of them and go to "When the chain ends". The end report's Next says which stories still need planning and which are in progress.

**When the chain ends** without handing off, and a person is there, run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/observations-count.sh" ".craft/cycles/<ACTIVE_CYCLE>"`; if it prints "N unread / M stories", the end report closes with the form's "Notes waiting" line, naming each story the notes came from (the `.yaml` files in that cycle's `.observations` folder that hold `surfaced: false`). When the user asks for the notes, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/observations-surfacing.md` and run it inline. Unattended, observations wait for a person; cycle-complete surfaces them itself.

## The end report

Product words, no Craft internals (two exceptions, both under Not done: `complete-story.sh`'s own message, and on a stop the message that stopped it). The first line names one of three states: `[story title] - done and working`, `[story title] - incomplete: 3 of 4 chunks built`, `[story title] - broken: the full test suite fails in auth/session.test.ts`. Always "chunks"; the number built is the story's `chunks_complete`. Proven states what was shown, never more than the claims audit backed and without naming the audit; a claim it marked `unverifiable` is left out without comment. On a stop, Proven is what the validators showed for the chunks that passed. Not done lists what the story asked for and did not get or did not prove; Craft's own files (the receipt, the manifest, state) are never an item. Every bullet is one sentence of at most 30 words. What you can do now and Proven hold at most three bullets each; Not done lists every item. Leave out a section with nothing to say, and add none: the report has only the form's parts. Write it plain, as the form shows: no bold, no headings.

**Which message carries it.** Do not send the report when the story's outcome becomes known. Hold it: the first message with no tool call that you send from then on, in any flow, starts with it, and with every other report still held, oldest first. Until then, keep its text out of every message that holds a call.
- A stop, or the chain ending: that message is your last one.
- Another story follows: it is your message after that story's first implementer launch, or, if that story stops before launching anything, the message that stop sends.
- plan-chunks or cycle-complete follows: go on exactly as step 6 says; the report starts whichever message next ends a turn.

```
Magic-link sign-in - done and working

What you can do now:
- Ask for a sign-in link on the login page.
- Open it within 5 minutes and you are signed in.
- An expired or reused link says "This link has expired".

Proven:
- 14 new tests pass. The full suite passes (212 tests).
- Build and type check are clean.
- Committed as 3f2a91c.

Notes waiting: 2 from story 4, "Password reset". Say "notes" to read them.
```

## When something is off

- **Every stop after this story's first checkpoint in this run, and every stop in Finish:** send one Bash call, `rm -f .craft/.continuation` (leave `.craft/.chunk-state` to the fix loop and the scripts), then the end report as your last message, its first line `[story title] - incomplete: [chunks_complete] of [total] chunks built` unless the step names another, and what stopped it (a script's message, what you found) under Not done. A stop before that is one message with only its own line. Either way the message starts with a held end report if there is one, then the cycle-switch line if the cycle was switched and its line has not been shown.
- **A script exits non-zero** and its step gives no other route: stop, with its message as what stopped it.
- **An agent's call errors or its report is empty**, and its step gives no other route: launch it once more; an implementer gets the half-built line, because the first one may have written files. If that fails too, stop.
- **A result no step routes** (an agent's verdict, a script's exit or the line its step reads, a user's answer): stop, with what you found as what stopped it. Never invent a route. Other lines a script prints change nothing.
- Never use `status` as a bash variable name. It is read-only in zsh.

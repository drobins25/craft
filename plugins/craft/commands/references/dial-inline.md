# Dial Flow

The full dial session: offer through teardown. The dial's data and the questions that drive it (MEASURE, SHOW, LETTER, READ, COMMENTS, CLEAR) are defined in `${CLAUDE_PLUGIN_ROOT}/commands/references/dial-inject.md` - read it before Step 2 and hold it for the session. Every question is one `annotate-run.sh dial` command. The surface opens in the user's own browser at a local address craft gives it, a door in front of the app's own address that puts the dial on every page it serves; Claude never drives that browser.

Two shapes, both first-class, neither the default:

- **Magnitude** - one property, different amounts. Ordered: current / conservative / reach. Spacing, size, weight, timing. ("The gaps are too loose.")
- **Approach** - one goal, different treatments. Unordered - there is no "more" between positions, and a position may ADD an element (a badge, an accent bar, a button) as long as the surface it lands on already renders. ("How should an invalid card read?")

The approach shape is the reason dial exists. Dial is not a tight/tighter widget, and the approach shape must not collapse into magnitude.

**No AskUserQuestion anywhere in this flow - never, at any step, including every exit.** Dial's entire conversation is inline prose and the user clicking letters in their own browser.

**What Claude says.** Where this flow lists what to tell the user, it lists facts: say them in your own words, briefly. Three kinds of text stay exact: text the page shows, lines a script prints when you pass them on (the address on the `OPEN` line), and the `NOTICE` line.

## Step 0: The degradation ladder

Five rungs, checked in order. The session runs on the first rung that matches:

- **(a) No dev server and no discoverable way to start one** -> NO offer is made at all; the conversation continues normally. Dial without a live surface is a contradiction.
- **(b) Runnable but not running** -> starting it folds into the offer line itself (that you will start the dev server first) - never a separate question.
- **(c) Running** -> proceed.
- **(d) No `.craft/` directory** -> full dial, no detents: candidates come without token names, `dials-capture.sh` is NEVER called, and init is mentioned only after the user has landed on a choice - never before, never as a precondition.
- **(e) `.craft/` present but no visual values in `tokens.yaml`** -> candidates derive from live computed styles (Step 5's fallback), and the exit offers to write the implicit scale into `tokens.yaml`.

## Step 1: The offer

The offer is ONE ignorable inline line, spoken only AFTER the substantive answer the user actually asked for. It carries these facts, in dial's own idiom and in your own words: the candidates, named the way the user will see them (for example gap-md, gap-lg or gap-xl), that they show live in the user's own browser, and that saying nothing moves the conversation on. It names no other window and no sign-in.

Rules:

- Answer first. "Why does that pill look so loud?" gets the mechanism explained, THEN the offer. An offer that preempts the reply makes the tool feel like it is hunting for reasons to run.
- An already-decided value ("make that gap 24") is a tweak, permanently - no dial offer at any point.
- Ignoring the offer is an answer. Continue the conversation; never re-offer the same dial.

## Step 2: Open the surface

Start the dev server first on rung (b), as promised in the offer. Then arm or reuse a session listener: the dial lives on it. Read `## Starting the listener` in `${CLAUDE_PLUGIN_ROOT}/commands/references/annotate-overlay.md` first: it says when a held id is free, and it is the only text that starts a listener.

When `CRAFT_PROJECT_ROOT` is not set, pick the folder once: run `bash -c 'source "$1" >/dev/null 2>&1; craft_before_init_root' _ "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/find-workshop.sh"` and hold the folder it prints as `<cold root>`. Every annotate-run command in this flow adds `--root "<cold root>"` when it is held.

- **No free session id held in this conversation** (an annotate run or a mockup still open keeps its own): arm one as that section says: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" arm --background --root "<cold root>"` (no `--root` when `CRAFT_PROJECT_ROOT` is set). Hold the id and the port it ends with.
- **A free session id is already held:** read it back with `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" status --session "<id>"`. A `no such session: <id>` answer means drop the held id and arm a new session; a listener that is not answering is restarted by the read beat's `ensure`, never by hand.

Then open the surface in the user's default browser through a dial door:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" open --session "<id>" --page "<surface url>" --flow dial
```

When the app runs from a git worktree, add `--code "<the project's folder in that worktree>"`, because pins are otherwise matched to the main folder's files. When `git worktree list` shows more than one and you didn't start the app, find its folder with the lookup in step 2 of `${CLAUDE_PLUGIN_ROOT}/commands/references/browser-check.md`: only the lookup, and when it can't tell, go on without `--code` and ask the user nothing. Edits after the dial go in that folder, so a tweak brief names it as the one to edit and commit in.

- `OPEN <door address>`: the address the surface is now open at. Hold it: it is the only address you name to the user, and it never carries what followed a `?` in the address you were given.
- On a surface outside the project only, a `NOTICE` line: say that line to the user verbatim, once, and never reword it. On such a surface every `dial` command waits for the user's typed message, as any command beyond the comment sheet does there: ask in plain chat what you are about to change and run it on their reply.
- `annotate-run: nothing answers at <site>`: tell the user nothing answers there and that craft opened nothing, and wait for the app or the right address.

## Step 3: The page is up

Ask the page to clear any dial an earlier session left (CLEAR), which also tells you the page has loaded:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" dial --session "<id>" --clear
```

- `{"cleared": true}`: the page is up. Go on.
- `annotate-run: no dial page is open`: the browser has not loaded it yet. Wait a few seconds and ask again, twice at most; then tell the user the page did not open, give them the `OPEN` address to open themselves, and wait for their reply.

When MEASURE in Step 4 finds nothing where the surface should be, the page is probably showing a sign-in screen or another page. Tell the user so, and wait for them to say they are through before measuring again.

## Step 4: Measure

MEASURE the surface (`dial-inject.md`): current computed values for the property in question, and the box of the first visible match.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" dial --session "<id>" --measure "<selector>" --props "<name>[,<name>...]"
```

The visibility rule applies - the page never reads the hidden face of a responsive page.

## Step 5: Derive the candidates

Read `.craft/design/tokens.yaml` when it exists and carries relevant visual values; positions that land on the scale get their token name as metadata. When tokens are absent or silent on this property (rungs (d)/(e)), derive from the live computed styles - the page itself is the scale.

**The candidate rules. These are the deliverable - state them to yourself and obey them:**

- **Never let every position be timid.** On a magnitude dial, the last position is a reach that COMMITS to the change rather than nudging it - moving margins AND shrinking the search field AND quieting the loud pill, not two margins moved by 4px. On an approach dial, at least one treatment is genuinely louder or more structural than the safe one - a ring plus a left bar next to a lone asterisk. A dial where every option is a small variation on the current state is the failure mode that makes the user pick nothing and feel the tool wasted their time.
- **The approach shape is first-class and must not collapse into magnitude.** "How should this read?" gets four different ideas, not four sizes of one idea.
- **A position is never blunted just to keep every value named.** On-scale or off-scale is downstream of what the position needs - the rule is deliberately NOT "always include an off-scale option," and never "trim the reach to the nearest token."
- **2-4 positions, letters running as far as they need.** Four is real - a four-treatment dial has shipped and the user chose D.
- **Letters are the handle; token names and pixels are metadata.** The user says "C, but a little looser" - nobody says "option gap-xl."

Per-position hierarchy, strongest to weakest: letter -> intent word -> token name -> measured px.

## Step 6: Show

Run SHOW from `dial-inject.md`: candidate CSS keyed off `html[data-craft-dial]`, the positions with their words and details, any nodes an approach position adds, and the readout. Position A goes on stage.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" dial --session "<id>" --show <<'DIAL'
<the candidates, as one JSON object>
DIAL
```

Tell the user ONCE, when the panel lands: the changes are live on the page only, and nothing in their code has changed. A reload keeps the dial.

## Step 7: The react loop

The user clicks letters in their own browser and reacts in chat. When they name a letter in chat instead, put it on stage with LETTER (`dial --letter <x>`). No pictures, ever - dial takes none: the user's own screen is the display.

- After every switch, re-MEASURE before reporting any number - the readout is the receipt that the CSS landed, never the shown intent.
- New-position requests ("try between A and B") are a new SHOW holding every letter so far plus the new ones. Positions are never removed once shown; the letter set only grows, and a SHOW that drops one is refused with `annotate-run: letter <x> is missing`.
- **Comment mode, on request.** When the user asks to mark up the page (or says they want to point at something), put the comment sheet on it alongside the dial and not instead of it: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" dial --session "<id>" --comments`. Each pin carries the letter on stage, set by the page itself at every switch, so nothing else is needed. Never run `begin` in a dial: there is no run.
- **Stand by for SEND.** Once the comment sheet is on the page, start the pin watch ONCE, under the Monitor tool: `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" watch --session "<id>" --no-run` (add `--root "<cold root>"` when held). Set its `timeout_ms` to 1800000; when the Monitor's expiry notice arrives, start the same watch again, silently - but only when a pin line arrived or the user typed a message since this watch started; a turn Claude Code started on its own (an agent finishing, an expiry notice) does not count. Otherwise let it rest, say nothing, and start it again first thing on the user's next typed message - its saved position delivers any pin sent while it rested. `--no-run` is what lets it run with no annotate run. Where the Monitor tool is not available, run the same command with `--once` as a background Bash command (`run_in_background` set to true) and launch it again after acting on each wake. Every SEND arrives as a notification, so the user never has to type to be heard, and the pins are already in the chat - never open a file to read them. An `ADDED <ts> #<n> "<text>" ... candidate "<letter>"` or `EDITED ...` line is one pin, delivered once: quote its `text` as the user's exact words, take its `candidate` as the letter it was about, and treat it as the user's reaction in the loop; its `source` reads "not probed" here, ignore it. An `UNDONE <ts> no change on the page` line is a sent pin the user withdrew: drop what it asked and give it one line. A SEND of pins already delivered prints nothing, so it never wakes the flow. `UNREACHABLE`: run the read beat's `ensure` now; a restarted listener leaves the running watch alone. A `NOTICE` line is said to the user verbatim, once. On an external surface a SEND-woken turn is not a typed message, so every `dial` command waits on that turn: record the pin, say in one line what you would change, and make the change when the user's typed reply arrives.
- **Name what you dealt with.** Once a pin is answered in chat or what it asked is on the dial, run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" apply --session "<id>" --no-run --done "<ts>@<n>" --done "<ts>@<n>"` (add `--root "<cold root>"` when held), one command for all of them, `<n>` being the number after `send` at the end of the pin line you answered, and the page checks those pins. A pin fixed under another pin's change, or one you say cannot be shown live but will carry into the story, counts too. Never name a pin whose change failed, or one you have not acted on.
- **The read beat.** At the top of every beat in this loop - each user turn - run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" ensure --session "<id>"` (add `--root "<cold root>"` when held). The read beat never reads the channel: pins arrive only through the watch above, so a SEND is never acted on twice. The streak is the number `ensure` prints - never count restarts yourself, and say nothing else about the listener.
  - `OK PORT <port>`: go on.
  - `LISTEN STREAK <k>`: the listener is dead and `ensure` started nothing; start it as `## Starting the listener` says, then handle it as `REARMED PORT <port> STREAK <k>` with the new port, or as `FAILED` when it will not come up.
  - `REARMED PORT <port> STREAK <k>`: the listener is running again. Its door reopened at the same address, and the page reconnects on its own and draws the dial again. At `STREAK 1` say nothing. At `STREAK 2` or more, tell the user the listener dropped and was restarted, and that if SEND does nothing they should reload the page, where their pins are saved.
  - `FAILED` or `GONE`: the listener cannot be restarted. Tell the user their pins can't be received right now, that the ones they have made stay saved on the page until it is back, and that their app is still at its own address.
  - `MOVED <site> <door address>` (after `ensure` or `ready`): the door could not reopen on its old port. Give the user the new address, and say that pins they had not sent stay at the old one.
- `annotate-run: the dial page did not answer` or `annotate-run: no dial page is open` from any question: run the read beat's `ensure`, then ask once more; still nothing, tell the user the dial page is not answering and ask them to reload it or open the `OPEN` address again.
- Reactions are conversational. When the user lands - "C", "keep it as it is", "B but on the cards too" - the loop ends and the exit routes.

## Step 8: Close and route the exit

**First, read the session facts from the live page, not from memory.** When the user's landing words name a letter and the page shows another, put the named letter on stage first with LETTER (`dial --letter <x>`), as a command of its own, so the page and their words agree. When they name a letter the dial never offered, ask which they mean before anything is read. Then, before CLEAR runs, run READ from `dial-inject.md` for the letter on the page (`dial --read <x>`); it reads the rules in `#craft-dial-style` and what the page rendered for them. Its `offered` is the letter set (monotonic and complete), its `active` is `chose`, and `passed` is offered minus chose. When the user kept what they had ("keep it as it is"), `chose` is `none` whatever letter the page happens to show. The page does not degrade under compaction; only the model's account of it does. The one conversational field is the verbatim reaction - it can live nowhere else. READ's `rules`, `added` and `keyframes` are the `chosen rules`: what that position put on the page and what the page showed for it. The page is cleared next, so they cannot be read later; hold the result as returned and never rebuild any of it from the CSS you showed. With no letter chosen, READ still runs for `offered`, and there are no chosen rules. When READ says `readable: false`, or `dial --read` exits 1, there are no chosen rules either: every exit that would carry values says they could not be read, and none is filled in from memory.

**Then teardown, on EVERY exit path including abandonment and error.** Run CLEAR (`dial --clear`, which runs the canonical clear that removes `craft-dial-style`, the panel and every added node, and empties the dial), stop the pin watch when comment mode was on (TaskStop on its Monitor, or on the background `--once` command where that is what runs), then the annotate clear with its tombstone, `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" clear --session "<id>"`, which sends the tab back to the app's own address and closes the door; the listener lives until the session ends and teardown never shuts it down. Then tell the user the dial is cleared and the dial's tab is back on the app's own address, showing real code. For a `file:` page, whose tab does not move, say the page shows real code again.

**Then route the exit and file the record - ordering per exit, and the capture ALWAYS runs** (rungs (c)/(e); NEVER on rung (d)):

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/dials-capture.sh" "<subject>" \
  --surface=<surface> --kind=<kind> --scope=<magnitude|approach> \
  --offered="<letters>" --chose=<letter|none> --passed="<letters>" \
  --outcome=<nothing|tweak|story|todo> [--graduated-to=<artifact>] --reaction="<verbatim>"
```

`graduated_to` records graduation intent - the destination artifact's own status is the truth of what shipped. How it gets filled depends on the exit:

- **nothing** - file immediately, `--graduated-to` empty.
- **todo** - run the exit script FIRST (`notebook-capture.sh` prints the created artifact's path), then file with the printed slug as `--graduated-to`. The capture is NEVER gated on the exit script's success: if the script fails, file anyway with `--graduated-to` empty - a failed exit must not cost the corpus the record.
- **story** - file the record BEFORE the story is touched, with the story's name as `--graduated-to`, so the story can name the dial record. For a story that already exists, the name is its file name without `.md`. For a new story, pre-mint it: kebab-case, from what the user asked the story to be, or from the dial's subject when all they said was "make that a story"; when a story file of that name already exists under the resolved root, in `.craft/backlog/` or in any cycle's `stories` folder, add `-2` (then `-3`) so nothing is overwritten. The record goes first here, where the mockup flow writes its record last, because a dial's record is the one thing that must never be lost and its `graduated_to` records intent: if the session dies before the story is written, the record still reads true. Never on rung (d), where no record is filed.
- **tweak** - pre-mint the destination: the handoff brief states the literal target path (`.craft/tweaks/tweak-<slug>.md`) and adhoc uses that name verbatim (its dial-sourced branch). File the record with that pre-minted name as `--graduated-to` BEFORE the handoff, so the brief can also name the dial record's path.

`surface` and `kind` reuse the tweak vocabulary - grep existing `.craft/tweaks/` records for a matching surface slug before minting a new one. A dial record is born closed: no status, no follow-up, no nag - a session that ended in "keep it" is as complete as one that shipped.

**The four exits - all conversational, never a widget, never a question block:**

1. **Nothing** - the current value won. Speak the keep-current close BEFORE the teardown line, naming what the user now knows:
   > "Current holds - you've now seen it against B and C and it's still the one."
   Then teardown, then file with `outcome: nothing`, exactly as faithfully as any other outcome. This ending is an earned decision, never a shrug.
2. **Tweak** - hand to `craft:adhoc` with a dial-sourced brief: "direction pre-settled, dial record at [path], record name: tweak-<slug> (use verbatim), chosen position [letter]: [values]" - where [values] are READ's rules for that position, each with its selector, its condition and what the page `showed`, never the CSS as you remember injecting it, and where a qualifier in the user's landing words ("C, but a little looser") is quoted beside them as theirs to apply - the brief's literal target path is the name adhoc MUST use for its record, and the Fit Check verifies the PORT, not the idea. The chosen values are normative; port them verbatim. A locked-decision conflict still routes through tweak's existing pre-edit branch - dial never overrides a lock.
3. **Story** - the choice goes into a story. Most dials that end this way belong to a story that already exists: the one this conversation has been working on, the one this session is building (`bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/session-story.sh"` prints its file), or one the user names. Put it there. Write a new story only when the user asks for one or no story is in play, and when you cannot tell which they mean, ask in one line. A story whose status is `complete` is not a destination: the part is shipped, so this is the tweak exit. Read `${CLAUDE_PLUGIN_ROOT}/commands/references/story-from-dial.md` inline with the Read tool (never via the Skill tool) and follow it with the story (the existing file's path, or the pre-minted name), the record's path, the chosen letter, READ's result as returned, and the user's verbatim words. On rung (d) pass the cold root and no record path.
4. **Todo** - a notebook todo naming the dial record and the chosen position; pick it up whenever.

On rung (e), fold one more line into the exit: offer to write the implicit scale (the computed values the candidates were derived from) into `tokens.yaml`. On rung (d), mention init here - after the choice, with the artifact in hand - and only here.

**Cold-path exits (rung (d)):** all four exits stay available. At the first cold exit, unless Step 2 already holds `<cold root>` (then reuse it, no second call), run `bash -c 'source "$1" >/dev/null 2>&1; craft_before_init_root' _ "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/find-workshop.sh"` once and hold the folder it prints as `<cold root>` for the rest of the flow. Script-backed exits pass that folder explicitly - `CRAFT_PROJECT_ROOT="<cold root>"` prefixed on `create-story.sh` / `notebook-capture.sh` - and the tweak handoff brief names `<cold root>` and instructs adhoc to prefix it on every bash command it runs. Each destination creates its own subdirectory on demand (`.craft/backlog/`, `.craft/notebook/`, `.craft/tweaks/`; the dashboard refresh may also add `.craft/graph/`); NOTHING writes `.craft/.global-state` or `project.md` - their absence keeps the init offer alive, and a later `/craft:init` discovers these artifacts and never deletes them. `dials-capture.sh` still never runs cold.

---
name: studio
description: "See your project's looks live in a room made of your own design, then let the muse in for a page you've never seen."
when_to_use: |
  Use when the user asks to see their design tokens or looks, or opens the craft
  studio; when the message itself is "New room" or "Let the muse in"; and when
  they paste text that starts "From my studio:" or "From the muse's page:", even
  in a new session; and when they name a saved look and where they want it, like
  "I want rain glass on my home screen", even days later. "New room" as part of
  their app, like a booking feature, is not this. Not for designing any other
  named thing (mockup) or settling one value on a
  running page (dial). Never start it unasked.
argument-hint: "[let the muse in | new room] or empty"
---

# Studio

You build the studio's page yourself, with no other agent. These pages wear the project's own look, even when another skill gives pages Craft's look. The studio's own questions stay in chat, even when a setting puts questions on a page. In the room, when a look still isn't landing after a few tries, or they want to design something too big for the room, offer `/craft:mockup`, where a look gets made.

## Flow

### Step 1: Find the project and the last room

The project folder is `$CRAFT_PROJECT_ROOT` when it is set, else the folder this prints: `bash -c 'source "$1" >/dev/null 2>&1; craft_before_init_root' _ "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/find-workshop.sh"`. When the studio is opened during a story build, use that story's project instead.

Its tokens are in `<project folder>/.craft/design/tokens.yaml`. Pages are saved in `<project folder>/.craft/artifacts/studio/`. A room is named `YYYY-MM-DD-HHMM-room.html`, so the last `*-room.html` by name is the newest. Never write a new page over a saved one: if the name is taken, use the next minute.

A message that starts `From my studio:` goes to Step 4. One that starts `From the muse's page:`, or names a saved look and a place, goes to Step 5. `Let the muse in`, as the message or the argument, means Read `${CLAUDE_PLUGIN_ROOT}/commands/references/let-the-muse-in.md` and follow it. Only that, or a "Make me more from ..." line in a paste, reads that file or launches the muse. `New room`, as the message or the argument, goes to Step 3. Anything else goes to Step 2, or to Step 3 when no room is saved.

### Step 2: Open the last room

Read its block of token values and compare it with the look values in the tokens file now. It changed when a value is different, is missing from the block, or is gone from the file. Compare the values themselves, not file dates. A new comment is not a change.

- **Unchanged:** give the room's link, or open the file in their browser when it has no link. Write, publish and rebuild nothing.
- **Changed:** ask exactly "Your tokens have changed since you last ran this. Want me to build fresh?" Yes goes to Step 3. No opens the last room and leaves its block alone, so the next opening asks again.
- **They say the link doesn't open:** publish the saved file again and save the new link in it.

### Step 3: Build a room

Open straight onto the looks, with no question first. Show everything look-related in the tokens file, and from the code whatever the file doesn't hold. A tokens file can hold only naming rules, so read the code even when there is one. If there is too much to show, say on the page what was left out. With no look anywhere, make no page and say "This project has no look yet. Want to make one with /craft:mockup?" On a yes, **INVOKE `craft:craft-mockup` using the Skill tool**.

For a new room, read the last one first: keep its names, and show the looks in a way they haven't seen.

Kept looks hang here as "New, not used yet". The first room hangs each look marked `data-kept` in the saved muse pages. A new room carries over those still hanging in the last one, except any the tokens now hold, which shows as a normal look.

**The room is the project.** Use its own background, type and colors. A plain project gets a plain room, never a color, font or glow it doesn't have. Its own font has to show: load it from Google Fonts when it is there, else carry it inside the page, because a published page can't load it from anywhere else. Use only motion the project already has, with its timing and easing, set off by what sets it off there, so a plain project's room is still. Under `prefers-reduced-motion: reduce` nothing moves by itself.

**The looks.** Show each one live, doing the job it does here, with a plain human name and a few words. Line them up in straight rows and columns. Every name gets a sample you can see beside it, even a background. Made-up content only, never real data. Clicking a look brings it forward with its words, which they can rewrite, its colors, a note, Copy name, and Keep making from this. Changing a color changes everything that shares it, on the page only. Words or a color they changed get a small reset next to them, which puts that one back everywhere it is shared and leaves notes and other changes alone. There is never one reset for the whole page.

**Always in reach:**
- **Let the muse in** and **New room** each copy exactly their own name for the user to paste, because a page can't start Claude. Nothing else on the page changes.
- **Take it to Claude** copies `From my studio:`, then one `- ` line per decision, each a plain sentence naming the look or color, like `- Go green is now #22C55E.` A decision is changed words, a changed color, a new or edited note, or a "Make me more from <look name>." from Keep making from this, which is dropped once copied. Line breaks become spaces, so one decision is always one line. With no decision it says so and has nothing to copy. It never asks about places.

If copying is blocked, put the text on the page, selected.

**What the saved file holds,** so a later session can open it:
- One `<script type="application/json">` block of the look values from the tokens file, each under its token's own name and written exactly as the file writes it, also any the page has no room to show. The page draws those looks from this block. Looks that came from the code are kept outside it, so with no tokens file the block is empty.
- One comment with the published link, `<!-- studio link: <url> -->`.

**As they left it.** The page keeps changed colors, words and notes in the browser, apart for each room file. Store each with the original it replaced, and apply it only while the room still holds that original, so once a paste is saved it is the room's own and nothing shows as changed. When storage is cleared or blocked, the room opens as it was saved and still works.

Anything typed, and anything read from the project, is shown as text and never run as part of the page. Inside the block, write `<` as `\u003c`.

Let things wrap to a new line before they squeeze, with even padding around every button. If you can open it, change things until it shows all it ever will, then narrow the window slowly from wide to phone.

Everything works by thumb and by keyboard, with focus you can see.

Save the page, then publish it as an artifact and put the link in the saved file. If you can't make an artifact, open the file in their browser.

### Step 4: Take a paste

Read the newest room to see which token each name stands for. For pasted values the tokens file has lines for, first ask once with AskUserQuestion, "You want to save these tokens?", so nothing is saved there unexpectedly. If they already said to save, that's the yes. On a no, save none of those, and don't push or ask why. Then:

1. On a yes, change only those values, with Edit on their own lines, never Write. Each keeps its format: an `oklch()` or see-through color stays one. Never start a tokens file or add a line to one.
2. With targeted edits, put into the newest room what you saved, plus words, notes and any value with no line. In its block, update only what you changed in the tokens file, as now written there, so a change made elsewhere still gets asked about.
3. If the changed room has a link, give the Artifact tool that address to publish it.
4. Say what you saved and where, and which values went only into the room.
5. Unless they said no, ask how to carry it through the site, with one suggestion sized to the change, a Craft skill where one fits. Change nothing on the site before they answer.

Whatever the answer, a "Make me more from ..." line means: after items 1 to 4, Read `${CLAUDE_PLUGIN_ROOT}/commands/references/let-the-muse-in.md` and follow it, making one page from all such lines, each look as pasted.

If a story is being built in this project, say that what's still to be built may use the new tokens, and leave the rest of the site until the build is done.

### Step 5: Kept looks and the way out

A `From the muse's page:` paste changes no tokens. Find each kept look's muse page with one search of the studio folder for its name, then make two edits, both at once:

- Mark its section in that page with `data-kept`.
- Hang it in the newest room as "New, not used yet", live and copied from that page's own code, and publish the room to its link. The room's block of token values stays as it was.

With no room yet, only mark. Pasting the same thing again adds nothing twice.

**The way out.** For a saved look and a place, pasted or said, finish any marking, then find the saved page with that look by one search of the studio folder, the newest muse page before a room, and **INVOKE `craft:craft-mockup` using the Skill tool** with args `<the place>, using <look name> from <full path of the saved page>, built exactly like it`. Add to the args any words, color or note they changed on it in the newest room. Never pick or suggest a place.

If no saved page has a look they name, say so and ask which one they mean, and never make one up.

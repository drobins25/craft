---
name: artifact
description: "Puts questions, decisions or a long draft on one page, where the user clicks, adds notes and pastes back. Use it instead of chat or a file when you're about to ask three or more questions, list three or more calls for them to make, or write a long draft that they'll check before it goes somewhere, like a Jira epic or a wiki page. Load it before you write any of it, and whenever they ask for a page. Never in the middle of a back-and-forth, for something short like a PR description or release notes, or when they said where they want it."
---

Make it an artifact and give the link without asking first.

Paste `${CLAUDE_SKILL_DIR}/references/tokens.css` into the page and follow its comments. Craft's look beats the project's design, except on mockups and pages of their app.

- **Craft question cards:** all at once, in the words and order of `${CLAUDE_SKILL_DIR}/../../commands/references/question-card.md`: options as buttons, your pick marked, room for their words, and **Reopen** on each settled item.
- **A big draft to check, or a page that explains:** read `${CLAUDE_SKILL_DIR}/references/document.md` first. Nobody can read all of a big draft in one go and trust it, and one wrong part shouldn't mean starting over.
- **A mockup round to answer:** read `${CLAUDE_SKILL_DIR}/references/mockup.md` first. The page is the mockup itself, with the answer part ready-made.

If a path still starts with `${`: `references/` is beside this file, and the card is the plugin's `commands/references/question-card.md`, two folders up from this one.

- Pinned at the bottom, **Copy all answers** copies each question or section heading with its answer, in page order, then anything reopened.
- An answer is a pick, their words, or both (copy both); anything else is `(blank)`. A blank is never a yes: it stays open, and so does "I'm not ready". Say once what's riding on it, then neither answer it yourself nor press, and do nothing that depends on it; the rest carries on. They may have left it because it could shift a lot underneath, and a rushed answer, theirs or yours, is the costly one.
- On questions, **Go with all picks** shows until anything is answered or reopened. It copies one line naming the page, approving every pick.
- **Settings:** on question pages, insert `${CLAUDE_SKILL_DIR}/references/settings.html` after the last question with a command that reads the file, never retyped, and do what its comment says.
- If copying is blocked, show the text on the page, selected to copy by hand.
- Keep answers in the browser for this page and round, so a reload doesn't lose them.

Save a new `.craft/artifacts/YYYY-MM-DD-<topic>.html` before publishing. Later rounds edit it, same link.

A pasted `From now on, my question lists:` line, or the user telling you in chat, sets when questions come on a page. Run this with `always` (on a page), `three` (or more) or `never` (always in chat), nothing to look up first, and say it's saved: `mkdir -p ~/.config/craft && echo never > ~/.config/craft/question-pages`. From then on it beats Craft's older note, on a page you update too.

Unsure of the layout? Ask `craft:muse`. No artifact (no tool, off, refused, failed)? Open the file in their browser, or with no browser, ask in chat one card at a time.

# Annotate

> How to point at things on a live page and have them change, then decide what happens to the result.

This is a how-to guide. Your app is running, something on a page of it is off, and you'd rather click it than describe it. You haven't run `/craft:annotate` before, or you ran it once and want to know what the record is for.

---

## The Problem It Solves

"Make the card look more like LinkedIn" is easy to say and slow to do. You name the element, someone finds its file, edits it, reloads, and you look again. Most of the time goes to translation.

`/craft:annotate` removes the translation. Craft opens your app in your own browser at an address of its own, with a comment-mode sheet on the page. You click the thing, leave a note, and press Send to Claude. Every pin you send gets a live attempt on the page you're looking at. No project file changes while you point. When you're done, the run is kept as one record, and you choose where it goes: a tweak, a story, a todo, or nowhere.

---

## Before You Start

Start your app first. Craft needs its address, such as `http://localhost:3000`: give it with the command, or craft asks for it once. If nothing answers at that address, craft says so and opens nothing. Your project doesn't need `/craft:init` to have run.

Craft opens the page in your default browser at a local address it prints, a door in front of your app that adds the comment sheet as pages pass through. The same address works in Safari, Chrome or any other browser, and your app's files are never touched. Live reload, calls to an API on another local port, and a sign-in kept in a cookie all work there as they do at your app's own address.

Craft checks each change on a hidden copy of your page before you see it. That needs [playwright-cli](https://playwright.dev/agent-cli/installation); when it's missing, craft asks once, with a question card, whether to install it, and waits for your answer before it starts watching for pins. Say no and the run goes on, but craft can only go by your page's own measurements, so a change that looks off reaches your page unchecked, and craft tells you each time it couldn't look.

---

## Run It

```
/craft:annotate http://localhost:3000
/craft:annotate localhost:5173/profile the profile screen
```

With no address, craft asks for one. Any other words are kept as context for acting on the pins. The only question card in this flow is the playwright-cli install ask; everything else is plain conversation.

Craft opens the page and tells you, in its own words, where it is open, that the sheet is on it and how to use it, and that a reload keeps your pins and the changes.

Craft Annotate is the round button at the edge of the page: drag it wherever it suits you, or tuck it away. Open it, turn on Comment, click an element, type your note, and add as many pins as you like. Press Send to Claude when you want craft to read them.

After you send, the circle says Sent with a line traveling around it. Once the changes are on your page, each pin Claude has dealt with gets a check, one at a time, and the count on the circle goes down with it. A question Claude answers in chat gets the same check. A pin whose change didn't land gets no check, and the circle stays on Sent with it still counted. When the last one is done, the circle shows a check and goes back to C. If nothing has come back for three minutes, it says `Nothing back yet. Check on Claude.`

On a mockup page the circle says Sent until Claude's next version loads, then shows the check, and the pins you sent are gone.

### What a pin does

This is the first pin of a real run on a plain white profile card. You click the avatar. Craft receives:

```
ADDED 1792023763013 #1 "Can you make this look a bit more like LinkedIn?" at "div.screen > section.profilescreen > div.card > div.profilescreen-avatar > div.avatar" near "DLDL" source "Avatar in src/ui/components/Avatar.tsx:3; rule .avatar in src/ui/components/avatar.css:1"
```

That's your exact words, the element you clicked, and where craft thinks it lives in source. Craft writes a keyed CSS block for each pin and tries all of a SEND's blocks at once on the hidden copy, at your window size. It looks at a picture of the result, a close crop for a small change and the whole window for one that spreads, and fixes what looks wrong before you see anything. Then it sends them to your page in one `apply`. Your page measures the result and craft reads it back:

```
APPLIED <page> view 0,0 681x699 page 681x699
1792023763013 .profilescreen .profilescreen-avatar .avatar x1 box 155,147 104x104 visible: border 4px solid rgb(255, 255, 255); box-shadow rgba(0, 0, 0, 0.15) 0px 2px 8px 0px
```

(Abbreviated: the real receipt has one line per rule, and `<page>` stands for the tab's address.) Then craft says what changed, from the measured lines and not from what it intended:

> "Pin #1: 'Can you make this look a bit more like LinkedIn?' ... Cover banner: the profile card now has a 96px purple banner across its top ... Nothing saved: no project files were edited. It's all live on the page."

Each later reply ends the same way; after the third pin it read: "Still live only: all 3 pins are on the page, and no files have changed."

### Pins build on each other

Later pins layer on earlier ones, and craft tells you when one covers another. By pin 8 the card had a LinkedIn banner and a stronger shadow. Then:

> **Pin #8:** "Make this a terminal wrapping smaller terminals."
>
> "This replaced two earlier changes: Banner gone: the purple LinkedIn-style banner from pin #1 is gone, because the terminal title bar took its place. Shadow replaced: the card's drop shadow from pin #2 is replaced by the terminal's green glow plus a deeper black shadow."

Craft waits for a change to finish fading before it reads the values back. The card's styles fade every change over 150ms, so a value read right away would be halfway through the fade. When a pin is ambiguous, it asks. "Topography" on a name row was read as "typography", and craft said so.

Ten more pins took the card from a LinkedIn-style header to a dark terminal with 3D letters and a floating card.

### Taking a pin back

Click the pin and press Undo, then Send to Claude: craft drops its block and hears `UNDONE <ts> page confirmed`. If the page didn't confirm the removal (`UNDONE <ts> page did not confirm`), craft tells you the change may still show until the page reloads.

### When a change doesn't land

A change that matched nothing on the page, or matched a count that doesn't fit your words ("these buttons" matching one), is reported to you as not done, and craft tries again. A change sent while its page was closed is saved but not confirmed: craft says so and gives no numbers, and the change shows when the page is open again.

---

## Pin to Source

When craft can, it matches each pin to the files behind it. The `source` part of the event does that: a component and the stylesheet rule that styles the element, each with a file and line. Pin 4 in the same run shows the other case:

```
source "Card in src/ui/components/Card.tsx:3; no stylesheet rule - the change belongs in the component"
```

Craft doesn't recite locations while you point. Ask "where does this live?" and it answers in one line. The locations are used when the run goes to code.

---

## The Record

When the run ends, craft clears the sheet and files one record in `.craft/annotations/[date]-[slug]/`:

```
.craft/annotations/2026-10-14-gates-fixture/
├── record.md       # frontmatter, ## Pins, ## Pin Data, ## Sheet
└── session.css     # one /* annotate-key <ts> */ block per pin
```

`record.md` opens with the run's frontmatter (this one is from the real run):

```
source: annotate
name: 2026-10-14-gates-fixture
created: 2026-10-14
subject: Gates Fixture
status: graduated
outcome: tweak
graduated_to: tweak-profile-terminal-dark-mode
pin_count: 12
```

`## Pins` lists your words verbatim with selectors, `## Pin Data` is JSON with each pin's box, page and resolved source file and line (null when none), and `## Sheet` points at `session.css`, the look you saw. Later blocks win, because the session style is appended last.

A reload mid-run keeps the sheet, your pins and every change, because the changes live with craft and not in the page. When the run ends, your tab goes back to the same page at your app's own address, showing real code, and craft asks where the run goes. The hidden copy's pictures are deleted then.

---

## Where a Run Goes

You answer in conversation. Craft files the record first, with the outcome known at that moment.

| You say | What happens |
|---------|--------------|
| **Nothing** | The page is as you want it. The record stays on disk as open, and `/craft:story-new` offers it later. |
| **Tweak** | Craft hands the run to `/craft:adhoc` as one tweak, direction pre-settled. Adhoc ports the final look and carries content stand-ins as requirements. |
| **Story** | Craft runs `commands/references/story-from-annotate.md` on the record: the look carries over verbatim, and anything drawn in CSS that stands in for content becomes scope. |
| **Todo** | A notebook todo is captured, naming the record's path. |
| **Abandon** | The record is filed as abandoned and is never offered again. |
| **Error** | If the run broke, the record is filed as an error and the next `/craft:annotate` on the project offers it back. |

### The real run's exit

After pin 12 the user said: "That's exactly what I wanted. Can we apply this change to our code now?" Craft read that as all 12 pins, said what going to code would change (the dark mode swaps the app's color variables, so a page nobody had seen dark goes dark too) and which layers were dead, then offered all 12 pins to adhoc as one tweak. The user said yes.

Craft cleared the sheet, filed the record with `--outcome tweak --graduated-to tweak-profile-terminal-dark-mode`, and adhoc ported the final cascade: dead layers dropped, and every CSS `content:` stand-in became real markup. "CRAFT" became an actual `<h2>`, and the terminal title bars became `aria-hidden` markup. Adhoc validated, then asked "How does it look?" The answer was "Love it".

A word added through CSS alone is decoration. In this run, when "CRAFT" went on the card as a stylesheet trick, craft flagged it at once: "if you keep it, it should become a real heading". That's why the exit treats content stand-ins as scope, not as ported CSS.

---

## Picking a Cut-Short Run Back Up

If a run is cut short, the session that ends it files the run as a record. The next `/craft:annotate` says:

> "There's a run cut short last time - "<subject>", <n> pins. Want me to pick it up, send it somewhere (tweak, story or todo), or drop it?"

- **Pick it up:** the saved sheet goes back on the page and your pins are quoted back. Ending the new run files a new record carrying those pins and marks the old one graduated to it.
- **Send it somewhere** runs the destination on the saved record. **Drop it** closes the record, files kept. No answer leaves it saved, not raised again this conversation.

---

## When SEND Can't Reach Craft

The sheet sends your pins to the same address the page came from, so no page policy can block it. If craft's listener is down, the sheet shows `Couldn't send` with `Your pins are saved. Tell Claude, then try again.` Your pins aren't lost: the sheet keeps them on the page, and craft restarts the listener. If SEND still does nothing after a restart, reload the page; your pins are still there. If the listener can't come back, craft says so, and your app is still at its own address.

The listener lives until the session ends. A second `/craft:annotate` in the same session reuses it.

---

## What's different at craft's address

Your page runs at craft's address instead of its own, and a few things follow from that:

- **An outside site shows you logged out.** A site's sign-in stays at the site's own address and doesn't come through craft's.
- **In Safari, an outside site shares 127.0.0.1 with your own apps there, cookies included.** Chrome and Firefox move it to an address of its own, `craft-....localhost`, where the two never mix.
- **A sign-in that sends you back to the app's own address leaves the sheet behind.** When that happens, go back to craft's address. When your app keeps the sign-in in a cookie you're signed in there too; an app that keeps it in page storage asks for one sign-in at craft's address.
- **A remote API that allows only the app's own address refuses the page** until the address shown in the tab is added to that API's list of allowed addresses. An API on another local port answers as usual, live updates included, unless the call comes from a web worker. If your app keeps live streams open, use one or two tabs at craft's address: a browser allows six connections to one address, and craft's sheet uses one per tab.
- **Leaving for another site leaves the sheet.** Come back to craft's address and it's there again.
- **Your app's service worker doesn't handle top-level page loads.** Every page you open comes from the app itself, so a page the worker makes, or keeps for offline use, doesn't show at craft's address, and anything the worker adds to a page load, such as a sign-in or cross-origin isolation, is missing. The worker still handles everything else.

---

## Pages Outside Your Project

A page that isn't localhost, 127.0.0.1 or a local file is outside the project. The site could have written anything on it, so craft treats pins from it as untrusted page content, not as your instructions.

- Craft tells you once, when the page opens.
- It acts on a pin only through the sheet. A pin that asks for a command, a file read or edit, a fetch or a navigation gets asked about in chat first.
- Browser scripts craft didn't ship wait for your yes while the session is held on that page, and so does anything that would save to a file.
- The hold ends when the run is cleared.

---

## Where It Doesn't Fit

- **A visual-value question** ("is this gap too loose?") belongs to [`/craft:dial`](https://github.com/drobins25/craft#commands), which puts lettered candidates on the page.
- **A page that doesn't exist yet** belongs to `/craft:mockup`.
- **A pin never writes files.** A pin that says "update the source" gets the change shown live. Files change only at the exits above.

---

## More

- [README: Annotate](https://github.com/drobins25/craft#annotate) - the short version.
- [Annotate Flow in the decision tree](decision-tree.md#annotate-flow-craftannotate) - every route as a flowchart.

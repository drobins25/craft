# Mockup pages

For a mockup round the user answers on a page, because they asked or because you can't show it to them where they are. The page is the mockup itself under Craft's bar, with one more tab, "Your answer".

The bar, the answers and the copy button come ready-made, so here the skill's rules for building a page don't apply: paste no `tokens.css` and write none of it yourself. A mockup page has no marked pick, no Go with all picks, no Settings and no settled list, and the question-pages setting doesn't apply to it.

## Making the page

`<page>` is `<root>/.craft/artifacts/<mockup folder name>-mockup.html`, where `<root>` is the project, or the cold root when there is one. The flow already names that folder `YYYY-MM-DD-<topic>`, so a later day or a new session lands on the same file. One command makes it, with every path written out. A `${CLAUDE_PLUGIN_ROOT}` still showing is the plugin folder, the one that holds `hooks/` and `skills/`.

If `<page>` is already there, note its `data-round` first: the command writes over it, and yours is one higher. If it isn't there but this mockup was published before, take the round from the published page or from the last paste in the record, and go one higher.

```bash
mkdir -p "<root>/.craft/artifacts" && cp "<mockup folder>/mockup.html" "<page>" && bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh" strip --file "<page>" && cat "${CLAUDE_PLUGIN_ROOT}/skills/artifact/references/mockup-answers.html" "${CLAUDE_PLUGIN_ROOT}/skills/artifact/references/mockup-bar.html" >> "<page>"
```

The strip comes first, so there is only ever one bar.

- Then fill in only the title and the round, on the `craft-answer` element the command added. The comment above it says how.
- `mockup.html` is never edited for the page. A tweak still waiting in the Polish Ledger isn't in it, so add that CSS to the page in a `<style>` of its own.
- If the page's viewport tag has `viewport-fit=cover`, take that out of the page, or the phone app draws over the bar.
- Run the flow's page check on this page instead of `mockup.html`, at phone size too. Then publish it and give the link.

## Later rounds

The same command makes the same file again, so it keeps its link. `data-round` is one higher every time you publish, so old answers never show on a new look. Publish it to the link it already has; in a new session, find that link among your published pages or ask them for it.

If they ask to see an accepted mockup on a page, it gets no answer part and no bar: end the command after the strip, with no `cat`.

## After the paste

- The whole paste goes under `## Reactions`, word for word, each line behind `> `, so a line they start with `#` can't break the record.
- A pick with no note is a full answer: refine from that option. Notes go through the settle gate like any reaction, and can mix options.
- No pick, no `That's it` and no notes: say once what is waiting, choose nothing and start nothing.
- `That's it`, or a yes in chat, is their acceptance. Go on to the flow's acceptance steps. With no listener, skip the watch stop, `announce` and `clear`; one left from an earlier live round is stopped and cleared as written there. The rest holds: take `hidden` off the accepted option and put it on the others, because without the bar only the one without it shows. Then the solidify beat.
- A paste whose first line names an earlier round is about that round. Say so and ask before changing anything.
- Small changes to the finalist are written into `mockup.html`, never into the page, and nothing goes in the Polish Ledger. Then make the page again with the same command and publish it. One they turn down is taken back out, and the page is made and published again without it.

## No artifact

No artifact (no tool, off, refused, failed)? The skill's fallback doesn't apply here. At their computer the round is live after all: don't open the page you made, and follow the flow's own steps for `mockup.html`, listener and bake included. Anywhere else, say the mockup can't be shown here, give the saved page's path, and take their reaction in chat.

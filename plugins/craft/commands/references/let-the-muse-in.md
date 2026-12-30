# Let the muse in

## Ask the muse

With no look anywhere, say the command's no-look line (Step 3) and stop. Otherwise launch the muse:

```
Task tool:
  subagent_type: "craft:muse"
  description: "Invent the muse's page"
  prompt: |
    [the quoted words below, every character, without the > marks]

    [what the project is, then its looks with their names and words, from the newest room, else from the tokens file and the code]

    [only for "Make me more from <look name>" lines: Grow the page from <every look they name>.]
```

> Please actually be the muse for this project. The person has just walked through everything their project is made of, and then said: let the muse in. Invent THE page: one full, scrolling page that could belong to them and to nobody else, grown from what they already have.
>
> What they want from you is something that looks like them that they've never seen before, and that makes them want it on their site. So the looks below are your seeds, not your limits. Take the plainest one and find out what it does when it's alive. If the project is plain, stay in its colors and its type, and be bold with scale, space, material and touch. A page that only tidies up what they have is a page they'll close.
>
> It's not a sampler of effects. Give it a reason to exist, and one mood that runs from the first line to the last.
>
> Four to six sections. Each carries one new look: a plain two-word name, a few words, and which look it grew from. In each one there's something your hands want to do again.
>
> No invented facts, people or numbers about the owner, and don't remake a page they already have. Any look can be saved without leaving the page; ask about finding places for them only at the very end.
>
> Say exactly what's on screen in each section: the words, what it looks like concretely enough to draw in CSS or a small canvas, and how it moves and answers a touch. It will be built from what you write, in one HTML file with no images. Under 800 words, plain sentences, no em dashes.

If the muse doesn't answer, launch it once more. If that fails too, say "The muse isn't answering. Say let the muse in to try again." and save nothing. Never write the page's idea yourself.

## Build the page

Build what the muse wrote, in one HTML file, without changing the idea. Every touch really works. It wears the project's colors and type, its font carried as in Step 3, and moves the way the muse wrote it. Under `prefers-reduced-motion: reduce` nothing moves by itself.

- Each look is its own `<section data-look="<look name>">`, with its styles and script marked by that name, so it can be hung in the room by itself.
- Each has a small save. The page ends by copying `From the muse's page:`, then one line for each kept look, like `- Keep rain glass: dark glass just after rain. It grew from dark glass.`
- The end also has an empty box to type a place in, and a typed place goes on the end of every kept line. No "Find places" button, and never suggest a place.
- With nothing kept it says so and has nothing to copy.

Step 3's rules on blocked copying, typed text, layout, thumb and keyboard hold here too.

Save it in the studio folder as `YYYY-MM-DD-HHMM-muse-<short-title>.html`, the title in lowercase words and dashes, its last word never `room`, before you publish or show it, and never over a saved page. Then publish it as an artifact, or open the file when you can't.

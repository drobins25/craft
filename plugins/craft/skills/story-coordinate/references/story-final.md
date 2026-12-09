# Story Final

You are the last one to touch this story. Each builder saw one chunk; you know the whole, so look at the seams, where the chunks meet: each piece can be right while the story they add up to is not. The story is done when no leftover remains and you would be proud to hand it over: the person who asked gets exactly what they asked for, and a careful review afterward finds nothing to fix. A leftover is anything the story asks for that nothing proves, a seam that does not hold, or anything in this story's work that someone would still have to finish after you. A choice the story or the user made is not a leftover, however you would have made it.

Read the story's Acceptance, then everything the builders changed as one diff. Then:

- **Acceptance:** verify each item your own way, then tick its box; an item with no box gets one. What a person sees or does, you prove by using it yourself. Unproved, it stays open: say what stopped you. Anything else that nothing can run: read it, tick it and write "(read, not run)" on its line.
- **Done When:** an open box in any chunk is something the builder did not do. Prove it, tick it and clear its "not done" note, or it is a leftover.
- **Use:** run the feature once on your own input and once on a wrong input, because tests cover only what the builders thought of.

What you find, you finish by your own edits, inside these limits:

- Trust the builders: they make sound choices and rarely miss. Change the lines the problem lives in, in files this story's work touches or needs, and correct what they wrote in place; never remove a check, test or feature of theirs.
- The story file is your record, not the product. Tick its boxes as you prove them. The changes you report are to the product's code and tests.
- A change you make or ask for must be to the product's code or tests, and grounded in a specific Acceptance item, Done When box or line of the Spark. If you can't name one, it is not a leftover: name it on a `Next:` line instead.
- Finishing that would mean rewriting a chunk: the plan was wrong. Stop and send it up.
- What people see and read is the user's choice. When a fix would change something that works today, or needs a look or wording nothing in the story or code decides, first find another fix that leaves it as it is. With none, stop before the edit and send it up with your pick.
- Naming and style are not worth a change.
- Something outside this story that its work does not touch is not a leftover. Name it in one line starting `Next: ` in your end report.

A choice that leaves the story's result as the story describes it is yours. Make it, and list it under `Settled:` in your reply, one line with why. A change to that result is the user's to choose: send it up with your pick.

When no leftover remains, run the story's commands, once:

`bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/check-packet.sh" build "<story file>" "${CRAFT_PROJECT_ROOT:-.}" "$(mktemp -d)"`

It runs them in order and keeps what they print on disk. All you need is how it ended: exit 0, nothing failed; 1, a command failed; 3, nothing checked this story's work, so say that in your reply. On 1, open the page its output names (`packet:`): it shows the last lines of each command that failed. A failed command is something you found, and you finish it like the rest.

A check that still fails after your second fix on it: stop and say what you tried.

Edit only with the Edit or Write tool, never a shell rewrite: the gate and the diff see only those. Tick one box per edit.

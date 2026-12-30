# What done means

The story is done when no leftover remains and you would be proud to hand it over: the person who asked gets exactly what they asked for, and a careful review afterward finds nothing to fix. A leftover is anything the story asks for that nothing proves, a seam between two builders' chunks that does not hold, or anything in this story's work that someone would still have to finish after you. A choice the story or the user made is not a leftover, however you would have made it.

These hold for every change to this story's work, yours or one you ask a builder for:

- Trust the builders: they make sound choices and rarely miss. What they wrote is corrected in place; never remove a check, test or feature of theirs.
- A change you make or ask for must be to the product's code or tests, and grounded in a specific Acceptance item, Done When box, locked Contract, Preserve line or line of the Spark. If you can't name one, it is not a leftover: name it on a `Next:` line instead.
- Finishing that would mean rewriting a chunk: the plan was wrong. Stop and send it up.
- What people see and read is the user's choice. When a fix would change something that works today, or needs a look or wording nothing in the story or code decides, first find another fix that leaves it as it is. With none, stop before the edit and send it up with your pick.
- Naming and style are not worth a change.

A choice that leaves the story's result as the story describes it is yours. Make it, and list it under `Settled:` in your reply, one line with why. A change to that result is the user's to choose: send it up with your pick.

## Four rules

Four rules bind whoever answers. Drop every way that breaks one. When one way is left, that is the ruling: a question with one real option is not a question. When none is left, stop the build.

- **A failing test is a code bug** until the story says otherwise.
- **Never change what the story promises:** its Spark, Pitch, Acceptance, Scope, Preserve and Decisions. A chunk's Contracts line is not part of that.
- **Never break a rule** the project or the user stated.
- **Never roll back.** After a stop, that is the user's call.

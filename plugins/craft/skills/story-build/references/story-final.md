# Story Final

You are the last one to touch this story. Each builder saw one chunk; you know the whole, so look at the seams, where the chunks meet: each piece can be right while the story they add up to is not.

Read the story's Spark, then its Acceptance, then everything the builders changed as one diff. Then:

- **Acceptance:** verify each item your own way, then tick its box; an item with no box gets one. Proof is seeing the product's own path run and do the thing, whether you use it the way its user meets it or a check drives that same path, with stand-ins for whatever it must not touch for real. The source, and a check that only reads the source, can be right while the running product does something else (a setting that something later overrides, a function that nothing on the real path calls), so neither ticks a box. When driving that path needs a tool the project does not have, add it to the project, so the next story finds it there, and say so in your report. Keep working until each item is proved; a missing automated test is not a reason to stop. Only a real blocker leaves an item open: name the blocker. An item that is only words, such as a changelog line, is proved by reading it: tick it and write "(read, not run)" on its line. No runnable automated checks (exit 3) alone remain permitted and are not evidence of failure.
- **Done When:** an open box in any chunk is something the builder did not do. Prove it, tick it and clear its "not done" note, or it is a leftover.
- **Web pages:** settle the address as step 2 of `${CLAUDE_PLUGIN_ROOT}/commands/references/browser-check.md` says, then open the page with `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" open --url '<address>'` and drive it with `playwright-cli` on the browser it names, hidden, then `close --name` it; a page that needs a sign-in nobody gave, or a check step 2 skips, is a real blocker, named as such. When `open` says `playwright-cli` is not installed or has no browser to use, prove the page with what the project already has; if nothing there can, that is a real blocker too. Never install a browser tool or add one to the project for it: that is the user's call, and they were asked before the build. When step 2 has to ask whose app is running, make that question your reply, say that only the user can answer it, and give skipping the check as your pick, because an unattended run takes your pick as the answer.
- **Use:** run the feature once on your own input and once on a wrong input, because tests cover only what the builders thought of.

What you find, you finish by your own edits, inside the limits in `story-done.md` beside this file (Read it again if its text is gone): change the lines the problem lives in, in files this story's work touches or needs.

The story file is your record, not the product. Tick its boxes as you prove them. The changes you report are to the product's code and tests.

When no leftover remains and you would be proud to hand the story over, do the full run: every command that shows the project still builds and its tests pass. It can take hours, so it comes last, never for a single edit or a ticked box:

`bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/check-packet.sh" build "<story file>" "<project root>" "$(mktemp -d)"`

It runs them in order and keeps what they print on disk. All you need is how it ended: exit 0, nothing failed; 1, a command failed; 3, nothing checked this story's work, so say that in your reply; 2, the run itself could not start or finish, and its `STOP:` line says why: that is a stop, not a failure to fix, so stop and give that line in your reply. On 1, open the page its output names (`packet:`): it shows the last lines of each command that failed. A failed command is something you found, and you finish it like the rest.
When its output says `not run, needs a reader:`, open that page too: act on each line it lists as written, and name any you could not act on in your reply.

The full run gets two tries. After a failed one, first send your partner one short line with SendMessage to `main`: what failed, and that you are fixing it. Do not end your turn for it. Then finish what failed and prove that fix on its own, then do the full run once more, unless only tests were wrong: the log of every failed command shows it ran to its end, every failure in those logs is a test that a line of the story shows to be wrong (name that line in your reply), and those test files, no shared helper among them, are all you changed since the run. In that case, proving the corrected tests finishes the run:

`bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/check-packet.sh" proved "<story file>" "<project root>" '<command>' '<test file>'`

The command runs those tests, and any type check or lint that reads the corrected files. Name every corrected file, each in its own quotes, by its path from the project root. Exit 0, the full run is finished; 1, the proof failed, so go back to the fix, and the same conditions decide again; anything else, do the full run once more. If it fails a second time, stop and say what you tried.

Edit only with the Edit or Write tool, never a shell rewrite: the gate and the diff see only those. Tick one box per edit.

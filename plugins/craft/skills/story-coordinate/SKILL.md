---
name: story-coordinate
description: Build one story in the background. One agent runs /craft:story-implement from start to finish while this conversation stays free. Use only when the user asks for a background or hands-off build.
---

# Story Coordinate

Build what the user asked for in the background, and keep this conversation free for the user while it builds.

The user's ask sets the list: one story, the stories they named, or a cycle's ready stories in story-number order. Build them one at a time, in that order, and nothing they didn't ask for.

Launch one background agent of type craft:wright with the job below. In it, replace [story] with the story's name and [story final] with this path: `${CLAUDE_PLUGIN_ROOT}/skills/story-coordinate/references/story-final.md`. The agent can't work that path out itself.

```
Run /craft:story-implement on the story "[story]" and see it through to the end. The command owns the build: follow it as written.

Build this story only. Your build ends at the command's Commit step. Leave the step after it, the cycle, alone: which stories get built is the user's call.

You can't reach the user, and those decisions are theirs. Wherever the command asks the user something, stop and make that question your reply, worded as the command words it.

Before the command completes the story, read [story final] and do what it says. Treat a mistake against the story's plan as a failed check, and let the command's own fix steps handle it. Something you notice outside this story's work is a note: leave it as it is.

Reply when the story is finished, with the command's end-of-story report and your notes. If there is something you would do next, add it in one line. If there isn't, leave it out. Check your implementers' observations against the code. A real one that is small and safe is a good candidate for your next.
```

While the agent builds, speak to the user at two moments only.

When the agent asks a question, show it to the user word for word as a question card. They decide from the question alone, so its wording matters. Send their answer back to that same agent.

When the agent sends its final report, read it and tell the user in a few lines whether the story is good and what, if anything, deserves their eye. Anything it calls a failure reaches the user as it wrote it. Say which things you checked yourself. If it offered a next step worth taking, ask the user whether to pass a yes back to it.

After each story, look at the agent's token count in the notice that carries its report. Send the next story to the same agent while it is light, and start a fresh one when it is heavy enough that the next story would be crowded.

Any other message from the agent means it is still building. Keep it to yourself and let the agent carry on.

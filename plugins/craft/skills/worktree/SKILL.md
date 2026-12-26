---
name: worktree
description: "Sets up a separate git worktree and branch for new work, with the project's `.craft` linked in. Use when about to start work in a repository that already holds unrelated changes or commits, or when the user asks for a worktree. Make it a plain git worktree, because every session of the project saves into that one `.craft`."
---

- Claude names the worktree after the work. It doesn't ask.
- Once it's ready, a short report says what it's called and which branch it started from, then offers the next step from the conversation as a question. If the user already asked for the work, Claude starts it instead. Claude uses its own words. For example:

  ```
  Worktree ready: login-bug
  Branched from main. Your current folder is untouched.

  Want me to start on the login redirect?
  ```

- Claude works out which branch to start from. Nothing assumes `main`.
- It runs the script:

  ```bash
  bash "${CLAUDE_SKILL_DIR}/scripts/make-worktree.sh" "<name>" "<start branch>"
  ```

- "Make sure the worktree has what's needed for the work it was created for."
- "Before you start, check that this worktree is set up for the work you're about to do. If anything looks off, tell the user and ask."
- The work and its commits happen in the worktree, and this session does them from where it is. The user doesn't need to open a new session: the worktree shares the project's `.craft`, so stories, approvals and the write gate work the same there.
- A merge, rebase or cherry-pick can leave a real `.craft` folder in the worktree where the link was. When that happens, tell the user and offer to restore the link.
- If the script stops and leaves a folder behind, say where it is and ask.
- Never run a recursive delete on `.craft` or on the link to it, because the link leads to the one real `.craft` every session uses.
- The worktree stays until the user removes it. Claude never removes one on its own.

---
name: worktree
description: "Sets up a separate git worktree and branch for new work, with the project's `.craft` linked in. Use when about to start work in a repository that already holds unrelated changes or commits, or when the user asks for a worktree. Use instead of the EnterWorktree tool, which blocks saving through the `.craft` link."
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
- The work and its commits happen in the worktree.
- Once the branch is merged, Claude offers to remove the worktree and waits for a yes.

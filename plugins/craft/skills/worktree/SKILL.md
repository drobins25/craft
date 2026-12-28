---
name: worktree
description: "Sets up a separate git worktree and branch for new work, with the project's `.craft` linked in. Use when new work should stay apart from what's already in the folder, such as unfinished changes or another task in progress, or when the user asks for a worktree or wants to work on things in parallel. Use this for any worktree in a Craft project, so the work keeps using the project's one `.craft`."
---

# Worktree

- If the user didn't ask for a worktree, offer one in a single sentence and let them decide. If they say no, carry on in the current folder.
- Claude names the worktree after the work. It doesn't ask.
- Once it's ready, a short report says what it's called and which branch it started from, then offers the next step from the conversation as a question. If the user already asked for the work, Claude gives the report without the question and starts. Every report has the `New session?` line below, word for word and on its own line. Claude uses its own words for the rest. For example:

  ```
  Worktree ready: login-bug
  Branched from main. Your current folder is untouched.
  New session? Start it in your main project folder, or Claude will ask before every story edit.

  Want me to start on the login redirect?
  ```

- Claude works out which branch to start from. Nothing assumes `main`.
- It runs the script:

  ```bash
  bash "${CLAUDE_SKILL_DIR}/scripts/make-worktree.sh" "<name>" "<start branch>"
  ```

- Claude can give the branch its own name, slashes included, by adding it as a third argument, `"<branch>"`; without it, the branch gets the worktree's name.
- "Make sure the worktree has what's needed for the work it was created for."
- "Before you start, check that this worktree is set up for the work you're about to do. If anything looks off, tell the user and ask."
- The work and its commits happen in the worktree, and this session does them from where it is. The user doesn't need to open a new session: the worktree shares the project's `.craft`, so stories, approvals and the write gate work the same there.
- A merge, rebase or cherry-pick can leave a real `.craft` folder in the worktree where the link was. When that happens, tell the user and offer to restore the link. Restore it only this way, from the project's folder in the worktree, once any merge or rebase is finished or aborted:
  1. Move the folder aside, out of the worktree: `[ -L .craft ] || mv .craft <folder outside the worktree>`, with no slash after `.craft`. If `.craft` is still a link, stop: nothing needs restoring, and moving it could move the project's real `.craft`. Never delete it, and tell the user where it is and what it holds that the real `.craft` doesn't.
  2. Run `git sparse-checkout reapply`. It has to come before the link: git then stops expecting `.craft` files here.
  3. Link the real one: `ln -s <the project's real .craft> .craft`.
  4. Run `git status --short`. If it lists any `.craft` file as deleted, commit nothing and tell the user, because that commit would delete the project's `.craft` files when it is merged.
- Never run `git sparse-checkout disable` in a worktree. Whenever `git status` there lists `.craft` files as deleted, commit nothing and tell the user, because merging that commit would delete the project's `.craft` files.
- If the script stops and leaves a folder behind, say where it is and ask.
- Never run a recursive delete on `.craft` or on the link to it, because the link leads to the one real `.craft` every session uses.
- The worktree stays until the user removes it. Claude never removes one on its own.

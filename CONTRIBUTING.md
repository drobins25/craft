# Contributing to Craft

Craft is built incrementally through cycles of small stories. Contributors are welcome.

This file covers the practical workflow for working on craft itself. For what craft IS, see README.md. For architecture, see DESIGN.md.

## Prerequisites

- Claude Code installed
- This repo cloned locally
- Read the README and skim DESIGN.md to understand the harness

## Setup

The repo's `.claude/commands/` and `.claude/agents/` directories ship project-local commands and agents that load automatically when you open Claude Code inside the repo. No marketplace install needed for development.

If you want craft installed as a plugin in another project to dogfood it, point the marketplace at your local clone:

```
/plugin marketplace add ~/path/to/craft
/plugin install craft@craft
```

## Implementing a story (manual procedure)

Craft stories go through `/craft:story-implement` like any other project. Craft runs from the installed plugin copy, so editing craft's own files during a story does not touch the running flow, and a change takes effect at the next reinstall. The steps below are the same flow done by hand, for when you want to drive a story manually.

### 1. Activate the cycle

Read `.craft/.global-state`. If `ACTIVE_CYCLE` is empty, activate the cycle containing your story:

```
bash plugins/craft/hooks/scripts/start-cycle.sh <cycle-dir-name>
```

### 2. Start the story

```
bash plugins/craft/hooks/scripts/start-story.sh <story-file-path>
```

This records the story's start snapshot (so it runs inside the git repository), sets the story to `active`, initializes chunk state in `.craft/cycles/<cycle>/.state`, and opens your session's write gate, the file `.craft/.gate/<session id>`, through `write-gate.sh`.

### 3. Read the story spec

Open the story file in `.craft/cycles/<cycle>/stories/`. Each story has chunks numbered 1..N. Each chunk lists files to touch, implementation details, and done-when criteria.

### 4. Implement each chunk

For each chunk:

- Read the chunk's file list and implementation details
- Make the changes directly (Edit, Write, Bash). Do NOT invoke the implementer agent
- Verify the done-when criteria
- Mark the chunk complete:

```
bash plugins/craft/hooks/scripts/complete-chunk.sh <story-file-path> <chunk-number>
```

This takes the chunk's snapshot, then marks that chunk complete: the story's `chunks_complete` becomes the chunk number and its `current_chunk` the next one. It refuses a chunk that is not the next one, and running it again for the same chunk changes nothing.

### 5. Finish the story

After the final chunk, read `plugins/craft/skills/story-build/references/story-final.md` and do what it says. The project's own suite is `./tests/run-all.sh`. The canonical flow is the Finish section of `plugins/craft/skills/story-build/SKILL.md`.

### 6. Complete the story

```
bash plugins/craft/hooks/scripts/complete-story.sh --no-commit <story-file-path>
```

This sets the story status to `complete` and gives up this session's write gate on it. In a build, the story commit is made first, from the commit list the build sends on standard input (a `story:` identity line, then one path per line), in its own index: never from a working-tree sweep, and never with anything else that is already staged. If that commit cannot be made, nothing is marked complete.

**Self-hosting note:** in a build, the commit list comes from `plugins/craft/skills/story-build/SKILL.md` (Finish, step 4: Commit), which does not run on the manual path. The manual procedure sends no list, so it runs the script with `--no-commit`: the story is completed and NO commit is made. Without that flag and with no list on standard input, the script refuses with exit 5 and nothing changes. Commit your story changes manually per the conventions below, or send the list yourself and leave out `--no-commit` if you want the script to create the commit:

```
bash plugins/craft/hooks/scripts/complete-story.sh <story-file-path> <<'LIST'
story: <story name>
<one project-relative path per line>
LIST
```

It then also needs a full run of the story taken after your last change, `check-packet.sh build`, or it refuses with exit 4 and changes nothing.

### 7. Commit

`complete-story.sh` commits only what the commit list names - in this repo, with no list, you commit manually. Manual commits (stories, fixes, docs) follow the commit conventions below; stage the files your change touched explicitly rather than `git add -A`.

## Commit conventions

- Use conventional prefixes: `feat:` / `fix:` / `chore:` / `refactor:` / `docs:` / `test:`
- Bump `plugins/craft/.claude-plugin/plugin.json` once per feature or fix that changes a file craft runs (commands, skills, agents, hooks and the scripts they call) - one bump per logical change, in its final commit. Changes to tests, CI or contributor tooling alone never bump. Never per chunk
- Notable changes add a `CHANGELOG.md` entry in that same final commit: a `## <version> - <YYYY-MM-DD>` heading with verb-first, user-facing bullets ("Added...", "Fixed...", "Changed..."). Features always count as notable; fixes only when a user would notice. Internal changes to files craft runs (refactors, prompt rewording) bump with no entry. The doc-drift check blocks a changelog ahead of plugin.json and blocks pushing `feat:` commits with no changelog change
- Translate internal jargon to what the change DOES. Public craft terms (skills, agents, commands, hooks, cycles, stories, backlog, phases) are fine. Internal mechanism names need explanation
- Regular dashes only, never em dashes (they read as AI-generated)

Example:

- Bad: `fix: chain break when content-spark invokes via Skill tool`
- Good: `fix: prevent skill nesting from breaking control flow back to caller`

## Testing

The bash test suite covers hook scripts, state management, and lifecycle operations:

```
./tests/run-all.sh
```

Run before opening a PR. All commits should pass.

The hooks module (`plugins/craft/mod/register.tsx`) has local-only checks. None of them run in CI:

- `claude plugin validate .` - exits 0 when the manifest is sound; the output should include a `hooks:` line naming the module.
- `claude plugin test plugins/craft` from the repo root - runs the module's kit tests (`plugins/craft/tests/progress-band.test.ts`) with no network or sign-in. It collects every `*.test.ts` under the folder it runs in, so run it where no dependency folder holds test files.
- `tsc -p plugins/craft` - type-checks the module and its kit tests against the engine-written `plugins/craft/.claude-plugin/types/`. Only a session that loads the folder with `--plugin-dir` writes that folder (git ignores it); `claude plugin validate plugins/craft` and `claude plugin test plugins/craft` do not. So type-check in a separate checkout: launch it once with `claude --plugin-dir <checkout>/plugins/craft` under its own `CLAUDE_CONFIG_DIR`, then run `tsc -p plugins/craft` inside that checkout. Never launch this working tree with `--plugin-dir`. Without the folder, `tsc -p plugins/craft` only reports errors; `noEmit` in `plugins/craft/tsconfig.json` keeps it from writing `.js` files into the tree.

CI covers the module through `tests/test-progress-band-wiring.sh`, which stays network-free and package-free.

CI runs these same suites on every pull request targeting `main` - the PR is
the enforcement layer, the local run is how you stay ahead of it. The suites
run as five grouped jobs (`dashboard`, `hooks`, `lifecycle`, `flows`, `misc`)
via `scripts/ci/run-suite-group.sh`; a new test file is picked up
automatically, no CI edit needed. A non-blocking `browser` job additionally
opens the built dashboard page in headless Chrome over `file://` and asserts
it renders - the only check that runs the page rather than reading it. A
second Chrome job, `annotate-browser`, is required and has a 10-minute timeout:
it runs the annotate loop in a real browser through
`scripts/ci/annotate-check.sh` and fails, rather than skips, when the runner
has no Chrome.

## Documentation integrity

Craft's reference docs (`plugins/craft/docs/agent-catalog.md`, `plugins/craft/docs/decision-tree.md`, `README.md`, `DESIGN.md`) must stay in sync with the source they describe - agent/command/skill counts, the catalog tables, the orchestration map. A deterministic check enforces this:

```
bash scripts/check-doc-drift.sh   # exit 0 = clean, exit 1 = drift (prints exactly what to fix)
```

It derives every expected value from source (`ls agents/*.md`, etc.) and never hardcodes a count. Run it after any change that adds, renames, or removes a command, skill, or agent. It also sanity-checks `CHANGELOG.md` (the newest entry can't be ahead of the plugin version) and, when there are unpushed `feat:` commits, requires a changelog change in that range - a feature can't ship without release notes.

Maintainers can wire it as a local pre-push gate so a drifted `git push` is blocked in-session: keep a small wrapper script in your local, gitignored `.claude/hooks/` that runs `scripts/check-doc-drift.sh` and emits a PreToolUse permission decision, and register it in `.claude/settings.local.json` as a `PreToolUse` hook (matcher `Bash`, `if: "Bash(git push *)"`). The wrapper and its registration stay local; the check script is the shared, version-controlled piece.

CI runs this same script on every pull request to `main` (the `doc-drift` job), passing the PR's commit range via `--range` so the changelog gate - a `feat:` commit must ship a `CHANGELOG.md` change - is live there too, including for contributors who never wired the local pre-push gate.

One more CI guard worth knowing before you touch the dashboard template: any edit to `plugins/craft/scripts/dashboard/template/index.html` must also bump the `craft-template-version` stamp in its `<meta>` tag, or the `template-stamp` check fails the PR. The stamp is what tells existing users a new page is available - an unbumped edit would strand them on the old one.

This is contributor tooling for developing craft itself - it has no role in projects built *with* craft.

## PR conventions

- One concern per PR. Small PRs review faster
- If the PR implements a planned story, link the story file in the description
- Include a brief test plan in the description if the change isn't covered by automated tests
- The PR title follows the same conventions as commit messages
- Eight CI checks must be green to merge: `dashboard`, `hooks`, `lifecycle`, `flows`, `misc`, `doc-drift`, `template-stamp`, `annotate-browser` (the `browser` check reports but never blocks). See `plugins/craft/docs/ci-branch-protection.md` for how they are enforced

## Questions

Open an issue on the repo. For broader discussion, the README points to the main entry points.

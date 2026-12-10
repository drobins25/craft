# Gate Reconcile Beat

Read-inline reference. Read only by the unattended command's Gate Pre-Flight, at launch, while the user is present. Read and run this file inline - NEVER invoke it via the Skill tool.

This beat keeps quality gates honest as the project's stack evolves: when a toolchain no gate measures is undecided, offer once to wire it up. The answer is written with provenance; enforcement follows the written record.

## Uncovered signals: the ask-once check

For each undecided manifest glob the launch found, check the per-signal record:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/hooks/scripts/gate-signals.sh lookup "<glob>"
```

- Non-empty result (`declined` or `wired`) → that signal is settled. Say nothing about it. (Decline permanence is glob-level: more manifests of a declined toolchain are still declined; only a never-seen glob is a new question.)
- Empty result → the signal is unrecorded. It goes in the offer.

**The never-re-ask check is this script lookup, not your memory.**

If no uncovered signal is unrecorded → return to the launch. No output.

## The offer (a question a human answers)

An unmeasured toolchain is a hole in the validation promise — craft requires a decision on it. Surface ONE **AskUserQuestion** naming every unrecorded uncovered signal. NEVER an inline line buried in a report:

```
question: "New since gates were last set: [signal list] - code in these toolchains currently passes validation unmeasured. Wire up gate(s)?"
header: "Gates"
options:
  - label: "Wire it up"
    description: "Propose a command per signal, verify it runs, stamp it into quality.yaml"
  - label: "Decline"
    description: "Don't gate [signal list] - craft will confirm what that means first"
```

There are exactly two answers. Route them:

- **Accept** ("Wire it up", or free text naming a subset — wire just those): run the setup beat below, then continue.
- **Decline:** declining waives measurement permanently, so confirm it consciously — one follow-up AskUserQuestion:

  ```
  question: "Craft doesn't normally let quality go unwatched, but this is your call: declining means [signal list] passes every future validation unmeasured. The coverage row will keep showing it as '(declined)' so the choice stays visible, and you can add a gate for it by hand in `.craft/quality.yaml` any time - but craft will never raise the question again. Decline for good?"
  header: "Confirm"
  options:
    - label: "Decline for good"
      description: "Silence the ask permanently; the coverage row keeps the choice visible"
    - label: "Actually, wire it up"
      description: "Run the setup beat instead"
  ```

  On a confirmed decline, per signal:
  ```bash
  bash ${CLAUDE_PLUGIN_ROOT}/hooks/scripts/gate-signals.sh record "<glob>" declined
  ```
  Decline permanence is GLOB-LEVEL: a new toolchain (a glob never seen) is a new question; more manifests of a declined toolchain are still declined. If the confirmation is NOT affirmed, record nothing — the decision stays open.

- **No answer / dialog timeout:** a timeout is not a decision. Record NOTHING and continue the flow; the beat never blocks the launch. No answer means the question returns at the next unattended launch - an open required decision remains open until a human closes it.

## The setup beat (on accept only)

For each accepted signal:

1. **Propose from evidence.** Look at what the manifest exposes (solution/project names, Makefile targets, script entries) and propose concrete command(s):

   > Tests for the .NET backend: `dotnet test backend/App.sln` — run it to verify?

   **The proposal is an editable draft, never take-it-or-leave-it.** Accept free text — a user-typed or user-edited command becomes the candidate. You MAY use AskUserQuestion here (an affirmative already opened the beat); its options present the three gate strengths visibly:
   - run/edit the command as a blocking gate
   - keep the command but `blocking: false` (runs in the story's full run, shows a failure, never fails the story)
   - decline the signal after all (record `declined`)

2. **Verify-run EVERY candidate** — agent-proposed or user-edited, editing never skips verification:
   ```bash
   cd "${CRAFT_PROJECT_ROOT:-.}" && <candidate command>
   ```
   Synchronous, NEVER `run_in_background`. Classify:
   - **Starts and passes** → proceed to write.
   - **Starts but fails** → brownfield reality. Report the pre-existing failure count honestly and offer `blocking: false` with a note, so the gate catches new errors only. On the user's choice, proceed to write.
   - **Cannot start (exit 127)** → report it, offer to edit the command or decline the signal. NEVER write a `verified:` stamp for a command that did not start.

3. **Write with provenance.** Add the gate to `.craft/quality.yaml` under `gates:` — a name that is NOT one of typecheck/lint/build/tests (those stay owned by the built-in checks):
   ```yaml
   tests-dotnet:
     enabled: true
     command: "dotnet test backend/App.sln"
     blocking: false        # 3 pre-existing failures, noted 2026-07-08
     verified: 2026-07-08
   ```
   Then record the signal as settled:
   ```bash
   bash ${CLAUDE_PLUGIN_ROOT}/hooks/scripts/gate-signals.sh record "<glob>" wired
   ```

The standing escape hatch is untouched by all of this: a user may hand-edit quality.yaml and self-stamp `verified:` — the story-end command run honors any non-empty stamp without ceremony.

## Exit

However the beat resolves, control returns to the Gate Pre-Flight, which goes on to launch the run. This beat never blocks the launch.

# Validate-Fix Loop

You are in story-implement's `## Finish`. Story Final sent you something to fix: a finding from reading the Story Final file (step 1), or a failed command or citation scan hit (step 3). Follow this loop to fix it. What runs after the fix is set by `## Finish` ("What follows a fix"); this file only says where to return.

## Initialize

The counter is `REFINE_COUNT` in `.craft/.chunk-state`, kept under `REFINE_CHUNK=final`. Restore it only when `REFINE_CHUNK` is `final`, so a resumed Story Final keeps its count. Otherwise start at 0.

```bash
CHUNK_STATE="${CRAFT_PROJECT_ROOT:-.}/.craft/.chunk-state"
REFINE_COUNT=0
if [ -f "$CHUNK_STATE" ]; then
  source "$CHUNK_STATE"
  if [ "$REFINE_CHUNK" != "final" ]; then
    REFINE_COUNT=0
  fi
fi
```

The count survives context compactions and loop iterations. Leaving this loop with a fix done does not clear it: fixes sent while doing what the Story Final file says and fixes after failed commands share the one count. Only the four-fix exit below and `complete-story.sh` clear it.

## Step 1: Classify what was sent

The input is what Story Final sent, as sent: for a failed command, its number and text, its exit and the last 20 lines of its output; for the citation scan, its `path:line:` hits; for a finding from the Story Final file, the finding.

`craft:test-fix` takes a set that is only failing tests. Anything else goes to `craft:refine-chunk`. When the set is mixed, route to refine-chunk first: type and build errors often cause test failures as a side effect, and if tests still fail afterwards the next pass routes to test-fix.

## Step 2: Invoke Fix Skill

**Escalation check, before each new fix attempt.** Check `REFINE_COUNT` first, ahead of anything below that sends a fix:

- `REFINE_COUNT >= 2`: in an autonomous run (RUN_MODE=autonomous), try a different approach, with no rollback (a rollback at Story Final takes back every chunk). Attended, ask nothing. **Continue the loop.**
- `REFINE_COUNT >= 4`: **Exit the loop.** Clean up breadcrumb and chunk state: `rm -f "${CRAFT_PROJECT_ROOT:-.}/.craft/.continuation" "${CRAFT_PROJECT_ROOT:-.}/.craft/.chunk-state"`. Go to "After four fixes" in `craft:story-implement`, which offers rollback or stop. Send no fix.

**Before invoking ANY fix skill**, run "Hold This Session's Gate" from `craft:story-implement` with `[STORY_FILE]`, so the fix never writes into a blocked gate. Then write a continuation breadcrumb so the stop hook catches premature stops:

```bash
cat > "${CRAFT_PROJECT_ROOT:-.}/.craft/.continuation" << CRUMB
ACTION: Fix skill returned. Go back to Story Final in craft:story-implement as its "What follows a fix" says. Do NOT stop.
WRITTEN_BY: validate-fix-loop
TIMESTAMP: $(date -u +%Y-%m-%dT%H:%M:%S)
CRUMB
```

Increment `REFINE_COUNT` and persist it, for every fix sent:

```bash
cat > "${CRAFT_PROJECT_ROOT:-.}/.craft/.chunk-state" << STATE
REFINE_COUNT=$REFINE_COUNT
REFINE_CHUNK=final
STATE
```

Fix skill args. `CHUNK:` is the number of the chunk whose `**Files:**` lists the failing file, else `final`. `CHUNK_GOAL:` is that chunk's Goal, or the story's Spark for `final`. `ERRORS:` is what was sent. `FILES_CHANGED:` is Story Final's changed files.

**Failing tests only** -> **INVOKE `craft:test-fix` using the Skill tool**:
```
"[STORY_FILE] - Chunk [CHUNK]. Test failures detected.
  CHUNK: [CHUNK value]
  CHUNK_GOAL: [goal from chunk spec, or the Spark for final]
  ERRORS: [what was sent]
  FILES_CHANGED: [FILES_CHANGED value]"
```

After test-fix returns:
1. Verdict "Test stale": test-fix updated the test. Go to Step 3. Do NOT increment `REFINE_COUNT` again.
2. Verdict "Code wrong" or "Compile error": go to Step 3. `REFINE_COUNT` is already incremented.
3. Verdict "Ambiguous": the user decides, then route accordingly.

**Anything else** -> **INVOKE `craft:refine-chunk` using the Skill tool**:
```
"[STORY_FILE] - Chunk [CHUNK]. Errors need fixing.
  CHUNK: [CHUNK value]
  ERRORS: [what was sent]
  FILES_CHANGED: [FILES_CHANGED value]
  REFINE_COUNT: [current count]"
```

## Step 3: Return to Story Final

After the fix skill returns (look for the `>>> HAND BACK` prefix in its output), go straight back to `## Finish`. Do not stop and do not output a summary. Leave `.craft/.chunk-state` in place.
- A fix that came from reading the Story Final file returns to step 1 of `## Finish`: carry on as that file says, and run no command now.
- A fix that follows a failed command returns to step 3 of `## Finish`: the whole command list runs again, and the Story Final file is not read a second time.

## Step 4: Salvage Before a Rollback

The escalation check is at the top of Step 2, so it runs before every fix is sent.

**Before any rollback, salvage partial work.** Use **Read** on `.craft/checkpoints/<story name>-chunk-1.yaml` (written by `create-checkpoint.sh`; there is no checkpoint for `final`, and a rollback leaves no chunks in place) -> parse `git_ref:` -> `CHECKPOINT_REF`

```bash
SALVAGE_PATH=$(${CLAUDE_PLUGIN_ROOT}/hooks/scripts/salvage-partial-work.sh \
  "$CHECKPOINT_REF" "[story-name]" 1 "${CRAFT_PROJECT_ROOT:-.}")
```

```bash
${CLAUDE_PLUGIN_ROOT}/hooks/scripts/append-recovery-log.sh \
  "${CRAFT_PROJECT_ROOT:-.}" "[story-name]" 1 \
  "[failure_type]" "$SALVAGE_PATH" "$CHECKPOINT_REF" "[error_details]"
```

## CLI Error Detection (runs alongside routing)

When a failed command's output contains CLI/infrastructure error patterns, capture them as learnings. This does NOT change what failed.

**Detection patterns:**
- `Unknown option` or `unknown option` - wrong flag
- `missing script` or `Missing script` - package.json not configured
- `command not found` - tool not installed
- `ENOENT` - file/directory missing
- `permission denied` - filesystem issue
- `Cannot find module` in non-test context - missing dependency

**When detected:** Read `.craft/.learnings.yaml`, add/merge enforcement entry:
```yaml
enforcements:
  - pattern: "[generalized pattern]"
    evidence:
      - source: cli_error
        quote: "[raw error message]"
        story: "[story name]"
        date: [today's date]
    occurrences: 1
    status: pending
    type: infrastructure
```

## Loop Summary

After the loop exits (a fix done, or escalation), output a single summary:

```
## Fix Loop: [FIXED after N fixes | ESCALATED at REFINE_COUNT N] - Story Final

Iterations:
1. FAILED (command 2: [detail]) -> refine-chunk -> fixed

REFINE_COUNT: [final count]
```

Then return to story-implement where you left it.

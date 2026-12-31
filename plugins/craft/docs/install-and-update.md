# Install and update

[← Back to the README](https://github.com/drobins25/craft)

> Requires Claude Code 2.1 or later. Tested on macOS and Linux; on Windows, WSL is recommended (native + Git Bash should work but is untested).
>
> The progress band above the prompt and its `/craft-progress` toggle need Claude Code 2.1.287 or later (the ready row's button needs 2.1.295); everything else in craft works on 2.1.
>
> The progress band never runs a command for you: when you press start on a ready story in its chooser, it puts `/craft:story-implement` for that story in your prompt box, and you press Enter to run it. Its `/craft-progress` command shows or hides the band.

Two commands from your terminal, then launch Claude Code - about a minute, start to finish.

```
claude plugin marketplace add drobins25/craft
claude plugin install craft@craft
```

The first command registers the **craft** marketplace by cloning this repo to `~/.claude/plugins/marketplaces/craft/`. The second installs the plugin from it.

Then start Claude Code - the plugin loads on launch. (Already in a session? Run `/reload-plugins` instead.)

Verify it worked:

```
/craft
```

You should see the Craft entry-point prompt. If you don't, run `/plugin` and check that the **craft** marketplace (drobins25/craft) is listed with the plugin installed.

One thing to expect once craft is enabled: Claude starts hinting when a craft feature fits the moment - most visibly at session start, when a story or cycle completes, and when you make small tweaks and fixes. Say "don't let me forget..." mid-session and the orchestrator offers to drop it in your notebook - one ignorable line, never a popup. You don't need to memorize the command table; the harness surfaces the right door.

## Updating craft

Craft keeps itself current. Once a day, shortly after a session starts, it runs in the background the same command you could run yourself:

```
claude plugin update craft@craft
```

The new version loads in your next session. The first time this runs you see a one-line notice; after that it is silent unless a new version landed. Nothing about you or your project is sent anywhere: the only network call is a `git fetch` of this repository, and the only files touched are craft's own under `~/.claude/plugins/`.

To turn self-update off, use any one of these:

- `CRAFT_AUTO_UPDATE=0` in your environment
- a marker file at `~/.claude/plugins/data/craft-craft/no-auto-update`, for launches that do not load your shell profile
- Claude Code's own `DISABLE_AUTOUPDATER` or `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`

With it off, run the command above to update by hand.

**Test and debugging variables.** Craft's tests use these. All are unset by default and stay on your machine.

- `CRAFT_ANNOTATE_BOUNDARY_DIR` - moves annotate's marker files
- `CRAFT_ANNOTATE_GATE_LOG` - logs each annotate check, with the start of your prompt, to a file you name
- `CRAFT_BROWSER_HOME` - moves craft's browser folder (`~/.cache/craft/browser`): the saved profile, sign-ins and the records of open browsers
- `CRAFT_SELF_UPDATE_INTERVAL` - seconds between update checks
- `CRAFT_SELF_UPDATE_SYNC` - runs self-update in the foreground

## One setting worth knowing about

In `/craft:mockup`, craft brings the alchemist back after each of your reactions. Claude Code keeps a subagent's context cached for 5 minutes, so if you take longer than that to react, the alchemist's whole context is sent again. If you often sit with a mockup that long, you can stretch the cache to an hour in `~/.claude/settings.json` (Claude Code 2.1.242+):

```json
{ "subagentPromptCacheTtl": "1h" }
```

It's a tradeoff, not a free win. An hour-long cache costs more to write than a 5-minute one, so if you rarely pause for more than five minutes, the default is usually cheaper.

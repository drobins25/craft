# Running a browser check

What the main conversation does around a check in a browser. The agent that does the clicking only gets a browser that is already open: installing, signing in and closing happen here, where the user is. Read this inline and follow it.

A check that cannot run never reads as clean. The user reads exactly this line, word for word, never a paraphrase. When a question follows, the line goes in the question's own text, because text sent along with a question may never reach the user:

```
browser check skipped: <reason>
```

`<reason>` is what follows `NONE - ` from the script, or one of `the app did not start`, `the page needs a sign-in`, `playwright-cli was not allowed to run`.

## 1. Ready

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" ready
```

`READY`: go on. `NONE - playwright-cli is not installed`: say in your own words that the check needs `playwright-cli`, that it isn't installed, and that the command is `npm install -g @playwright/cli@latest`, and ask with AskUserQuestion whether to install it. When `CLAUDE_CODE_REMOTE` is `true`, install it without asking. On a yes, run the command as its own Bash call, then `ready` again. On a no, print the skipped line.

The offer is made once per conversation, and annotate's install offer is the same one: after a no, to either, don't ask again.

## 2. The app's address

Open the app's own address, never the address craft serves a page at for annotate. A `file:` page needs no server.

A walkthrough restarts the app first, because a server left running may not hold the latest changes. Stop only the process listening on the app's port, listed by `lsof -ti tcp:<port> -sTCP:LISTEN`. Start the app in the background and wait, for a minute at most, until the address answers. If it never does, print the skipped line with `the app did not start`.

## 3. Open

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" open --url "<app address>"
```

It prints `BROWSER <name>`, `SHOTS <folder>`, `PAGE <address it landed on>` and sometimes `NOTICE <line>`, which you pass to the user. Keep the name and the folder. `NONE - <reason>` means there is no browser: print the skipped line. For `playwright-cli has no browser to use`, the install offer above covers it, with `playwright-cli install-browser` as the command: after an earlier yes run it without asking again, otherwise make the offer now. Then `open` again.

In your own `playwright-cli` commands, write the command first and the browser last: `playwright-cli snapshot -s=<BROWSER>`. Run them, and launch any agent that uses the browser, from the folder you ran `open` in: the tool finds a browser by folder, and an agent starts in yours.

## 4. Sign-in

Before the check starts, judge whether it, or any check or story after it, will need a sign-in. If so, say so in your own words and open one window for all of them, a `--url` for each site, the app's address first:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" signin --name <BROWSER> --url "<app address>"
```

Ask the user to sign in, to leave the window open, and to tell you when they are done: closing it first can lose the sign-in. Then:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" hide --name <BROWSER>
```

`PAGE <address>` is where the hidden browser now is. A `playwright-cli snapshot -s=<BROWSER>` shows whether that is still a sign-in page. Pass on any `NOTICE` line from either command. `NONE - <reason>` from either, or a page that still asks for a sign-in nobody will give: close the run and print the skipped line.

With no run open, leave `--name` out: `signin` starts one, which you close once it is hidden.

A sign-in you could not foresee is asked for in one line when you meet it, the same way.

## 5. The check

Launch the agent with these lines in its brief:

```
BROWSER: <name>
SHOTS: <folder>
URL: <app address>
```

## 6. Stop

As soon as the agent returns:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" stop --name <BROWSER>
```

The pictures stay. Send no `playwright-cli` command to that browser after this. When the agent met a sign-in page, sign in (step 4) and launch it again before stopping.

## 7. Pictures and close

With the check's summary, give the `SHOTS` folder and say in your own words that the pictures are deleted when this work is done unless the user asks to keep them. When a question follows the summary, the folder and that sentence go in the question's own text. After the user's next answer, whatever it is about:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" close --name <BROWSER>
```

If they asked to keep them, add `--keep`: it prints `KEPT <folder>`. Add that folder to the `## References` of the records this check filed. A check that was skipped is closed at once, with nothing to say about pictures.

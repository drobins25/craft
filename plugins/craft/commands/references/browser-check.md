# Running a browser check

What the main conversation does around a check in a browser. The agent that does the clicking only gets a browser that is already open: installing, signing in and closing happen here, where the user is. Read this inline and follow it.

A check that cannot run never reads as clean. The user reads exactly this line, word for word, never a paraphrase. When a question follows, the line goes in the question's own text, because text sent along with a question may never reach the user:

```
browser check skipped: <reason>
```

`<reason>` is what follows `NONE - ` from the script, or one of `the app did not start`, `the page needs a sign-in`, `playwright-cli was not allowed to run`, `another folder's app is on this app's port`, `could not tell which folder the running app came from`.

## 1. Ready

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" ready
```

`READY`: go on. `NONE - playwright-cli is not installed`: say in your own words that the check needs `playwright-cli`, that it isn't installed, and that the command is `npm install -g @playwright/cli@latest`, and ask with AskUserQuestion whether to install it. When `CLAUDE_CODE_REMOTE` is `true`, install it without asking. On a yes, run the command as its own Bash call, then `ready` again. On a no, print the skipped line.

The offer is made once per conversation, and annotate's install offer is the same one: after a no, to either, don't ask again.

## 2. The app's address

Open the app's own address, never the address craft serves a page at for annotate. A `file:` page needs no server.

Worktrees and other projects often share a port. When something is already on the app's port on this machine, find out which folder it runs from before you open or stop it: `lsof -ti tcp:<port> -sTCP:LISTEN` lists the processes and `lsof -a -p <pid> -d cwd -Fn` gives each one's folder. On Windows, use PowerShell: `Get-NetTCPConnection -LocalPort <port> -State Listen | Select-Object -ExpandProperty OwningProcess` lists the processes and `Get-CimInstance Win32_Process -Filter "ProcessId=<pid>" | Select-Object -ExpandProperty CommandLine` gives each one's command line. Windows shows no folder, so go by a full path inside a project there; the path of a program such as `node.exe` says nothing, and neither does one in a `node_modules` that another worktree also runs from, because it has none of its own or a linked one. If any process is left with no path that counts, it is "Can't tell" below. For a container, use the folder Docker says it was started from instead. "This folder" is the one that holds the code being checked, even when you are in another worktree.

- **This folder's app:** every folder found has the same `git rev-parse --show-toplevel` as this one or, only when this folder isn't in git, is inside the project. Say nothing about it. A walkthrough restarts it first, because a server left running may not hold the latest changes: stop only those processes or, for a container, only that container.
- **Another folder's app:** any folder found has a different top level or, without git, belongs to another project. Never stop another folder's app. Use this folder's on another port, where it already runs or started there with no edit to the project, and stop a server you started this way once nothing needs it. Tell the agent in its brief, and the user with the results, which address and why: a sign-in or an API tied to the usual address can fail there without being a bug. When the check can't be done on another port, print the skipped line with `another folder's app is on this app's port`.
- **Can't tell:** anything else, such as a container Docker can't trace, a process running outside any project, or no process listed. Don't open it yet, and never stop it either. Ask the user, once per conversation, whether it is this folder's app; only their own answer counts. On a yes, check it as it is, with no restart; on a no, treat it as another folder's. When nobody can answer, print the skipped line with `could not tell which folder the running app came from`.

When nothing is on the port, a walkthrough starts the app. Start an app in the background and wait, for a minute at most, until its address answers. If it never does, print the skipped line with `the app did not start`.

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

When the agent's report says a sign-in page stood in its way, sign in (step 4) and launch it again, once, before anything else here. Then, or at once when none did:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" stop --name <BROWSER>
```

The pictures stay. Send no `playwright-cli` command to that browser after this.

## 7. Pictures and close

With the check's summary, give the `SHOTS` folder and say in your own words that the pictures are deleted once the user answers, unless they ask to keep them. When a question follows the summary, the folder and that sentence go in the question's own text. After the user's next answer, whatever it is about:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-run.sh" close --name <BROWSER>
```

If they asked to keep them, add `--keep`: it prints `KEPT <folder>`. Add that folder to the `## References` of the records this check filed. A check that was skipped is closed at once, with nothing to say about pictures.

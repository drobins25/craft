# Browser Checks

> What Claude does in the hidden browser, and what you see while it works.

## When Claude uses it

- `/craft:analyze` - uses your app for QA, UX, style, creative and the walkthrough, which also runs when a UI cycle completes
- `/craft:adhoc` - looks at a visual fix or tweak before and after
- `/craft:init` and the taste pass - look at the sites you name as inspiration, and at your other screens
- `/craft:mockup` - makes sure each round's page renders
- `/craft:annotate` - tries each change on a hidden copy before you see it
- a story build - opens the web page it just made

All of that is out of sight. Your page still opens in your own browser for annotate and dial, because that's where you point and pick.

## Install it once

```bash
npm install -g @playwright/cli@latest
```

You may never type that. When a check or a story build needs it, Craft asks, and your yes installs it.

## Sign in once

- **Craft tells you first.** A window opens before the check starts. Sign in, leave it open, and tell Claude you're done.
- **A sign-in page turns up halfway?** Claude asks you to sign in, then runs the check again.
- **It's remembered.** The next check starts signed in, in any session.
- **Two sessions at once?** The second one starts with a copy of your sign-ins.
- **It stays on your machine**, in `~/.cache/craft/browser/`.

## Your other work keeps running

- **Another worktree on the same port?** Craft leaves it alone, runs yours on another port and tells you.
- **Not sure whose app it is?** It asks.
- **Your own browser stays yours.** Craft closes only the browsers it opened.

## See what Claude saw

- **Checks take pictures.** The summary tells you where they are.
- **Want them?** Say so and they move to `.craft/analysis/screenshots/`. Otherwise they're deleted once you're done with the results.

## No check, no pass

- **You always know.** If the browser can't run, you read `browser check skipped:` and the reason.
- **Clean means clicked.** `Walkthrough clean.` only appears when Claude really used your app.

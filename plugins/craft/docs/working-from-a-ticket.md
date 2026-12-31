# Work straight from Jira, Linear, or whatever your team uses

[← Back to the README](https://github.com/drobins25/craft)

```
grab ticket ABC-123 from Linear
```

Point craft at a ticket in Jira, Linear, or whatever tool your team uses, and it plans from the whole thread, reading the ticket and every comment. Add a Go comment and craft takes the work from there, inside the limits the Go sets:

```
## Go - build (Sam, March 3, 2027)
Scope: the settings page only
Workflow prompts: answer them yourself.
Questions and decisions: comments on this issue
```

- **The header sets how far craft goes:** `plan`, `build`, `build and open the PR`, or `hold`. Craft opens by naming whose Go it's following and when.
- **`Scope` keeps it on target.** Craft works inside it.
- **`Workflow prompts` decides who answers craft's routine questions:** craft itself (`answer them yourself`) or you (`bring them to me`). Real product decisions always come to a person.
- **`Questions and decisions` turns the ticket into the conversation.** With `comments on this issue`, craft posts each product decision to the ticket as a comment and keeps building: if it can wait, craft goes with its proposed option and picks up your team's answer at the next story or the next time you hand it the ticket; if it can't, craft pauses for an answer. You can always answer right in your session too.
- **Pushing stays yours.** Craft never pushes or opens a PR on its own, and anything shared or destructive still waits for your yes.
- **No Go, no handoff.** Without one, craft plans from the ticket and asks you every prompt, like any other cycle.

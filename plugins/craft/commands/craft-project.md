---
name: project
description: "Switch between projects in a monorepo, or show a cross-project dashboard."
---

# Craft Project

Manage which project is active in a multi-project monorepo.

## Behavior

### No arguments: Show dashboard

Run the `discover-projects.sh` script to list all projects:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/discover-projects.sh"
```

This returns `name|path|status|package_manager` lines.

In a terminal at the monorepo top that has no pick yet (the every-prompt line says `No project selected`), first ask:
```
question: "Which project should this terminal work in?"
header: "Project"
options:
  - label: "[last pick] (Recommended)"
    description: "Your last pick"
  - label: "[project name]"
    description: "[its path from the top, e.g. apps/api]"
```
The last pick is the project at the path on line 1 of `.craft/.session/last-picked-project` at the git top; with no such file, no option is recommended. At most four options: the last pick, then the others in the registry's order; any other project can be picked by typing its name. A pick runs the switch steps below. A dismissed card switches nothing: show the dashboard with no `●` and no `This terminal:` line.

Display a dashboard like:

```
┌──────────────────────────────────────────────────────┐
│  PROJECTS                                             │
├──────────────┬──────────┬───────────┬────────────────┤
│ Project      │ Cycle    │ Progress  │ Status         │
├──────────────┼──────────┼───────────┼────────────────┤
│ ● craftsman  │ 7-ext    │ 4/5 done  │ active-dev     │
│ ○ you-coded  │ —        │ —         │ pre-dev        │
│ ○ master     │ —        │ —         │ planning       │
└──────────────┴──────────┴───────────┴────────────────┘
This terminal: craftsman
```

For each project, run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/open-cycles.sh" --root <its path>`; its first `row open` line gives the Cycle and Progress columns (`—` with none). Mark this terminal's project, the one the every-prompt line names, with a `●`.

### With project name argument: Switch project

When the user provides a project name (e.g., `/craft:project craftsman`):

1. Validate the project exists in the registry (or is "root"/"master" for the monorepo root)
2. Resolve its absolute path
3. Run `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/pin-project.sh" "<absolute path>" "<name>"`. It records the pick for this terminal only and as the last pick. A line starting `pin-project:` is a refusal: say it and stop. For the rest of this conversation, `${CRAFT_PROJECT_ROOT:-.}` in any Craft step means `<absolute path>`: Claude Code gives no way to change this terminal's environment after it starts.
4. Show a mini status summary for the new project (waiting backlog stories from `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/backlog-waiting.sh" count "<project root>"`, its newest open cycle from `open-cycles.sh --root "<project root>"`, etc.)

## Important

- This command only applies to monorepo setups with multiple `.craft/` directories
- In single-project repos, inform the user there's only one project and no switching needed
- The project registry lives at the git repo root: `.craft/projects/*.md`
- Each registry file has YAML frontmatter with `name`, `path`, `status`, `package_manager`

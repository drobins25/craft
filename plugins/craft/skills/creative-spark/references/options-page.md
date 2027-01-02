# Presenting the options

How both Creative Spark files show the options and read the answer.

**Save the story first**, when there is one and any of it is only in this conversation, in the asking flow's own format, because the answer comes in a later message. From then on edit that file in place and never write it again from a template, or a pick made while planning a cycle is lost at the save step.

## In chat

For a technical or wording story, when `new` below prints `IN CHAT`, or with no artifact and no browser: write every option out in full, sketch included, then ask which one in plain words, with no mockup button. In a Go run, make no page: the question goes where `go-run.md` sends it.

## On a page

For a story with something to look at:

1. `bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/options-page.sh" new --story "<story file>"`, or `new --title "<words>"` with no story. It prints `PAGE <path>`, then a `LOOK` line. If it refuses, say why and use chat.
2. Read the page, then fill it in as its comment says. The drawings show the project's real copy, in the colors and fonts of the file `LOOK` names. On `LOOK none saved`, use the look in the project's code, and with none there leave them plain gray. Never a made-up palette. Each option's full content, as `output-formats.md` has it, goes in a `<template>` inside its `<article>`, which never shows, with `&` as `&amp;` and `<` as `&lt;`.
3. Run the same script with `check "<page>"` and fix what it lists until it prints `READY`.
4. Quote the muse's or alchemist's take in chat first, when one drove. Publish the page, or open it, as `${CLAUDE_PLUGIN_ROOT}/skills/artifact/SKILL.md` says. Read that file, never invoke it with the Skill tool. The page is already saved, with its styles and Settings.

## The pasted answer

- **A pick:** read the page, write the story's look and wireframe from that option's `<template>`, then carry on: the motion questions, then the next step of the flow that asked. Words with it can mix in another option; say what you combined.
- **`go with all picks`:** a yes to your pick.
- **Words that none fit:** run the script with `round "<page>"`, fill in three new directions, replacing last round's drawing styles and font links, check, and publish at the same link.
- **`(blank)` and nothing else:** stays open, as `${CLAUDE_PLUGIN_ROOT}/commands/references/question-card.md` says for a blank.
- **A `From now on, my question lists:` line:** a setting, not their words. Save it as the artifact skill says.
- **A paste that says `with /craft:mockup`:** Read `${CLAUDE_PLUGIN_ROOT}/commands/craft-mockup.md` and follow it, never through the Skill tool, because control wouldn't come back. Before that:
  - save any story of a cycle that's still only listed, as a spark;
  - with neither `.craft/project.md` nor `.craft/.global-state`, keep the paste as a notebook todo naming the story (`bash "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/notebook-capture.sh" todo "<text>"`, with any backtick, `$` or quote in it escaped), because `/craft:init` can come before the mockup's record exists.

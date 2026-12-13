#!/usr/bin/env python3
"""Decision logic for builder-gate.sh: the background builder runs only in Wright.

Reads one PreToolUse input on stdin. Prints a deny (and exits 0) when the call
runs the builder skill, or reads or shell-names its installed file, from a caller
that is not a Wright subagent, or when Wright itself runs the coordinator. Prints nothing for every other call. Exits 1 when
the input is not a JSON object, which the shell wrapper turns into a held call.

Never answers allow or ask: approving a call stays the user's own permission flow.
"""
import json
import os
import re
import sys

BUILDER = "craft:story-build"
BARE = "story-build"
WRIGHT = "craft:wright"
COORDINATOR = "craft:story-implement"
COORDINATOR_BARE = "story-implement"

SKILL_REASON = (
    "craft:story-build runs only inside Wright, the background builder that "
    "/craft:story-implement launches. Do not run it or follow it another way. "
    "Tell the user to run /craft:story-implement, which builds the story in the "
    "background and reports back."
)
READ_REASON = (
    "This file is the background builder's own flow, and it runs only inside "
    "Wright, which /craft:story-implement launches. Do not follow it by hand. "
    "Tell the user to run /craft:story-implement, which builds the story in the "
    "background and reports back."
)

IMPLEMENT_REASON = (
    "Wright runs the build with craft:story-build. craft:story-implement launches "
    "Wright and must never run inside it. Run craft:story-build on your story instead."
)

# What may follow the folder name in a shell command, so story-builder never matches.
FOLDER_END = r"""(?=[/"'\s;|)&<>`}]|$)"""
# What may not come right before a path, so a longer path that merely contains
# the plugin root is not mistaken for it.
PATH_START = r"(?<![\w./~-])"


def plugin_root():
    """The plugin root as the hook was started, two folders above this script's folder."""
    return os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def is_wright(data):
    agent_id = data.get("agent_id")
    return (
        data.get("agent_type") == WRIGHT
        and isinstance(agent_id, str)
        and agent_id.strip() != ""
    )


def own_skill_exists(data):
    """True when the person has a skill named story-build, which a bare name runs."""
    config = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")
    project = os.environ.get("CLAUDE_PROJECT_DIR")
    if project:
        project_skills = os.path.join(project, ".claude", "skills")
    else:
        cwd = data.get("cwd")
        project_skills = os.path.join(cwd, ".claude", "skills") if isinstance(cwd, str) else None
    for folder in (os.path.join(config, "skills"), project_skills):
        if folder and os.path.isfile(os.path.join(folder, BARE, "SKILL.md")):
            return True
    return False


def normalize(text):
    text = text.strip()
    if text.startswith("/"):
        text = text[1:]
    return text.lower()


def skill_names(tool_input):
    """The names a Skill call can carry, read from every field but args, which holds
    the user's own text and says nothing about which skill runs."""
    return {normalize(v) for k, v in tool_input.items() if k != "args" and isinstance(v, str)}


def is_builder_skill_call(data, tool_input):
    names = skill_names(tool_input)
    if BUILDER in names:
        return True
    return BARE in names and not own_skill_exists(data)


def is_coordinator_call(tool_input):
    names = skill_names(tool_input)
    return COORDINATOR in names or COORDINATOR_BARE in names


def is_builder_read(data, tool_input):
    path = tool_input.get("file_path")
    if not isinstance(path, str) or not path:
        return False
    if not os.path.isabs(path):
        cwd = data.get("cwd")
        base = cwd if isinstance(cwd, str) and cwd else os.getcwd()
        path = os.path.join(base, path)
    installed = os.path.join(plugin_root(), "skills", BARE, "SKILL.md")
    try:
        return os.path.samefile(path, installed)
    except (OSError, ValueError):
        return False


def folder_forms():
    """Every way a shell command can write the installed builder folder."""
    logical = plugin_root()
    forms = {logical, os.path.realpath(logical)}
    home = os.path.expanduser("~")
    if home and home != "/":
        for root in list(forms):
            if root.startswith(home + "/"):
                rest = root[len(home) + 1:]
                forms.update(("~/" + rest, "$HOME/" + rest, "${HOME}/" + rest))
    forms.update(("${CLAUDE_PLUGIN_ROOT}", "$CLAUDE_PLUGIN_ROOT"))
    return forms


def form_pattern(form):
    """The folder under one spelling of the root: any case, repeated slashes, and
    a quote that closes right after a variable name."""
    path = form + "/skills/" + BARE
    head = re.match(r"\$(\{\w+\}|\w+)", path)
    start = ""
    if head:
        start = re.escape(head.group(0)) + '"?'
        path = path[head.end():]
    return start + "/+".join(re.escape(part) for part in path.split("/"))


def is_builder_shell_read(tool_input):
    command = tool_input.get("command")
    if not isinstance(command, str):
        return False
    for form in folder_forms():
        pattern = PATH_START + form_pattern(form) + FOLDER_END
        if re.search(pattern, command, re.IGNORECASE):
            return True
    return False


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": reason,
    }}))


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return 1
    if not isinstance(data, dict):
        return 1
    tool_input = data.get("tool_input")
    if not isinstance(tool_input, dict):
        return 0
    tool = data.get("tool_name")
    if is_wright(data):
        # The builder is Wright's own flow; only the coordinator is off limits here.
        if tool == "Skill" and is_coordinator_call(tool_input):
            deny(IMPLEMENT_REASON)
        return 0
    if tool == "Skill" and is_builder_skill_call(data, tool_input):
        deny(SKILL_REASON)
    elif tool == "Read" and is_builder_read(data, tool_input):
        deny(READ_REASON)
    elif tool == "Bash" and is_builder_shell_read(tool_input):
        deny(READ_REASON)
    return 0


if __name__ == "__main__":
    sys.exit(main())

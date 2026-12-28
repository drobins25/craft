#!/usr/bin/env python3
"""Check-write-permission: Gate writes to story-driven or workflow-driven flow.

PreToolUse hook — allows writes if:
  1. File is in .craft/ or .claude/ directory
  2. File is outside the project workspace, or the project was never set up
     (neither .craft/.global-state nor .craft/project.md: write-gate.sh opens
     no gate there). A folder that shares the project's .craft through a link,
     as a worktree does, is inside the project
  3. dev_mode: true in .craft/settings.yaml
  4. The writing session holds a gate file, .craft/.gate/<session_id>
     (a workflow session's writes clear here too, on the gate of the session
     running it; an active session.md alone allows nothing)

Otherwise blocks with guidance to use craft workflow.

Fail open on ANY unexpected error — never crash a write gate.
"""
import json
import os
import re
import shlex
import subprocess
import sys


def _fwd(path):
    """`path` written with forward slashes, the way every comparison below is
    written. Windows hands folders over with backslashes. On a system whose own
    separator is the forward slash, the path comes back as it went in."""
    return path.replace("\\", "/") if os.sep == "\\" else path


def _plugin_path(path):
    """`path` with ${CLAUDE_PLUGIN_ROOT} filled in, quoted for a shell command."""
    return shlex.quote(os.path.expandvars(path))


def _git_repo_root():
    """Get the git repo root, or None."""
    try:
        result = subprocess.run(
            ["git", "rev-parse", "--show-toplevel"],
            capture_output=True, text=True, timeout=5
        )
        if result.returncode == 0:
            return result.stdout.strip()
    except Exception:
        pass
    return None


def _may_be_project(d):
    """Craft never takes the home folder, or a folder above it, as a project:
    a .craft/ there is a stray (mirrors find-workshop.sh)."""
    p = os.path.realpath(d)
    if p == "/":
        return False
    home = os.environ.get("HOME", "")
    if home:
        h = os.path.realpath(home)
        if p == h or h.startswith(p.rstrip(os.sep) + os.sep):
            return False
    return True


def _walk_up(start, top):
    """`start` and each folder above it that may be a project, ending at the git
    repository's top `top` when there is one."""
    top = os.path.realpath(top) if top else None
    d = start
    while _may_be_project(d):
        yield d
        if top and os.path.realpath(d) == top:
            return
        parent = os.path.dirname(d)
        if parent == d:
            return
        d = parent


def _find_nearest_craft():
    """The project for cwd, by find-workshop.sh's rule: walk up from cwd looking
    for .craft/.global-state, else .craft/project.md, never past the git
    repository's top or to the home folder; with none, cwd itself when its
    .craft/ holds stories (cycles/ or backlog/), a project init never set up. A
    set-up project above wins, so a hand-made .craft/ in a sub-folder never takes
    a folder out from under that project's gate."""
    start = os.getcwd()
    top = _git_repo_root()
    # Prefer .craft/.global-state (fully initialized project)
    for d in _walk_up(start, top):
        if os.path.isfile(os.path.join(d, ".craft", ".global-state")):
            return d.rstrip("/") + "/"

    # Then .craft/ with project.md but no .global-state. A bare .craft/ — e.g.
    # only mockups/ in a never-inited project — is not a project root; treating
    # it as one would arm the write gate against every source edit there.
    for d in _walk_up(start, top):
        if os.path.isdir(os.path.join(d, ".craft")) and os.path.isfile(
            os.path.join(d, ".craft", "project.md")
        ):
            return d.rstrip("/") + "/"

    if _may_be_project(start) and (
        os.path.isdir(os.path.join(start, ".craft", "cycles"))
        or os.path.isdir(os.path.join(start, ".craft", "backlog"))
    ):
        return start.rstrip("/") + "/"

    return None


def find_workshop():
    """Resolve the active Craft project root, by find-workshop.sh's rule.

    Resolution order:
      1. CRAFT_PROJECT_ROOT env var (set by session-start)
      2. Walk up from cwd looking for .craft/.global-state, else
         .craft/project.md; with none, cwd when its .craft/ holds stories
    """
    # 1. Check env var
    env_root = os.environ.get("CRAFT_PROJECT_ROOT", "")
    if env_root:
        root = _fwd(env_root).rstrip("/") + "/"
        if os.path.isdir(os.path.join(root, ".craft")):
            return root

    # 2. Walk up from cwd
    root = _find_nearest_craft()
    return _fwd(root) if root else root


SESSION_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,128}$")


def _is_craft_project(folder):
    craft = os.path.join(folder, ".craft")
    return os.path.isfile(os.path.join(craft, ".global-state")) or os.path.isfile(
        os.path.join(craft, "project.md")
    )


def session_holds_gate(session_id, project_root, file_path, cwd):
    """True when .craft/.gate/<session_id> is a file under the resolved root or
    under any Craft project that encloses the written file."""
    if not isinstance(session_id, str) or not SESSION_ID_RE.match(session_id):
        return False

    roots = [project_root]
    absolute = file_path if file_path.startswith("/") else os.path.join(cwd, file_path)
    d = os.path.dirname(os.path.normpath(absolute))
    while True:
        if _is_craft_project(d):
            roots.append(d)
        parent = os.path.dirname(d)
        if parent == d:
            break
        d = parent

    for root in roots:
        if os.path.isfile(os.path.join(root, ".craft", ".gate", session_id)):
            return True
    return False


def _git_checkout(folder):
    """(checkout, git folder) for `folder`: the top of its working tree, and the
    git folder every worktree of its repository shares. None outside git."""
    try:
        result = subprocess.run(
            ["git", "-C", folder, "rev-parse", "--show-toplevel", "--git-common-dir"],
            capture_output=True, text=True, timeout=5
        )
        if result.returncode == 0:
            top, common = result.stdout.splitlines()
            return os.path.realpath(top), os.path.realpath(os.path.join(folder, common))
    except Exception:
        pass
    return None


def _shares_project_craft(path, project_root):
    """True when `path` is in another worktree of this repository whose .craft is
    this project's own .craft through a link, as in a worktree Craft made. Folders
    joined that way are one project under one write gate. A .craft linked from
    another repository, from a plain folder or from a folder of the same checkout
    joins nothing. Where no .craft is a link, this is always False."""
    own = os.path.join(project_root, ".craft")
    own_real = os.path.realpath(own)
    own_linked = os.path.islink(own)
    d = os.path.dirname(os.path.normpath(path))
    while True:
        other = os.path.join(d, ".craft")
        if (
            (own_linked or os.path.islink(other))
            and os.path.isdir(other)
            and os.path.realpath(other) == own_real
        ):
            here = _git_checkout(project_root)
            there = _git_checkout(d) if here else None
            return bool(there) and here[1] == there[1] and here[0] != there[0]
        parent = os.path.dirname(d)
        if parent == d:
            return False
        d = parent


def deny():
    """Output deny decision in hookSpecificOutput format."""
    result = {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": (
                "BLOCKED: No active story or workflow session. "
                "For workflow sessions, run start-workflow-session.sh to activate the session first. "
                "For small targeted changes to existing behavior or appearance - a bug with a "
                "known root cause OR a small enhancement to something already built (different "
                "icon, wording, spacing) - use Skill(craft:adhoc). "
                "For new features or complex changes, use Skill(craft:craft-story-new) or "
                "Skill(craft:story-implement)."
            ),
        }
    }
    print(json.dumps(result, indent=2))


def main():
    # Read hook input from stdin
    input_data = json.load(sys.stdin)
    tool_input = input_data.get("tool_input", {})

    # Extract file path
    file_path = (
        tool_input.get("file_path", "")
        or tool_input.get("filePath", "")
        or ""
    )

    # If we can't determine file path, allow (fail open)
    if not file_path:
        return
    file_path = _fwd(file_path)

    # Get the working directory from input
    cwd = _fwd(input_data.get("cwd", "."))

    # Check 0: an EXISTING .craft/design/tokens.yaml is a merge target - the Write
    # tool regenerates whole files, which destroys every key and comment it didn't
    # think about (live-run incident 2026-07-11). Deny Write (not Edit) and carry the
    # correct action in the message. Creation (file absent) stays allowed - the
    # mockup cold path depends on it.
    tool_name = input_data.get("tool_name", "")
    if tool_name == "Write" and (
        file_path.endswith("/.craft/design/tokens.yaml")
        or file_path == ".craft/design/tokens.yaml"
    ):
        resolved_design_file = file_path if file_path.startswith("/") else os.path.join(cwd, file_path)
        if os.path.isfile(resolved_design_file):
            result = {
                "hookSpecificOutput": {
                    "hookEventName": "PreToolUse",
                    "permissionDecision": "deny",
                    "permissionDecisionReason": (
                        "BLOCKED: .craft/design/tokens.yaml already exists - it is a "
                        "merge target, never regenerated. For a keyed merge "
                        "(init extraction or inspiration Lock): run "
                        f"python3 {_plugin_path('${CLAUDE_PLUGIN_ROOT}/hooks/scripts/merge-tokens.py')} "
                        "merge .craft/design/tokens.yaml --template "
                        f"{_plugin_path('${CLAUDE_PLUGIN_ROOT}/templates/craft/design/tokens.yaml')} "
                        "with values on stdin as section.key=value|comment lines "
                        "(--precedence incoming for inspiration; --resolve only for "
                        "user-chosen conflict keys). For a single accepted-value "
                        "update (tweak reconcile, lock-decision): use the Edit tool "
                        "on the specific key's line."
                    ),
                }
            }
            print(json.dumps(result, indent=2))
            return

    # Check 1: Is this a .craft/ or .craft-director/ file? Always allow
    if "/.craft/" in file_path or file_path.startswith(".craft/"):
        return
    if "/.craft-director/" in file_path or file_path.startswith(".craft-director/"):
        return

    # Check 1b: Is this Claude's own internal storage? Always allow
    if "/.claude/" in file_path:
        return

    # Resolve project root
    project_root = find_workshop()

    # No project, or one init never set up (neither .global-state nor project.md):
    # allow. write-gate.sh opens no gate there either, so arming it would block
    # every write a build makes in it.
    if not project_root or not _is_craft_project(project_root.rstrip("/")):
        return

    # Check 2: Is the file outside the project? Always allow. A folder that
    # shares this project's .craft through a link is inside it. normcase lets a
    # Windows path match whatever its slashes and letter case; elsewhere it
    # changes nothing.
    resolved = file_path if os.path.isabs(file_path) else os.path.join(cwd, file_path)
    inside = os.path.normcase(resolved).startswith(os.path.normcase(project_root))
    if not inside and not _shares_project_craft(resolved, project_root):
        return

    # Check 3: dev_mode enabled?
    settings_file = os.path.join(project_root, ".craft", "settings.yaml")
    if os.path.isfile(settings_file):
        with open(settings_file, "r") as f:
            for line in f:
                stripped = line.strip()
                if stripped.startswith("dev_mode:"):
                    value = stripped.split(":", 1)[1].strip()
                    if value == "true":
                        return

    # Check 4: does the writing session hold a gate file? The file's name is the
    # session id the hook input carries; its content is never read. An opener
    # resolves its root through CRAFT_PROJECT_ROOT, which hooks never receive, so
    # the file is also looked for under every Craft project enclosing the file.
    if session_holds_gate(input_data.get("session_id"), project_root, file_path, cwd):
        return

    # All checks failed — block the write
    deny()


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass  # Fail open — any error allows the write
    sys.exit(0)

#!/usr/bin/env python3
"""Decision logic for wright-memory-gate.sh: keeps Wright's local memory out of git.

Wright's `memory: local` writes to <project>/.claude/agent-memory-local/craft-wright/,
which git does not ignore. This puts a `.gitignore` holding `*` inside that one folder.

Modes (first argument):
  start  SubagentStart: when the agent is craft:wright, make the folder and its
         .gitignore before Wright runs. Never blocks the start.
  tool   PreToolUse: a Write, Edit, MultiEdit or NotebookEdit into the folder, or a Wright
         Bash command that names it, makes sure the .gitignore is there first. The call is
         refused when it cannot be made safe: the .gitignore cannot be ensured, git
         already tracks a file in the folder (a .gitignore cannot untrack it), or the
         call targets the folder's own .gitignore. Every other call passes untouched.

Only the .gitignore inside Wright's folder is ever written; the project's own ignore
rules, the global git config and .git are never touched. Exits 1 on input that is not a
JSON object, which the shell wrapper turns into a held call.
"""
import json
import os
import re
import signal
import subprocess
import sys
import time

WRIGHT = "craft:wright"
REL = ".claude/agent-memory-local/craft-wright"
MARK = "/" + REL
# A path in a shell command that ends at the folder: an absolute prefix or a relative one.
CMD_PATH = re.compile(r"([^\s'\"=:;|&()<>]*?)" + re.escape(REL), re.IGNORECASE)
PROBES = ("MEMORY.md", "topic/note.md")


class Refuse(Exception):
    pass


# Every git call shares one deadline, inside the hook's 10-second budget.
BUDGET = 7.0
DEADLINE = [time.monotonic() + BUDGET]


def git(folder, args):
    """(returncode, stdout, stderr) of git run in folder, or None when git is not installed."""
    left = DEADLINE[0] - time.monotonic()
    if left <= 0:
        raise Refuse("git took too long to check the folder")
    # English messages, so "not a git repository" is recognised under any locale.
    env = dict(os.environ, LC_ALL="C", LANGUAGE="C")
    try:
        p = subprocess.Popen(
            ["git", "-C", folder] + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, env=env, start_new_session=True,
        )
    except FileNotFoundError:
        return None
    except OSError:
        raise Refuse("git could not be run to check the folder")
    try:
        out, err = p.communicate(timeout=left)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(p.pid, signal.SIGKILL)  # git and anything it started
        except OSError:
            pass
        p.communicate()
        raise Refuse("git took too long to check the folder")
    return p.returncode, out, err


def in_repo(folder):
    r = git(folder, ["rev-parse", "--is-inside-work-tree"])
    if r is None:
        return False
    if r[0] == 0:
        return r[1].strip() == "true"
    if "not a git repository" in r[2]:
        return False
    raise Refuse("git could not tell whether the folder is inside a repository")


def ignored(folder):
    for probe in PROBES:
        r = git(folder, ["check-ignore", "-q", "--no-index", "--", probe])
        if r is None or r[0] not in (0, 1):
            raise Refuse("git could not check the folder's ignore rules")
        if r[0] == 1:
            return False
    return True


def last_rule(path):
    """The last line of an ignore file that is a rule: not blank, not a comment."""
    rules = [
        line.strip() for line in open(path, encoding="utf-8").read().splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    ]
    return rules[-1] if rules else None


COMMENT = "# craft keeps Wright's memory out of git.\n"


def append_star(path):
    try:
        text = ""
        lead = ""
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                text = f.read()
            lead = "" if text == "" or text.endswith("\n") else "\n"
        else:
            lead = COMMENT  # only a file the gate creates gets the comment
        with open(path, "a", encoding="utf-8") as f:
            f.write(lead + "*\n")
    except (OSError, UnicodeDecodeError):
        raise Refuse("its .gitignore could not be written")


def ensure(folder):
    """Make folder and a .gitignore with `*`; raise Refuse when it cannot be made safe."""
    try:
        os.makedirs(folder, exist_ok=True)
    except OSError:
        raise Refuse("its folder could not be created")
    # The .gitignore comes first, before any git call, so a cut-off later leaves it in place.
    gi = os.path.join(folder, ".gitignore")
    if os.path.islink(gi) or (os.path.exists(gi) and not os.path.isfile(gi)):
        raise Refuse("its .gitignore is not a plain file")
    try:
        # Git's last matching rule wins, so `*` covers the folder only as the last rule.
        have = os.path.exists(gi) and last_rule(gi) == "*"
    except (OSError, UnicodeDecodeError):
        raise Refuse("its .gitignore could not be read")
    if not have:
        append_star(gi)
    repo = in_repo(folder)
    if repo:
        r = git(folder, ["ls-files", "-z", "--", "."])
        if r is None or r[0] != 0:
            raise Refuse("git could not list the files it tracks in the folder")
        if r[1]:
            raise Refuse(
                "git already tracks files in this folder, and an ignore rule cannot untrack them. "
                "Ask the user to run: git rm -r --cached " + REL
            )
    if repo and not ignored(folder):
        # An earlier rule in the same file un-ignores something: a last `*` wins over it.
        append_star(gi)
        if not ignored(folder):
            raise Refuse("git still does not ignore the folder's files")


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": (
            "Wright's memory folder (" + REL + ") is not safe to write to: " + reason + ". "
            "Skip saving memory for now and carry on with the rest of the work."
        ),
    }}))


def is_wright(data):
    agent_id = data.get("agent_id")
    return (
        data.get("agent_type") == WRIGHT
        and isinstance(agent_id, str)
        and agent_id.strip() != ""
    )


def project_dir(data):
    return os.environ.get("CLAUDE_PROJECT_DIR") or data.get("cwd") or os.getcwd()


def start(data):
    if data.get("agent_type") != WRIGHT:
        return
    try:
        ensure(os.path.join(project_dir(data), REL))
    except Refuse:
        pass  # the tool check still refuses each memory write that cannot be made safe


def folder_in_path(path, cwd):
    """(folder, rest) when path lies in Wright's folder, else None."""
    full = os.path.normpath(os.path.join(cwd, path))
    low = full.lower()
    i = low.find(MARK + "/")
    if i < 0 and low.endswith(MARK):
        i = len(low) - len(MARK)
    if i < 0:
        return None
    end = i + len(MARK)
    return full[:end], full[end:]


def tool(data):
    ti = data.get("tool_input")
    if not isinstance(ti, dict):
        return
    cwd = data.get("cwd") or os.getcwd()
    name = data.get("tool_name")
    folders = []
    if name in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        path = ti.get("file_path") or ti.get("notebook_path")
        hit = folder_in_path(path, cwd) if isinstance(path, str) and path else None
        if hit is None:
            return
        if hit[1].lower() == "/.gitignore":
            deny("its .gitignore is managed by craft and is not edited by hand")
            return
        folders.append(hit[0])
    elif name == "Bash" and is_wright(data):
        command = ti.get("command")
        low = command.lower() if isinstance(command, str) else ""
        if "craft-wright" not in low and "agent-memory-local" not in low:
            return
        # A path split across a cd can land in the folder of the project or of the cwd.
        # Only inside the project folder: a command that merely names the folder from
        # elsewhere, or names another project's path, leaves nothing behind there.
        proj = project_dir(data)
        folders.append(os.path.join(proj, REL))
        candidates = [os.path.join(cwd, REL)]
        for m in CMD_PATH.finditer(command):
            if m.group(1).startswith("/"):
                candidates.append(m.group(1) + REL)
        real = os.path.realpath(proj)
        folders += [c for c in candidates if (os.path.realpath(c) + os.sep).startswith(real + os.sep)]
    else:
        return
    try:
        for folder in dict.fromkeys(os.path.normpath(f) for f in folders):
            ensure(folder)
    except Refuse as e:
        deny(str(e))


def main():
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return 1
    if not isinstance(data, dict):
        return 1
    mode = sys.argv[1] if len(sys.argv) > 1 else "tool"
    if mode == "start":
        start(data)
    else:
        tool(data)
    return 0


if __name__ == "__main__":
    sys.exit(main())

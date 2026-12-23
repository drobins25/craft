#!/usr/bin/env python3
"""Decision logic for browser-gate.sh: what may touch craft's browser and its files.

Reads one PreToolUse input on stdin and prints a deny, or nothing. Exits 1 when
the input is not a JSON object, which the shell wrapper turns into a held
walkthrough call.

Never answers allow or ask: approving a call stays the user's own permission flow.

A craft browser is one with a live record, live/<name> under the craft browser
folder. The allowed folder is the record's own `folder`, never guessed from how
a path looks.
"""
import json
import os
import re
import sys

WALKTHROUGH = "craft:walkthrough-analyzer"
NAME = re.compile(r"cb[0-9a-f]{8}\Z")

READ_REASON = (
    "The walkthrough opens only its own pictures and page outlines, in the SHOTS "
    "folder from its brief."
)
BASH_REASON = "The walkthrough runs only playwright-cli commands on the browser in its brief."
FILE_REASON = "Leave out --filename, or give a path inside %s."

# The ones that open or end a browser, move sign-ins or other browsers' data, or
# install software.
NOT_FOR_WALKTHROUGH = {
    "open", "close", "attach", "state-save", "state-load", "install",
    "install-browser", "close-all", "kill-all", "delete-data",
}

# Words that stand before the command they run.
LEADERS = {"if", "then", "elif", "else", "while", "until", "do", "!", "{", "time",
           "command", "exec", "nohup", "env"}


def live_folder(name):
    """The run folder of a craft browser, or None without a whole record."""
    if not NAME.match(name):
        return None
    base = os.environ.get("CRAFT_BROWSER_HOME") or os.path.join(
        os.environ.get("HOME") or os.path.expanduser("~"), ".cache", "craft", "browser")
    try:
        with open(os.path.join(base, "live", name), encoding="utf-8", errors="surrogateescape") as handle:
            text = handle.read()
    except OSError:
        return None
    if not text.endswith("\n"):
        return None
    fields = dict(line.split("=", 1) for line in text.split("\n") if "=" in line)
    if not fields.get("folder") or not fields.get("project") or not fields.get("started", "").isdigit():
        return None
    return fields["folder"]


def inside(path, folder):
    """True when path is under folder with links followed, however .. is read."""
    root = os.path.normcase(os.path.realpath(folder))
    for form in (path, os.path.normpath(path)):
        real = os.path.normcase(os.path.realpath(form))
        if not real.startswith(root.rstrip(os.sep) + os.sep):
            return False
    return True


def heredoc_end(command, start, delimiters):
    """Where the text after the heredoc bodies opened on the line ending at start begins."""
    at = start
    for delimiter, strip_tabs in delimiters:
        while at < len(command):
            end = command.find("\n", at)
            end = len(command) if end < 0 else end
            line = command[at:end]
            at = end + 1
            if (line.lstrip("\t") if strip_tabs else line) == delimiter:
                break
    return at


def lex(command):
    """Splits a shell command into ("word", text) and ("op", text) tokens.

    The second value is True when the command does anything beyond passing
    literal words and joining commands: an expansion, a substitution, a
    redirect, a comment or an unclosed quote. Comments and heredoc bodies yield
    no words, so text that only mentions a command is never read as one.
    """
    tokens, word, quoted = [], [], False
    extra = False
    heredocs, want_delimiter = [], None
    i, size = 0, len(command)

    def flush():
        nonlocal word, quoted, want_delimiter
        if word or quoted:
            text = "".join(word)
            if want_delimiter is not None:
                heredocs.append((text, want_delimiter))
                want_delimiter = None
            else:
                tokens.append(("word", text))
        word, quoted = [], False

    while i < size:
        char = command[i]
        if char == "\\":
            if command[i + 1:i + 2] != "\n":
                word.append(command[i + 1:i + 2])
                quoted = True
            i += 2
            continue
        if char == "'":
            end = command.find("'", i + 1)
            if end < 0:
                extra, end = True, size
            word.append(command[i + 1:end])
            quoted = True
            i = end + 1
            continue
        if char == '"':
            i += 1
            while i < size and command[i] != '"':
                inner = command[i]
                if inner == "\\" and command[i + 1:i + 2] in ('"', "\\", "$", "`", "\n"):
                    if command[i + 1] != "\n":
                        word.append(command[i + 1])
                    i += 2
                    continue
                if inner == "`" or (inner == "$" and command[i + 1:i + 2] in ("(", "{", "[")):
                    extra = True
                word.append(inner)
                i += 1
            if i >= size:
                extra = True
            quoted = True
            i += 1
            continue
        if char in " \t\r":
            flush()
            i += 1
            continue
        if char == "#" and not word and not quoted:
            extra = True
            end = command.find("\n", i)
            i = size if end < 0 else end
            continue
        if char in "<>" or command[i:i + 2] == "&>":
            extra = True
            flush()
            if command[i:i + 2] == "<<" and command[i:i + 3] != "<<<":
                strip_tabs = command[i + 2:i + 3] == "-"
                want_delimiter = strip_tabs
                i += 3 if strip_tabs else 2
                continue
            i += 1
            while i < size and command[i] in "<>&|":
                i += 1
            continue
        if char in ";|&()`\n":
            flush()
            pair = command[i:i + 2]
            op = pair if pair in ("&&", "||") else char
            if op == "`":
                extra = True
            tokens.append(("op", op))
            i += len(op)
            if op == "\n" and heredocs:
                i = heredoc_end(command, i, heredocs)
                heredocs = []
            continue
        if char == "$":
            extra = True
        word.append(char)
        i += 1
    flush()
    return tokens, extra


def walkthrough_commands(command):
    """The word lists of a command made only of literal commands joined by &&,
    or None for anything else."""
    tokens, extra = lex(command)
    if extra:
        return None
    commands, current, ended, joined = [], [], False, False
    for kind, text in tokens:
        if kind == "word":
            if ended:
                return None
            current.append(text)
            joined = False
        elif text == "&&":
            if not current or ended:
                return None
            commands.append(current)
            current, joined = [], True
        elif text == "\n":
            ended = bool(current)
        else:
            return None
    if joined:
        return None
    if current:
        commands.append(current)
    return commands or None


def sessions(words):
    """Every browser name a command's words select."""
    names = []
    for at, word in enumerate(words):
        match = re.match(r"(?:-s|--s|--session)=(.*)\Z", word, re.S)
        if match:
            names.append(match.group(1))
        elif word in ("-s", "--s", "--session") and at + 1 < len(words):
            names.append(words[at + 1])
    return names


def walkthrough_may_run(words):
    if len(words) < 2 or words[0] != "playwright-cli":
        return False
    flags = [w for w in words[1:] if w.startswith("-s=")]
    if len(flags) != 1 or live_folder(flags[0][3:]) is None:
        return False
    # Any other way of naming a browser would override the one checked.
    if any(w != flags[0] and re.match(r"(--s(ession)?(=|\Z)|-[A-Za-z]*s)", w) for w in words[1:]):
        return False
    rest = words[2:] if words[1] == flags[0] else words[1:]
    if not rest or rest[0].startswith("-"):
        return False
    return rest[0] not in NOT_FOR_WALKTHROUGH


def opens_a_file(words):
    """True for a goto or tab-new to a file: address. A file: app's browser can
    open any file on disk, so this would show the walkthrough the source."""
    args = [w for w in words[1:] if not w.startswith("-s=")]
    if not args or args[0] not in ("goto", "tab-new"):
        return False
    for word in args[1:]:
        # As the browser reads an address: tabs and new lines dropped, leading
        # blanks and control characters ignored, any letter case.
        address = re.sub(r"[\t\r\n]", "", word).lstrip("".join(map(chr, range(33)))).lower()
        if re.sub(r"\A(view-source:)+", "", address).startswith("file:"):
            return True
    return False


def playwright_calls(command):
    """(browser names, arguments) of each playwright-cli call anywhere in a command."""
    tokens, _ = lex(command)
    words = []
    for kind, text in tokens + [("op", ";")]:
        if kind == "word":
            words.append(text)
            continue
        named = []
        while words:
            head = words[0]
            if re.match(r"[A-Za-z_]\w*=", head):
                key, value = head.split("=", 1)
                if key == "PLAYWRIGHT_CLI_SESSION":
                    named.append(value)
            elif head == "timeout" and len(words) > 1:
                words = words[1:]
            elif head not in LEADERS and head != "npx":
                break
            words = words[1:]
        if words and (os.path.basename(words[0]) == "playwright-cli" or words[0].startswith("@playwright/cli")):
            names = sessions(words[1:]) or named
            yield names[-1:], words[1:]
        words = []


def files_written(args):
    """The files a call names for the tool to write."""
    plain = [a for a in args if not re.match(r"(-s|--s|--session)=", a)]
    for at, arg in enumerate(plain):
        if arg.startswith("--filename="):
            yield arg[len("--filename="):]
        elif arg == "--filename":
            yield plain[at + 1] if at + 1 < len(plain) else ""
        elif arg == "video-start" and at + 1 < len(plain) and not plain[at + 1].startswith("-"):
            yield plain[at + 1]


def misplaced_file(command):
    """The run folder a call should have written into, or None."""
    for names, args in playwright_calls(command):
        folder = live_folder(names[0]) if names else None
        if folder is None:
            continue
        for path in files_written(args):
            if not (os.path.isabs(path) and inside(path, folder)):
                return folder
    return None


def read_allowed(data, path):
    if not isinstance(path, str) or not path:
        return False
    if not os.path.isabs(path):
        cwd = data.get("cwd")
        path = os.path.join(cwd if isinstance(cwd, str) and cwd else os.getcwd(), path)
    base = os.environ.get("CRAFT_BROWSER_HOME") or os.path.join(
        os.environ.get("HOME") or os.path.expanduser("~"), ".cache", "craft", "browser")
    try:
        names = os.listdir(os.path.join(base, "live"))
    except OSError:
        return False
    folders = (live_folder(name) for name in names)
    return any(folder and inside(path, folder) for folder in folders)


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
    tool = data.get("tool_name")
    tool_input = data.get("tool_input")
    if not isinstance(tool_input, dict):
        tool_input = {}
    agent_id = data.get("agent_id")
    walkthrough = (data.get("agent_type") == WALKTHROUGH
                   and isinstance(agent_id, str) and agent_id.strip() != "")

    if tool == "Read":
        if walkthrough and not read_allowed(data, tool_input.get("file_path")):
            deny(READ_REASON)
    elif tool == "Bash":
        command = tool_input.get("command")
        if not isinstance(command, str):
            command = ""
        if walkthrough:
            commands = walkthrough_commands(command)
            if not commands or not all(walkthrough_may_run(words) for words in commands):
                deny(BASH_REASON)
                return 0
            if any(opens_a_file(words) for words in commands):
                deny(READ_REASON)
                return 0
        folder = misplaced_file(command)
        if folder is not None:
            deny(FILE_REASON % folder)
    return 0


if __name__ == "__main__":
    sys.exit(main())

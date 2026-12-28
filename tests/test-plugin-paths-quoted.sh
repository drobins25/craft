#!/bin/bash
# test-plugin-paths-quoted.sh - every shell call to a plugin path in craft's
# commands, skills and agents keeps the path as one word, so the call still runs
# when the plugin is installed under a folder with a space in its name.
#
# Claude Code pastes the real plugin path into the text, so the check does the
# same: it puts a path with a space in place of ${CLAUDE_PLUGIN_ROOT} (or a
# <PLUGIN_ROOT> placeholder), splits the command into words the way a shell
# would, and requires the path to survive as one word.
#
# A shell call is a use that names a .sh or .py script, or that is an argument of
# a shell command or a --flag. Other uses are paths an agent reads, and stay
# unquoted.
# Usage: bash tests/test-plugin-paths-quoted.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

# First line: "<shell calls found> <split calls>". Then one "file:line path" for
# each split call (a backslash-continued command reports its first line).
scan() {
  python3 -I - "$1" <<'PY'
import os, re, sys

REF = re.compile(r'(?:\$\{CLAUDE_PLUGIN_ROOT\}|\$CLAUDE_PLUGIN_ROOT\b|<PLUGIN_ROOT>|\[PLUGIN_ROOT\])(/[^\s`"\'()]*)?')
SPAN = re.compile(r'(`+)(.+?)\1')
FENCE = re.compile(r'^[\s>]*(`{3,}|~{3,})(.*)$')
SPACED = "/tmp/plugin root with spaces/craft"
HERE = "/tmp/plugin here root/craft"
COMMANDS = {"bash", "sh", "zsh", "source", ".", "python", "python3", "node", "cat", "cp", "mv",
            "ls", "cd", "head", "tail", "grep", "sed", "awk", "jq", "find", "test", "diff", "chmod"}
# Lines that name a script for an agent to read and do not run it.
MENTIONS = (
    ("commands/craft-init.md", "see `${CLAUDE_PLUGIN_ROOT}/hooks/scripts/merge-tokens.py` (docstring)"),
    ("commands/references/annotate-inline.md", "Everything here runs through `${CLAUDE_PLUGIN_ROOT}/hooks/scripts/annotate-run.sh`."),
)


def logical_lines(text):
    """(line number, line); inside a code fence, backslash continuations are joined."""
    fence, pending, start = None, "", 0
    for number, line in enumerate(text.split("\n"), 1):
        mark = FENCE.match(line)
        if mark and not pending:
            ticks, info = mark.group(1), mark.group(2).strip()
            if fence is None:
                fence = ticks
                continue
            if ticks[0] == fence[0] and len(ticks) >= len(fence) and not info:
                fence = None
                continue
        if not pending:
            start = number
        if fence and line.rstrip().endswith("\\"):
            pending += line.rstrip()[:-1] + " "
            continue
        yield start, pending + line
        pending = ""


def words(command):
    """The words a shell would see, including those inside $( ), even within quotes."""
    out, frames, i = [], [["", None]], 0  # each frame: [word so far, open quote]

    def end_word():
        if frames[-1][0]:
            out.append(frames[-1][0])
        frames[-1][0] = ""

    while i < len(command):
        char, quote = command[i], frames[-1][1]
        if quote != "'" and command.startswith("$(", i):
            frames.append(["", None])
            i += 2
            continue
        if quote:
            if char == quote:
                frames[-1][1] = None
            else:
                frames[-1][0] += char
        elif char == '"' or (char == "'" and not (i and command[i - 1].isalnum())):
            frames[-1][1] = char  # an apostrophe inside a word opens no quote
        elif char == ")" and len(frames) > 1:
            end_word()
            frames.pop()
        elif char == "#" and not frames[-1][0]:
            break
        elif char.isspace() or char in ";|&":
            end_word()
        else:
            frames[-1][0] += char
        i += 1
    while frames:
        end_word()
        frames.pop()
    return out


def is_shell_call(before, path):
    if path.endswith((".sh", ".py")):
        return True
    before = before.rstrip("\"'")
    if re.search(r'(^|\s)--[A-Za-z][\w-]*[=\s]+$', before):
        return True
    command = re.split(r'\$\(|[|;&{]', before)[-1].split()
    while command and (command[0] in ("Bash:", "Run", "!") or re.match(r'^[A-Za-z_]\w*=', command[0])):
        command = command[1:]
    return bool(command) and command[0].lstrip("!") in COMMANDS


def stays_one_word(segment, ref):
    path = ref.group(1) or ""
    spaced = lambda text: REF.sub(lambda m: SPACED + (m.group(1) or ""), text)
    rendered = spaced(segment[:ref.start()]) + HERE + path + spaced(segment[ref.end():])
    return any(HERE + path in word for word in words(rendered))


root = sys.argv[1]
calls, split = 0, []
for top in ("commands", "skills", "agents"):
    for folder, folders, names in os.walk(os.path.join(root, top)):
        folders.sort()
        for name in sorted(n for n in names if n.endswith(".md")):
            full = os.path.join(folder, name)
            rel = os.path.relpath(full, root).replace(os.sep, "/")
            with open(full, encoding="utf-8") as handle:
                text = handle.read()
            for number, line in logical_lines(text):
                spans = [(m.start(2), m.group(2)) for m in SPAN.finditer(line)]
                for found in REF.finditer(line):
                    offset, segment = 0, line
                    for begin, body in spans:
                        if begin <= found.start() < begin + len(body):
                            offset, segment = begin, body
                    ref = REF.match(segment, found.start() - offset)
                    if not is_shell_call(segment[:ref.start()], ref.group(1) or ""):
                        continue
                    if any(rel == f and said in line and ref.group(0) in said for f, said in MENTIONS):
                        continue
                    calls += 1
                    if not stays_one_word(segment, ref):
                        split.append("%s:%d %s" % (rel, number, ref.group(0)))
print(calls, len(split))
print("\n".join(split))
PY
}

FIXTURE="$(mktemp -d)"
trap 'rm -rf -- "$FIXTURE"' EXIT
mkdir -p "$FIXTURE/commands" "$FIXTURE/skills/s" "$FIXTURE/agents"
cat > "$FIXTURE/commands/split.md" <<'MD'
Run `${CLAUDE_PLUGIN_ROOT}/s/inline.sh open` now.
```bash
bash ${CLAUDE_PLUGIN_ROOT}/s/fenced.sh list
dir=$(${CLAUDE_PLUGIN_ROOT}/s/substituted.sh --values -)
echo "$X" | python3 "${CLAUDE_PLUGIN_ROOT}/s/quoted.py" merge \
  --template ${CLAUDE_PLUGIN_ROOT}/templates/flag.yaml
cat ${CLAUDE_PLUGIN_ROOT}/templates/command.yaml
```
Bash: ${CLAUDE_PLUGIN_ROOT}/s/labelled.sh → the session's rows
Don't skip `bash <PLUGIN_ROOT>/s/placeholder.sh`.
MD
cat > "$FIXTURE/skills/s/quoted.md" <<'MD'
Run `"${CLAUDE_PLUGIN_ROOT}/s/inline.sh" open` now.
```bash
bash "${CLAUDE_PLUGIN_ROOT}/s/fenced.sh" list
dir=$("${CLAUDE_PLUGIN_ROOT}/s/substituted.sh" --values -)
[ "$(bash "${CLAUDE_PLUGIN_ROOT}/s/nested.sh" check)" = mine ] && echo yes
echo "$X" | python3 "${CLAUDE_PLUGIN_ROOT}/s/quoted.py" merge \
  --template "${CLAUDE_PLUGIN_ROOT}/templates/flag.yaml"
cat "${CLAUDE_PLUGIN_ROOT}"/templates/command.yaml
```
Bash: "${CLAUDE_PLUGIN_ROOT}/s/labelled.sh" → the session's rows
MD
cat > "$FIXTURE/agents/reads.md" <<'MD'
Read `${CLAUDE_PLUGIN_ROOT}/commands/references/a.md` first; agents are in `${CLAUDE_PLUGIN_ROOT}/agents/*.md`.
You CANNOT resolve `${CLAUDE_PLUGIN_ROOT}` yourself.
```
PLUGIN_ROOT: ${CLAUDE_PLUGIN_ROOT}
[Paste full contents of ${CLAUDE_PLUGIN_ROOT}/commands/references/a.md]
${CLAUDE_PLUGIN_ROOT}/commands/references/a.md
```
MD

begin_test "the check catches a split plugin path (it can fail) and leaves read paths alone"
assert_eq "only the unquoted shell calls are flagged" '16 7
commands/split.md:1 ${CLAUDE_PLUGIN_ROOT}/s/inline.sh
commands/split.md:3 ${CLAUDE_PLUGIN_ROOT}/s/fenced.sh
commands/split.md:4 ${CLAUDE_PLUGIN_ROOT}/s/substituted.sh
commands/split.md:5 ${CLAUDE_PLUGIN_ROOT}/templates/flag.yaml
commands/split.md:7 ${CLAUDE_PLUGIN_ROOT}/templates/command.yaml
commands/split.md:9 ${CLAUDE_PLUGIN_ROOT}/s/labelled.sh
commands/split.md:10 <PLUGIN_ROOT>/s/placeholder.sh' "$(scan "$FIXTURE")"

begin_test "commands, skills and agents keep every plugin path in a shell call as one word"
RESULT="$(scan "$PLUGIN_ROOT")"
assert_not_eq "shell calls were found to check" "0" "$(echo "$RESULT" | head -1 | cut -d' ' -f1)"
assert_eq "no shell call splits the plugin path" "" "$(echo "$RESULT" | tail -n +2)"

finish_tests "test-plugin-paths-quoted"

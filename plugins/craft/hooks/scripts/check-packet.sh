#!/usr/bin/env bash
# check-packet.sh - run a finished story's commands and write one page of
# their results.
#
# Story Final runs build last, once nothing is left to finish, and once more
# after fixing a failed run, unless only tests were wrong: then proved runs the
# corrected tests and finishes the failed run. build works out which commands
# show the story left the project building and tested, runs them, and writes one
# page: each command's result, what
# changed, and the story's Acceptance items, numbered. Nobody who reads the
# page needs to know where the commands came from: that is decided here and
# nowhere else, and the page never says.
#
#   check-packet.sh list <story-file> <project-dir>
#       Prints the commands build would run, numbered, in the order they run,
#       then under "Not run, needs a reader:" every line it will not run.
#       Runs nothing and writes nothing.
#
#   check-packet.sh build <story-file> <project-dir> <out-dir>
#       Runs each command through sh inside <project-dir>, with no standard
#       input, and writes into <out-dir>:
#         packet.md          the page: every command with passed, FAILED or
#                            could not start, and its seconds; the last 20
#                            lines of each one that did not pass; the lines
#                            it did not run; what changed (git status); the
#                            Acceptance items, numbered
#         command-<n>.cmd    the exact text of command <n>
#         command-<n>.log    everything command <n> printed
#         commands.tsv       <n>, exit code and seconds for each command
#         plan.json          the command list and the Acceptance items
#         items.count        how many Acceptance items the page numbers
#         tree.before        a fingerprint of the tree outside every .craft/, for verify
#         scratch/           an empty folder for the reader's own files
#       Prints "packet: <path>", one "commands: ..." line, "not run, needs a
#       reader: <n>" when there are such lines, "acceptance items: <n>", and
#       "tree: no fingerprint taken (<why>)" when it could take none.
#       Run again, it runs the same commands the same way and replaces all of
#       the above. With CHECK_PACKET_REUSE=1 and an earlier run in <out-dir>
#       it runs nothing and only writes the page again. CHECK_STORY_TITLE and
#       CHECK_ACCEPTANCE_FROM replace the story title and the "Acceptance
#       copied from" line on the page.
#
#       A build that ran its commands also writes <project-dir>/.craft/.full-run.<story name>
#       (one record for each story, so two stories built in one project never share one)
#       when <project-dir>/.craft exists: "story: <name>", "exit: <0, 1 or 3>",
#       "fingerprint: taken" or "fingerprint: none (<why>)", "changed: yes" when
#       the commands changed what git would stage, "changed: unknown" when that
#       could not be read before them (else "changed: no"), then what
#       `git add -A` would stage after them outside every .craft/, as `git ls-files -s -z` prints it,
#       then, after the line "changed paths" and only when "changed: yes", the
#       paths whose entry the commands changed (NUL-separated),
#       and last the line "end of record". Before its commands start, an earlier record is overwritten
#       with "exit: running", so it never outlives a run; one that cannot be set
#       aside, or a record that cannot be written, is exit 2. A build under
#       CHECK_PACKET_REUSE never writes it. A record proved has finished also
#       holds "proved: yes"; the next build writes its record from scratch.
#
#   check-packet.sh proved <story-file> <project-dir> <proof-command> <test-file>...
#       Finishes a failed full run whose only failures were wrong tests, by
#       proving the corrected ones. <test-file> is each corrected test, relative
#       to <project-dir>; a leading "./" is dropped. Needs a whole record of this
#       story with "exit: 1" and "fingerprint: taken", and runs nothing without
#       one. Before the proof, what git would stage, every .craft/ left out, has
#       to differ from the record in exactly the named files, each one a file the
#       run had and still has, with a path that names a test (a test, tests,
#       spec, specs, e2e or cy word or folder, or a name ending Test, Tests, Spec
#       or Specs). Then <proof-command> runs through sh inside <project-dir>,
#       with no standard input, and its last 20 lines are printed. It has to exit
#       0 and change nothing git would stage. The record keeps "exit: 1", gains
#       "proved: yes", and holds the files as they are now. Every other ending
#       leaves the record as it was. It cannot tell whether every failure was in
#       the named tests: the run's logs have to show that.
#
#   check-packet.sh fresh <story-file> <project-dir> <commit-list> [<index-file>]
#       Checks that the last full run covers the files a commit list names.
#       Exit 0 when .craft/.full-run.<story name> names this story, its exit is 0 or 3
#       (or 1 with "proved: yes"), and for every listed path outside every .craft/ that git does not ignore, what
#       `git add` would stage now (a file's content, a link's target, a
#       submodule's commit, each file in a folder) is what it would have staged
#       at the run. Exit 4, with a "refused:"
#       line, when there is no run of this story on record, the run failed and
#       was not proved, or
#       a path changed (each listed), or the run did not finish, or the run
#       changed a path the commit list names (each listed). A change to any other
#       path does not count: the commit is judged on its own files. Exit 5, with a "cannot verify:" line, when the run took
#       no fingerprint or a path cannot be read now. With <index-file>, the
#       paths are compared as that index holds them (the index a commit is about
#       to publish) instead of as git would stage them now. A leading "./" on a
#       commit list line is dropped.
#
#   OLD=<text> NEW=<text> check-packet.sh break <work-dir> <out-dir> <file> <proof-command>
#       Replaces the first <text> of OLD in <file> (relative to <work-dir>)
#       with NEW, runs <proof-command> in <work-dir>, prints "proof exit <n>"
#       and up to 20 of its lines that say fail, not ok or error, and puts
#       the file back, also when interrupted. Refuses to start while an
#       earlier break is still in place.
#
#   check-packet.sh verify <work-dir> <out-dir>
#       Checks <out-dir>/results.md against the packet, then compares the tree
#       with the fingerprint build took. Prints one "results: ..." line, with
#       each problem under it, and one "tree: ..." line, with each changed
#       path under it. results.md needs:
#         one line starting "Verdict: PASS" or "Verdict: FAIL"
#         one row "| <n> | <proof> | <broke it> | <result> |" for each
#         Acceptance item, and one row "U" for using the finished work
#           proof     none, "command <n>", <path>:<line> or
#                     "read: <path>:<line>", parts joined by " + "
#           broke it  red, green or n/a
#           result    pass, "fail: F<n>", "read: holds", "read: fails: F<n>"
#                     or waiting; on row U "pass: ...", "fail: F<n>",
#                     "not run: ..." or waiting
#       A row with a green or missing proof cannot pass. A row that cites
#       "command <n>" needs <n> to be a command of the packet, and a pass can
#       rest only on a command that passed. The Verdict has to agree with the
#       rows: PASS with a row that fails or waits is a problem, and so is FAIL
#       with none. A tree that changed, or that could not be compared, is a
#       problem.
#
# Where the commands come from:
#   1. The story's own commands. Each "### Chunk N" section may hold a
#      "**Run:**" list, and every chunk's lines are taken in chunk order. A
#      plain line is a list marker, one command in backticks, and at most one
#      note in parentheses after it: the command runs and the note is dropped.
#      A command named in several chunks runs once, at its first place. Any
#      other line under a Run heading (words before the command, an
#      expectation after it, no backticks, a code block) is never run: it goes
#      on the page word for word, with its chunk, for a reader.
#      A "## Full Suite" section, wherever it sits, is read the same way and
#      its commands run last, after what the chunks list, or after 2 below
#      when no chunk holds a Run line. A command already listed keeps its
#      earlier place and is not run twice.
#   2. The project's checks, used only when no chunk holds a Run line. These
#      are the commands that show a project still builds and passes its tests:
#        lint    "<pm> run lint"  when package.json has a "lint" script
#        build   "<pm> run build" when package.json has a "build" script
#        tests   "npx vitest run" when vitest is a dependency or
#                vitest.config.ts or .js exists; else
#                "<pm> test -- --watchAll=false" when jest.config.ts or .js
#                exists; else "<pm> test" when package.json has a "test" script
#        then every gate in .craft/quality.yaml that is not named typecheck,
#        lint, build or tests and carries both a command and a verified
#        stamp, in file order, exactly as written.
#      A gate with "enabled: false" is left out, which for lint, build and
#      tests switches that check off. A gate written with a YAML anchor, an
#      alias or a merge key is not read: nothing is run for it and the page
#      says so by name. <pm> is package_manager in .craft/project.md when it
#      names pnpm, npm, yarn or bun, else the first lockfile found
#      (pnpm-lock.yaml, yarn.lock, bun.lockb, package-lock.json), else npm.
#      On this path a gate with "blocking: false" that fails, or cannot
#      start (exit 127), is shown and does not fail the run, unless the Full
#      Suite names the same command: then it blocks. Any other
#      command that cannot start fails the run like any failure, and the page
#      says it could not start. Among the story's own commands every exit
#      other than 0 is a failure.
#   The Acceptance items come from the story's "## Acceptance" section.
#
# Exit, list and build: 0 when no command failed (list: when there is a
# command to run), 1 when a command failed (build only), 3 when there was
# nothing to run, no command could start, or the only commands that ran were
# gates that do not block and none of them passed (build only), which is
# never a pass, and 2 with
# a message for a bad call, a story or project that cannot be read, or a page
# that could not be written. With no mode or an unknown one, prints this
# header and exits 2.
# Exit, proved: 0 when the failed run is finished; 1 when the proof failed; 4,
# with a "refused:" line, when there is no failed run of this story to finish,
# the files that changed are not exactly the named tests, the proof changed a
# file, or the record changed while it ran; 5, with a "cannot verify:" line,
# when the run took no fingerprint or git cannot read every file; 2 for a bad
# call (no proof command, no test file) or a record that cannot be written; 130
# when interrupted.
# Exit, break: 0 when the proof ran, whatever it returned; 1 when an earlier
# break is still in place or <file> is missing; 3 when the text in OLD is not
# in <file>.
# Exit, verify: 0 when the results and the tree both hold, 1 otherwise.
set -euo pipefail
# shellcheck source=craft-out.sh
CP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$CP_DIR/craft-out.sh"

mode="${1:-}"

usage() { # prints the header above
  awk 'NR > 1 { if ($0 !~ /^#/) exit; sub(/^# ?/, ""); print }' "$0"
}

fingerprint() { # <work-dir> <file>: writes "sha  path" per file, sorted, to <file>
  # Ignored files and every .craft/ (craft-out.sh) are left out, and so is a path git still lists that is not a regular file:
  # one deleted and not committed, a submodule or nested repository, a link to a folder. Returns 3 outside a git repository and 1 when a listed file
  # could not be read. On either, <file> is removed: a half-taken fingerprint is never compared.
  rm -f "$2" "$2.partial"
  [ "$(cd "$1" && git rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ] || return 3
  if ( cd "$1" && git ls-files -co --exclude-standard -z -- . "${CRAFT_OUT[@]}" | sort -z \
         | perl -0ne 'chomp; print "$_\0" if -f $_' | xargs -0 shasum ) > "$2.partial" 2>/dev/null; then
    mv "$2.partial" "$2"
  else
    rm -f "$2.partial"
    return 1
  fi
}

staged_view() { # <work-dir> <file>: what `git add -A` would stage under <work-dir>, every .craft/ left out, as `git ls-files -s -z`
  # Taken in a copy of the index, so nothing the user staged changes. Mode and object id per
  # path: a file's content, a link's target, a submodule's commit, each file in a folder.
  # Returns 3 outside a git repository and 1 when git could not add a path (a file it cannot
  # read). On either, <file> is removed.
  local work="$1" index real rc=0
  rm -f "$2"
  [ "$(cd "$work" && git rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ] || return 3
  real="$(cd "$work" && git rev-parse --git-path index)" || return 3
  case "$real" in /*) ;; *) real="$work/$real" ;; esac
  index="$(mktemp -d)/index" || return 1
  [ ! -f "$real" ] || cp "$real" "$index" || rc=1
  if [ "$rc" = 0 ] && ( cd "$work" && GIT_INDEX_FILE="$index" git add -A -- . "${CRAFT_OUT[@]}" >/dev/null 2>&1 \
       && GIT_INDEX_FILE="$index" git ls-files -s -z ) > "$2.partial"; then
    mv "$2.partial" "$2"
  else
    rm -f "$2.partial"; rc=1
  fi
  rm -rf "$(dirname "$index")"
  return "$rc"
}

changed_paths() { # <before> <after>: the paths whose entry differs between two staged views, NUL-separated
  python3 - "$1" "$2" <<'PYEOF'
import sys

def read(path):
    found = {}
    for item in open(path, 'rb').read().split(b'\0'):
        if item:
            info, _, name = item.partition(b'\t')
            found[name] = info
    return found

before, after = read(sys.argv[1]), read(sys.argv[2])
for name in sorted(n for n in set(before) | set(after) if before.get(n) != after.get(n)):
    sys.stdout.buffer.write(name + b'\0')
PYEOF
}

planner() { # plan|list|render ... : reads the story and the project, writes the page. Runs no command.
  python3 - "$@" <<'PYEOF'
import json
import os
import re
import subprocess
import sys

PACKAGE_MANAGERS = ('pnpm', 'npm', 'yarn', 'bun')
LOCKFILES = (('pnpm-lock.yaml', 'pnpm'), ('yarn.lock', 'yarn'), ('bun.lockb', 'bun'),
             ('package-lock.json', 'npm'))
BUILT_IN_GATES = ('typecheck', 'lint', 'build', 'tests')


class Stop(Exception):
    """Something that keeps the script from doing its job; the message is for the caller."""


def read_text(path):
    with open(path, 'rb') as handle:
        return handle.read().decode('utf-8', errors='replace').lstrip('\ufeff')


def split_lines(text):
    return [line[:-1] if line.endswith('\r') else line for line in text.split('\n')]


# ---------------------------------------------------------------- markdown

FENCE = re.compile(r'^ {0,3}(`{3,}|~{3,})(.*)$')
CHUNK = re.compile(r'^### Chunk (\d+)(?:[:/\s]|$)')
HEADING = re.compile(r'^#{1,6}(?:\s|$)')
RUN = re.compile(r'^\*\*Run:\*\*[ \t]*(.*)$')
ITEM = re.compile(r'^(?:[-*+]|\d+[.)])[ \t]+(.*)$')
BOX = re.compile(r'^\[[ xX]\][ \t]+(.*)$')
FULL_SUITE = re.compile(r'^## Full Suite[ \t]*$')
SUITE = 'suite'  # stands where a chunk number would, for lines of the Full Suite section
ACCEPTANCE = re.compile(r'^## Acceptance(?: [Cc]riteria)?[ \t]*(?:\(.*\))?[ \t]*:?[ \t]*$')


def with_fences(lines):
    """Yield (line, fenced): fenced is True for a code fence's own lines and all it holds."""
    char, length = None, 0
    for line in lines:
        match = FENCE.match(line)
        if char is None:
            if match and not (match.group(1)[0] == '`' and '`' in match.group(2)):
                char, length = match.group(1)[0], len(match.group(1))
                yield line, True
            else:
                yield line, False
        else:
            if (match and match.group(1)[0] == char and len(match.group(1)) >= length
                    and not match.group(2).strip()):
                char = None
            yield line, True


def closing_run(text, start, length):
    """Index of the next run of exactly `length` backticks at or after `start`, or -1."""
    for match in re.finditer(r'`+', text[start:]):
        if len(match.group(0)) == length:
            return start + match.start()
    return -1


def one_note(rest):
    """True when rest is one parenthesized note and nothing else."""
    if not (rest.startswith('(') and rest.endswith(')')):
        return False
    depth, index = 0, 0
    while index < len(rest):
        char = rest[index]
        if char == '`':
            run = re.match(r'`+', rest[index:]).group(0)
            close = closing_run(rest, index + len(run), len(run))
            index = close + len(run) if close != -1 else index + len(run)
            continue
        if char == '(':
            depth += 1
        elif char == ')':
            depth -= 1
            if depth < 0 or (depth == 0 and index != len(rest) - 1):
                return False
        index += 1
    return depth == 0


def plain_command(text):
    """The command when text is one backticked command and at most one note; else None."""
    opening = re.match(r'^`+', text)
    if not opening:
        return None
    length = len(opening.group(0))
    close = closing_run(text, length, length)
    if close == -1:
        return None
    command = text[length:close].strip()
    rest = text[close + length:].strip()
    if not command or (rest and not one_note(rest)):
        return None
    return command


def story_commands(lines):
    """Every line under a chunk's Run heading or the Full Suite heading -> (commands, unread, found).

    commands: command texts in order, the Full Suite's last, each once. unread:
    [{'from': ..., 'lines': [...]}] for lines that are not a plain command. found: whether any
    chunk held a Run line at all.
    """
    entries = []
    chunk, in_run, current, block = None, False, None, None
    for line, fenced in with_fences(lines):
        if fenced:
            if in_run:
                if block is None:
                    block = {'chunk': chunk, 'raw': [], 'text': None}
                    entries.append(block)
                block['raw'].append(line)
            current = None
            continue
        block = None
        if HEADING.match(line):
            in_run, current = False, None
            match = CHUNK.match(line)
            if match:
                chunk = match.group(1)
            elif FULL_SUITE.match(line):
                chunk, in_run = SUITE, True  # the section itself is the list
            elif re.match(r'^#{1,3}(?:\s|$)', line):
                chunk = None
            continue
        if chunk is None:
            continue
        match = RUN.match(line)
        if match:
            in_run, current = True, None
            if match.group(1).strip():
                entries.append({'chunk': chunk, 'raw': [line], 'text': match.group(1).strip()})
            continue
        if not in_run:
            continue
        if line.startswith('**') or line.startswith('---'):
            in_run, current = False, None
            continue
        if not line.strip():
            current = None
            continue
        match = ITEM.match(line)
        if match:
            text = match.group(1)
            box = BOX.match(text)
            current = {'chunk': chunk, 'raw': [line], 'text': (box.group(1) if box else text).strip()}
            entries.append(current)
        elif line[0] in ' \t' and current is not None:
            current['raw'].append(line)
            current['text'] += ' ' + line.strip()
        else:
            current = None
            entries.append({'chunk': chunk, 'raw': [line], 'text': None})

    commands, unread = [], []
    for entry in sorted(entries, key=lambda e: e['chunk'] == SUITE):  # stable: suite last
        command = plain_command(entry['text']) if entry['text'] else None
        if command is None:
            source = 'the full suite' if entry['chunk'] == SUITE else 'chunk ' + entry['chunk']
            unread.append({'from': source, 'lines': entry['raw']})
        elif command not in commands:
            commands.append(command)
    return commands, unread, any(entry['chunk'] != SUITE for entry in entries)


def acceptance_blocks(lines):
    """The story's Acceptance section -> (found, blocks).

    A block is {'item': text, 'sub': [nested lines]} for a top-level list item, or
    {'kept': [lines]} for anything else in the section, carried as written.
    """
    blocks = []
    inside, found, gap, current = False, False, False, None
    for line, fenced in with_fences(lines):
        if not inside:
            if not fenced and not found and ACCEPTANCE.match(line):
                inside = found = True
            continue
        if not fenced and (re.match(r'^#{1,2}(?:\s|$)', line) or CHUNK.match(line)):
            break
        if fenced:
            if blocks and 'kept' in blocks[-1] and not gap:
                blocks[-1]['kept'].append(line)
            else:
                blocks.append({'kept': [line]})
            current, gap = None, False
            continue
        if not line.strip():
            gap = True
            continue
        match = ITEM.match(line)
        if match:
            text = match.group(1)
            box = BOX.match(text)
            current = {'item': (box.group(1) if box else text).strip(), 'sub': []}
            blocks.append(current)
        elif line[0] in ' \t' and current is not None:
            if ITEM.match(line.strip()):
                current['sub'].append(line.strip())
            elif current['sub']:
                current['sub'][-1] += ' ' + line.strip()
            else:
                current['item'] += ' ' + line.strip()
        elif (current is not None and not gap and not HEADING.match(line)
                and not line.startswith(('**', '|'))):
            if current['sub']:
                current['sub'][-1] += ' ' + line.strip()
            else:
                current['item'] += ' ' + line.strip()
        else:
            current = None
            if blocks and 'kept' in blocks[-1] and not gap:
                blocks[-1]['kept'].append(line)
            else:
                blocks.append({'kept': [line]})
        gap = False
    return found, blocks


def story_title(lines):
    if lines and lines[0].strip() == '---':
        for line in lines[1:]:
            if line.strip() == '---':
                break
            match = re.match(r'^title:[ \t]*(.*)$', line)
            if match:
                field, _ = read_value([match.group(1)], 0, match.group(1), -1)
                if field['ok'] and field['value']:
                    return field['value'].strip()
    for line, fenced in with_fences(lines):
        if not fenced and line.startswith('# '):
            return line[2:].strip()
    return ''


# ---------------------------------------------------------------- the gates file
# A small reader for the one part of .craft/quality.yaml this script needs: the top-level
# "gates:" mapping, each gate's name, and its scalar fields. Standard library only.

ESCAPES = {'0': '\0', 'a': '\a', 'b': '\b', 't': '\t', '\t': '\t', 'n': '\n', 'v': '\v',
           'f': '\f', 'r': '\r', 'e': '\x1b', ' ': ' ', '"': '"', '/': '/', '\\': '\\',
           'N': '\x85', '_': '\xa0', 'L': '\u2028', 'P': '\u2029'}
HEX_ESCAPES = {'x': 2, 'u': 4, 'U': 8}
KEY = re.compile(r'^(?:"([^"]+)"|\'([^\']+)\'|([A-Za-z0-9_][^:#]*?))[ \t]*:(?:[ \t]+(.*)|[ \t]*)$')


def indent_of(line):
    return len(line) - len(line.lstrip(' '))


def good(value):
    return {'ok': True, 'value': value}


def bad():
    return {'ok': False, 'value': None}


def cut_comment(text):
    text = text.strip()
    if text.startswith('#'):
        return ''
    match = re.search(r'[ \t]#', text)
    return text[:match.start()].rstrip() if match else text


def split_key(text):
    match = KEY.match(text)
    if not match:
        return None, None
    return (match.group(1) or match.group(2) or match.group(3)).strip(), match.group(4) or ''


def scan_quoted(text, quote, out):
    """Decode text up to the closing quote into out. -> (index after the quote or -1, ok)."""
    index = 0
    while index < len(text):
        char = text[index]
        if quote == "'":
            if char == "'":
                if text[index + 1:index + 2] == "'":
                    out.append("'")
                    index += 2
                    continue
                return index + 1, True
            out.append(char)
            index += 1
            continue
        if char == '"':
            return index + 1, True
        if char != '\\':
            out.append(char)
            index += 1
            continue
        code = text[index + 1:index + 2]
        if code == '':
            out.append('\\\n')  # an escaped line break: the caller joins with no space
            return -1, True
        if code in HEX_ESCAPES:
            digits = text[index + 2:index + 2 + HEX_ESCAPES[code]]
            if len(digits) != HEX_ESCAPES[code] or not re.match(r'^[0-9A-Fa-f]+$', digits):
                return -1, False
            try:
                out.append(chr(int(digits, 16)))
            except (ValueError, OverflowError):
                return -1, False
            index += 2 + len(digits)
            continue
        if code not in ESCAPES:
            return -1, False
        out.append(ESCAPES[code])
        index += 2
    return -1, True


def read_quoted(lines, index, rest, indent):
    quote, text, out = rest[0], rest[1:], []
    while True:
        end, ok = scan_quoted(text, quote, out)
        if not ok:
            return bad(), index + 1
        if end != -1:
            tail = text[end:].strip()
            if tail and not tail.startswith('#'):
                return bad(), index + 1
            return good(''.join(out)), index + 1
        # the value runs on to the next line: fold the line break the way YAML does
        if out and out[-1] == '\\\n':
            out.pop()
            joiner = ''
        else:
            while out and out[-1] in ' \t':
                out.pop()
            joiner = ' '
        index += 1
        blanks = 0
        while index < len(lines) and not lines[index].strip():
            blanks += 1
            index += 1
        if index >= len(lines) or indent_of(lines[index]) <= indent:
            return bad(), index
        out.append('\n' * blanks if blanks else joiner)
        text = lines[index].strip()


def read_block(lines, index, style, indent):
    body, depth = [], None
    index += 1
    while index < len(lines):
        line = lines[index]
        if not line.strip():
            body.append('')
            index += 1
            continue
        if indent_of(line) <= indent or (depth is not None and indent_of(line) < depth):
            break
        if depth is None:
            depth = indent_of(line)
        body.append(line[depth:])
        index += 1
    while body and body[-1] == '':
        body.pop()
    if style == '|':
        return good('\n'.join(body) or None), index
    text, breaks = '', 0
    for line in body:
        if line == '':
            breaks += 1
        elif not text:
            text = line
        else:
            text += ('\n' * breaks if breaks else ' ') + line
            breaks = 0
    return good(text or None), index


def read_value(lines, index, rest, indent):
    """The scalar after "key:" on lines[index]. -> ({'ok', 'value'}, next index)."""
    rest = (rest or '').strip()
    if rest[:1] in ('"', "'"):
        return read_quoted(lines, index, rest, indent)
    if rest[:1] in ('|', '>'):
        if re.match(r'^[|>][-+0-9]{0,2}[ \t]*(#.*)?$', rest):
            return read_block(lines, index, rest[0], indent)
        return bad(), index + 1
    if rest[:1] in ('&', '*'):
        return bad(), index + 1  # an anchor or an alias: the value is not the text on this line
    parts = [cut_comment(rest)] if cut_comment(rest) else []
    index += 1
    while index < len(lines):
        line = lines[index]
        if line.strip() and not line.strip().startswith('#'):
            if indent_of(line) <= indent:
                break
            parts.append(cut_comment(line))
        index += 1
    text = ' '.join(part for part in parts if part)
    if text in ('', '~', 'null', 'Null', 'NULL'):
        return good(None), index
    return good(text), index


def read_flow(rest):
    """A one-line "{ key: value, ... }" mapping -> fields, or None when it cannot be read."""
    rest = rest.strip()
    close = rest.rfind('}')
    if not rest.startswith('{') or close == -1:
        return None
    tail = rest[close + 1:].strip()
    if tail and not tail.startswith('#'):
        return None
    inner, parts, piece, quote, depth, index = rest[1:close], [], '', None, 0, 0
    while index < len(inner):
        char = inner[index]
        if quote:
            piece += char
            if quote == '"' and char == '\\':
                piece += inner[index + 1:index + 2]
                index += 1
            elif char == quote:
                quote = None
        elif char in '"\'':
            quote = char
            piece += char
        elif char in '{[':
            depth += 1
            piece += char
        elif char in '}]':
            depth -= 1
            piece += char
        elif char == ',' and depth == 0:
            parts.append(piece)
            piece = ''
        else:
            piece += char
        index += 1
    if quote or depth:
        return None
    parts.append(piece)
    fields = {}
    for part in parts:
        if not part.strip():
            continue
        key, value = split_key(part.strip())
        if key is None:
            return None
        fields[key], _ = read_value([value], 0, value, -1)
    return fields


def read_gates(text):
    """-> [(name, fields)] in file order; fields is None for a gate that cannot be read.

    A gate written with an anchor ("name: &a"), as an alias ("name: *a") or with a merge key
    ("<<:") in its body cannot be read here: what it holds is written somewhere else. The whole
    result is None when the gates section itself is written on its heading line.
    """
    lines = split_lines(text)
    start = None
    for index, line in enumerate(lines):
        match = re.match(r'^(?:gates|"gates"|\'gates\')[ \t]*:(.*)$', line)
        if match:
            if cut_comment(match.group(1)) not in ('', '{}', '~', 'null'):
                return None
            start = index + 1
            break
    if start is None:
        return []
    gates, names = [], {}
    index, gate_indent, fields, field_indent = start, None, None, None
    while index < len(lines):
        line = lines[index]
        text = line.strip()
        if not text or text.startswith('#'):
            index += 1
            continue
        indent = indent_of(line)
        if indent == 0:
            break
        if gate_indent is None:
            gate_indent = indent
        if indent <= gate_indent:
            fields, field_indent = None, None
            name, rest = split_key(text)
            index += 1
            if name is None:
                continue
            rest = cut_comment(rest) if rest[:1] not in ('"', "'", '{') else rest
            if rest.startswith('{'):
                fields = read_flow(rest)
                entry = [name, fields]
                fields = None
            elif rest[:1] in ('&', '*'):
                entry = [name, None]  # an anchor or an alias
            elif rest:
                continue  # "name: value" is not a gate
            else:
                fields = {}
                entry = [name, fields]
            if name in names:
                gates[names[name]] = entry
            else:
                names[name] = len(gates)
                gates.append(entry)
            continue
        if fields is None:
            index += 1
            continue
        if field_indent is None:
            field_indent = indent
        if indent == field_indent and re.match(r'^<<[ \t]*:', text):
            entry[1] = fields = None  # a merge key: the gate's fields come from somewhere else
            index += 1
            continue
        key, rest = split_key(text) if indent == field_indent else (None, None)
        if key is None:
            index += 1
            continue
        fields[key], index = read_value(lines, index, rest, indent)
    return [(name, fields) for name, fields in gates]


def switched_off(fields, key='enabled'):
    field = (fields or {}).get(key)
    return bool(field and field['ok'] and field['value'] is not None
                and field['value'].strip().lower() in ('false', 'no', 'off'))


def filled(field):
    return bool(field and field['ok'] and field['value'] is not None and field['value'].strip())


# ---------------------------------------------------------------- the project's checks

def package_manager(project):
    notes = os.path.join(project, '.craft', 'project.md')
    if os.path.isfile(notes):
        for line in split_lines(read_text(notes)):
            match = re.match(r'^package_manager:[ \t]*(.*)$', line)
            if match:
                words = match.group(1).replace('"', '').replace("'", '').split()
                if words and words[0].lower() in PACKAGE_MANAGERS:
                    return words[0].lower()
                break
    for lockfile, manager in LOCKFILES:
        if os.path.exists(os.path.join(project, lockfile)):
            return manager
    return 'npm'


def project_checks(project):
    """The commands story-final validation runs for this project -> (commands, unread).

    commands: [{'text', 'kind'}] with kind 'check' (lint, build, tests), 'gate', or
    'gate-soft' (a gate marked blocking: false).
    """
    commands, unread = [], []
    gates = []
    gates_path = os.path.join(project, '.craft', 'quality.yaml')
    if os.path.isfile(gates_path):
        gates = read_gates(read_text(gates_path))
    if gates is None:
        return [], [{'from': 'the project', 'lines': [
            "The project's checks are written in a form this script could not read, "
            'so none of them were run.']}]

    def readable(name, fields):  # a switch that cannot be read makes the whole gate unreadable
        switches = ('enabled',) if name in BUILT_IN_GATES else ('enabled', 'blocking')
        return fields is not None and all(fields[key]['ok'] for key in switches if key in fields)

    gates = [(name, fields if readable(name, fields) else None) for name, fields in gates]
    by_name = dict(gates)
    unreadable = set(name for name, fields in gates if fields is None)

    scripts, dependencies = {}, {}
    package_path = os.path.join(project, 'package.json')
    if os.path.isfile(package_path):
        try:
            package = json.loads(read_text(package_path))
        except ValueError:
            package = None
            unread.append({'from': 'the project', 'lines': [
                'package.json could not be read, so its lint, build and test scripts were not looked up.']})
        if isinstance(package, dict):
            if isinstance(package.get('scripts'), dict):
                scripts = package['scripts']
            for key in ('dependencies', 'devDependencies'):
                if isinstance(package.get(key), dict):
                    dependencies.update(package[key])
    manager = package_manager(project)

    def has(name):
        return os.path.isfile(os.path.join(project, name))

    def on(name):  # a gate that cannot be read is neither run on a guess nor called off
        return name not in unreadable and not switched_off(by_name.get(name))

    if on('lint') and 'lint' in scripts:
        commands.append({'text': manager + ' run lint', 'kind': 'check'})
    if on('build') and 'build' in scripts:
        commands.append({'text': manager + ' run build', 'kind': 'check'})
    if on('tests'):
        if 'vitest' in dependencies or has('vitest.config.ts') or has('vitest.config.js'):
            commands.append({'text': 'npx vitest run', 'kind': 'check'})
        elif has('jest.config.ts') or has('jest.config.js'):
            commands.append({'text': manager + ' test -- --watchAll=false', 'kind': 'check'})
        elif 'test' in scripts:
            commands.append({'text': manager + ' test', 'kind': 'check'})

    for name, fields in gates:
        if name == 'typecheck' or (name in BUILT_IN_GATES and fields is not None):
            continue
        if fields is None:
            unread.append({'from': 'the project', 'lines': [
                'The project check named "%s" is written in a form this script could not read, '
                'so nothing was run for it.' % name]})
            continue
        if switched_off(fields):
            continue
        command, stamp = fields.get('command'), fields.get('verified')
        pair = (command, stamp)
        if (None not in pair and not all(field['ok'] for field in pair)
                and all(not field['ok'] or filled(field) for field in pair)):
            unread.append({'from': 'the project', 'lines': [
                'The project check named "%s" has a command or a stamp this script could not '
                'read, so it was not run.' % name]})
            continue
        if filled(command) and filled(stamp):
            kind = 'gate-soft' if switched_off(fields, 'blocking') else 'gate'
            commands.append({'text': command['value'].strip('\n'), 'kind': kind})
    return commands, unread


# ---------------------------------------------------------------- the plan

def make_plan(story_path, project):
    if not os.path.isfile(story_path):
        raise Stop('no such story file: ' + story_path)
    if not os.path.isdir(project):
        raise Stop('no such project folder: ' + project)
    lines = split_lines(read_text(story_path))
    texts, unread, found = story_commands(lines)
    commands = []
    if not found:  # texts then holds the Full Suite's commands only
        commands, project_unread = project_checks(project)
        unread = unread + project_unread
    listed = [command['text'] for command in commands]
    commands += [{'text': text, 'kind': 'story'} for text in texts if text not in listed]
    for command in commands:  # a command the Full Suite names blocks, whatever its gate says
        if command['kind'] == 'gate-soft' and command['text'] in texts:
            command['kind'] = 'gate'
    has_section, blocks = acceptance_blocks(lines)
    return {
        'story': os.path.abspath(story_path),
        'title': story_title(lines),
        'commands': commands,
        'unread': unread,
        'acceptance_found': has_section,
        'acceptance': blocks,
    }


def fence_for(lines):
    longest = max([len(run) for line in lines for run in re.findall(r'`+', line)] or [0])
    return '`' * max(3, longest + 1)


def code(text):
    lengths = set(len(run) for run in re.findall(r'`+', text))
    ticks = 1
    while ticks in lengths:
        ticks += 1
    pad = ' ' if text.startswith('`') or text.endswith('`') else ''
    return '`' * ticks + pad + text + pad + '`' * ticks


def unread_lines(unread):
    out = []
    for entry in unread:
        fence = fence_for(entry['lines'])
        out += ['', 'From %s:' % entry['from'], fence] + entry['lines'] + [fence]
    return out


def print_list(plan):
    commands = plan['commands']
    if commands:
        print('Commands, in the order they run:')
        for number, command in enumerate(commands, 1):
            first, rest = command['text'].split('\n')[0], command['text'].split('\n')[1:]
            print('%d. %s' % (number, first))
            for line in rest:
                print('   ' + line)
        soft = [str(n) for n, c in enumerate(commands, 1) if c['kind'] == 'gate-soft']
        if soft:
            print('')
            print('A failure of command %s is shown but does not fail the run.' % ', '.join(soft))
        if soft:
            print('')
            print('If %s cannot start (exit 127), that is shown and does not fail the run either.'
                  % ('it' if len(soft) == 1 else 'one of them'))
    else:
        print('Nothing to run: no command was found for this story.')
    if plan['unread']:
        print('')
        print('Not run, needs a reader:')
        print('\n'.join(unread_lines(plan['unread'])))
    return 0 if commands else 3


def write_plan(plan, out, reuse):
    plan_path = os.path.join(out, 'plan.json')
    if reuse and os.path.isfile(plan_path):
        with open(plan_path, encoding='utf-8') as handle:
            plan['commands'] = json.load(handle)['commands']
    else:
        for number, command in enumerate(plan['commands'], 1):
            with open(os.path.join(out, 'command-%d.cmd' % number), 'w', encoding='utf-8') as handle:
                handle.write(command['text'] + '\n')
    with open(plan_path, 'w', encoding='utf-8') as handle:
        json.dump(plan, handle, indent=1)
    print(len(plan['commands']))


# ---------------------------------------------------------------- the page

def what_changed(work):
    def git(*args):
        try:
            done = subprocess.run(('git',) + args, cwd=work, stdin=subprocess.DEVNULL,
                                  stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        except OSError:
            return None
        return done.stdout.decode('utf-8', errors='replace') if done.returncode == 0 else None

    status = git('status', '--short')
    if status is None:
        return ['(not a git repository)']
    out = status.splitlines()
    stat = git('diff', '--stat', 'HEAD')
    if stat is None:
        return out + ['(not a git repository)']
    return out + stat.splitlines()[-1:]


def result_of(kind, code_):
    """-> (text for the page, 'passed' | 'failed' | 'soft' | 'unstarted')"""
    if code_ == 0:
        return 'passed', 'passed'
    if kind == 'gate-soft' and code_ == 127:
        return 'could not start (exit 127), not counted as a failure', 'unstarted'
    if kind != 'story' and code_ == 127:
        return 'FAILED: could not start (exit 127)', 'failed'
    if kind == 'gate-soft':
        return 'FAILED (exit %d), does not block' % code_, 'soft'
    return 'FAILED (exit %d)' % code_, 'failed'


def render(work, out):
    with open(os.path.join(out, 'plan.json'), encoding='utf-8') as handle:
        plan = json.load(handle)
    rows = []
    with open(os.path.join(out, 'commands.tsv'), encoding='utf-8') as handle:
        for line in handle.read().splitlines():
            number, code_, seconds = line.split('\t')[:3]
            rows.append((int(number), int(code_), seconds))
    if len(rows) != len(plan['commands']):
        raise Stop('the saved results do not match the command list; run build again without CHECK_PACKET_REUSE')

    title = os.environ.get('CHECK_STORY_TITLE') or plan['title']
    page = ['# Check packet', '']
    if title:
        page.append('Story: ' + title)
    page.append('Acceptance copied from: ' + (os.environ.get('CHECK_ACCEPTANCE_FROM') or plan['story']))
    page += ['Work folder: ' + work, 'Scratch folder: ' + os.path.join(out, 'scratch'), '',
             '## Commands', '']

    counts = {'passed': 0, 'failed': 0, 'soft': 0, 'unstarted': 0}
    tails = []
    if rows:
        page += ['Already run, in this order. Each log is %s/command-<#>.log.' % out, '',
                 '| # | Command | Result | Seconds |', '|---|---|---|---|']
        for (number, code_, seconds), command in zip(rows, plan['commands']):
            text, outcome = result_of(command['kind'], code_)
            counts[outcome] += 1
            shown = command['text'].split('\n')
            cell = code(shown[0])
            if len(shown) > 1:
                cell += ' (and %d more lines, in command-%d.cmd)' % (len(shown) - 1, number)
            page.append('| %d | %s | %s | %s |' % (number, cell, text, seconds))
            if code_ != 0:
                log = read_text(os.path.join(out, 'command-%d.log' % number)).splitlines()[-20:]
                fence = fence_for(log)
                tails += ['', 'Last lines of command %d:' % number, fence] + log + [fence]
        page += tails
    ran = counts['passed'] + counts['failed'] + counts['soft']
    # A failing gate that does not block ran, but it checked nothing the run can stand on.
    checked = counts['passed'] + counts['failed']
    if not rows:
        page.append('Nothing was run: no command was found for this story. '
                    'Nothing was checked, so this is not a pass.')
    elif not ran:
        page += ['', 'None of these commands could start. Nothing was checked, so this is not a pass.']
    elif not checked:
        page += ['', 'Only commands that do not block ran, and none of them passed. '
                 'Nothing was checked, so this is not a pass.']

    if plan['unread']:
        page += ['', '## Not run, needs a reader', '',
                 'These lines sit with the commands but are not one plain command, so nothing ran '
                 'them and no result above covers them. Each needs someone to read it and act on it.']
        page += unread_lines(plan['unread'])

    fence = '```'
    page += ['', '## What changed', '', fence] + what_changed(work) + [fence, '', '## Acceptance items', '']
    items = 0
    body = []
    for block in plan['acceptance']:
        if 'item' in block:
            items += 1
            body.append('%d. %s' % (items, block['item']))
            body += ['   ' + line for line in block['sub']]
        else:
            if body and body[-1] != '':
                body.append('')
            body += block['kept'] + ['']
    while body and body[-1] == '':
        body.pop()
    if not plan['acceptance_found']:
        page.append('The story has no Acceptance section, so there are no items to check.')
    elif not items:
        page.append('The story\'s Acceptance section holds no list items.')
        if body:
            page.append('')
    page += body

    with open(os.path.join(out, 'packet.md'), 'w', encoding='utf-8') as handle:
        handle.write('\n'.join(page) + '\n')
    with open(os.path.join(out, 'items.count'), 'w', encoding='utf-8') as handle:
        handle.write('%d\n' % items)
    status = 1 if counts['failed'] else (0 if checked else 3)
    # The page is complete: the status is saved here, so that nothing after this point
    # (a closed output, a crash) can turn into a wrong exit.
    with open(os.path.join(out, 'build.status'), 'w', encoding='utf-8') as handle:
        handle.write('%d\n' % status)

    print('packet: ' + os.path.join(out, 'packet.md'))
    warnings = counts['soft'] + counts['unstarted']
    if not rows:
        print('commands: none to run, nothing was checked')
    elif not ran:
        print('commands: %d listed, none could start, nothing was checked' % len(rows))
    elif not checked:
        print('commands: %d run, none that blocks passed, nothing was checked' % len(rows))
    elif counts['failed']:
        print('commands: %d run, some FAILED' % len(rows))
    elif warnings:
        print('commands: %d run, none FAILED, %d shown with a warning' % (len(rows), warnings))
    else:
        print('commands: %d run, all passed' % len(rows))
    if plan['unread']:
        print('not run, needs a reader: %d' % len(plan['unread']))
    print('acceptance items: %d' % items)
    return status


def main(argv):
    action = argv[0]
    if action == 'list':
        return print_list(make_plan(argv[1], argv[2]))
    if action == 'plan':
        write_plan(make_plan(argv[1], argv[2]), argv[3], len(argv) > 4 and argv[4] == 'reuse')
        return 0
    if action == 'render':
        return render(argv[1], argv[2])
    raise Stop('unknown action: ' + action)


try:
    sys.exit(main(sys.argv[1:]))
except Stop as stop:
    print('STOP: %s' % stop)
    sys.exit(2)
except Exception as error:  # a crash must never read as "a command failed"
    print('STOP: check-packet.sh could not finish: %s: %s' % (type(error).__name__, error))
    sys.exit(2)
PYEOF
}

same_project() { # <story-file> <project-dir>: stops when either is missing, or the project is not the story's own
  [ -f "$1" ] || { echo "STOP: no such story file: $1"; exit 2; }
  [ -d "$2" ] || { echo "STOP: no such project folder: $2"; exit 2; }
  # shellcheck source=story-cycle.sh
  source "$CP_DIR/story-cycle.sh"
  _own="$(story_project_dir "$1")"
  if [ -n "$_own" ] && [ -d "$_own" ] && [ "$(cd "$_own" && pwd -P)" != "$(cd "$2" && pwd -P)" ]; then
    echo "STOP: the story's project root is $_own, and this was run for $2: run it for the story's own project root"
    exit 2
  fi
}

record_unwritable() { # a tool error, never a failed command
  echo "STOP: could not write the full-run record ($record)"
  exit 2
}

write_record() { # <new record> <record>
  # Atomic when .craft/ can be written to, in place when only the record can be.
  if ! { cp "$1" "$2.partial" 2>/dev/null && mv "$2.partial" "$2" 2>/dev/null; }; then
    rm -f "$2.partial" 2>/dev/null
    cat "$1" > "$2" 2>/dev/null || record_unwritable
  fi
}

# The one reader of the full-run record, so that fresh and proved cannot drift apart:
#   fresh   <story-name> <work-dir> <record> <commit-list> <index-file or empty>
#   judge   <story-name> <work-dir> <record> <view-now> <test-file>...
#   rewrite <story-name> <work-dir> <record> <view-before-proof> <view-after-proof> <new-record>
full_run_record() {
  python3 - "$@" <<'PYEOF'
import os
import re
import shutil
import subprocess
import sys
import tempfile

mode, name, work, record = sys.argv[1:5]
env = dict(os.environ, GIT_LITERAL_PATHSPECS='1')
# A path that names a test by a folder or by the end of the file's name.
TEST_NAME = re.compile(rb'(^|[^A-Za-z])([Tt]ests?|[Ss]pecs?|e2e|cy)([^A-Za-z]|$)|(Tests?|Specs?)\.[A-Za-z]+$')


def git(*args, index=None):
    run_env = dict(env, GIT_INDEX_FILE=index) if index else env
    return subprocess.run(['git', '-C', work] + list(args), env=run_env,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)


def craft_state(path):
    """craft-out.sh's rule for a path string: a path with a .craft component, at the
    start or after a slash, is Craft's state, never the project's work. The full-run
    record leaves every such path out, so the files a commit holds are judged without
    them too."""
    return (path == b'.craft' or path.startswith(b'.craft/')
            or path.endswith(b'/.craft') or b'/.craft/' in path)


def entries(raw):
    """`git ls-files -s -z` output as {path: (mode, object id)}, every .craft left out."""
    found = {}
    for item in raw.split(b'\0'):
        if not item:
            continue
        info, _, path = item.partition(b'\t')
        mode_, oid, _stage = info.split(b' ')
        if not craft_state(path):
            found[path] = (mode_, oid)
    return found


def view(path):
    """A staged view taken by the caller; one that is missing means git could not take it."""
    try:
        with open(path, 'rb') as handle:
            return handle.read()
    except OSError:
        print('cannot verify: git could not read every file')
        sys.exit(5)


def differing(before, after):
    return sorted(p for p in set(before) | set(after) if before.get(p) != after.get(p))


def refuse(message, paths=()):
    print(message)
    for path in paths:
        print('  ' + path.decode('utf-8', 'replace'))


def staged(index, paths, label):
    """What `index` holds for paths; an index git cannot read is a tool error, not an empty one."""
    done = git('ls-files', '-s', '-z', '--', *paths, index=index)
    if done.returncode != 0:
        print('STOP: git cannot read the index: %s' % label)
        sys.exit(2)
    return entries(done.stdout)


def under(found, paths):
    return {p: v for p, v in found.items()
            if any(p == q or p.startswith(q.rstrip(b'/') + b'/') for q in paths)}


try:
    with open(record, 'rb') as handle:
        data = handle.read()
except OSError:
    print('refused: no full run of this story on record')
    sys.exit(4)
# Header lines ("key: value") come first; what git would stage follows them.
head = {}
rest = data
while True:
    line, sep, after = rest.partition(b'\n')
    if not sep or not re.match(rb'^[a-z]+: ', line):
        break
    key, _, value = line.decode('utf-8', 'replace').partition(': ')
    head[key] = value
    rest = after
if head.get('story') != name:
    print('refused: no full run of this story on record')
    sys.exit(4)
if head.get('exit') == 'running':
    print('refused: the last full run did not finish; run it again')
    sys.exit(4)
if mode == 'fresh':
    # A failed run covers the files only once its corrected tests were proved.
    if head.get('exit') not in ('0', '3') and not (head.get('exit') == '1' and head.get('proved') == 'yes'):
        print('refused: the last full run failed')
        sys.exit(4)
elif head.get('exit') != '1':
    print('refused: the last full run did not fail, so there is nothing to prove')
    sys.exit(4)
if head.get('fingerprint') != 'taken':
    reason = head.get('fingerprint', 'none').partition(' ')[2] or '(no reason recorded)'
    print('cannot verify: the full run took no fingerprint %s' % reason)
    sys.exit(5)
if head.get('changed') not in ('no', 'yes'):
    print('refused: the last full run could not tell whether it changed the files it checks; run it again')
    sys.exit(4)
CHANGED_REFUSAL = ('refused: the last full run changed the files it checks; run it again, so the run checks '
                   'the files as they are')
# What git would stage is NUL-separated, so the end line is the last NUL-separated
# piece of a whole record. A record without it was cut off.
pieces = rest.split(b'\0')
if pieces[-1] != b'end of record\n':
    print('refused: the full run record is incomplete; run it again')
    sys.exit(4)
# A run that changed something lists the paths it changed after the staged view.
# A record that says so without the list is from an earlier Craft: judged as it was, refused.
body = pieces[:-1]
changed_paths = []
changed_section = []
if b'changed paths\n' in body:
    cut = body.index(b'changed paths\n')
    changed_paths = [p for p in body[cut + 1:] if p]
    changed_section = body[cut:]
    body = body[:cut]
elif head.get('changed') == 'yes':
    print(CHANGED_REFUSAL)
    sys.exit(4)
recorded = entries(b'\0'.join(body))

if mode == 'judge':
    now = entries(view(sys.argv[5]))
    named = []
    for argument in sys.argv[6:]:
        p = os.fsencode(argument)
        while p.startswith(b'./'):
            p = p[2:]
        if p not in named:
            named.append(p)
    changed = differing(recorded, now)
    unnamed = [p for p in changed if p not in named]
    # A corrected test is one the run had and still has: a deleted test proves nothing.
    not_corrected = [p for p in named if not (p in changed and p in recorded and p in now)]
    not_tests = [p for p in named if not TEST_NAME.search(p)]
    if unnamed:
        refuse('refused: changed since the full run, and not named as a corrected test:', unnamed)
    if not_corrected:
        refuse('refused: named, but not a file the full run had that was corrected since:', not_corrected)
    if not_tests:
        refuse('refused: not a test file, by its name or folder:', not_tests)
    sys.exit(4 if unnamed or not_corrected or not_tests else 0)

if mode == 'rewrite':
    after_view = view(sys.argv[6])
    by_proof = differing(entries(view(sys.argv[5])), entries(after_view))
    if by_proof:
        refuse('refused: the proof command changed files:', by_proof)
        sys.exit(4)
    header = data[:len(data) - len(rest)].split(b'\n')[:-1]
    header = [line for line in header if not line.startswith(b'proved: ')] + [b'proved: yes']
    # exit: 1 stays, since the run did fail, and what it changed is carried over.
    with open(sys.argv[7], 'wb') as handle:
        handle.write(b''.join(line + b'\n' for line in header) + after_view
                     + b''.join(piece + b'\0' for piece in changed_section) + b'end of record\n')
    sys.exit(0)

commit_list, given_index = sys.argv[5:7]
with open(commit_list, 'rb') as handle:
    listed = []
    for p in handle.read().split(b'\n')[1:]:
        while p.startswith(b'./'):
            p = p[2:]  # "./a.txt" is a.txt, here as when the commit stages it
        if not p:
            continue
        wrapped = b'/' + p + b'/'
        if wrapped.startswith(b'//') or b'/../' in wrapped or b'/./' in wrapped or b'//' in wrapped:
            print("cannot verify: the commit list line '%s' is not a plain project-relative path"
                  % p.decode('utf-8', 'replace'))
            sys.exit(5)
        if not craft_state(p):
            listed.append(p)
plain = dict(os.environ)
plain.pop('GIT_LITERAL_PATHSPECS', None)  # check-ignore refuses literal pathspecs
paths = [p for p in listed
         if subprocess.run(['git', '-C', work, 'check-ignore', '-q', '--', p], env=plain,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode != 0]

# Only a file this commit holds counts: the run's other changes do not.
hits = sorted(c for c in changed_paths
              if any(c == q or c.startswith(q.rstrip(b'/') + b'/') for q in paths))
if hits:
    print(CHANGED_REFUSAL)
    for path in hits:
        print('  ' + path.decode('utf-8', 'replace'))
    sys.exit(4)

real = git('rev-parse', '--git-path', 'index').stdout.strip()
real = real if os.path.isabs(real) else os.path.join(work.encode(), real)
scratch = tempfile.mkdtemp()
index = os.path.join(scratch, 'index')
try:
    if given_index:
        # The index a commit is about to publish: compare exactly what it holds.
        now = staged(given_index, paths, given_index) if paths else {}
        paths_staged = True
    else:
        paths_staged = False
    if not paths_staged and os.path.isfile(real):
        shutil.copyfile(real, index)
    for path in ([] if paths_staged else paths):
        full = os.path.join(work.encode(), path)
        tracked = git('ls-files', '-z', '--', path, index=index).stdout
        if not os.path.lexists(full) and not tracked:
            continue  # never existed: nothing git would stage
        if git('add', '-A', '--', path, index=index).returncode != 0:
            print('cannot verify: git could not read %s' % path.decode('utf-8', 'replace'))
            sys.exit(5)
    if not paths_staged:
        now = staged(index, paths, real.decode('utf-8', 'replace')) if paths else {}
finally:
    shutil.rmtree(scratch, ignore_errors=True)

then = under(recorded, paths)
now = under(now, paths)
changed = differing(then, now)
if changed:
    print('refused: changed since the full run:')
    for path in changed:
        print('  ' + path.decode('utf-8', 'replace'))
    sys.exit(4)
print('fresh: the full run covers every file to commit')
PYEOF
}

case "$mode" in
  list)
    [ "$#" -eq 3 ] || { usage; exit 2; }
    status=0
    planner list "$2" "$3" || status=$?
    case "$status" in 0|3) exit "$status" ;; *) exit 2 ;; esac
    ;;
  build)
    [ "$#" -eq 4 ] || { usage; exit 2; }
    story="$2"
    [ -f "$story" ] || { echo "STOP: no such story file: $story"; exit 2; }
    [ -d "$3" ] || { echo "STOP: no such project folder: $3"; exit 2; }
    # shellcheck source=story-cycle.sh
    CP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    source "$CP_DIR/story-cycle.sh"
    _own="$(story_project_dir "$2")"
    if [ -n "$_own" ] && [ -d "$_own" ] && [ "$(cd "$_own" && pwd -P)" != "$(cd "$3" && pwd -P)" ]; then
      echo "STOP: the story's project root is $_own, and this was run for $3: run it for the story's own project root"
      exit 2
    fi
    work="$(cd "$3" && pwd)"
    mkdir -p "$4/scratch" || { echo "STOP: cannot create $4"; exit 2; }
    out="$(cd "$4" && pwd)"
    ran_now=0
    if [ "${CHECK_PACKET_REUSE:-}" = "1" ] && [ -f "$out/commands.tsv" ] && [ -f "$out/plan.json" ]; then
      planner plan "$story" "$work" "$out" reuse > /dev/null || exit 2
    else
      ran_now=1
      rm -f "$out"/command-*.cmd "$out"/command-*.log "$out/commands.tsv" "$out/plan.json" \
        "$out/staged.before" "$out/staged.view"
      count="$(planner plan "$story" "$work" "$out")" || { echo "$count"; exit 2; }
      # An earlier run's record never outlives a run that starts: it is overwritten
      # in place, which works even when .craft/ itself cannot be written to.
      record="$work/.craft/.full-run.$(basename "$story" .md)"
      if [ -e "$record" ] || [ -L "$record" ]; then
        printf 'story: %s\nexit: running\nfingerprint: none (a full run started and did not finish)\nchanged: no\n' \
          "$(basename "$story" .md)" > "$record" 2>/dev/null || rm -f "$record" 2>/dev/null || true
        if [ -e "$record" ] && ! grep -qx 'exit: running' "$record" 2>/dev/null; then
          echo "STOP: could not set aside the last full run's record ($record)"
          exit 2
        fi
      fi
      # What git would stage before the commands run, to tell a run that changed
      # the files it checks from one that only read them.
      before_viewed=1
      [ ! -d "$work/.craft" ] || { before_viewed=0; staged_view "$work" "$out/staged.before" || before_viewed=$?; }
      : > "$out/commands.tsv"
      n=0
      while [ "$n" -lt "$count" ]; do
        n=$((n + 1))
        cmd="$(cat "$out/command-$n.cmd")"
        start=$(date +%s); rc=0
        ( cd "$work" && sh -c "$cmd" ) > "$out/command-$n.log" 2>&1 < /dev/null || rc=$?
        printf '%s\t%s\t%s\n' "$n" "$rc" "$(( $(date +%s) - start ))" >> "$out/commands.tsv"
      done
    fi
    rm -f "$out/build.status"
    planner render "$work" "$out" || true
    taken=0
    fingerprint "$work" "$out/tree.before" || taken=$?
    case "$taken" in
      0) ;;
      3) echo "tree: no fingerprint taken (not a git repository)" ;;
      *) echo "tree: no fingerprint taken (a listed file could not be read)" ;;
    esac
    [ -f "$out/items.count" ] || echo 0 > "$out/items.count"
    # The exit comes from the status the page writer saved, never from how python ended.
    status="$(cat "$out/build.status" 2>/dev/null || echo 2)"
    case "$status" in 0|1|3) ;; *) exit 2 ;; esac
    # The record the commit checks: only a run that ran its commands writes it.
    if [ "$ran_now" = "1" ] && [ -d "$work/.craft" ]; then
      record="$work/.craft/.full-run.$(basename "$story" .md)"
      viewed=0
      staged_view "$work" "$out/staged.view" || viewed=$?
      case "$viewed" in
        0) taken_line="fingerprint: taken" ;;
        3) taken_line="fingerprint: none (not a git repository)" ;;
        *) taken_line="fingerprint: none (git could not read every file)" ;;
      esac
      changed_line="changed: no"
      if [ "$viewed" = "0" ] && [ "$before_viewed" != "0" ]; then
        changed_line="changed: unknown"
        echo "changed: unknown, git could not read every file before the commands ran; the commit needs a run that can tell"
      elif [ "$viewed" = "0" ] && ! cmp -s "$out/staged.before" "$out/staged.view"; then
        changed_line="changed: yes"
        changed_paths "$out/staged.before" "$out/staged.view" > "$out/changed.paths" || record_unwritable
      fi
      # The end line comes last, so a record cut off anywhere is never read as whole.
      { printf 'story: %s\nexit: %s\n%s\n%s\n' "$(basename "$story" .md)" "$status" "$taken_line" "$changed_line"
        [ "$viewed" != "0" ] || cat "$out/staged.view"
        # Which paths the commands changed, for the commit to judge by its own list.
        [ "$changed_line" != "changed: yes" ] || { printf 'changed paths\n\0'; cat "$out/changed.paths"; }
        printf 'end of record\n'; } > "$out/record.new" || record_unwritable
      write_record "$out/record.new" "$record"
    fi
    exit "$status"
    ;;
  fresh)
    { [ "$#" -eq 4 ] || [ "$#" -eq 5 ]; } || { usage; exit 2; }
    same_project "$2" "$3"
    [ -f "$4" ] || { echo "STOP: no such commit list: $4"; exit 2; }
    [ "$#" -eq 4 ] || [ -f "$5" ] || { echo "STOP: no such index: $5"; exit 2; }
    work="$(cd "$3" && pwd)"
    name="$(basename "$2" .md)"
    full_run_record fresh "$name" "$work" "$work/.craft/.full-run.$name" "$4" "${5:-}"
    ;;
  proved)
    [ "$#" -ge 5 ] || { usage; exit 2; }
    proof="$4"
    # sh -c "" exits 0, so a blank command would prove anything.
    [[ "$proof" =~ [^[:space:]] ]] || { echo "STOP: no proof command given"; exit 2; }
    same_project "$2" "$3"
    work="$(cd "$3" && pwd)"
    name="$(basename "$2" .md)"
    record="$work/.craft/.full-run.$name"
    shift 4
    scratch="$(mktemp -d)" || { echo "STOP: cannot create a temporary folder"; exit 2; }
    trap 'rm -rf "$scratch"' EXIT
    # An interrupted proof ends here, so it is never taken for one that passed.
    trap 'exit 130' INT TERM HUP
    # Every check reads this copy, and the record is replaced only while it still matches.
    cp "$record" "$scratch/record" 2>/dev/null || true
    staged_view "$work" "$scratch/before" || true  # no view is reported after the record's own state
    judged=0
    full_run_record judge "$name" "$work" "$scratch/record" "$scratch/before" "$@" || judged=$?
    # Exit 1 means the proof failed, so a checker that crashed must not return it.
    case "$judged" in 0) ;; 4|5) exit "$judged" ;; *) exit 2 ;; esac
    rc=0
    ( cd "$work" && sh -c "$proof" ) > "$scratch/proof.log" 2>&1 < /dev/null || rc=$?
    tail -n 20 "$scratch/proof.log"
    [ -z "$(tail -c 1 "$scratch/proof.log")" ] || echo
    [ "$rc" = 0 ] || { echo "proof FAILED (exit $rc): the failed full run still stands"; exit 1; }
    staged_view "$work" "$scratch/after" || true
    written=0
    full_run_record rewrite "$name" "$work" "$scratch/record" "$scratch/before" "$scratch/after" "$scratch/new" || written=$?
    case "$written" in 0) ;; 4|5) exit "$written" ;; *) exit 2 ;; esac
    cmp -s "$scratch/record" "$record" || { echo "refused: the full run record changed while the proof ran"; exit 4; }
    write_record "$scratch/new" "$record"
    echo "proved: the corrected tests pass, so the failed full run is finished"
    ;;
  break)
    work="$(cd "$2" && pwd)"; out="$(cd "$3" && pwd)"; file="$work/$4"; proof="$5"
    scratch="$out/scratch"; mkdir -p "$scratch"
    : "${OLD:?set OLD to the exact text to replace}"; : "${NEW?set NEW to the broken text}"
    if [ -e "$scratch/break.orig" ]; then
      echo "STOP: an earlier break is still in place. Restore $scratch/break.orig to $(cat "$scratch/break.path") first."
      exit 1
    fi
    [ -f "$file" ] || { echo "STOP: no such file: $file"; exit 1; }
    cp -p "$file" "$scratch/break.orig"; echo "$file" > "$scratch/break.path"
    restore() {
      if [ -e "$scratch/break.orig" ]; then
        if cp -p "$scratch/break.orig" "$file"; then rm -f "$scratch/break.orig" "$scratch/break.path"; echo "restored"; else echo "RESTORE FAILED"; fi
      fi
    }
    trap restore EXIT
    trap 'exit 130' INT TERM
    perl -0pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/' "$file"
    if cmp -s "$file" "$scratch/break.orig"; then
      echo "BREAK DID NOT APPLY: the text in OLD is not in $4"
      exit 3
    fi
    rc=0
    ( cd "$work" && sh -c "$proof" ) > "$scratch/proof.log" 2>&1 || rc=$?
    echo "proof exit $rc"
    grep -inE 'fail|not ok|error' "$scratch/proof.log" | head -20 || true
    ;;
  verify)
    work="$(cd "$2" && pwd)"; out="$(cd "$3" && pwd)"
    problems=0
    if [ -f "$out/results.md" ]; then
      python3 - "$out/results.md" "$(cat "$out/items.count" 2>/dev/null || echo 0)" "$out/commands.tsv" <<'PYEOF' || problems=1
import re
import sys

path, count = sys.argv[1], int(sys.argv[2])
exits = {}  # command number -> its exit code, from the packet's own record of what ran
try:
    for record in open(sys.argv[3], encoding='utf-8').read().splitlines():
        parts = record.split('\t')
        exits[parts[0]] = parts[1]
except (OSError, IndexError):
    pass
text = open(path, encoding='utf-8').read().splitlines()
problems = []
verdicts = [m.group(1) for line in text for m in [re.match(r'^Verdict: (PASS|FAIL)\b', line)] if m]
if len(verdicts) != 1:
    problems.append('results.md needs exactly one line starting "Verdict: PASS" or "Verdict: FAIL"')
row_re = re.compile(r'^\| *([0-9]+|U) *\| *(.+?) *\| *(.+?) *\| *(.+?) *\|$')
proof_re = re.compile(r'^(none|command [0-9]+|(read: )?[^ |]+:[0-9]+( \+ (read: )?[^ |]+:[0-9]+)*)$')
result_re = re.compile(r'^(pass|fail: F[0-9]+|read: holds|read: fails: F[0-9]+|waiting)$')
use_re = re.compile(r'^(pass: .+|fail: F[0-9]+|not run: .+|waiting)$')
rows = {}
for line in text:
    m = row_re.match(line)
    if not m or m.group(1) == '#':
        continue
    key = m.group(1)
    if key in rows:
        problems.append('row %s appears more than once' % key)
    rows[key] = m.groups()[1:]
wanted = [str(n) for n in range(1, count + 1)] + ['U']
bad = False
for key in wanted:
    if key not in rows:
        problems.append('row %s is missing' % key)
        continue
    proof, broke, result = rows[key]
    if broke not in ('red', 'green', 'n/a'):
        problems.append('row %s: "Broke it" must be red, green or n/a' % key)
    if key == 'U':
        if not use_re.match(result):
            problems.append('row U: Result must be "pass: ...", "fail: F<n>", "not run: ..." or "waiting"')
    else:
        if not proof_re.match(proof):
            problems.append('row %s: Proof must be path:line, "read: path:line", "command <n>", parts joined by " + ", or none' % key)
        if not result_re.match(result):
            problems.append('row %s: Result must be pass, "fail: F<n>", "read: holds", "read: fails: F<n>" or waiting' % key)
        if (broke == 'green' or proof == 'none') and result in ('pass', 'read: holds'):
            problems.append('row %s: a green or missing proof cannot pass' % key)
    # A row that cites "command N" is held to what the packet says about command N. Only a
    # command that passed can carry a pass: one that failed, failed without blocking the run,
    # or could not start showed nothing about the item.
    for cited in re.findall(r'(?:^| \+ )command ([0-9]+)(?= \+ |$)', proof):
        if cited not in exits:
            problems.append('row %s: command %s is not in the packet' % (key, cited))
        elif exits[cited] != '0' and (result.startswith('pass') or result == 'read: holds'):
            problems.append('row %s: command %s did not pass (exit %s), so a pass cannot rest on it'
                            % (key, cited, exits[cited]))
    if result.startswith('fail') or result.startswith('read: fails') or result == 'waiting':
        bad = True
for key in rows:
    if key not in wanted:
        problems.append('row %s is not an item in the packet' % key)
if verdicts == ['PASS'] and bad:
    problems.append('Verdict is PASS but a row fails or waits')
if verdicts == ['FAIL'] and not bad:
    problems.append('Verdict is FAIL but no row fails or waits')
if problems:
    print('results: %d problem(s)' % len(problems))
    for p in problems:
        print('  ' + p)
    sys.exit(1)
print('results: %d rows and U, all filled' % count)
PYEOF
    else
      echo "results: MISSING ($out/results.md was not written)"; problems=1
    fi
    if [ -e "$out/scratch/break.orig" ]; then
      echo "break: STILL IN PLACE (restore $out/scratch/break.orig to $(cat "$out/scratch/break.path" 2>/dev/null))"; problems=1
    fi
    taken=0
    fingerprint "$work" "$out/tree.after" || taken=$?
    if [ "$taken" -eq 3 ]; then
      echo "tree: NOT COMPARED (not a git repository, so no fingerprint could be taken)"; problems=1
    elif [ "$taken" -ne 0 ]; then
      echo "tree: NOT COMPARED (a listed file could not be read, so no fingerprint could be taken)"; problems=1
    elif [ ! -f "$out/tree.before" ]; then
      echo "tree: NOT COMPARED (build took no fingerprint of this folder)"; problems=1
    elif cmp -s "$out/tree.before" "$out/tree.after"; then
      echo "tree: unchanged"
    else
      echo "tree: CHANGED"
      diff "$out/tree.before" "$out/tree.after" | grep '^[<>]' | awk '{print $3}' | sort -u | sed 's/^/  /'
      problems=1
    fi
    exit "$problems"
    ;;
  *)
    usage
    exit 2
    ;;
esac

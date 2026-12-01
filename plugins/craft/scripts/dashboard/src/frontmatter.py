"""Stdlib-only frontmatter reader for .craft/ records.

Fields are parsed ONLY from a `---` fence starting at byte 0 of the file
(after an optional UTF-8 BOM) - a `---` appearing later is body content.
Record bodies quote craft syntax at itself (code samples with their own
frontmatter-lookalike lines), so position-anchored parsing is a correctness
requirement, not a nicety.

Missing or malformed frontmatter returns ({}, full_text). Never raises on
file content.
"""

import re

BOM = "\ufeff"

_FIELD_RE = re.compile(r"^([A-Za-z0-9_-]+):(.*)$")
_COMMENT_RE = re.compile(r"\s#\s?")
# A block scalar header: `|` or `>`, then the two optional header indicators
# (a chomping `-`/`+` and an explicit indent digit) in EITHER order, then an
# optional trailing comment. Matching them as one unordered group matters:
# pinning an order rejected `|2-` and `|2+`, and a rejected header falls
# through to the plain-scalar path, where the indicator character itself
# becomes the value and the prose beneath it is dropped by the indented-line
# skip below.
_BLOCK_RE = re.compile(r"^([|>])([-+0-9]*)\s*(?:#.*)?$")


def read(path):
    """Read a record file -> (fields dict, body str)."""
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return {}, ""
    return parse(text)


def parse(text):
    """Parse full file text -> (fields dict, body str)."""
    if text.startswith(BOM):
        text = text[len(BOM):]
    lines = text.split("\n")
    if not lines or lines[0].rstrip("\r") != "---":
        return {}, text
    close = None
    for i in range(1, len(lines)):
        if lines[i].rstrip("\r") == "---":
            close = i
            break
    if close is None:
        return {}, text
    fields = parse_mapping(lines[1:close])
    body = "\n".join(lines[close + 1:])
    return fields, body


def parse_mapping(lines):
    """Parse top-level `key: value` lines -> dict.

    Values are strings, except inline lists (`[a, b]`) which become list[str]
    (`[]` becomes []). Trailing ` # comment` is stripped from unquoted
    scalars. Indented (nested) lines and comment lines are skipped, EXCEPT
    where they form the body of a block scalar (`key: |` / `key: >`), which
    is collected as that key's value.
    """
    fields = {}
    lines = [line.rstrip("\r") for line in lines]
    i = 0
    while i < len(lines):
        line = lines[i]
        i += 1
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if line[0] in (" ", "\t"):
            continue
        m = _FIELD_RE.match(line)
        if not m:
            continue
        name = m.group(1)
        rest = m.group(2).strip()
        block = _BLOCK_RE.match(rest)
        if block:
            fields[name], i = _read_block(lines, i, block.group(1), block.group(2))
            continue
        if rest.startswith("["):
            end = rest.rfind("]")
            if end != -1:
                fields[name] = _parse_list(rest[1:end])
                continue
        fields[name] = _parse_scalar(rest)
    return fields


def _read_block(lines, start, style, indicators):
    """Collect a block scalar's indented body -> (value, index after it).

    `|` keeps the body's newlines, `>` folds them to spaces. `indicators` is
    the header's raw indicator text (chomping and explicit-indent digit, in
    either order); a `-` anywhere in it drops the trailing newline.

    Known divergence from spec YAML: `+` (keep) does not preserve trailing
    blank lines. No craft record uses `|+`, and card summaries collapse
    whitespace before display, so the difference is unobservable here.
    """
    body = []
    i = start
    while i < len(lines):
        line = lines[i]
        if line.strip() and not line[0].isspace():
            break
        body.append(line)
        i += 1
    while body and not body[-1].strip():
        body.pop()
    indents = [len(l) - len(l.lstrip()) for l in body if l.strip()]
    indent = min(indents) if indents else 0
    body = [l[indent:] if l.strip() else "" for l in body]
    value = _fold(body) if style == ">" else "\n".join(body)
    if "-" not in indicators and value:
        value += "\n"
    return value, i


def _fold(body):
    """Join a folded block's lines with spaces. A blank line is a paragraph
    break, and a more-indented line keeps its own newline - YAML's
    literal-inside-folded rule."""
    out = []
    for line in body:
        if not line.strip():
            out.append("\n")
        elif line[0].isspace():
            out.append("\n" + line)
        elif out and not out[-1].endswith("\n"):
            out.append(" " + line)
        else:
            out.append(line)
    return "".join(out)


def _parse_scalar(raw):
    s = raw.strip()
    if not s:
        return ""
    if s[0] in ('"', "'"):
        quote = s[0]
        if quote == "'":
            # A doubled quote inside a single-quoted scalar is one literal quote.
            out = []
            i = 1
            while i < len(s):
                if s[i] == "'":
                    if s[i + 1:i + 2] == "'":
                        out.append("'")
                        i += 2
                        continue
                    return "".join(out)
                out.append(s[i])
                i += 1
            return s
        end = s.find(quote, 1)
        if end != -1:
            return s[1:end]
        return s
    m = _COMMENT_RE.search(s)
    if m:
        s = s[: m.start()].rstrip()
    return s


def _parse_list(inner):
    items = []
    for part in _split_commas(inner):
        part = part.strip()
        if not part:
            continue
        items.append(_parse_scalar(part))
    return items


def _split_commas(s):
    """Split on commas, respecting single- and double-quoted spans."""
    out = []
    buf = []
    quote = None
    for ch in s:
        if quote:
            buf.append(ch)
            if ch == quote:
                quote = None
        elif ch in ('"', "'"):
            quote = ch
            buf.append(ch)
        elif ch == ",":
            out.append("".join(buf))
            buf = []
        else:
            buf.append(ch)
    out.append("".join(buf))
    return out

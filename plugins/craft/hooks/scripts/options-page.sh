#!/bin/bash
# options-page.sh - Writes, renews and checks the page Creative Spark's options go
# on, from the frame in skills/creative-spark/references/options-page.html, so its
# buttons, words and pasted answer are the same every time.
#
#   options-page.sh new --story <story file>   writes <project>/.craft/artifacts/
#   options-page.sh new --title "<words>"      <date>-<story name>-options.html
#       (-2, -3 when taken) and prints "PAGE <path>", then "LOOK <tokens.yaml>"
#       or "LOOK none saved". With question pages set to never it writes nothing
#       and prints "IN CHAT question pages are set to never"
#   options-page.sh round <page>   empties the options for three new ones in the
#       same file and raises the round; prints "PAGE <path>"
#   options-page.sh check <page>   prints "READY <n> options", or "NOT READY" and
#       one line a problem, exit 1
#   options-page.sh story          reads a pasted answer on stdin and prints
#       "STORY <name>" for the story its page was made for, or a "NOTE" line
#
# A refusal is "options-page: <why>" on stderr, exit 1, with nothing written.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN="${SCRIPT_DIR%/hooks/scripts}"
FRAME="$PLUGIN/skills/creative-spark/references/options-page.html"
TOKENS_CSS="$PLUGIN/skills/artifact/references/tokens.css"
SETTINGS="$PLUGIN/skills/artifact/references/settings.html"

refuse() {
  printf 'options-page: %s\n' "$1" >&2
  exit 1
}

command -v python3 >/dev/null 2>&1 || refuse "python3 is needed and wasn't found"

# The page work is one Python program, handed over as text so that `story` still
# has stdin for the paste. Titles and paths reach it as arguments, never as code.
IFS= read -r -d '' PY <<'PYTHON' || true
import html, os, re, sys, uuid, datetime
from html.parser import HTMLParser

def refuse(why):
    sys.stderr.write("options-page: %s\n" % why)
    sys.exit(1)

def read(path, what):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except (OSError, UnicodeDecodeError):
        refuse("%s can't be read: %s" % (what, path))

# One line, no control characters: a title is the first line of every paste.
def one_line(text):
    text = text.encode("utf-8", "replace").decode("utf-8")
    return re.sub(r"[\x00-\x1f\x7f-\x9f\u2028\u2029]+", " ", text).strip()

REGIONS = ("pull", "options", "why")

def region(text, key):
    open_mark, close_mark = "<!-- craft:%s -->" % key, "<!-- /craft:%s -->" % key
    start, end = text.find(open_mark), text.rfind(close_mark)
    if start < 0 or end < start:
        refuse("the page has lost its %s comments" % open_mark)
    return start + len(open_mark), end

def meta(text, name):
    found = re.search(r'<meta name="%s" content="([^"]*)">' % name, text)
    return html.unescape(found.group(1)) if found else None

def ours(path):
    text = read(path, "the page")
    if meta(text, "craft:options-page") is None:
        refuse("%s isn't a page options-page.sh made" % path)
    return text

def settings(saved):
    piece = read(SETTINGS, "the artifact skill's Settings")
    tag = '<div class="craft-set" data-saved="three">'
    if tag not in piece:
        refuse("the artifact skill's Settings has changed: its saved choice wasn't found")
    return piece.replace(tag, tag.replace("three", saved))

def has_look(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except OSError:
        return False
    # Comments go first: they may name a placeholder or a color that isn't set.
    text = "\n".join(re.sub(r"(^|\s)#(\s.*)?$", "", line) for line in text.splitlines())
    color = r"#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})\b|\b(?:rgba?|hsla?|oklch|oklab|lab|lch|hwb)\("
    return "{{" not in text and re.search(color, text) is not None

def new(root, title, story, saved):
    title = one_line(title)
    if not title:
        refuse("a title is needed")
    story = one_line(story)
    parts = {
        "TITLE": html.escape(title),
        "STORY": html.escape(story),
        "PAGE": uuid.uuid4().hex,
        "TOKENS": read(TOKENS_CSS, "the artifact skill's tokens.css"),
        "SETTINGS": settings(saved),
    }
    # One pass, so a title that spells a placeholder stays a title.
    page = re.sub(r"__CRAFT_(TITLE|STORY|PAGE|TOKENS|SETTINGS)__", lambda m: parts[m.group(1)], read(FRAME, "the page's frame"))
    slug = re.sub(r"[^a-z0-9]+", "-", (story or title).lower()).strip("-")[:80].strip("-") or "options"
    folder = os.path.join(root, ".craft", "artifacts")
    stem = os.path.join(folder, "%s-%s-options" % (datetime.date.today().isoformat(), slug))
    try:
        os.makedirs(folder, exist_ok=True)
        number, path = 1, stem + ".html"
        while True:
            try:
                with open(path, "x", encoding="utf-8") as f:
                    f.write(page)
                break
            except FileExistsError:
                number += 1
                path = "%s-%d.html" % (stem, number)
    except OSError as e:
        refuse("the page couldn't be written: %s" % e)
    tokens = os.path.join(root, ".craft", "design", "tokens.yaml")
    print("PAGE " + path)
    print("LOOK " + (tokens if has_look(tokens) else "none saved"))

def next_round(path, saved):
    page = ours(path)
    frame = read(FRAME, "the page's frame")
    for key in REGIONS:
        start, end = region(page, key)
        frame_start, frame_end = region(frame, key)
        page = page[:start] + frame[frame_start:frame_end] + page[end:]
    page, raised = re.subn(r'(<body [^>]*data-round=")(\d+)"', lambda m: '%s%d"' % (m.group(1), int(m.group(2)) + 1), page, count=1)
    if not raised:
        refuse("the page has lost its round number")
    page = re.sub(r'(<div class="craft-set" data-saved=")(?:always|three|never)"', lambda m: m.group(1) + saved + '"', page, count=1)
    # Written beside the page and moved over it, so a failed write leaves it whole.
    real = os.path.realpath(path)
    beside = real + ".new"
    try:
        with open(beside, "w", encoding="utf-8") as f:
            f.write(page)
        os.replace(beside, real)
    except OSError as e:
        refuse("the page couldn't be written: %s" % e)
    print("PAGE " + os.path.abspath(path))

VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}
BLOCK = {"article", "div", "h1", "h2", "h3", "h4", "h5", "h6", "header", "main", "ol", "p", "pre", "section", "table", "ul"}

class Node:
    def __init__(self, tag, attrs, parent):
        self.tag, self.attrs, self.parent, self.kids = tag, dict(attrs), parent, []

    def classes(self):
        return (self.attrs.get("class") or "").split()

    def elements(self):
        return [k for k in self.kids if isinstance(k, Node)]

    def inside(self):
        for kid in self.elements():
            yield kid
            yield from kid.inside()

    def text(self):
        return "".join(k.text() if isinstance(k, Node) else k for k in self.kids)

    def child(self, tag=None, cls=None):
        for kid in self.elements():
            if (tag is None or kid.tag == tag) and (cls is None or cls in kid.classes()):
                return kid
        return None

# Enough of a browser's tree to ask what the page's own script will find.
class Tree(HTMLParser):
    def __init__(self):
        super().__init__()
        self.top = self.here = Node("", [], None)

    def handle_starttag(self, tag, attrs):
        if tag in BLOCK and self.here.tag == "p":
            self.here = self.here.parent
        node = Node(tag, attrs, self.here)
        self.here.kids.append(node)
        if tag not in VOID:
            self.here = node

    def handle_startendtag(self, tag, attrs):
        self.here.kids.append(Node(tag, attrs, self.here))

    def handle_endtag(self, tag):
        node = self.here
        while node.parent and node.tag != tag:
            node = node.parent
        if node.parent:
            self.here = node.parent

    def handle_data(self, data):
        self.here.kids.append(data)

# The page's own class names: a drawing that takes one gets the page's styling.
PAGE_CLASSES = {"bar", "but", "card", "count", "craft-set", "glass", "light", "mine", "note", "opt", "opts", "punched",
                "ready", "ruled", "sheet", "site", "skip", "skipped", "today", "top", "wall", "why", "words", "wrap"}

# Selectors in the drawings' styles that could restyle the page around them. A
# rule's own block is skipped, at-rules that group rules are read into, and the
# others (keyframes, font faces) name no element.
def outside_site(css):
    css = re.sub(r'/\*.*?\*/|("(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\')', lambda m: '""' if m.group(1) else " ", css, flags=re.S)
    found, head, opened, deep, skip = [], "", [], 0, 0
    for char in css:
        if skip:
            skip += {"{": 1, "}": -1}.get(char, 0)
        elif char == "{":
            prelude, head = head.strip(), ""
            if re.match(r"@(media|supports|container|layer)\b", prelude):
                opened.append(prelude)
                continue
            skip = 1
            if not prelude.startswith("@"):
                parts, part = [], ""
                for c in prelude:
                    deep += {"(": 1, "[": 1, ")": -1, "]": -1}.get(c, 0)
                    if c == "," and deep <= 0:
                        parts.append(part)
                        part = ""
                    else:
                        part += c
                found += [p.strip() for p in parts + [part] if not re.match(r"\s*\.site(?![\w-])", p)]
        elif char == "}":
            head = ""
            if opened:
                opened.pop()
        elif char == ";":
            head = ""
        else:
            head += char
    return [one_line(s) for s in found]

def check(path):
    page = ours(path)
    slots = []
    parts = {}
    for key in REGIONS:
        start, end = region(page, key)
        parts[key] = Tree()
        parts[key].feed(page[start:end])
        parts[key].close()
        slots += re.findall(r"\[\[fill:[^\]]*\]\]", page[start:end])
    styles = re.search(r'<style id="craft-drawings">(.*?)</style>', page, re.S)
    slots += re.findall(r"\[\[fill:[^\]]*\]\]", styles.group(1) if styles else "")

    # A part still holding the frame's words is reported once, as a slot.
    def said(node):
        return one_line(node.text()) if node else ""

    problems = []
    pull = next((n for n in parts["pull"].top.inside() if "today" in n.classes()), None)
    if not said(pull):
        problems.append("no paragraph about the pull")
    holder = next((n for n in parts["options"].top.inside() if "opts" in n.classes()), None)
    options = [n for n in holder.elements() if n.tag == "article" and "opt" in n.classes()] if holder else []
    stray = [n for n in parts["options"].top.inside() if n.tag == "article" and "opt" in n.classes() and n not in options]
    if stray:
        problems.append("an option is inside another one: a drawing left a tag open")
    if not 3 <= len(options) + len(stray) <= 4:
        problems.append("%d options; a page has 3 or 4" % (len(options) + len(stray)))
    names = []
    for i, option in enumerate(options):
        letter = chr(65 + i)
        site, words = option.child("div", "site"), option.child("div", "words")
        h3 = words.child("h3") if words else None
        if not site or not (site.elements() or said(site)):
            problems.append("option %s has no drawing" % letter)
        for node in site.inside() if site else []:
            if node.tag in ("button", "input", "select", "textarea", "script") or (node.tag == "a" and "href" in node.attrs):
                problems.append("option %s's drawing holds a <%s>; a drawing is a still picture" % (letter, node.tag))
            for cls in PAGE_CLASSES.intersection(node.classes()):
                problems.append('option %s\'s drawing uses the class "%s", which is the page\'s own; name it d-%s' % (letter, cls, cls))
        name = said(h3)
        if not name:
            problems.append("option %s has no name" % letter)
        elif not name.startswith("[[fill:"):
            if h3.elements():
                problems.append("option %s's name holds markup; write < as &lt;" % letter)
            elif name in names:
                problems.append('the name "%s" is used twice' % name)
            names.append(name)
        plain = [n for n in words.elements() if n.tag == "p" and "but" not in n.classes()] if words else []
        if not any(said(n) for n in plain):
            problems.append("option %s has no words" % letter)
        if not said(words.child("p", "but") if words else None):
            problems.append("option %s has no cost" % letter)
        if not any(n.tag == "template" and said(n) for n in option.inside()):
            problems.append("option %s has no <template> holding its full content" % letter)
    picks = sum("data-pick" in o.attrs for o in options)
    if picks != 1:
        problems.append("%d options are marked as Claude's pick; mark exactly one with data-pick" % picks)
    why = next((n for n in parts["why"].top.inside() if "why" in n.classes()), None)
    # A label typed with the reason is replaced by the page's, so it isn't one.
    reason = "".join(k.text() if isinstance(k, Node) else k for k in why.kids
                     if not (isinstance(k, Node) and k.tag == "b" and k.text().strip().startswith("Why I"))) if why else ""
    if not one_line(reason):
        problems.append("no reason for the pick")
    for selector in outside_site(styles.group(1) if styles else ""):
        problems.append('the drawing styles reach past the drawings: "%s" must start with .site' % selector)
    if slots:
        problems.insert(0, "a slot still holds the frame's own words: %s" % ", ".join(dict.fromkeys(slots)))
    if problems:
        print("NOT READY")
        print("\n".join(dict.fromkeys(problems)))
        sys.exit(1)
    print("READY %d options" % len(options))

def story(root):
    lines = [l.strip() for l in sys.stdin.buffer.read().decode("utf-8", "replace").lstrip("\ufeff").split("\n")]
    filled = [l for l in lines if l]
    title = filled[0] if filled else ""
    ask = "Which direction speaks to you?"
    if ask in filled and filled.index(ask) > 0:
        title = filled[filled.index(ask) - 1]
    else:
        for line in filled:
            every = re.match(r"(.*): go with all picks \([A-Z]\. .*\)\.$", line)
            if every:
                title = every.group(1)
                break
    folder = os.path.join(root, ".craft", "artifacts")
    found, stories = False, set()
    try:
        files = sorted(os.listdir(folder))
    except OSError:
        files = []
    for name in files:
        if not name.endswith(".html"):
            continue
        try:
            with open(os.path.join(folder, name), encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            continue
        heading = re.search(r'<h1 id="craft-title">(.*?)</h1>', text)
        if meta(text, "craft:options-page") is None or not heading or html.unescape(heading.group(1)) != title:
            continue
        found = True
        made_for = one_line(meta(text, "craft:story") or "")
        if made_for:
            stories.add(made_for)
    if not found:
        print("NOTE No options page has that name.")
    elif not stories:
        print("NOTE That page wasn't made for a story.")
    elif len(stories) > 1:
        print("NOTE %d stories have a page with that name: %s" % (len(stories), ", ".join(sorted(stories))))
    else:
        print("STORY " + stories.pop())

FRAME, TOKENS_CSS, SETTINGS, verb, *args = sys.argv[1:]
{"new": new, "round": next_round, "check": check, "story": story}[verb](*args)
PYTHON

page_py() { python3 -I -X utf8 -c "$PY" "$FRAME" "$TOKENS_CSS" "$SETTINGS" "$@"; }

# The word the user chose for when questions come on a page, read the way the
# prompt hook reads it.
saved_choice() {
  local file="${HOME:-}/.config/craft/question-pages" word=""
  if [ -f "$file" ] && [ -r "$file" ]; then
    { IFS=$' \t\r' read -r -n 16 word < "$file"; } 2>/dev/null || true
  fi
  case "$word" in
    always|never) printf '%s\n' "$word" ;;
    *) echo three ;;
  esac
}

# The project for the folder Claude is in, set up or not.
here_root() {
  # shellcheck source=find-workshop.sh
  source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1 || true
  craft_before_init_root >/dev/null
  printf '%s\n' "${CRAFT_BEFORE_INIT_ROOT%/}"
}

usage="usage: options-page.sh new --story <story file> | new --title <words> | round <page> | check <page> | story"

case "${1:-}" in
  new)
    [ -n "${3:-}" ] || refuse "$usage"
    name=""
    case "$2" in
      --story)
        [ -f "$3" ] && [ -r "$3" ] || refuse "no story file at $3"
        # Made absolute but not resolved: .craft can be a link to a folder with
        # another name, and the project is what comes before /.craft/.
        file="$(cd "$(dirname "$3")" && pwd)/$(basename "$3")"
        case "$file" in
          */.craft/*) root="${file%/.craft/*}" ;;
          *) refuse "that story isn't in a project's .craft folder: $3" ;;
        esac
        # shellcheck source=mockup-story.sh
        source "$SCRIPT_DIR/mockup-story.sh"
        title=$(mockup_record_field "$file" title) || refuse "the story's header can't be read: $3"
        name=$(mockup_record_field "$file" name) || name=""
        # A title written by hand may escape its quotes.
        if grep -q '^title:[[:space:]]*"' "$file"; then title="${title//\\\"/\"}"; fi
        if [ -z "$name" ]; then
          name="$(basename "$file" .md)"
          [[ "$name" =~ ^[0-9]+-(.+)$ ]] && name="${BASH_REMATCH[1]}"
        fi
        [ -n "$title" ] || title="$name"
        ;;
      --title)
        title="$3"
        root="$(here_root)"
        ;;
      *) refuse "$usage" ;;
    esac
    saved=$(saved_choice)
    if [ "$saved" = "never" ]; then
      echo "IN CHAT question pages are set to never"
      exit 0
    fi
    page_py new "$root" "$title" "$name" "$saved"
    ;;
  round)
    [ -f "${2:-}" ] || refuse "no page at ${2:-(none given)}"
    page_py round "$2" "$(saved_choice)"
    ;;
  check)
    [ -f "${2:-}" ] || refuse "no page at ${2:-(none given)}"
    page_py check "$2"
    ;;
  story)
    page_py story "$(here_root)"
    ;;
  *) refuse "$usage" ;;
esac

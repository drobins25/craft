import json
import os
import re
import sys

sys.path.insert(0, os.environ["CRAFT_ANNOTATE_SCRIPTS_DIR"])
import annotate_write
del sys.path[0]

path, only_if = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as handle:
    lines = handle.read().split("\n")


def one_line(text):
    return " ".join(str(text).split())


def scalar(text):
    """A frontmatter value: plain when safe, a JSON string when YAML would misread it."""
    text = one_line(text)
    if re.search(r"(^[-?:,\[\]{}#&*!|>'\"%@`])|(: )|( #)|(:$)", text):
        return json.dumps(text)
    return text


wanted = {}
for pair in sys.argv[3:]:
    name, _, value = pair.partition("=")
    wanted[name] = scalar(value)

if only_if:
    fences = 0
    current = None
    for line in lines:
        if line == "---":
            fences += 1
            if fences == 2:
                break
            continue
        found = re.match(r"status: *(.*)$", line)
        if fences == 1 and found:
            current = found.group(1).strip()
            break
    if current != only_if:
        sys.exit(3)

fences = 0
for index, line in enumerate(lines):
    if line == "---":
        fences += 1
        if fences == 2:
            break
        continue
    found = re.match(r"([a-z_]+):", line)
    if fences == 1 and found and found.group(1) in wanted:
        lines[index] = "%s: %s" % (found.group(1), wanted[found.group(1)])

# A temp of this writer's own, so two writers at once never share one; it
# gets the mode a newly created file gets, the mode the filer gave record.md.
umask = os.umask(0)
os.umask(umask)
annotate_write.write_atomic(path, "\n".join(lines), mode=0o666 & ~umask)
print(path)

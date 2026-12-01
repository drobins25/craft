import sys
lines = sys.stdin.buffer.read().decode("utf-8").split("\n")
while lines and not lines[0].strip():
    lines.pop(0)
while lines and not lines[-1].strip():
    lines.pop()
sys.stdout.buffer.write("\n".join(lines).encode("utf-8"))

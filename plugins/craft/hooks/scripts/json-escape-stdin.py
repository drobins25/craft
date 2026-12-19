import json, sys
# Bytes in, bytes out: a name that is not UTF-8 reads as U+FFFD, and the output
# is UTF-8 whatever the locale, so the hook that pipes a name through this never
# fails on it.
text = sys.stdin.buffer.read().decode("utf-8", errors="replace")
if text.endswith("\n"):
    text = text[:-1]
sys.stdout.buffer.write(json.dumps(text, ensure_ascii=False)[1:-1].encode("utf-8"))

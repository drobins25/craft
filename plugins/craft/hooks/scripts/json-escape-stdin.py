import json, sys
text = sys.stdin.read()
if text.endswith("\n"):
    text = text[:-1]
sys.stdout.write(json.dumps(text, ensure_ascii=False)[1:-1])

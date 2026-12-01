import json, re, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
if not isinstance(data, dict):
    sys.exit(0)
sid = data.get("session_id")
if not (isinstance(sid, str) and re.fullmatch(r"[A-Za-z0-9_-]{1,128}", sid)):
    sys.exit(0)
cwd = data.get("cwd")
sys.stdout.write(sid + "\n" + (cwd if isinstance(cwd, str) else ""))

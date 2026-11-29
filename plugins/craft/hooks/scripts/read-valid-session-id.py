import json, re, sys
try:
    sid = json.load(sys.stdin).get("session_id")
except Exception:
    sid = None
if isinstance(sid, str) and re.fullmatch(r"[A-Za-z0-9_-]{1,128}", sid):
    sys.stdout.write(sid)

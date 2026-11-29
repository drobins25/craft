import json,sys
try:
    v = json.load(sys.stdin).get("session_id", "")
except Exception:
    v = ""
sys.stdout.write(v if isinstance(v, str) else "")

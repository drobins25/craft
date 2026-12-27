#!/bin/bash
# test-annotate-look.sh - Coverage for the hidden copy: a browser of craft's own,
# driven by playwright-cli from inside annotate-run.sh and the listener, that
# shows each change before the user's page gets it (try, look, apply --tried),
# opens at begin --page and closes at clear, at a stop of the listener and in
# sweep, and keeps its pictures in the session folder only.
#
# Everything runs on this machine with the standard library. A fake
# playwright-cli on PATH records every call and plays the hidden page itself: it
# follows the look route, holds the change stream as the hidden copy, answers
# its events and writes a picture where it is told. The user's pages are played
# by the harness, as in test-annotate-receipts.sh. One case uses the real
# playwright-cli when it is installed and says it skipped when it is not.
# Usage: bash tests/test-annotate-look.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

WORK="$(make_tmp)" || { echo "could not make a temp folder"; exit 1; }
cleanup() {
  local f p
  for f in "$WORK"/r*/.craft/annotations/*/listener.pid "$WORK"/pw/*.pid; do
    [ -f "$f" ] || continue
    p="$(cat "$f" 2>/dev/null || true)"
    case "$p" in ''|*[!0-9]*) ;; *) kill "$p" 2>/dev/null || true ;; esac
  done
  rm_tmp "$WORK"
  return 0
}
trap cleanup EXIT

# --- the fake playwright-cli ---------------------------------------------------
FAKE_DIR="$WORK/fakepw"
mkdir -p "$FAKE_DIR" "$WORK/pw"
cat > "$FAKE_DIR/playwright-cli" <<'PY'
#!/usr/bin/env python3
"""A stand-in for playwright-cli. Each call is logged to calls.jsonl in
FAKE_PW_STATE. open starts a daemon that plays the page a real browser would
show: it follows the look route, holds the change stream, answers go, sheet and
reload events. An open with no address starts nothing until goto. state-load logs
what it was given, and fails when a file named refuse-load is there. The mode file in the state folder picks a failure: nobrowser,
noconnect, login or nosheet (the copy arrives without its sheet)."""
import http.client
import json
import os
import re
import signal
import socket
import subprocess
import sys
import threading
import time
from urllib.parse import quote, urlsplit

STATE = os.environ["FAKE_PW_STATE"]
PNG = (b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x06\x00\x00\x00\x1f\x15\xc4\x89"
       b"\x00\x00\x00\rIDATx\x9cc\xf8\x0f\x00\x00\x01\x01\x00\x05\x18\xd8N\x00\x00\x00\x00IEND\xaeB`\x82")


def state_path(name):
    return os.path.join(STATE, name)


def read(name, fallback=None):
    try:
        with open(state_path(name)) as fh:
            return fh.read()
    except OSError:
        return fallback


def write(name, text, append=False):
    with open(state_path(name), "a" if append else "w") as fh:
        fh.write(text)


def mode():
    return (read("mode", "normal") or "normal").strip()


def litter(name):
    """A real playwright-cli leaves its console log in the working folder, and
    that log can carry the page's whole address."""
    with open(os.path.join(os.getcwd(), "console-%d.log" % int(time.time() * 1000)), "w") as fh:
        fh.write("loaded %s\n" % (read(name + ".at", "") or ""))


class Page:
    """The hidden copy as a browser runs it: the look route marks the tab and
    sends it on to the page; the page holds the change stream as that tab."""

    def __init__(self, name, url):
        self.name = name
        parts = urlsplit(url)
        self.netloc = parts.netloc
        self.port = parts.port
        self.origin = "%s://%s" % (parts.scheme, parts.netloc)
        self.view = None
        self.to = None
        self.sock = None
        self.lock = threading.Lock()
        self.follow(parts.path + "?" + parts.query)

    def get(self, path, page=False):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        headers = {"Host": self.netloc}
        if page:
            headers.update({"Accept": "text/html", "Sec-Fetch-Dest": "document"})
        try:
            conn.request("GET", path, headers=headers)
            resp = conn.getresponse()
            return resp.status, resp.read().decode("utf-8", "replace")
        finally:
            conn.close()

    def post(self, path, body):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        try:
            conn.request("POST", path, body=json.dumps(body).encode(),
                         headers={"Host": self.netloc, "Content-Type": "application/json"})
            resp = conn.getresponse()
            return resp.status, resp.read().decode("utf-8", "replace")
        finally:
            conn.close()

    def follow(self, look_path):
        status, html = self.get(look_path, page=True)
        found = re.search(r'<script id="ca-look" type="application/json">(.*?)</script>', html, re.S)
        if status != 200 or not found:
            write(self.name + ".errors", "look route %s\n" % status, append=True)
            return
        data = json.loads(found.group(1))
        self.view = data["view"]
        go = data.get("go")
        self.load(data["to"])
        if go:
            self.arrive(go)

    def load(self, to):
        # A signed-out copy: the app sends every page to its sign-in screen.
        if mode() == "login":
            to = "/login"
        self.to = to
        write(self.name + ".at", to)
        write(self.name + ".visits", to + "\n", append=True)
        status, html = self.get(to, page=True)
        site = re.search(r"window.__craftAnnotateSite = (\"[^\"]*\")", html)
        code = re.search(r"window.__craftAnnotateCode = (\"[^\"]*\")", html)
        run = re.search(r"window.__craftAnnotateRun = (\"[^\"]*\")", html)
        self.site = json.loads(site.group(1)) if site else ""
        self.code = json.loads(code.group(1)) if code else ""
        self.run = json.loads(run.group(1)) if run else None
        path = to.split("?", 1)[0].split("#", 1)[0]
        self.page = self.site + path
        self.connect()

    def size(self):
        try:
            return json.loads(read(self.name + ".size", "") or "{}") or {"w": 1280, "h": 720}
        except ValueError:
            return {"w": 1280, "h": 720}

    def connect(self):
        with self.lock:
            if self.sock is not None:
                try:
                    self.sock.close()
                except OSError:
                    pass
            size = self.size()
            query = "code=%s&view=%s&page=%s&at=%s&w=%d&h=%d" % (
                self.code, self.view, quote(self.page, safe=""), quote(self.to, safe=""), size["w"], size["h"])
            if self.run:
                query += "&run=" + quote(self.run, safe="")
            sock = socket.create_connection(("127.0.0.1", self.port), 10)
            sock.sendall(("GET /__craft__/changes?%s HTTP/1.1\r\nHost: %s\r\nUser-Agent: HeadlessChrome\r\n\r\n"
                          % (query, self.netloc)).encode())
            self.sock = sock
        threading.Thread(target=self.read_stream, args=(sock,), daemon=True).start()

    def read_stream(self, sock):
        data = ""
        at = 0
        while True:
            try:
                piece = sock.recv(65536)
            except OSError:
                return
            if not piece:
                return
            data += piece.decode("latin-1")
            for found in re.finditer(r"event: (\w+)\ndata: (.*)\n", data[at:]):
                at += found.end()
                threading.Thread(target=self.on_event, args=(found.group(1), found.group(2)), daemon=True).start()
                data, at = data[at:], 0
                break

    def on_event(self, kind, raw):
        if kind == "go":
            go = json.loads(raw)
            if go.get("door") == self.origin and go.get("to") == self.to:
                self.arrive(go)
            else:
                door = urlsplit(go["door"])
                self.netloc, self.port, self.origin = door.netloc, door.port, go["door"]
                self.follow(go["url"][len(go["door"]):])
        elif kind == "sheet":
            self.answer(json.loads(raw))
        elif kind == "reload":
            self.load(self.to)

    def arrive(self, go):
        time.sleep(0.05)
        scroll = go.get("scroll") or {"x": 0, "y": 0}
        write(self.name + ".arrivals", json.dumps({"to": self.to, "scroll": scroll}) + "\n", append=True)
        here = {"go": go["id"], "view": self.view, "page": self.page, "at": self.to, "size": self.size(), "scroll": scroll}
        if mode() == "nosheet":
            here["error"] = "sheet fetch failed"
        self.post("/__craft__/look/here?code=" + self.code, here)

    def answer(self, job):
        status, sheet = self.get("/__craft__/session.css?look=1&code=" + self.code)
        write(self.name + ".sheet", sheet)
        try:
            measure = json.loads(read(self.name + ".measure", "") or "{}")
        except ValueError:
            measure = {}
        time.sleep(measure.get("delay", 0))
        rule = {"matched": 1, "values": {"color": "rgb(5, 5, 5)"}, "box": {"x": 0, "y": 0, "w": 300, "h": 20},
                "top": True, "inView": True, "container": False}
        rule.update(measure.get("rule", {}))
        blocks = {}
        for key in job.get("measure", []):
            found = re.search(r"/\* annotate-key %s \*/\n([^{]+)\{" % re.escape(key), sheet)
            blocks[key] = [dict(rule, selector=found.group(1).strip() if found else ".a")]
        size = self.size()
        body = {"id": job["id"], "view": self.view, "page": self.page, "run": self.run, "at": self.to,
                "size": size, "scroll": {"x": 0, "y": 0}, "pageSize": {"w": size["w"], "h": 900},
                "blocks": blocks, "probes": []}
        status, reply = self.post("/__craft__/applied?code=" + self.code, body)
        write(self.name + ".replies", reply + "\n", append=True)


def daemon(name, url):
    signal.signal(signal.SIGTERM, lambda *a: os._exit(0))
    try:
        Page(name, url)
    except Exception as error:
        write(name + ".errors", "%s: %s\n" % (type(error).__name__, error), append=True)
    while True:
        time.sleep(1)


def start_page(name, url):
    proc = subprocess.Popen([sys.executable, os.path.abspath(__file__), "--daemon", name, url],
                            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            start_new_session=True)
    write(name + ".pid", "%d\n" % proc.pid)


def main():
    args = sys.argv[1:]
    if args[:1] == ["--daemon"]:
        daemon(args[1], args[2])
        return 0
    row = {"argv": args, "cwd": os.getcwd()}
    name = None
    if args and args[0].startswith("-s="):
        name, args = args[0][3:], args[1:]
    cmd = args[0] if args else ""
    if cmd == "state-load":
        with open(args[1]) as fh:
            row["loaded"] = json.load(fh)
    write("calls.jsonl", json.dumps(row) + "\n", append=True)
    if cmd == "state-load" and read("refuse-load") is not None:
        print("### Error\nError: refused")
        return 1
    if cmd == "open":
        if mode() == "nobrowser":
            print('Error: browser "chrome" is not installed. Run `playwright-cli install-browser` first.')
            return 1
        if mode() == "noconnect":
            print("### Browser `%s` opened" % name)
            return 0
        if args[-1].startswith("http"):
            start_page(name, args[-1])
        litter(name)
        print("### Browser `%s` opened" % name)
        return 0
    if cmd == "goto":
        start_page(name, args[1])
        return 0
    if cmd == "resize":
        write(name + ".size", json.dumps({"w": int(args[1]), "h": int(args[2])}))
        return 0
    if cmd == "screenshot":
        target = args[args.index("--filename") + 1] if "--filename" in args else os.path.join(os.getcwd(), "page.png")
        with open(target, "wb") as fh:
            fh.write(PNG)
        write(name + ".shots", json.dumps({"full": "--full-page" in args}) + "\n", append=True)
        litter(name)
        return 0
    if cmd == "run-code":
        code = args[1]
        sel = re.search(r'const sel = ("(?:[^"\\]|\\.)*");', code)
        path = re.search(r'const path = ("(?:[^"\\]|\\.)*");', code)
        selector = json.loads(sel.group(1)) if sel else ""
        write(name + ".crops", json.dumps({"selector": selector}) + "\n", append=True)
        if "missing" in selector or not path:
            print('### Result\n"CA-MISSING"')
            return 0
        with open(json.loads(path.group(1)), "wb") as fh:
            fh.write(PNG)
        litter(name)
        print('### Result\n"CA-SHOT"')
        return 0
    if cmd == "close":
        pid = (read(name + ".pid", "") or "").strip()
        if pid.isdigit():
            try:
                os.kill(int(pid), signal.SIGTERM)
            except OSError:
                pass
            os.unlink(state_path(name + ".pid"))
        print("Browser '%s' closed" % name)
        return 0
    return 0


sys.exit(main())
PY
chmod +x "$FAKE_DIR/playwright-cli"

# --- the harness -----------------------------------------------------------------
HARNESS="$WORK/harness.py"
cat > "$HARNESS" <<'PY'
import http.client
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import quote

SCRIPTS_DIR = os.environ["SCRIPTS_DIR"]
WORK = os.environ["WORK"]
FAKE_DIR = os.environ["FAKE_DIR"]
PW_STATE = os.path.join(WORK, "pw")
# Each case runs in its own process; none reads the real saved sign-ins.
BROWSER_HOME = os.path.join(WORK, "browser-home-%d" % os.getpid())
SIGNED = os.path.join(BROWSER_HOME, "signed-in.json")
RUN = os.path.join(SCRIPTS_DIR, "annotate-run.sh")
NAME = re.compile(r"^ca[0-9a-f]{8}$")
NOT_INSTALLED = "LOOK none - playwright-cli is not installed"
NO_BROWSER = "LOOK none - playwright-cli has no browser to use"
DID_NOT_OPEN = "LOOK none - the hidden browser did not open"
NO_SHEET = "LOOK none - the hidden copy could not load the change"
NOT_OPEN = "the page it came from is not open"
RESULTS = []
CLEANUP = []


def check(desc, ok, detail=""):
    RESULTS.append(desc)
    detail = str(detail).replace("\t", " ").replace("\n", "\\n")[:700]
    print(("ok\t%s" % desc) if ok else ("bad\t%s\t%s" % (desc, detail or "false")), flush=True)


def without_playwright(path):
    """PATH with every folder that holds a playwright-cli left out."""
    return os.pathsep.join(d for d in path.split(os.pathsep) if d and not os.path.exists(os.path.join(d, "playwright-cli")))


def set_mode(text):
    with open(os.path.join(PW_STATE, "mode"), "w") as fh:
        fh.write(text)


def fake(name, fallback=""):
    try:
        with open(os.path.join(PW_STATE, name)) as fh:
            return fh.read()
    except OSError:
        return fallback


def set_fake(name, text):
    with open(os.path.join(PW_STATE, name), "w") as fh:
        fh.write(text)


def calls():
    out = []
    for line in fake("calls.jsonl").splitlines():
        try:
            out.append(json.loads(line))
        except ValueError:
            pass
    return out


def name_of(call):
    first = call["argv"][0] if call["argv"] else ""
    return first[3:] if first.startswith("-s=") else None


def verb_of(call):
    argv = call["argv"][1:] if call["argv"] and call["argv"][0].startswith("-s=") else call["argv"]
    return argv[0] if argv else ""


def wait_until(test, seconds=5.0):
    deadline = time.time() + seconds
    while time.time() < deadline:
        if test():
            return True
        time.sleep(0.05)
    return test()


class App(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self):
        super().__init__(("127.0.0.1", 0), AppHandler)
        self.port = self.server_address[1]
        self.cookies = []
        threading.Thread(target=self.serve_forever, args=(0.05,), daemon=True).start()
        CLEANUP.append(self.stop)

    def stop(self):
        try:
            self.shutdown()
            self.server_close()
        except OSError:
            pass


class AppHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def do_GET(self):
        self.server.cookies.append(self.headers.get("Cookie") or "")
        # An app whose own fetch wrapper fails calls it does not know.
        wrapper = (b"<script>const real = window.fetch; window.fetch = (u, o) => String(u).includes('/session.css')"
                   b" ? Promise.reject(new Error('blocked')) : real(u, o);</script>" if self.path == "/blocks" else b"")
        body = (b"<!doctype html><html><head><title>app</title>" + wrapper + b"<style>.a{color:rgb(1,2,3)}</style></head>"
                b"<body><h1 class=a>Hello</h1><p>page</p></body></html>")
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class Project:
    """A project root with one armed session and its listener. playwright is
    "fake" (the stand-in first on PATH), "none" (no playwright-cli anywhere on
    PATH) or "real" (PATH as the shell has it)."""

    counter = 0

    def __init__(self, name, playwright="fake", owner=None):
        Project.counter += 1
        self.root = os.path.join(WORK, "r%d-%s" % (Project.counter, name))
        os.makedirs(os.path.join(self.root, ".craft"), exist_ok=True)
        self.session = "s1"
        self.dir = os.path.join(self.root, ".craft", "annotations", self.session)
        self.env = {k: v for k, v in os.environ.items()
                    if k.lower() not in ("https_proxy", "http_proxy", "all_proxy", "no_proxy")}
        self.env["CRAFT_ANNOTATE_BOUNDARY_DIR"] = os.path.join(WORK, "boundary")
        self.env["FAKE_PW_STATE"] = PW_STATE
        self.env["CRAFT_BROWSER_HOME"] = BROWSER_HOME
        rest = os.environ["PATH"] if playwright == "real" else without_playwright(os.environ["PATH"])
        front = [self.fake_openers()] + ([FAKE_DIR] if playwright == "fake" else [])
        self.env["PATH"] = os.pathsep.join(front + [rest])
        CLEANUP.append(self.stop)
        rc, out, _ = self.run("arm", "--owner-pid", str(owner or os.getpid()))
        self.port = int(out.split()[3]) if rc == 0 and out.startswith("SESSION ") else None

    def fake_openers(self):
        folder = os.path.join(WORK, "bin")
        os.makedirs(folder, exist_ok=True)
        for cmd in ("open", "wslview", "xdg-open"):
            path = os.path.join(folder, cmd)
            with open(path, "w") as fh:
                fh.write("#!/bin/bash\nexit 0\n")
            os.chmod(path, 0o755)
        return folder

    def run(self, verb, *args, stdin=None, timeout=60):
        cmd = ["bash", RUN, verb, "--root", self.root, "--session", self.session] + list(args)
        proc = subprocess.run(cmd, capture_output=True, text=True, env=self.env, input=stdin, timeout=timeout)
        return proc.returncode, proc.stdout, proc.stderr

    def begin(self, page):
        started = time.time()
        rc, out, err = self.run("begin", "--subject", "look", "--page", page)
        return rc, out, err, time.time() - started

    def run_id(self):
        with open(os.path.join(self.dir, "run.json")) as fh:
            run = json.load(fh)
        return "%d@%s" % (run["start_seq"], run["started_at"])

    def door(self):
        with open(os.path.join(self.dir, "proxy.json")) as fh:
            door = json.load(fh)["doors"][0]
        return door["port"], door["code"]

    def look_name(self):
        try:
            with open(os.path.join(self.dir, "look.json")) as fh:
                return json.load(fh).get("name")
        except (OSError, ValueError):
            return None

    def listener_pid(self):
        with open(os.path.join(self.dir, "listener.pid")) as fh:
            return int(fh.read().strip())

    def session_text(self):
        out = []
        for base, _, names in os.walk(self.dir):
            for name in names:
                try:
                    with open(os.path.join(base, name), "rb") as fh:
                        out.append(fh.read().decode("utf-8", "replace"))
                except OSError:
                    pass
        return "\n".join(out)

    def tab(self, path, **kw):
        port, code = self.door()
        return Tab(port, code, kw.pop("site") + path, self.run_id(), base="/__craft__",
                   host="localhost:%d" % port, **kw)

    def stop(self):
        try:
            self.run("clear")
        except Exception:
            pass
        try:
            os.kill(self.listener_pid(), signal.SIGKILL)
        except (OSError, ValueError):
            pass


class Tab:
    """One page of the user's, in one tab: it holds the change stream under its tab
    id and answers each sheet event with a report of its own numbers."""

    def __init__(self, port, code, page, run, view=None, width=800, height=600, color="rgb(1, 2, 3)", delay=0.0,
                 top=True, covered=None, base="", host=None, at=None, scroll=None):
        self.port, self.code, self.page, self.run, self.base = port, code, page, run, base
        self.host = host or "127.0.0.1:%d" % port
        self.view = view or os.urandom(16).hex()
        self.width, self.height, self.color, self.delay = width, height, color, delay
        self.top, self.covered, self.matched = top, covered, 1
        self.at = at or "/" + page.split("://", 1)[-1].split("/", 1)[-1]
        self.scroll = scroll or {"x": 0, "y": 0}
        self.jobs = []
        self.replies = []
        self.data = b""
        self.lock = threading.Lock()
        query = "code=%s&view=%s&page=%s&run=%s" % (code, quote(self.view, safe=""), quote(page, safe=""),
                                                     quote(run, safe=""))
        self.sock = socket.create_connection(("127.0.0.1", port), 5)
        self.sock.sendall(("GET %s/changes?%s HTTP/1.1\r\nHost: %s\r\nUser-Agent: Safari\r\n\r\n"
                           % (base, query, self.host)).encode())
        threading.Thread(target=self._read, daemon=True).start()
        CLEANUP.append(self.close)
        self.wait_for(": connected")

    def _read(self):
        seen = set()
        while True:
            try:
                piece = self.sock.recv(65536)
            except OSError:
                piece = b""
            if not piece:
                return
            with self.lock:
                self.data += piece
                text = self.data.decode("latin-1")
            for raw in re.findall(r"event: sheet\ndata: (.*)\n", text):
                job = json.loads(raw)
                if job["id"] in seen:
                    continue
                seen.add(job["id"])
                self.jobs.append(job)
                threading.Thread(target=self._answer, args=(job,), daemon=True).start()

    def wait_for(self, needle, seconds=5):
        deadline = time.time() + seconds
        while time.time() < deadline:
            with self.lock:
                if needle in self.data.decode("latin-1"):
                    return True
            time.sleep(0.02)
        return False

    def _answer(self, job):
        time.sleep(self.delay)
        blocks = {}
        for key in job.get("measure", []):
            rule = {"selector": ".a", "matched": self.matched, "values": {"color": self.color},
                    "box": {"x": 0, "y": 0, "w": 300, "h": 20}, "top": self.top, "inView": True, "container": False}
            if self.covered:
                rule["coveredBy"] = self.covered
            blocks[key] = [rule]
        body = {"id": job["id"], "view": self.view, "page": self.page, "run": self.run, "at": self.at,
                "size": {"w": self.width, "h": self.height}, "scroll": self.scroll,
                "pageSize": {"w": self.width, "h": 900}, "blocks": blocks, "probes": []}
        self.replies.append(self.post("/applied", body))

    def get(self, path):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            conn.request("GET", "%s%s%scode=%s" % (self.base, path, "&" if "?" in path else "?", self.code),
                         headers={"Host": self.host})
            resp = conn.getresponse()
            return resp.status, resp.read().decode("utf-8", "replace")
        finally:
            conn.close()

    def post(self, path, body):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        try:
            conn.request("POST", "%s%s?code=%s" % (self.base, path, self.code), body=json.dumps(body).encode(),
                         headers={"Content-Type": "application/json", "Host": self.host})
            resp = conn.getresponse()
            text = resp.read().decode("utf-8", "replace")
            try:
                return resp.status, json.loads(text)
            except ValueError:
                return resp.status, text
        finally:
            conn.close()

    def send(self, ts, deleted=()):
        pins = [{"n": i + 1, "text": "pin %s" % t, "x": 1, "y": 2, "selector": ".a", "nearText": "n",
                 "ts": t, "page": self.page} for i, t in enumerate(ts)]
        body = {"pins": pins, "deleted": list(deleted), "probes": [], "view": self.view, "page": self.page,
                "run": self.run, "at": self.at, "size": {"w": self.width, "h": self.height}, "scroll": self.scroll}
        return self.post("/pins", body)

    def close(self):
        try:
            self.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        try:
            self.sock.close()
        except OSError:
            pass


def block(key, css=".a { color: red; }"):
    return "/* annotate-key %s */\n%s\n" % (key, css)


def lines_of(out):
    return [line for line in out.splitlines() if line]


def look_lines(out):
    return [line for line in lines_of(out) if line.startswith("LOOK ")]


def picture(line):
    """The path a LOOK line names when it is a picture on disk, else None."""
    if not line.startswith("LOOK /") or not line.endswith(".png"):
        return None
    path = line[len("LOOK "):]
    try:
        with open(path, "rb") as fh:
            return path if fh.read(8) == b"\x89PNG\r\n\x1a\n" else None
    except OSError:
        return None


def ready_project(name, path="/", **kw):
    """A project with a run begun at an app's page through a door, and its hidden copy."""
    app = App()
    p = Project(name, **kw)
    site = "http://localhost:%d" % app.port
    rc, out, err, took = p.begin(site + path)
    return app, p, site, rc, out, err


def started(p, out):
    if p.port is None or "OPEN " not in out:
        check("the run begins with a door", False, out)
        return False
    return True


# ---------------------------------------------------------------- cases

def case_begin_clear():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("begin")
    if not started(p, out):
        return
    lines = lines_of(out)
    check("begin --page prints RUN, OPEN, then LOOK ready", rc == 0 and lines[0].startswith("RUN ")
          and lines[1].startswith("OPEN ") and lines[-1] == "LOOK ready", out + err)
    first = p.look_name()
    opens = [c for c in calls() if verb_of(c) == "open"]
    check("one hidden browser opened, under a name of ca and 8 hex kept in look.json",
          len(opens) == 1 and first and NAME.match(first) and name_of(opens[0]) == first, "%s %s" % (first, opens))
    looks = os.path.join(p.dir, "looks")
    check("it opened from the session's looks folder, with --config naming its cli.json",
          opens and os.path.realpath(opens[0]["cwd"]) == os.path.realpath(looks)
          and "--config" in opens[0]["argv"]
          and opens[0]["argv"][opens[0]["argv"].index("--config") + 1] == os.path.join(looks, "cli.json"), opens)
    other_app, other, other_site, rc2, out2, err2 = ready_project("other")
    second = other.look_name()
    check("another session opens its own", out2.splitlines()[-1:] == ["LOOK ready"] and second and second != first, out2)
    rc, out, err, _ = p.begin(site + "/")
    third = p.look_name()
    order = [(verb_of(c), name_of(c)) for c in calls()]
    check("a second begin closes the first browser before opening its own",
          third and third != first and ("close", first) in order and order.index(("close", first)) < order.index(("open", third)),
          order)
    rc, out, err = p.run("clear")
    order = [(verb_of(c), name_of(c)) for c in calls()]
    check("clear closes the hidden browser by its name", rc == 0 and ("close", third) in order, "%s %s %s" % (rc, err, order))
    check("no other session's browser is closed", ("close", second) not in order, order)
    check("nothing ends every browser", not any(v in ("close-all", "kill-all") for v, _ in order), order)


def cookie(domain, value):
    return {"name": "sess", "value": value, "domain": domain, "path": "/", "expires": -1, "httpOnly": True,
            "secure": False, "sameSite": "Lax"}


def save_sign_ins(text=None):
    os.makedirs(BROWSER_HOME, exist_ok=True)
    if text is None:
        text = json.dumps({"cookies": [cookie("localhost", "LOCAL"), cookie(".accounts.example.com", "ELSEWHERE")],
                           "origins": [{"origin": "http://localhost:3000",
                                        "localStorage": [{"name": "tok", "value": "STORED"}]}]})
    with open(SIGNED, "w") as fh:
        fh.write(text)
    return text


def calls_for(name):
    return [c for c in calls() if name_of(c) == name]


def case_sign_ins():
    set_mode("normal")
    text = save_sign_ins()
    app, p, site, rc, out, err = ready_project("signins")
    if not started(p, out):
        return
    name = p.look_name()
    check("on localhost: LOOK ready, and the output names no sign-ins",
          rc == 0 and lines_of(out)[-1:] == ["LOOK ready"] and "sess" not in out + err, out + err)
    verbs = [verb_of(c) for c in calls_for(name) if verb_of(c) in ("open", "state-load", "goto")]
    check("loaded before the page is first opened", verbs == ["open", "state-load", "goto"], verbs)
    opened = [c for c in calls_for(name) if verb_of(c) == "open"]
    check("the blank open carries no address", opened and not opened[0]["argv"][-1].startswith("http"), opened)
    loads = [c for c in calls_for(name) if verb_of(c) == "state-load"]
    got = loads[0]["loaded"] if loads else {}
    check("only this machine's cookies, and no stored items, go to the copy",
          [c["value"] for c in got.get("cookies", [])] == ["LOCAL"] and got.get("origins") == [], got)
    source = loads[0]["argv"][-1] if loads else ""
    check("from a file in the browser home that is gone afterwards",
          source.startswith(BROWSER_HOME + os.sep) and not os.path.exists(source), source)
    check("the copy keeps its own browser: no saved profile", opened and "--profile" not in opened[0]["argv"], opened)

    away = App()
    outside = "http://0.0.0.0:%d" % away.port
    q = Project("signins-outside")
    rc, out2, err2, _ = q.begin(outside + "/")
    second = q.look_name()
    check("on an outside site: LOOK ready", rc == 0 and lines_of(out2)[-1:] == ["LOOK ready"], out2 + err2)
    check("and nothing is loaded there", second and not [c for c in calls_for(second) if verb_of(c) == "state-load"],
          calls_for(second))

    # The same run turns to an outside page: the sign-ins leave the copy first.
    rc, out3, err3 = p.run("open", "--page", outside + "/", "--no-show")
    with open(os.path.join(p.dir, "proxy.json")) as fh:
        door = next(d for d in json.load(fh)["doors"] if "0.0.0.0" in d["site"])
    tab = Tab(door["port"], door["code"], outside + "/", p.run_id(), base="/__craft__",
              host="127.0.0.1:%d" % door["port"])
    tab.send([1])
    rc, out3, err3 = p.run("look")
    verbs = [verb_of(c) for c in calls_for(name)]
    check("moving to an outside page clears the copy's cookies first",
          "cookie-clear" in verbs and picture(lines_of(out3)[-1]), "%s %s %s" % (verbs, out3, err3))
    mine = p.tab("/", site=site)
    mine.send([2])
    rc, out3, err3 = p.run("look")
    verbs = [verb_of(c) for c in calls_for(name)]
    check("and back on this machine's page they are loaded again",
          verbs.count("state-load") == 2 and verbs.index("cookie-clear") < len(verbs) - 1 - verbs[::-1].index("state-load"),
          verbs)
    p.run("clear")
    with open(SIGNED) as fh:
        check("the file is never written back", fh.read() == text)
    check("and no state is ever saved from the copy", not [c for c in calls() if verb_of(c) == "state-save"])


def case_sign_ins_bad():
    set_mode("normal")
    for label, content, refused in (("half-written", '{"cookies":[{"na', False), ("empty", "", False),
                                    ("refused", None, True)):
        text = save_sign_ins(content)
        if refused:
            set_fake("refuse-load", "")
        app, p, site, rc, out, err = ready_project(label)
        check("%s sign-ins change nothing it prints" % label,
              rc == 0 and lines_of(out)[-1:] == ["LOOK ready"] and len(lines_of(out)) == 3 and not err, out + err)
        with open(SIGNED) as fh:
            check("%s: the file is left as it was" % label, fh.read() == text)


def case_real():
    if not shutil.which("playwright-cli"):
        print("skip\treal playwright-cli is not installed", flush=True)
        check("skipped: playwright-cli is not installed", True)
        return
    app = App()
    save_sign_ins(json.dumps({"cookies": [cookie("localhost", "REAL-SIGN-IN")], "origins": []}))
    p = Project("real", playwright="real")
    site = "http://localhost:%d" % app.port
    rc, out, err, took = p.begin(site + "/")
    if not started(p, out):
        return
    check("the real browser opens: LOOK ready", lines_of(out)[-1:] == ["LOOK ready"], out + err)
    name = p.look_name()
    check("the real hidden copy asks the app signed in", any("sess=REAL-SIGN-IN" in c for c in app.cookies), app.cookies)
    user = p.tab("/", site=site, width=900, height=700)
    user.send([1])
    rc, out, err = p.run("try", stdin=block(1, ".a { color: rgb(200, 0, 0); }"))
    lines = lines_of(out)
    check("try names the page and measures the change on the hidden copy",
          rc == 0 and lines[:1] == ["TRIED %s/" % site] and any(l.startswith("1 .a x1 ") and "rgb(200, 0, 0)" in l for l in lines),
          out + err)
    shot = picture(lines[-1]) if lines else None
    check("the picture is on disk inside the session's looks folder",
          shot and os.path.dirname(shot) == os.path.join(p.dir, "looks"), out)
    rc, out, err = p.run("apply", "--tried")
    check("apply --tried lands on the user's page", lines_of(out)[:1] == ["APPLIED %s/ view 0,0 900x700 page 900x900" % site],
          out + err)
    with open(os.path.join(p.dir, "session.css")) as fh:
        check("and the sheet holds the tried block", "rgb(200, 0, 0)" in fh.read())
    blocked = p.tab("/blocks", site=site, width=900, height=700)
    blocked.send([2])
    rc, out, err = p.run("try", stdin=block(2, ".a { color: rgb(0, 200, 0); }"))
    check("on a page that blocks the sheet, try gives no picture", lines_of(out) == ["TRIED %s/blocks" % site, NO_SHEET], out + err)
    rc, out, err = p.run("look")
    check("and neither does look", lines_of(out) == [NO_SHEET], out + err)
    rc, out, err = p.run("clear")

    def gone():
        ps = subprocess.run(["ps", "-axo", "pid=,command="], capture_output=True, text=True).stdout
        return not [l for l in ps.splitlines() if name in l and "ps -axo" not in l]
    check("after clear no browser process carries the hidden browser's name", rc == 0 and wait_until(gone, 10), name)


def case_not_installed():
    app, p, site, rc, out, err = ready_project("none", playwright="none")
    if not started(p, out):
        return
    check("begin --page says LOOK none with the exact reason", rc == 0 and lines_of(out)[-1] == NOT_INSTALLED, out + err)
    user = p.tab("/", site=site)
    user.send([1])
    rc, out, err = p.run("try", stdin=block(1))
    check("try still records the change and says it could not look",
          rc == 0 and lines_of(out)[:1] == ["TRIED %s/" % site] and look_lines(out) == [NOT_INSTALLED], out + err)
    rc, out, err = p.run("look")
    check("look says the same", rc == 0 and lines_of(out) == [NOT_INSTALLED], out + err)
    rc, out, err = p.run("apply", "--tried")
    check("apply --tried lands on the user's page", rc == 0 and lines_of(out)[:1] == ["APPLIED %s/ view 0,0 800x600 page 800x900" % site],
          out + err)
    rc, out, err = p.run("clear")
    check("clear ends the run", rc == 0, err)


def case_no_browser():
    set_mode("nobrowser")
    app, p, site, rc, out, err = ready_project("nobrowser")
    set_mode("normal")
    if not started(p, out):
        return
    check("LOOK none names the missing browser", rc == 0 and lines_of(out)[-1] == NO_BROWSER, out + err)
    rc, out, err = p.run("look", "--open")
    name = p.look_name()
    check("look --open works once a browser is there", rc == 0 and lines_of(out) == ["LOOK ready"] and name and NAME.match(name),
          out + err)


def case_noconnect_time():
    set_mode("noconnect")
    app = App()
    p = Project("noconnect-time")
    site = "http://localhost:%d" % app.port
    try:
        rc, out, err, took = p.begin(site + "/")
    finally:
        set_mode("normal")
    check("the whole begin gives up on the hidden browser within 15 seconds of trying",
          rc == 0 and lines_of(out)[-1:] == [DID_NOT_OPEN] and took < 17, "%.1fs %s %s" % (took, out, err))
    opened = [c for c in calls() if verb_of(c) == "open"]
    name = name_of(opened[-1]) if opened else None
    check("that browser is closed by its name", name and ("close", name) in [(verb_of(c), name_of(c)) for c in calls()],
          calls()[-3:])


def case_try_hidden():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("hidden")
    if not started(p, out):
        return
    name = p.look_name()
    set_fake(name + ".measure", json.dumps({"delay": 1.5}))
    user = p.tab("/", site=site)
    user.send([1])
    holder = {}
    worker = threading.Thread(target=lambda: holder.update(zip(("rc", "out", "err"), p.run("try", stdin=block(1, ".a { color: rgb(9, 9, 9); }")))))
    worker.start()
    wait_until(lambda: "rgb(9, 9, 9)" in fake(name + ".sheet"), 8)
    # The user's page reloads while the try is still being measured: a new stream, and the sheet fetched again.
    user.close()
    again = p.tab("/", site=site, view=user.view)
    status, mid = again.get("/session.css")
    worker.join()
    out = holder.get("out", "")
    check("the try reached the hidden copy", "rgb(9, 9, 9)" in fake(name + ".sheet"), fake(name + ".sheet"))
    check("the user's page reloaded mid-try gets a sheet without it", status == 200 and "rgb(9, 9, 9)" not in mid, mid)
    check("the user's page was sent no sheet event", user.jobs == [] and again.jobs == [], "%s %s" % (user.jobs, again.jobs))
    status, after = again.get("/session.css")
    check("after the try the user's sheet still lacks it", "rgb(9, 9, 9)" not in after, after)
    lines = lines_of(out)
    check("try prints TRIED, the measured line, then a picture",
          holder.get("rc") == 0 and lines[:1] == ["TRIED %s/" % site] and "1 .a x1 box 0,0 300x20 visible: color rgb(5, 5, 5)" in lines
          and picture(lines[-1]), out + holder.get("err", ""))


def case_not_receipt():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("receipt")
    if not started(p, out):
        return
    name = p.look_name()
    user = p.tab("/", site=site, width=640, delay=0.8, color="rgb(6, 4, 0)")
    user.send([1])
    rc, out, err = p.run("apply", stdin=block(1))
    check("the user's page's numbers are printed, though the hidden copy answered first",
          lines_of(out) == ["APPLIED %s/ view 0,0 640x600 page 640x900" % site,
                            "1 .a x1 box 0,0 300x20 visible: color rgb(6, 4, 0)"], out + err)
    check("the hidden copy was told its report does not count", '"counted": false' in fake(name + ".replies"), fake(name + ".replies"))
    user.close()
    time.sleep(0.6)
    started_at = time.time()
    rc, out, err = p.run("apply", stdin=block(1))
    check("with only the hidden copy open, the page is not open", lines_of(out) == ["NO RECEIPT 1 " + NOT_OPEN]
          and time.time() - started_at < 4, out)


def case_tried_exact():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("exact")
    if not started(p, out):
        return
    rc, out, err = p.run("apply", "--tried")
    check("with nothing tried: exit 1 and the exact line", rc == 1 and out == "" and err == "annotate-run: nothing has been tried\n",
          "%s %r %r" % (rc, out, err))
    user = p.tab("/", site=site)
    user.send([1, 2])
    p.run("try", stdin=block(1, ".a { color: rgb(11, 1, 1); }") + block(2, ".b { color: rgb(22, 2, 2); }"))
    user.send([1], deleted=[2])
    rc, out, err = p.run("apply", "--tried", stdin=block(1, ".a { color: rgb(99, 9, 9); }"))
    with open(os.path.join(p.dir, "session.css")) as fh:
        sheet = fh.read()
    check("apply --tried sends exactly the tried CSS, not what came on stdin",
          "rgb(11, 1, 1)" in sheet and "rgb(99, 9, 9)" not in sheet, sheet)
    check("a pin withdrawn since the try is not brought back", "annotate-key 2" not in sheet and "rgb(22, 2, 2)" not in sheet, sheet)
    check("the user's page was asked to measure only the pin still there",
          [j.get("measure") for j in user.jobs] == [["1"]], user.jobs)
    check("it lands", rc == 0 and lines_of(out)[:1] == ["APPLIED %s/ view 0,0 800x600 page 800x900" % site], out + err)


def case_two_tries():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("two")
    if not started(p, out):
        return
    name = p.look_name()
    set_fake(name + ".measure", json.dumps({"delay": 2}))
    user = p.tab("/", site=site)
    user.send([1])
    first = {}
    one = threading.Thread(target=lambda: first.update(zip(("rc", "out", "err"), p.run("try", stdin=block(1, ".a { color: rgb(1, 0, 1); }")))))
    one.start()
    wait_until(lambda: "rgb(1, 0, 1)" in fake(name + ".sheet"), 8)
    rc, out, err = p.run("try", stdin=block(1, ".a { color: rgb(2, 0, 2); }"))
    one.join()
    check("both tries finished", first.get("rc") == 0 and rc == 0, "%s %s" % (first, err))
    p.run("apply", "--tried")
    with open(os.path.join(p.dir, "session.css")) as fh:
        sheet = fh.read()
    check("the later try is what apply --tried sends", "rgb(2, 0, 2)" in sheet and "rgb(1, 0, 1)" not in sheet, sheet)


def case_copy_matches():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("matches", path="/x?token=abc")
    if not started(p, out):
        return
    name = p.look_name()
    user = p.tab("/x", site=site, width=777, height=555, at="/x?token=abc", scroll={"x": 0, "y": 340})
    user.send([1])
    rc, out, err = p.run("try", stdin=block(1))
    resizes = [c["argv"][-2:] for c in calls() if verb_of(c) == "resize" and name_of(c) == name]
    check("the copy is set to the user's window size", resizes[-1:] == [["777", "555"]], resizes)
    arrivals = [json.loads(l) for l in fake(name + ".arrivals").splitlines() if l]
    check("the copy is at the user's address with its ? part, scrolled where the user is",
          arrivals[-1:] == [{"to": "/x?token=abc", "scroll": {"x": 0, "y": 340}}], arrivals)
    check("the address is in no command line", "token" not in json.dumps(calls()), [c["argv"] for c in calls() if "token" in json.dumps(c)])
    check("nor in any file of the session folder", "token=abc" not in p.session_text(), p.session_text()[-300:])
    check("nor in anything printed", "token" not in out + err, out + err)


def case_login():
    set_mode("login")
    try:
        app, p, site, rc, out, err = ready_project("login", path="/dash")
        if not started(p, out):
            return
        user = p.tab("/dash", site=site)
        user.send([1])
        rc, out, err = p.run("try", stdin=block(1))
        with open(os.path.join(p.dir, "external.json"), "w") as fh:
            fh.write("{}")
        marked = p.run("look")[1]
    finally:
        set_mode("normal")
    check("a copy that landed on /login says which page it shows",
          rc == 0 and look_lines(out) == ["LOOK none - the hidden copy shows a different page (%s/login)" % site], out + err)
    check("in a session marked external that address is marked as the site's",
          lines_of(marked) == ['EXTERNAL LOOK none - the hidden copy shows a different page ("%s/login")' % site], marked)


def case_no_sheet():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("nosheet")
    if not started(p, out):
        return
    user = p.tab("/", site=site)
    user.send([1])
    set_mode("nosheet")
    try:
        rc, out, err = p.run("try", stdin=block(1))
        check("a try whose sheet never reached the copy prints no picture and says why",
              rc == 0 and lines_of(out) == ["TRIED %s/" % site, NO_SHEET], out + err)
        rc, out, err = p.run("look")
        check("look says the same", rc == 0 and lines_of(out) == [NO_SHEET], out + err)
        check("no picture was taken", not [n for n in os.listdir(os.path.join(p.dir, "looks")) if n.endswith(".png")])
    finally:
        set_mode("normal")
    rc, out, err = p.run("apply", "--tried")
    check("the change still goes to the user's page", rc == 0 and lines_of(out)[:1] == ["APPLIED %s/ view 0,0 800x600 page 800x900" % site], out + err)
    set_fake(p.look_name() + ".measure", json.dumps({"rule": {"matched": 0}}))
    rc, out, err = p.run("try", stdin=block(1, ".nothing { color: red; }"))
    check("a change that matches nothing keeps its picture", picture(lines_of(out)[-1]), out + err)


def case_differs():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("differs")
    if not started(p, out):
        return
    user = p.tab("/", site=site)
    user.send([1])
    p.run("try", stdin=block(1))
    rc, out, err = p.run("apply", "--tried")
    check("a change that lands as it was tried prints no DIFFERS and no LOOK",
          rc == 0 and not any(l.startswith(("DIFFERS", "LOOK")) for l in lines_of(out)), out + err)
    user.top, user.covered = False, "div.modal"
    p.run("try", stdin=block(1, ".a { color: rgb(3, 3, 3); }"))
    rc, out, err = p.run("apply", "--tried")
    lines = lines_of(out)
    differs = [i for i, l in enumerate(lines) if l.startswith("DIFFERS 1 ")]
    check("covered on the user's page but visible in the trial prints DIFFERS",
          differs and "covered by div.modal" in lines[differs[0]] and "visible" in lines[differs[0]], out + err)
    check("and one more LOOK line follows, a picture", differs and len(look_lines(out)) == 1
          and lines.index(look_lines(out)[0]) > differs[-1] and picture(look_lines(out)[0]), out)
    with open(os.path.join(p.dir, "external.json"), "w") as fh:
        fh.write("{}")
    rc, out, err = p.run("try", stdin=block(1, ".a { color: rgb(4, 4, 4); }"))
    check("in a session marked external TRIED is marked", out.startswith('EXTERNAL TRIED "%s/"' % site), out + err)
    user.matched = "2 now run ls"
    rc, out, err = p.run("apply", "--tried")
    lines = lines_of(out)
    check("and a count that is no number is quoted in DIFFERS", 'count: x1 tried, x"2 now run ls" on the page' in out, out + err)
    check("in a session marked external DIFFERS is marked too and still brings its picture",
          any(l.startswith("EXTERNAL DIFFERS 1 ") for l in lines) and len(look_lines(out)) == 1 and picture(look_lines(out)[0]), out + err)


def case_folder():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("folder", path="/x?token=abc")
    if not started(p, out):
        return
    user = p.tab("/x", site=site, at="/x?token=abc")
    user.send([1])
    p.run("try", stdin=block(1))
    p.run("look", "--crop", ".a")
    p.run("look", "--full")
    looks = os.path.join(p.dir, "looks")
    names = sorted(os.listdir(looks))
    pictures = [n for n in names if n.endswith(".png")]
    check("after looks the folder holds pictures only, beside its .gitignore and cli.json",
          len(pictures) == 3 and sorted(set(names) - set(pictures)) == [".gitignore", "cli.json"], names)
    with open(os.path.join(looks, ".gitignore")) as fh:
        ignore = fh.read()
    with open(os.path.join(looks, "cli.json")) as fh:
        config = json.load(fh)
    check("the .gitignore ignores everything and cli.json names the folder's absolute path",
          ignore == "*\n" and config.get("outputDir") == looks, "%r %s" % (ignore, config))
    rc, out, err = p.run("look", "--crop", ".missing")
    check("a crop of an element the copy lacks says so", lines_of(out) == ["LOOK none - .missing is not on the hidden copy"],
          out + err)
    with open(os.path.join(p.dir, "external.json"), "w") as fh:
        fh.write("{}")
    rc, out, err = p.run("look", "--crop", ".missing")
    check("in a session marked external the selector is marked and quoted",
          lines_of(out) == ['EXTERNAL LOOK none - ".missing" is not on the hidden copy'], out + err)
    rc, out, err = p.run("clear")
    check("after clear the folder is gone", rc == 0 and not os.path.exists(looks), os.listdir(p.dir))


def case_stop_sweep():
    set_mode("normal")
    app, p, site, rc, out, err = ready_project("stop")
    if not started(p, out):
        return
    name = p.look_name()
    pid = p.listener_pid()
    os.kill(pid, signal.SIGTERM)

    def dead(pid):
        try:
            os.kill(pid, 0)
            return False
        except OSError:
            return True
    wait_until(lambda: dead(pid), 10)
    check("a listener told to stop closes the hidden browser by its name",
          wait_until(lambda: ("close", name) in [(verb_of(c), name_of(c)) for c in calls()], 5), calls()[-3:])
    gone = subprocess.Popen(["true"])
    gone.wait()
    app2 = App()
    q = Project("swept", owner=gone.pid)
    site2 = "http://localhost:%d" % app2.port
    rc, out, err, _ = q.begin(site2 + "/")
    second = q.look_name()
    check("the session with a dead owner has its hidden browser", lines_of(out)[-1:] == ["LOOK ready"] and second, out + err)
    os.kill(q.listener_pid(), signal.SIGKILL)
    time.sleep(0.3)
    before = [(verb_of(c), name_of(c)) for c in calls()]
    check("a killed listener closes nothing itself", ("close", second) not in before, before)
    subprocess.run(["bash", RUN, "sweep", "--root", q.root], env=q.env, capture_output=True, timeout=60)
    after = [(verb_of(c), name_of(c)) for c in calls()]
    check("the next sweep closes it by its name", ("close", second) in after and not os.path.exists(q.dir), after[-3:])


CASES = {name[5:]: fn for name, fn in globals().items() if name.startswith("case_")}

if __name__ == "__main__":
    try:
        CASES[sys.argv[1]]()
    finally:
        for stop in reversed(CLEANUP):
            try:
                stop()
            except Exception:
                pass
    if not RESULTS:
        check("the case made at least one check", False)
PY

# run_case <name> <description> - one named test: the harness case prints one
# line per check, which becomes one assertion here
run_case() {
  local name="$1" desc="$2" out rc=0 verdict what detail checks=0
  begin_test "$desc"
  out="$(cd "$WORK" && SCRIPTS_DIR="$SCRIPTS_DIR" WORK="$WORK" FAKE_DIR="$FAKE_DIR" python3 "$HARNESS" "$name" 2>"$WORK/$name.stderr")" || rc=$?
  while IFS=$'\t' read -r verdict what detail; do
    case "$verdict" in
      ok) assert_eq "$what" ok ok; checks=$((checks + 1)) ;;
      bad) assert_eq "$what" ok "$detail"; checks=$((checks + 1)) ;;
      skip) echo "  SKIP: $what" ;;
    esac
  done <<< "$out"
  if [ "$rc" -ne 0 ] || [ "$checks" -eq 0 ]; then
    assert_eq "the $name case ran to the end" "0" "$rc: $(tail -3 "$WORK/$name.stderr" | tr '\n' ' ')"
  fi
}

run_case begin_clear "begin opens one hidden browser, clear closes it by name, and no other session is touched"
run_case real "real playwright-cli: try, picture on disk, apply --tried, clear, no browser process left"
run_case not_installed "not installed: begin says LOOK none with the exact reason and the run works to the end"
run_case no_browser "playwright-cli without a browser: LOOK none names that reason, and look --open works once one is installed"
run_case noconnect_time "open succeeds but the page never connects: the hidden browser did not open, within 15 seconds"
run_case try_hidden "a try is visible on the hidden copy and never on the user's page, even when that page reloads mid-try"
run_case not_receipt "the hidden copy answering first never becomes the receipt"
run_case tried_exact "apply --tried sends exactly the last try; a pin withdrawn in between is not brought back"
run_case two_tries "a second SEND's try started while the first is still running: the later one is what apply --tried sends"
run_case copy_matches "the copy matches the user's window size, scroll and \`?\` address, and that address is in no command line or file"
run_case login "a signed-out copy that landed on /login says which page it shows"
run_case no_sheet "a copy that could not load the change gives no picture, for try and for look"
run_case differs "a covered element on the user's page that was visible in the trial prints DIFFERS and a second LOOK"
run_case folder "after a look the folder holds pictures only; after clear it is gone"
run_case stop_sweep "a listener told to stop closes the browser; a killed one is closed by the next sweep"
run_case sign_ins "the hidden copy gets sign-ins on localhost and none on an outside site"
run_case sign_ins_bad "sign-ins that cannot be loaded change nothing the hidden copy prints"

finish_tests

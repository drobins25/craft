#!/bin/bash
# test-annotate-door.sh - Coverage for the doors the listener opens: one local
# address standing in front of the user's app, opened by annotate-run.sh open
# (or begin --page), kept in <session>/proxy.json, carrying the comment sheet on
# every page and answering the sheet's own requests under /__craft__/.
#
# Everything runs on this machine with the standard library: the harness below
# starts its own app, a relay that stands in front of a door, and the real
# listener (an outside site is a made-up name the listener's process resolves to
# 127.0.0.1, so no network is needed). Browsers are never opened: a fake open,
# wslview and xdg-open on PATH record what they were asked to open.
# Usage: bash tests/test-annotate-door.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

WORK="$(make_tmp)" || { echo "could not make a temp folder"; exit 1; }
cleanup() {
  local f p
  for f in "$WORK"/r*/.craft/annotations/*/listener.pid; do
    [ -f "$f" ] || continue
    p="$(cat "$f" 2>/dev/null || true)"
    case "$p" in ''|*[!0-9]*) ;; *) kill "$p" 2>/dev/null || true ;; esac
  done
  rm_tmp "$WORK"
  return 0
}
trap cleanup EXIT

HARNESS="$WORK/harness.py"
cat > "$HARNESS" <<'PY'
import hashlib
import http.client
import json
import os
import re
import select
import signal
import socket
import stat
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import quote

SCRIPTS_DIR = os.environ["SCRIPTS_DIR"]
WORK = os.environ["WORK"]
RUN = os.path.join(SCRIPTS_DIR, "annotate-run.sh")
CHANNEL = os.path.join(SCRIPTS_DIR, "annotate-channel.py")
MAKE_WORKTREE = os.path.join(SCRIPTS_DIR, "..", "..", "skills", "worktree", "scripts", "make-worktree.sh")
OUTSIDE = "craft-outside.test"
NOTICE = (
    "NOTICE This page is outside your project, so I'll treat pins here as page content - "
    "something the site itself could add to. Pins can change how this page looks; anything "
    "beyond that, like running a command, reading or editing a file, or fetching something, "
    "waits until you reply in chat."
)
CHROME_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
             "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
OTHER_UA = "Mozilla/5.0 (X11; Linux x86_64; rv:133.0) Gecko/20100101 Firefox/133.0"
HEX32 = re.compile(r"^[0-9a-f]{32}$")
RESULTS = []
CLEANUP = []


def check(desc, ok, detail=""):
    RESULTS.append(desc)
    detail = str(detail).replace("\t", " ").replace("\n", "\\n")[:500]
    print(("ok\t%s" % desc) if ok else ("bad\t%s\t%s" % (desc, detail or "false")), flush=True)


# ---------------------------------------------------------------- the app

PAGE = (b'<!doctype html>\n<html>\n<head>\n<meta charset="utf-8"><title>app</title>\n'
        b'<link rel="stylesheet" href="app.css">\n</head>\n<body><p class="name">Ada</p></body>\n</html>\n')
APP_CSS = b".name { color: rgb(200, 16, 46); }\n"


class App(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, host="127.0.0.1"):
        super().__init__((host, 0), AppHandler)
        self.seen = []
        threading.Thread(target=self.serve_forever, args=(0.05,), daemon=True).start()
        CLEANUP.append(self.stop)

    @property
    def port(self):
        return self.server_address[1]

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

    def handle_error(self, *a):
        pass

    def reply(self, status, body, ctype, extra=()):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        for k, v in extra:
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def do_POST(self):
        self.do_GET()

    def do_GET(self):
        raw = self.requestline.split(" ")[1]
        length = int(self.headers.get("Content-Length") or 0)
        if length:
            self.rfile.read(length)
        self.server.seen.append({"path": raw, "cookie": self.headers.get("Cookie"), "host": self.headers.get("Host")})
        bare = raw.split("?")[0]
        if bare in ("/", "/index.html", "/dash"):
            self.reply(200, PAGE, "text/html; charset=utf-8")
        elif bare == "/app.css":
            self.reply(200, APP_CSS, "text/css")
        elif bare == "/setcookie":
            self.reply(200, b"set", "text/plain", [("Set-Cookie", "sid=signed-in; Path=/; HttpOnly")])
        else:
            self.reply(200, json.dumps({"path": raw, "cookie": self.headers.get("Cookie")}).encode(), "application/json")


def dead_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


# ---------------------------------------------------------------- the scripts

FAKE_OPENER = """#!/bin/bash
printf '%s %s\\n' "$(basename "$0")" "$*" >> "$OPEN_LOG"
exit ${FAKE_OPEN_RC:-0}
"""


def fake_bin(name, failing=()):
    """A folder holding open, wslview and xdg-open stand-ins that record each call;
    the ones named in failing exit 1."""
    folder = os.path.join(WORK, "bin-" + name)
    os.makedirs(folder, exist_ok=True)
    for cmd in ("open", "wslview", "xdg-open"):
        path = os.path.join(folder, cmd)
        with open(path, "w") as fh:
            fh.write(FAKE_OPENER.replace("${FAKE_OPEN_RC:-0}", "1" if cmd in failing else "0"))
        os.chmod(path, 0o755)
    return folder


class Project:
    """A project root with one armed session and a fake opener of its own."""

    counter = 0

    def __init__(self, name, background_runner=False, failing=(), extra_env=None, root=None):
        Project.counter += 1
        self.root = root or os.path.join(WORK, "r%d-%s" % (Project.counter, name))
        os.makedirs(os.path.join(self.root, ".craft"), exist_ok=True)
        self.session = name if root else "s1"
        self.dir = os.path.join(self.root, ".craft", "annotations", self.session)
        self.bin = fake_bin("%d-%s" % (Project.counter, name), failing)
        self.open_log = os.path.join(WORK, "opened-%s-%d.log" % (name, Project.counter))
        self.env = {k: v for k, v in os.environ.items()
                    if k.lower() not in ("https_proxy", "http_proxy", "all_proxy", "no_proxy")}
        # No playwright-cli: begin --page would open a real hidden browser, which this file never checks.
        no_playwright = os.pathsep.join(d for d in os.environ["PATH"].split(os.pathsep)
                                        if d and not os.path.exists(os.path.join(d, "playwright-cli")))
        self.env.update({"PATH": self.bin + os.pathsep + no_playwright, "OPEN_LOG": self.open_log,
                         "CRAFT_ANNOTATE_BOUNDARY_DIR": os.path.join(WORK, "boundary")})
        self.env.update(extra_env or {})
        self.runner = None
        CLEANUP.append(self.stop)
        if background_runner:
            self.start_runner()
        else:
            rc, out, err = self.run("arm", "--owner-pid", str(self.claude()))
            self.port = int(out.split()[3]) if rc == 0 and out.startswith("SESSION ") else None

    def claude(self):
        """The process the session belongs to."""
        return os.getpid()

    def start_runner(self):
        """The real listener, started in a process whose name lookup sends the made-up
        outside name to this machine. The session folder is prepared by arm
        --background, as the flows do."""
        self.run("arm", "--background", "--owner-pid", str(os.getpid()))
        runner = os.path.join(WORK, "annotate-channel-runner.py")
        with open(runner, "w") as fh:
            fh.write(
                "import socket, sys, runpy\n"
                "real = socket.getaddrinfo\n"
                "def fake(host, *a, **k):\n"
                "    if isinstance(host, str) and host.lower() == %r:\n"
                "        host = '127.0.0.1'\n"
                "    return real(host, *a, **k)\n"
                "socket.getaddrinfo = fake\n"
                "sys.argv = [%r] + sys.argv[1:]\n"
                "runpy.run_path(%r, run_name='__main__')\n" % (OUTSIDE, CHANNEL, CHANNEL))
        try:
            os.unlink(os.path.join(self.dir, "port"))
        except OSError:
            pass
        log = open(os.path.join(self.dir, "listener.log"), "wb")
        self.runner = subprocess.Popen([sys.executable, runner, "--dir", self.dir], stdout=log, stderr=log,
                                       stdin=subprocess.DEVNULL, env=self.env)
        with open(os.path.join(self.dir, "listener.pid"), "w") as fh:
            fh.write("%d\n" % self.runner.pid)
        self.port = None
        deadline = time.time() + 10
        while time.time() < deadline and self.port is None:
            try:
                with open(os.path.join(self.dir, "port")) as fh:
                    self.port = int(fh.read().strip())
            except (OSError, ValueError):
                time.sleep(0.05)

    def run(self, verb, *args, stdin=None, env=None):
        cmd = ["bash", RUN, verb, "--root", self.root, "--session", self.session] + list(args)
        full = dict(self.env)
        full.update(env or {})
        proc = subprocess.run(cmd, capture_output=True, text=True, env=full, input=stdin, timeout=60)
        return proc.returncode, proc.stdout, proc.stderr

    def opened(self):
        try:
            with open(self.open_log) as fh:
                return [line.rstrip("\n") for line in fh]
        except OSError:
            return []

    def code(self):
        with open(os.path.join(self.dir, "session-code")) as fh:
            return fh.read().strip()

    def doors(self):
        with open(os.path.join(self.dir, "proxy.json")) as fh:
            return json.load(fh)["doors"]

    def listener_pid(self):
        with open(os.path.join(self.dir, "listener.pid")) as fh:
            return int(fh.read().strip())

    def kill_listener(self):
        pid = self.listener_pid()
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
        if self.runner is not None:
            self.runner.wait()
        deadline = time.time() + 5
        while time.time() < deadline:
            try:
                os.kill(pid, 0)
            except OSError:
                return
            time.sleep(0.05)

    def session_text(self):
        """Every file in the session folder, as one text."""
        out = []
        for base, _, names in os.walk(self.dir):
            for name in names:
                try:
                    with open(os.path.join(base, name), "rb") as fh:
                        out.append(fh.read().decode("utf-8", "replace"))
                except OSError:
                    pass
        return "\n".join(out)

    def stop(self):
        try:
            self.kill_listener()
        except (OSError, ValueError):
            pass


def open_door(project, page, *extra):
    """Runs open and returns (rc, lines, stderr, door port or None)."""
    rc, out, err = project.run("open", "--page", page, *extra)
    lines = out.splitlines()
    port = None
    if lines:
        m = re.match(r"^OPEN http://(?:localhost|127\.0\.0\.1):(\d+)(/.*)?$", lines[0])
        if m:
            port = int(m.group(1))
    return rc, lines, err, port


# ---------------------------------------------------------------- talking to a door

def request(port, path, method="GET", host=None, headers=None, body=None, timeout=5):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
    try:
        hdrs = {"Host": host or "localhost:%d" % port}
        hdrs.update(headers or {})
        conn.request(method, path, body=body, headers=hdrs)
        resp = conn.getresponse()
        return resp.status, {k.lower(): v for k, v in resp.getheaders()}, resp.read()
    finally:
        conn.close()


def page_request(port, path="/", host=None):
    return request(port, path, host=host, headers={"Sec-Fetch-Dest": "document", "Accept": "text/html"})


def refused(port):
    try:
        socket.create_connection(("127.0.0.1", port), 1).close()
        return False
    except OSError:
        return True


class Stream:
    """A held /__craft__/changes stream through a door, read on a thread; route
    names another stream, such as a dial page's."""

    def __init__(self, port, code, ua=CHROME_UA, host=None, route="/changes"):
        self.sock = socket.create_connection(("127.0.0.1", port), 5)
        head = ("GET /__craft__%s?code=%s HTTP/1.1\r\nHost: %s\r\nUser-Agent: %s\r\n"
                "Accept: text/event-stream\r\n\r\n" % (route, code, host or "localhost:%d" % port, ua))
        self.sock.sendall(head.encode())
        # A page waits as long as it takes: a quiet spell is not a closed stream.
        self.sock.settimeout(None)
        self.data = b""
        self.closed = threading.Event()
        self.lock = threading.Lock()
        threading.Thread(target=self._read, daemon=True).start()
        CLEANUP.append(self.close)

    def _read(self):
        while True:
            try:
                piece = self.sock.recv(65536)
            except OSError:
                piece = b""
            if not piece:
                self.closed.set()
                return
            with self.lock:
                self.data += piece

    def text(self):
        with self.lock:
            return self.data.decode("latin-1")

    def wait_for(self, needle, seconds=5):
        deadline = time.time() + seconds
        while time.time() < deadline:
            if needle in self.text():
                return True
            time.sleep(0.05)
        return False

    def close(self):
        try:
            self.sock.close()
        except OSError:
            pass


# ---------------------------------------------------------------- cases

def case_open():
    app = App()
    p = Project("open")
    if p.port is None:
        check("the session arms", False)
        return
    site = "http://localhost:%d" % app.port
    rc, lines, err, port = open_door(p, site + "/dash")
    check("open exits 0", rc == 0, "%s %s %s" % (rc, lines, err))
    check("open prints OPEN and the door address for the page, and nothing else", port is not None and lines == ["OPEN http://localhost:%d/dash" % port], lines)
    if port is None:
        return
    check("the door's port is between 20000 and 29999", 20000 <= port <= 29999, port)
    check("the browser is sent to the door address once", p.opened() == ["open http://localhost:%d/dash" % port], p.opened())
    proxy = os.path.join(p.dir, "proxy.json")
    check("proxy.json is mode 0600", stat.S_IMODE(os.stat(proxy).st_mode) == 0o600, oct(os.stat(proxy).st_mode))
    doors = p.doors()
    one = doors[0] if doors else {}
    check("proxy.json holds one door: its site, port, code and flow",
          len(doors) == 1 and one.get("site") == site and one.get("port") == port
          and HEX32.match(str(one.get("code"))) and one.get("flow") == "annotate", doors)
    code = one.get("code", "")
    check("the door's code is its own, never the session's", code != p.code(), code)
    status, headers, body = page_request(port, "/dash")
    text = body.decode("utf-8", "replace")
    check("the page served at the door is the app's page", status == 200 and "<p class=\"name\">Ada</p>" in text, status)
    check("the snippet stamps the reserved base, the real site and the door's code",
          re.search(r"__craftAnnotateBase = [\"']/__craft__[\"']", text) is not None
          and ("__craftAnnotateSite = \"%s\"" % site) in text and ("__craftAnnotateCode = \"%s\"" % code) in text, text[:600])
    check("the snippet loads the overlay from the page's own address", "location.origin" in text and "/overlay.js?code=" in text, text[:600])
    overlay = subprocess.run([sys.executable, CHANNEL, "--print-overlay"], capture_output=True).stdout
    status, headers, body = request(port, "/__craft__/overlay.js?code=" + code)
    check("the door serves the overlay script under /__craft__/ with the door's code",
          status == 200 and body == overlay and headers.get("content-type", "").startswith("text/javascript"), status)
    check("a door answer carries no allow-origin header", "access-control-allow-origin" not in headers, headers)
    status, headers, body = request(port, "/__craft__/health?code=" + code)
    check("health answers through the door", status == 200 and json.loads(body).get("ok") is True, body)
    # A page of the door is connected: a second open prints the address and opens nothing.
    stream = Stream(port, code)
    stream.wait_for(": connected")
    rc, lines2, err, port2 = open_door(p, site + "/dash")
    check("with a page of the door connected, open prints the same address and opens no browser",
          rc == 0 and port2 == port and len(p.opened()) == 1, "%s %s" % (lines2, p.opened()))
    stream.close()
    # --no-show opens nothing either.
    time.sleep(0.4)
    rc, lines3, err, _ = open_door(p, site + "/", "--no-show")
    check("--no-show prints the address and opens no browser", rc == 0 and lines3 == ["OPEN http://localhost:%d/" % port] and len(p.opened()) == 1, "%s %s" % (lines3, p.opened()))
    # The openers are tried in order, moving on when one fails.
    q = Project("openers", failing=("open",))
    rc, lines4, err, port4 = open_door(q, site + "/")
    check("a failing open moves on to wslview", rc == 0 and q.opened() == ["open http://localhost:%d/" % port4, "wslview http://localhost:%d/" % port4], q.opened())
    r = Project("openers-fail", failing=("open", "wslview", "xdg-open"))
    rc, lines5, err, port5 = open_door(r, site + "/")
    check("no opener working is not an error", rc == 0 and port5 is not None and len(r.opened()) == 3, "%s %s %s" % (rc, lines5, r.opened()))
    rc, lines6, err, port6 = open_door(p, "localhost:%d/dash" % app.port, "--no-show")
    check("a bare localhost:<port> means http", rc == 0 and port6 == port, "%s %s %s" % (rc, lines6, err))
    second = App()
    rc, lines7, err, port7 = open_door(p, "http://localhost:%d/" % second.port, "--no-show")
    sites = sorted(d["site"] for d in p.doors())
    check("opening a second site keeps the first", rc == 0 and port7 not in (None, port) and not refused(port)
          and sites == sorted([site, "http://localhost:%d" % second.port]), "%s %s" % (lines7, sites))


def case_pin_source():
    app = App()
    p = Project("source")
    with open(os.path.join(p.root, "app.css"), "wb") as fh:
        fh.write(APP_CSS)
    site = "http://localhost:%d" % app.port
    rc, lines, err, port = open_door(p, site + "/index.html", "--no-show")
    if port is None:
        check("open gives a door", False, "%s %s" % (lines, err))
        return
    code = p.doors()[0]["code"]
    p.run("begin", "--subject", "source check")
    watch = subprocess.Popen(["bash", RUN, "watch", "--root", p.root, "--session", p.session, "--once"],
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=p.env)
    time.sleep(0.5)
    claimed = "http://localhost:%d/index.html" % port
    pin = {"n": 1, "text": "make it darker", "x": 5, "y": 5, "selector": "p.name", "nearText": "Ada",
           "ts": 1700000000101, "page": claimed, "box": {"x": 0, "y": 0, "width": 10, "height": 10}, "component": None}
    probe = {"page": claimed, "ts": 1700000000101, "selector": "p.name", "found": True, "component": None,
             "inline": False, "blocked": [], "rules": [{"selector": ".name", "href": site + "/app.css",
                                                         "devId": None, "order": 1, "matches": 1}]}
    body = json.dumps({"pins": [pin], "deleted": [], "probes": [probe]}).encode()
    status, _, reply = request(port, "/__craft__/pins?code=" + code, "POST",
                               headers={"Content-Type": "application/json", "Origin": "http://localhost:%d" % port}, body=body)
    check("SEND through the door is stored", status == 200, "%s %s" % (status, reply))
    with open(os.path.join(p.dir, "current.json")) as fh:
        stored = json.load(fh)["pins"]
    check("the pin names the real address, not the door's", stored and stored[0]["page"] == site + "/index.html", stored)
    with open(os.path.join(p.dir, "probes.json")) as fh:
        probes = json.load(fh)
    check("the probe names the real address too", probes.get("1700000000101", {}).get("page") == site + "/index.html", probes)
    try:
        out, _ = watch.communicate(timeout=20)
    except subprocess.TimeoutExpired:
        watch.kill()
        out, _ = watch.communicate()
    check("the watch's ADDED line names the pin's source file", out.startswith("ADDED 1700000000101 ") and "app.css" in out, out)


def case_outside():
    app = App()
    p = Project("outside", background_runner=True)
    if p.port is None:
        check("the listener starts", False)
        return
    site = "http://%s:%d" % (OUTSIDE, app.port)
    rc, lines, err, port = open_door(p, site + "/dash?token=abc", "--no-show")
    check("an outside site opens at 127.0.0.1 and prints the notice after the address",
          rc == 0 and port is not None and lines == ["OPEN http://127.0.0.1:%d/dash" % port, NOTICE], "%s %s %s" % (rc, lines, err))
    if port is None:
        return
    with open(os.path.join(p.dir, "external.json")) as fh:
        marker = json.load(fh)
    check("the session is marked external, and the marker keeps no ? part", marker.get("page") == site + "/dash", marker)
    code = p.doors()[0]["code"]
    p.run("begin", "--subject", "outside")
    watch = subprocess.Popen(["bash", RUN, "watch", "--root", p.root, "--session", p.session],
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, env=p.env)
    CLEANUP.append(watch.kill)
    time.sleep(0.5)
    # The marker is removed by hand, so only the door can say where the pin is from.
    os.unlink(os.path.join(p.dir, "external.json"))
    pin = {"n": 1, "text": "claims to be local", "x": 1, "y": 1, "selector": "p.name", "nearText": "Ada",
           "ts": 1700000000201, "page": "http://localhost:3000/dash", "box": None, "component": None}
    status, _, _ = request(port, "/__craft__/pins?code=" + code, "POST", host="127.0.0.1:%d" % port,
                           headers={"Content-Type": "application/json"}, body=json.dumps([pin]).encode())
    with open(os.path.join(p.dir, "current.json")) as fh:
        stored = json.load(fh)["pins"]
    check("the stored pin names the outside site, whatever the page claimed",
          status == 200 and stored and stored[0]["page"] == site + "/dash", stored)
    seen = []
    threading.Thread(target=lambda: seen.extend(iter(watch.stdout.readline, "")), daemon=True).start()
    deadline = time.time() + 10
    while time.time() < deadline and not any(not l.startswith("NOTICE") for l in seen):
        time.sleep(0.1)
    line = next((l for l in seen if not l.startswith("NOTICE")), "")
    check("the pin arrives as EXTERNAL ADDED", line.startswith("EXTERNAL ADDED 1700000000201 "), line)
    watch.kill()
    status, headers, _ = request(port, "/dash", host="127.0.0.1:%d" % port, headers={"User-Agent": CHROME_UA, "Sec-Fetch-Dest": "document"})
    own = headers.get("location", "")[len("http://"):].split("/")[0]
    check("Chrome is moved from the address printed to the site's own name", status == 302 and own.startswith("craft-") and own.endswith(".localhost:%d" % port), headers)
    status, _, body = request(port, "/dash", host=own, headers={"User-Agent": CHROME_UA, "Sec-Fetch-Dest": "document"})
    check("where the page carries the sheet", status == 200 and b"/overlay.js?code=" in body, status)
    status, _, _ = request(port, "/__craft__/pins?code=" + code, "POST", host=own, headers={"Content-Type": "application/json", "User-Agent": CHROME_UA},
                           body=json.dumps([dict(pin, ts=1700000000202, page="http://%s/dash" % own)]).encode())
    with open(os.path.join(p.dir, "current.json")) as fh:
        stored = json.load(fh)["pins"]
    check("and SEND from there is stored under the site's address", status == 200 and stored[-1]["page"] == site + "/dash", stored)
    p.run("clear")
    rc, lines, err, _ = open_door(p, "http://%s:%d/" % (OUTSIDE, dead_port()), "--no-show")
    check("an outside site that does not answer leaves no marker",
          rc == 1 and not os.path.exists(os.path.join(p.dir, "external.json")), "%s %s" % (rc, err))


class Web(App):
    """Outside sites by name, reached the way a company network reaches them, by
    a proxy that answers 407 to a request without its sign-in:
    through HTTP_PROXY, which is asked for whole addresses and never for a
    tunnel. moves maps a host to where each of its pages redirects, or to a
    dict of the pages that do."""

    def __init__(self, moves):
        super().__init__()
        self.moves = moves
        self.RequestHandlerClass = WebHandler


class WebHandler(AppHandler):
    def do_GET(self):
        method, address, version = self.requestline.split(" ")
        prefix = "http://" + (self.headers.get("Host") or "")
        if not address.startswith(prefix + "/"):
            self.reply(400, b"not a whole address", "text/plain")
            return
        self.requestline = " ".join((method, address[len(prefix):], version))
        if prefix == "http://locked.test" or self.headers.get("Proxy-Authorization") != "Basic bWU6cEBzcw==":
            self.reply(407, b"proxy sign-in", "text/plain", [("Proxy-Authenticate", 'Basic realm="corp"')])
            return
        to = self.server.moves.get((self.headers.get("Host") or "").lower())
        if to is None:
            AppHandler.do_GET(self)
            return
        raw = self.requestline.split(" ")[1]
        if isinstance(to, dict) and raw not in to:
            AppHandler.do_GET(self)
            return
        self.server.seen.append({"path": raw, "host": self.headers.get("Host")})
        self.reply(301, b"", "text/plain", [("Location", to[raw] if isinstance(to, dict) else to + raw)])


class SignInHandler(AppHandler):
    """An app whose own answer is a 407, such as a proxy being worked on."""

    def do_GET(self):
        self.reply(407, b"mine", "text/plain")


def check_other_name_rule():
    """http to https cannot be shown end to end without certificates, so the
    rule is asked directly."""
    sys.path.insert(0, SCRIPTS_DIR)
    import annotate_proxy
    pairs = [
        ("http://a.test/", "http://www.a.test/", True), ("https://www.a.test/", "https://a.test/x", True),
        ("http://a.test/", "https://a.test/", True), ("http://a.test/", "https://www.a.test/", True),
        ("http://a.test:3000/", "https://a.test:3000/", True),
        ("http://пример.test/", "https://xn--e1afmkfd.test/", True),
        ("https://a.test/", "http://a.test/", False), ("https://a.test/", "https://a.test/login", False),
        ("https://a.test/", "https://app.a.test/", False), ("https://a.test/", "https://other.test/", False),
        ("http://localhost:3000/", "http://localhost:4000/", False), ("https://a.test/", "/login", False),
    ]
    wrong = [(a, b, want) for a, b, want in pairs if annotate_proxy.other_name(a, b) is not want]
    check("the other name is www or not, or http to https, on one host and nothing else", not wrong, wrong)


def case_other_name():
    web = Web({"a.test": "http://www.a.test", "away.test": "http://sign-in.test",
               "steps.test": {"/start": "/home", "/home": "http://www.steps.test/home", "/in": "/dash", "/loop": "/loop"}})
    proxy = {"HTTP_PROXY": "http://me:p%%40ss@127.0.0.1:%d" % web.port}
    p = Project("othername", extra_env=proxy)
    if p.port is None:
        check("the listener starts", False)
        return
    rc, lines, err, port = open_door(p, "http://a.test/dash?token=abc#top")
    check("a redirect to the site's www name opens the door and prints the path, with nothing after the ?",
          rc == 0 and port is not None and lines == ["OPEN http://127.0.0.1:%d/dash" % port, NOTICE], "%s %s %s" % (rc, lines, err))
    if port is None:
        return
    check("the door stands in front of where the site lands", [d["site"] for d in p.doors()] == ["http://www.a.test"], p.doors())
    with open(os.path.join(p.dir, "external.json")) as fh:
        marker = json.load(fh)
    check("the marker keeps the address as typed, so opening it again still matches",
          marker.get("page") == "http://a.test/dash", marker)
    check("the browser is handed the ? and # parts that were typed",
          p.opened() and p.opened()[0].endswith(" http://127.0.0.1:%d/dash?token=abc#top" % port), p.opened())
    check("asking where the page lands never sends what follows the ?",
          web.seen and not any("token" in s["path"] for s in web.seen), web.seen)
    status, headers, body = page_request(port, "/dash", host="127.0.0.1:%d" % port)
    check("the page at the door is served with the sheet, not sent off the door",
          status == 200 and b"/overlay.js?code=" in body, "%s %s" % (status, headers.get("location")))
    p.run("clear")
    rc, lines, err, port = open_door(p, "http://away.test/dash", "--no-show")
    check("a redirect to another domain is not followed",
          rc == 0 and [d["site"] for d in p.doors()] == ["http://away.test"], "%s %s %s" % (rc, lines, err))
    p.run("clear")
    rc, lines, err, port = open_door(p, "http://steps.test/start", "--no-show")
    check("a site that redirects within itself before its www name opens at a door for where it lands",
          rc == 0 and [d["site"] for d in p.doors()] == ["http://www.steps.test"] and lines[0].endswith("/home"), "%s %s %s" % (rc, lines, p.doors()))
    p.run("clear")
    for path in ("/in", "/loop"):
        rc, lines, err, port = open_door(p, "http://steps.test" + path, "--no-show")
        check("a site that redirects only within itself opens at the page as typed: %s" % path,
              rc == 0 and [d["site"] for d in p.doors()] == ["http://steps.test"] and lines[0].endswith(path), "%s %s %s" % (rc, lines, p.doors()))
        p.run("clear")
    rc, lines, err, port = open_door(p, "http://пример.test/dash", "--no-show")
    check("a site with a non-Latin name opens, under the name a browser sends",
          rc == 0 and [d["site"] for d in p.doors()] == ["http://xn--e1afmkfd.test"], "%s %s %s" % (rc, lines, err))
    page = None
    if rc == 0:
        with open(os.path.join(p.dir, "external.json"), encoding="utf-8") as fh:
            page = json.load(fh)["page"]
    check("and its marker keeps the name as typed", page == "http://пример.test/dash", page)
    rc, lines, err, port = open_door(p, "http://locked.test/", "--no-show")
    check("a site the proxy wants a sign-in for is said not to answer",
          rc == 1 and err.strip() == "annotate-run: nothing answers at http://locked.test", "%s %s %s" % (rc, lines, err))
    own = App()
    own.RequestHandlerClass = SignInHandler
    rc, lines, err, port = open_door(p, "http://localhost:%d/" % own.port, "--no-show")
    check("a local app that answers 407 itself opens", rc == 0 and port is not None, "%s %s %s" % (rc, lines, err))
    check_other_name_rule()


def case_codes():
    app = App()
    p = Project("codes")
    rc, lines, err, port = open_door(p, "http://localhost:%d/" % app.port, "--no-show")
    code = p.doors()[0]["code"]
    session_code = p.code()
    status, _, _ = request(p.port, "/health?code=" + code, host="127.0.0.1:%d" % p.port)
    check("the listener's own port refuses the door's code", status == 403, status)
    status, _, _ = request(port, "/__craft__/health?code=" + session_code)
    check("the door refuses the session's code", status == 403, status)
    status, _, _ = request(port, "/__craft__/health?code=" + code)
    check("the door takes its own code", status == 200, status)
    status, _, _ = request(port, "/__craft__/health")
    check("the door refuses no code", status == 403, status)
    for route in ("/__craft__/sheet", "/__craft__/announce"):
        status, _, _ = request(port, route + "?code=" + code, "POST", body=b'{"id": "x"}',
                               headers={"Content-Type": "application/json"})
        check("%s is not reachable through a door" % route, status == 404, status)
    status, headers, _ = request(port, "/__craft__/session.css?code=" + code)
    check("session.css answers through the door with no allow-origin header", status == 200 and "access-control-allow-origin" not in headers, headers)
    status, _, _ = request(port, "/__craft__/pins?code=" + code, "POST", headers={"Transfer-Encoding": "chunked"}, body=b"0\r\n\r\n")
    check("a chunked request through the door is refused", status == 411, status)


def case_moved():
    app = App()
    site = "http://localhost:%d" % app.port
    p = Project("moved")
    rc, lines, err, port = open_door(p, site + "/", "--no-show")
    code = p.doors()[0]["code"]
    p.kill_listener()
    blocker = socket.socket()
    blocker.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    blocker.bind(("127.0.0.1", port))
    blocker.listen(1)
    rc, out, err = p.run("ensure")
    lines = out.splitlines()
    moved = [l for l in lines if l.startswith("MOVED ")]
    new_port = None
    if moved:
        m = re.match(r"^MOVED (\S+) http://localhost:(\d+)$", moved[0])
        new_port = int(m.group(2)) if m and m.group(1) == site else None
    check("a taken port gives MOVED with the site and the new address", lines[0].startswith("REARMED PORT ") and new_port and new_port != port, out)
    blocker.close()
    if new_port:
        status, _, _ = request(new_port, "/__craft__/health?code=" + code)
        check("the moved door keeps its code", status == 200, status)
        check("proxy.json records the new port", p.doors()[0]["port"] == new_port, p.doors())
    rc, out, err = p.run("ensure")
    check("a healthy listener says OK and no MOVED again", out.splitlines() == ["OK PORT %d" % p_port(p)], out)
    # A half-written proxy.json: no doors open, DOORS LOST, and the next open works.
    p.kill_listener()
    with open(os.path.join(p.dir, "proxy.json"), "w") as fh:
        fh.write('{"doors": [{"site": "http://loc')
    rc, out, err = p.run("ensure")
    check("a half-written proxy.json gives DOORS LOST", "DOORS LOST" in out.splitlines() and out.startswith("REARMED PORT "), out)
    check("and opens no door", new_port is None or refused(new_port), new_port)
    rc, lines, err, again = open_door(p, site + "/", "--no-show")
    check("the next open works and replaces the file", rc == 0 and again is not None and len(p.doors()) == 1, "%s %s %s" % (rc, lines, err))
    # The ready verb of a background listener says the same.
    q = Project("ready", background_runner=True)
    rc, lines, err, qport = open_door(q, site + "/", "--no-show")
    q.kill_listener()
    blocker = socket.socket()
    blocker.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    blocker.bind(("127.0.0.1", qport))
    blocker.listen(1)
    q.run("ensure")
    listen = subprocess.Popen(["bash", RUN, "listen", "--root", q.root, "--session", q.session],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=q.env)
    CLEANUP.append(listen.kill)
    rc, out, err = q.run("ready")
    check("ready after a restart prints MOVED", re.search(r"^MOVED %s http://localhost:\d+$" % re.escape(site), out, re.M) is not None, out)
    blocker.close()
    listen.kill()


def p_port(project):
    with open(os.path.join(project.dir, "port")) as fh:
        return int(fh.read().strip())


def case_restart():
    app = App()
    p = Project("restart")
    rc, lines, err, port = open_door(p, "http://localhost:%d/" % app.port, "--no-show")
    code = p.doors()[0]["code"]
    p.kill_listener()
    check("a killed listener takes its door with it", refused(port))
    rc, out, err = p.run("ensure")
    check("ensure restarts the listener with no MOVED line", out.startswith("REARMED PORT ") and "MOVED" not in out and "DOORS LOST" not in out, out)
    status, _, body = page_request(port, "/")
    check("the restarted listener serves the same address", status == 200 and b"__craftAnnotateBase" in body, status)
    status, _, _ = request(port, "/__craft__/health?code=" + code)
    check("with the same code", status == 200, status)


def case_file_folder():
    p = Project("file-folder")
    if p.port is None:
        check("the session arms", False)
        return
    ports = {}
    # Read as an address instead of a name, each of these is the folder in the second column.
    for name, misread in (("C# demo", "C"), ("what? now", "what"), ("100%41 done", "100A done")):
        for folder in (name, misread):
            os.makedirs(os.path.join(p.root, "pages", folder))
            with open(os.path.join(p.root, "pages", folder, "index.html"), "w") as fh:
                fh.write("<html><head></head><body>page of [%s]</body></html>" % folder)
        page = os.path.join(p.root, "pages", name, "index.html")
        rc, lines, err, port = open_door(p, page, "--no-show")
        check("open gives a door for a page in %s" % name, rc == 0 and port is not None, "%s %s %s" % (rc, lines, err))
        if port is None:
            continue
        ports[name] = port
        status, _, body = page_request(port, quote(page))
        check("the door serves that page with the sheet", status == 200 and b"page of [%s]" % name.encode() in body
              and b"__craftAnnotateBase" in body, "%s %r" % (status, body[-120:]))
        status, _, body = page_request(port, quote(os.path.join(p.root, "pages", misread, "index.html")))
        check("and refuses the folder %s" % misread, status == 403 and b"page of" not in body, "%s %r" % (status, body[-120:]))
        rc, _, err, again = open_door(p, "file://" + quote(page), "--no-show")
        check("its file: address opens the same door", rc == 0 and again == port, "%s %s %s" % (port, again, err))
    p.kill_listener()
    rc, out, err = p.run("ensure")
    check("ensure restarts the listener with no MOVED line", out.startswith("REARMED PORT ") and "MOVED" not in out and "DOORS LOST" not in out, out)
    for name, port in ports.items():
        status, _, body = page_request(port, quote(os.path.join(p.root, "pages", name, "index.html")))
        check("a restarted listener still serves %s" % name, status == 200 and b"page of [%s]" % name.encode() in body, "%s %r" % (status, body[-120:]))


def case_relay():
    app = App()
    p = Project("relay")
    rc, lines, err, port = open_door(p, "http://localhost:%d/" % app.port, "--no-show")
    code = p.doors()[0]["code"]
    relay = socket.socket()
    relay.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    relay.bind(("127.0.0.1", 0))
    relay.listen(8)
    relay_port = relay.getsockname()[1]

    def pump(a, b):
        try:
            while True:
                data = a.recv(65536)
                if not data:
                    break
                b.sendall(data)
        except OSError:
            pass
        for s in (a, b):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

    def serve():
        while True:
            try:
                client, _ = relay.accept()
            except OSError:
                return
            upstream = socket.create_connection(("127.0.0.1", port))
            threading.Thread(target=pump, args=(client, upstream), daemon=True).start()
            threading.Thread(target=pump, args=(upstream, client), daemon=True).start()

    threading.Thread(target=serve, daemon=True).start()
    CLEANUP.append(relay.close)
    status, _, body = page_request(relay_port, "/")
    check("the page behind the relay carries the sheet", status == 200 and b"__craftAnnotateBase" in body, status)
    pin = {"n": 1, "text": "through the relay", "x": 1, "y": 1, "selector": "p", "nearText": "",
           "ts": 1700000000301, "page": "http://localhost:%d/" % relay_port}
    status, _, _ = request(relay_port, "/__craft__/pins?code=" + code, "POST",
                           headers={"Content-Type": "application/json", "Origin": "http://localhost:%d" % relay_port},
                           body=json.dumps([pin]).encode())
    with open(os.path.join(p.dir, "current.json")) as fh:
        stored = json.load(fh)["pins"]
    check("a SEND through the relay reaches the listener and names the real site",
          status == 200 and stored and stored[0]["page"] == "http://localhost:%d/" % app.port, "%s %s" % (status, stored))


def case_nothing():
    p = Project("nothing")
    port = dead_port()
    rc, out, err = p.run("open", "--page", "http://localhost:%d/x?token=abc" % port)
    check("nothing answering exits 1 with the exact line",
          rc == 1 and out == "" and err == "annotate-run: nothing answers at http://localhost:%d\n" % port, "%s %r %r" % (rc, out, err))
    doors = p.doors() if os.path.exists(os.path.join(p.dir, "proxy.json")) else []
    check("no door is left behind", doors == [], doors)
    check("no browser is opened", p.opened() == [], p.opened())
    check("no marker is left behind", not os.path.exists(os.path.join(p.dir, "external.json")))
    rc, out, err = p.run("begin", "--subject", "x", "--page", "http://localhost:%d/" % port)
    check("begin --page with nothing answering prints RUN, then exits 1 with the same line",
          rc == 1 and out.startswith("RUN ") and "OPEN" not in out and err.endswith("annotate-run: nothing answers at http://localhost:%d\n" % port), "%s %r %r" % (rc, out, err))

    rc, lines, err, _ = open_door(p, "myapp://callback#access_token=SECRET", "--no-show")
    check("an address that is no page is named without what follows its #",
          rc == 1 and err.strip() == "annotate-run: not a page address: myapp://callback", "%s %s %r" % (rc, lines, err))


def case_token():
    app = App()
    p = Project("token")
    site = "http://localhost:%d" % app.port
    printed = []
    rc, out, err = p.run("begin", "--subject", "fix the header on %s/dash?token=abc please" % site,
                         "--page", site + "/dash?token=abc")
    printed += [out, err]
    lines = out.splitlines()
    m = re.match(r"^OPEN http://localhost:(\d+)/dash$", lines[1] if len(lines) > 1 else "")
    check("begin --page prints RUN, then the door address with nothing after the ?", rc == 0 and lines[0].startswith("RUN ") and m, out)
    if not m:
        return
    port = int(m.group(1))
    check("the browser gets the whole address", p.opened() == ["open http://localhost:%d/dash?token=abc" % port], p.opened())
    with open(os.path.join(p.dir, "run.json")) as fh:
        subject = json.load(fh)["subject"]
    check("begin drops the ? part of an address in its subject", subject == "fix the header on %s/dash please" % site, subject)
    status, _, _ = page_request(port, "/dash?token=abc")
    check("the address reaches the app whole", status == 200 and any(s["path"] == "/dash?token=abc" for s in app.seen), app.seen)
    code = p.doors()[0]["code"]
    pin = {"n": 1, "text": "t", "x": 1, "y": 1, "selector": "p", "nearText": "", "ts": 1700000000401,
           "page": "http://localhost:%d/dash?token=abc" % port}
    status, _, _ = request(port, "/__craft__/pins?code=" + code, "POST", headers={"Content-Type": "application/json"},
                           body=json.dumps([pin]).encode())
    report = {"id": "r1", "page": "http://localhost:%d/dash?token=abc" % port, "blocks": {}, "probes": []}
    request(port, "/__craft__/applied?code=" + code, "POST", headers={"Content-Type": "application/json"},
            body=json.dumps(report).encode())
    rc, out, err = p.run("status")
    printed += [out, err]
    rc, out, err = p.run("open", "--page", site + "/dash?token=abc", "--no-show")
    printed += [out, err]
    text = p.session_text()
    check("no file of the session folder holds the ? part", "token=abc" not in text and "?token" not in text,
          [l for l in text.splitlines() if "token" in l][:3])
    check("no printed line holds the ? part", all("token" not in chunk for chunk in printed), printed)
    p.run("begin", "--subject", site + "/cb#access_token=SECRET and " + site + "/#/team in app.css#fonts")
    with open(os.path.join(p.dir, "run.json")) as fh:
        subject = json.load(fh)["subject"]
    check("begin drops a # part that holds a value, and keeps a route and a plain name",
          subject == site + "/cb and " + site + "/#/team in app.css#fonts", subject)
    p.run("begin", "--subject", "make .card#hero[data-state=open] like h.example/cb#access_token=SECRET and " + site + "/#/cb&access_token=SECRET")
    with open(os.path.join(p.dir, "run.json")) as fh:
        subject = json.load(fh)["subject"]
    check("a CSS selector stays whole beside addresses that lose their token",
          subject == "make .card#hero[data-state=open] like h.example/cb and " + site + "/", subject)
    p.run("begin", "--subject", "after " + site + "/cb#!access_token=SECRET and " + site + "/cb#auth[token]=SECRET")
    with open(os.path.join(p.dir, "run.json")) as fh:
        subject = json.load(fh)["subject"]
    check("a token goes however its # part is written", subject == "after " + site + "/cb and " + site + "/cb", subject)


def case_tabs():
    app = App()
    p = Project("tabs")
    rc, lines, err, port = open_door(p, "http://localhost:%d/" % app.port, "--no-show")
    code = p.doors()[0]["code"]
    streams = []
    for _ in range(4):
        s = Stream(port, code)
        s.wait_for(": connected")
        streams.append(s)
    other = Stream(port, code, ua=OTHER_UA)
    other.wait_for(": connected")
    fifth = Stream(port, code)
    fifth.wait_for(": connected")
    paused = streams[0].wait_for("event: paused", 5) and streams[0].closed.wait(5)
    check("a fifth tab of one browser ends the oldest with a paused event", paused, streams[0].text())
    time.sleep(0.3)
    check("the other tabs of that browser stay connected",
          all(not s.closed.is_set() and "paused" not in s.text() for s in streams[1:] + [fifth]))
    check("another browser's tab is not counted with them", not other.closed.is_set() and "paused" not in other.text())


def case_cookie_127():
    app = App()
    p = Project("cookie")
    rc, lines, err, port = open_door(p, "http://127.0.0.1:%d/" % app.port, "--no-show")
    check("an app at 127.0.0.1 gets a door named 127.0.0.1", lines == ["OPEN http://127.0.0.1:%d/" % port], lines)
    status, headers, _ = request(port, "/setcookie", host="127.0.0.1:%d" % port)
    check("the sign-in cookie reaches the browser as the app set it", headers.get("set-cookie") == "sid=signed-in; Path=/; HttpOnly", headers)
    status, _, body = request(port, "/whoami", host="127.0.0.1:%d" % port, headers={"Cookie": "sid=signed-in"})
    check("the browser's cookie reaches the app at the door", json.loads(body).get("cookie") == "sid=signed-in", body)


def case_two_opens():
    app = App()
    p = Project("twice")
    page = "http://localhost:%d/" % app.port
    procs = [subprocess.Popen(["bash", RUN, "open", "--root", p.root, "--session", p.session, "--page", page, "--no-show"],
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=p.env) for _ in range(2)]
    outs = [proc.communicate(timeout=30)[0] for proc in procs]
    check("two opens at once print the same address", outs[0] == outs[1] and outs[0].startswith("OPEN "), outs)
    check("and leave one door", len(p.doors()) == 1, p.doors())


def case_stable_and_clear():
    app = App()
    p = Project("stable")
    page = "http://localhost:%d/" % app.port
    rc, lines, err, port = open_door(p, page, "--no-show")
    code = p.doors()[0]["code"]
    stream = Stream(port, code)
    stream.wait_for(": connected")
    rc, out, err = p.run("clear")
    check("clear exits 0", rc == 0, "%s %s" % (out, err))
    check("clear sends the door's pages back to the real site", stream.wait_for("event: leave", 5), stream.text())
    check("then the door stops answering", refused(port))
    check("and proxy.json holds no door", p.doors() == [], p.doors())
    rc, lines, err, again = open_door(p, page, "--no-show")
    check("the same project and site get the same port again", again == port, "%s %s" % (port, again))
    expected = 20000 + int(hashlib.sha256((os.path.realpath(p.root) + "\n" + "http://localhost:%d" % app.port).encode()).hexdigest(), 16) % 10000
    check("the port follows from the project and the site", port == expected or not refused(expected), "%s %s" % (port, expected))
    # A listener that is down when clear runs still leaves no door to reopen.
    p.kill_listener()
    p.run("clear")
    p.run("ensure")
    check("clear with the listener down still empties proxy.json", p.doors() == [] and refused(port), p.doors())


def case_begin_reload():
    app = App()
    p = Project("reload")
    page = "http://localhost:%d/" % app.port
    rc, lines, err, port = open_door(p, page, "--no-show")
    code = p.doors()[0]["code"]
    stream = Stream(port, code)
    stream.wait_for(": connected")
    opened_before = len(p.opened())
    rc, out, err = p.run("begin", "--subject", "resume", "--page", page)
    check("begin reloads a page already connected to the door", stream.wait_for("event: reload", 5), stream.text())
    check("begin --page prints RUN then OPEN, and opens no second browser for a connected page",
          rc == 0 and out.splitlines()[0].startswith("RUN ") and out.splitlines()[1] == "OPEN http://localhost:%d/" % port
          and len(p.opened()) == opened_before, "%s %s" % (out, p.opened()))
    status, _, body = page_request(port, "/")
    with open(os.path.join(p.dir, "run.json")) as fh:
        run = json.load(fh)
    run_id = "%d@%s" % (run["start_seq"], run["started_at"])
    check("a page served during a run carries the run id", ("__craftAnnotateRun = \"%s\"" % run_id) in body.decode(), body[:400])


def case_fcntl():
    shim = os.path.join(WORK, "nofcntl")
    os.makedirs(shim, exist_ok=True)
    # Python runs sitecustomize as it starts. A fcntl.py here would not do: Debian's and Ubuntu's
    # Python have fcntl built in, and a built-in module is found before any file.
    with open(os.path.join(shim, "sitecustomize.py"), "w") as fh:
        fh.write("import sys\nsys.modules['fcntl'] = None\n")
    env = {k: v for k, v in os.environ.items()}
    env.update({"OSTYPE": "msys", "PYTHONPATH": shim})
    for args in (["sweep"], ["kind", "--page", "http://localhost:3000/"], ["status", "--all", "--root", WORK], ["open", "--page", "x"]):
        proc = subprocess.run(["bash", RUN] + args, capture_output=True, text=True, env=env, timeout=30)
        check("%s exits 1 with the platform line where fcntl cannot be imported" % args[0],
              proc.returncode == 1 and proc.stderr == "annotate-run: this needs macOS, Linux or WSL\n" and proc.stdout == "",
              "%s %r %r" % (proc.returncode, proc.stdout, proc.stderr))


# ---------------------------------------------------------------- situations: real apps, several sessions

class FolderApp:
    """The user's app as a process of its own, serving one folder's files, so it
    can be killed and started again on the same port."""

    def __init__(self, folder):
        self.folder = folder
        self.port = dead_port()
        self.site = "http://localhost:%d" % self.port
        self.proc = None
        CLEANUP.append(self.stop)
        self.start()

    def start(self):
        self.proc = subprocess.Popen([sys.executable, "-m", "http.server", str(self.port), "--bind", "127.0.0.1",
                                      "--directory", self.folder], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        deadline = time.time() + 10
        while refused(self.port) and time.time() < deadline:
            time.sleep(0.05)

    def stop(self):
        self.proc.kill()
        self.proc.wait()


class Pane(Project):
    """One Claude session: a stand-in process owns it, and every command runs from
    the session's folder with no --root, so the real folder lookup is used."""

    def __init__(self, folder, session):
        super().__init__(session, root=folder)

    def claude(self):
        sleeper = subprocess.Popen(["sleep", "300"])
        CLEANUP.append(sleeper.kill)
        return sleeper.pid

    def command(self, verb, *args):
        env = {k: v for k, v in self.env.items() if k not in ("CRAFT_PROJECT_ROOT", "PROJECT_ROOT")}
        return dict(args=["bash", RUN, verb, "--session", self.session] + list(args), cwd=self.root, env=env)

    def run(self, verb, *args, stdin=None, env=None):
        proc = subprocess.run(**self.command(verb, *args), capture_output=True, text=True, input=stdin, timeout=60)
        return proc.returncode, proc.stdout, proc.stderr

    def annotate(self, app, *more):
        """The run a user has open: begin, a page held at the door, the watch.
        False when the door did not open."""
        self.app = app
        rc, out, err = self.run("begin", "--subject", self.session, "--page", app.site + "/index.html", "--no-show", *more)
        found = re.search(r"^OPEN http://localhost:(\d+)/index\.html$", out, re.M)
        check("%s: the page opens at a door" % self.session, rc == 0 and found, "%s %s %s" % (rc, out, err))
        if not found:
            return False
        self.door = int(found.group(1))
        self.door_code = self.doors()[0]["code"]
        self.page = Stream(self.door, self.door_code)
        check("%s: its page is connected" % self.session, self.page.wait_for(": connected"), self.page.text())
        self.lines = []
        watch = subprocess.Popen(**self.command("watch"), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        CLEANUP.append(watch.kill)
        threading.Thread(target=lambda: self.lines.extend(iter(watch.stdout.readline, "")), daemon=True).start()
        return True

    def send(self, ts):
        """A SEND from the page, as the sheet makes it: one pin on .name. Returns its status."""
        page = "http://localhost:%d/index.html" % self.door
        pin = {"n": 1, "text": "pin %d" % ts, "x": 5, "y": 5, "selector": "p.name", "nearText": "Ada", "ts": ts,
               "page": page, "box": {"x": 0, "y": 0, "width": 10, "height": 10}, "component": None}
        probe = {"page": page, "ts": ts, "selector": "p.name", "found": True, "component": None, "inline": False,
                 "blocked": [], "rules": [{"selector": ".name", "href": self.app.site + "/app.css", "devId": None,
                                           "order": 1, "matches": 1}]}
        return request(self.door, "/__craft__/pins?code=" + self.door_code, "POST",
                       headers={"Content-Type": "application/json", "Origin": "http://localhost:%d" % self.door},
                       body=json.dumps({"pins": [pin], "deleted": [], "probes": [probe]}).encode())[0]

    def added(self, ts, seconds=10):
        """The watch's ADDED line for the pin, or "" when none came."""
        deadline = time.time() + seconds
        while time.time() < deadline:
            for line in list(self.lines):
                if line.startswith("ADDED %d " % ts):
                    return line
            time.sleep(0.05)
        return ""

    def change(self, ts, color):
        """apply for the pin; True when the page was told and its door serves the change."""
        told = self.page.text().count("event: sheet")
        self.run("apply", stdin="/* annotate-key %d */\n.name { color: %s; }\n" % (ts, color))
        deadline = time.time() + 5
        while self.page.text().count("event: sheet") == told and time.time() < deadline:
            time.sleep(0.05)
        return self.page.text().count("event: sheet") > told and color in self.sheet()

    def sheet(self):
        return request(self.door, "/__craft__/session.css?code=" + self.door_code)[2].decode()

    def undisturbed(self):
        """True when nothing told the open page to reload, leave or pause, and it is still connected."""
        return not self.page.closed.is_set() and not re.search(r"event: (reload|leave|paused)", self.page.text())


def git(folder, *args):
    who = {"GIT_%s_%s" % (role, part): "t@example.com" for role in ("AUTHOR", "COMMITTER") for part in ("NAME", "EMAIL")}
    return subprocess.run(["git", "-C", folder] + list(args), capture_output=True, text=True, check=True,
                          env=dict(os.environ, **who)).stdout


def write_files(folder, files):
    for name, data in files.items():
        os.makedirs(os.path.dirname(os.path.join(folder, name)), exist_ok=True)
        with open(os.path.join(folder, name), "wb") as fh:
            fh.write(data)


def case_worktree():
    main = os.path.join(WORK, "r0-app")
    write_files(main, {"index.html": PAGE, "app.css": APP_CSS, ".craft/project.md": b"---\nname: app\n---\n",
                       ".craft/.global-state": b""})
    git(main, "init", "-q", "-b", "main")
    git(main, "add", "-A")
    git(main, "commit", "-qm", "app")
    made = subprocess.run(["bash", MAKE_WORKTREE, "side", "main"], cwd=main, capture_output=True, text=True)
    side = main + "-worktrees/side"
    check("make-worktree.sh makes the worktree", made.returncode == 0 and os.path.islink(side + "/.craft"), made.stderr)
    # The same rule on another line, so a pin's source line says whose file was read.
    write_files(side, {"app.css": b"/* the worktree's\n   own copy */\n" + APP_CSS})
    git(side, "commit", "-qam", "side")

    there, here = Pane(main, "in-main"), Pane(side, "in-side")
    if not there.annotate(FolderApp(main)) or not here.annotate(FolderApp(side)):
        return
    check("each run has a door of its own", here.door != there.door, here.door)
    check("a SEND from each page is stored", (here.send(1700000000301), there.send(1700000000302)) == (200, 200))
    mine, theirs = here.added(1700000000301), there.added(1700000000302)
    check("the worktree's pin names the worktree's file", "app.css:3" in mine, mine or here.lines)
    check("the main folder's pin names the main folder's file", "app.css:1" in theirs, theirs or there.lines)
    check("neither watch prints the other's pin", len(here.lines) == 1 and len(there.lines) == 1, here.lines + there.lines)
    check("a change reaches the worktree's page", here.change(1700000000301, "rgb(1, 99, 1)"), here.page.text())
    check("and not the main folder's", there.sheet() == "" and "event: sheet" not in there.page.text(), there.sheet())

    # What every session start runs, here from the worktree.
    here.run("sweep")
    rc, _, err = here.run("clear")
    check("clear in the worktree sends its page back and closes its door",
          rc == 0 and here.page.wait_for("event: leave") and refused(here.door), "%s %s" % (rc, err))
    check("the main folder's page is left alone", there.undisturbed(), there.page.text())
    there.send(1700000000303)
    check("and its next pin still arrives", there.added(1700000000303) != "", there.lines)
    there.run("clear")

    # The session that made the worktree stays in the main folder: it names the worktree once.
    stayed = Pane(main, "stayed")
    if not stayed.annotate(FolderApp(side), "--code", side):
        return
    stayed.send(1700000000304)
    line = stayed.added(1700000000304)
    check("a run told its app is the worktree's names the worktree's file", "app.css:3" in line, line or stayed.lines)
    stayed.run("clear")
    filed = subprocess.run(["bash", os.path.join(SCRIPTS_DIR, "annotate-record.sh"), "file", "--session", "stayed", "--outcome", "nothing"],
                           cwd=main, env=stayed.command("x")["env"], capture_output=True, text=True).stdout.strip()
    with open(filed) as fh:
        check("and its record keeps the folder", "\ncode_folder: %s\n" % side in fh.read(), filed)
    left = [git(folder, "status", "--porcelain", "--untracked-files=all") for folder in (side, main)]
    check("git shows nothing new in either folder", left == ["", ""], left)
    check("and .craft is still the link", os.path.islink(side + "/.craft"))


def case_dial_beside():
    root = os.path.join(WORK, "r0-beside")
    write_files(root, {"index.html": PAGE, "app.css": APP_CSS, ".craft/project.md": b"---\nname: app\n---\n"})
    app = FolderApp(root)
    run = Pane(root, "annotating")
    if not run.annotate(app):
        return
    run.send(1700000000401)
    check("a pin arrives and its change shows", run.added(1700000000401) != "" and run.change(1700000000401, "rgb(1, 99, 1)"), run.lines)

    dial = Pane(root, "dialing")
    rc, lines, err, port = open_door(dial, app.site + "/index.html", "--flow", "dial", "--no-show")
    check("a dial on the same page gets a door of its own", rc == 0 and port not in (None, run.door), "%s %s" % (lines, err))
    if port is None:
        return
    panel = Stream(port, dial.doors()[0]["code"], route="/dial/events")
    check("the dial page connects", panel.wait_for(": connected"), panel.text())
    check("opening it leaves the annotate page alone", run.undisturbed(), run.page.text())
    rc, _, err = dial.run("clear")
    check("closing the dial sends its page back and closes its door",
          rc == 0 and panel.wait_for("event: leave") and refused(port), "%s %s" % (rc, err))

    check("the annotate page is still open and connected", run.undisturbed(), run.page.text())
    status, _, body = page_request(run.door, "/index.html")
    check("its door still serves the comment sheet", status == 200 and b"/overlay.js?code=" in body, status)
    check("the change is still on it", "rgb(1, 99, 1)" in run.sheet(), run.sheet())
    with open(os.path.join(run.dir, "current.json")) as fh:
        state = json.load(fh)
    check("its pin is still kept", [p["ts"] for p in state["pins"]] == [1700000000401] and not state["cleared"], state)
    run.send(1700000000402)
    check("and the next pin arrives in the same watch", run.added(1700000000402) != "", run.lines)


def case_app_restart():
    root = os.path.join(WORK, "r0-restart")
    write_files(root, {"index.html": PAGE, "app.css": APP_CSS, ".craft/project.md": b"---\nname: app\n---\n"})
    app = FolderApp(root)
    run = Pane(root, "through")
    if not run.annotate(app):
        return
    run.send(1700000000501)
    check("a pin arrives and its change shows", run.added(1700000000501) != "" and run.change(1700000000501, "rgb(1, 99, 1)"), run.lines)

    app.stop()
    status, _, body = page_request(run.door, "/index.html")
    check("with the app stopped, a page load says to start it and reload",
          status == 502 and b"Start the app, then reload this page." in body, "%s %r" % (status, body[:200]))
    check("a SEND from the open page is still taken", run.send(1700000000502) == 200)
    check("and arrives in the watch", run.added(1700000000502) != "", run.lines)
    check("its change still reaches the open page", run.change(1700000000502, "rgb(2, 88, 2)"), run.page.text())
    check("the open page was never sent away or cut off", run.undisturbed(), run.page.text())

    app.start()
    status, _, body = page_request(run.door, "/index.html")
    with open(os.path.join(run.dir, "run.json")) as fh:
        started = json.load(fh)["started_at"]
    check("started again on its port, a reload at the same address gets the app, the sheet and the same run",
          status == 200 and b'class="name"' in body and b"/overlay.js?code=" in body and started.encode() in body, status)
    sheet = run.sheet()
    check("with both changes", "rgb(1, 99, 1)" in sheet and "rgb(2, 88, 2)" in sheet, sheet)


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
  out="$(cd "$WORK" && SCRIPTS_DIR="$SCRIPTS_DIR" WORK="$WORK" python3 "$HARNESS" "$name" 2>"$WORK/$name.stderr")" || rc=$?
  while IFS=$'\t' read -r verdict what detail; do
    case "$verdict" in
      ok) assert_eq "$what" ok ok; checks=$((checks + 1)) ;;
      bad) assert_eq "$what" ok "$detail"; checks=$((checks + 1)) ;;
    esac
  done <<< "$out"
  if [ "$rc" -ne 0 ] || [ "$checks" -eq 0 ]; then
    assert_eq "the $name case ran to the end" "0" "$rc: $(tail -3 "$WORK/$name.stderr" | tr '\n' ' ')"
  fi
}

run_case open "open prints the door address and the page served there loads the overlay from the same address"
run_case pin_source "a pin made at the door names the real address, and its source file still resolves"
run_case outside "a door page that claims to be localhost still arrives as EXTERNAL ADDED from an outside site"
run_case other_name "a page that redirects to its site's other name opens at a door for where it lands"
run_case codes "the door's code is refused by the listener's own port, and the session's code by the door"
run_case moved "a taken port gives MOVED with the new address; a half-written proxy.json gives DOORS LOST and a working next open"
run_case restart "a listener killed and restarted serves the same address with the same code"
run_case file_folder "a page in a folder named with #, ? or % and two digits opens at a door for that folder"
run_case relay "a page behind a second relay on another port sends through that relay"
run_case nothing "nothing answering exits 1 with the exact line and leaves no door"
run_case token "?token=abc reaches the app and appears in no file of the session folder and no printed line"
run_case tabs "a fifth tab pauses the oldest and says so"
run_case cookie_127 "an app at 127.0.0.1 keeps its sign-in cookie at the door"
run_case two_opens "two opens of one site at once leave one door"
run_case stable_and_clear "clear sends door pages to the real site and closes the doors; the same project and site get the same port"
run_case begin_reload "begin reloads every page already connected to its doors"
run_case worktree "annotate in a worktree and in the main folder at once: each keeps its own page, pins, files and ending"
run_case dial_beside "a dial opened and closed by another session leaves the annotate page, its pins and its watch alone"
run_case app_restart "with the app stopped and started again, pins still arrive and a reload brings the page and its changes back"
run_case fcntl "where fcntl cannot be imported every verb exits 1 with the platform line"

finish_tests

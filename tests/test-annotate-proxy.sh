#!/bin/bash
# test-annotate-proxy.sh - Coverage for the door (hooks/scripts/annotate_proxy.py):
# one local address standing in front of one site, passing the app's traffic
# through unharmed and putting a snippet at the top of each page.
#
# Everything runs on this machine with the standard library: the harness below
# starts its own upstream apps (pages, an endless event stream, a WebSocket-style
# echo, 50 MB bodies), runs each door in a process of its own (so its memory and
# its output can be read), and talks to it with plain sockets and curl. An
# outside site is a made-up name the door's process resolves to 127.0.0.1, so no
# network is needed.
# Usage: bash tests/test-annotate-proxy.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

WORK="$(make_tmp)" || { echo "could not make a temp folder"; exit 1; }
cleanup() { rm_tmp "$WORK"; return 0; }
trap cleanup EXIT

HARNESS="$WORK/harness.py"
cat > "$HARNESS" <<'PY'
import gzip
import hashlib
import html.parser
import http.client
import json
import os
import random
import select
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urljoin

SCRIPTS_DIR = os.environ["SCRIPTS_DIR"]
WORK = os.environ["WORK"]
SNIP = "<script>/*craft-snippet*/</script>"
SNIPB = SNIP.encode("ascii")
SAFARI_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
             "(KHTML, like Gecko) Version/18.0 Safari/605.1.15")
FIREFOX_UA = "Mozilla/5.0 (X11; Linux x86_64; rv:133.0) Gecko/20100101 Firefox/133.0"
WEBVIEW_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"
CHROME_UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
             "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
OUTSIDE = "craft-outside.test"
CODE = "0123456789abcdef0123456789abcdef"
MB50 = 50 * 1024 * 1024

RESULTS = []


def check(desc, ok, detail=""):
    RESULTS.append(desc)
    detail = str(detail).replace("\t", " ").replace("\n", "\\n")[:400]
    print(("ok\t%s" % desc) if ok else ("bad\t%s\t%s" % (desc, detail or "false")), flush=True)


# ---------------------------------------------------------------- the app

PAGES = {
    "/page/basic": b'<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8"><title>Basic</title>\n</head>\n<body><p>hello</p></body>\n</html>\n',
    "/page/nohead": b"<!DOCTYPE html><html><body><p>no head</p></body></html>",
    "/page/comment": b"<!-- put the sheet in <head> please -->\n<!doctype html><html><head><title>c</title></head><body></body></html>",
    "/page/attr": b"<!doctype html><html data-x=\"a>b\"><head data-y='c>d'><title>a</title></head><body></body></html>",
    "/page/bom": b"\xef\xbb\xbf<!doctype html><html><head></head><body></body></html>",
    "/page/script-first": b'<html><script>var s = "<head>";</script><head></head><body></body></html>',
    "/page/bare": b"<p>just a paragraph</p>",
}
FRAGMENT = b"<div class=\"row\"><head>not a head</head><p>fragment</p></div>"
WORKER_JS = b"self.addEventListener('fetch', (e) => e.respondWith(caches.match('/')));\n"
JSON_BODY = b'{"items": [1, 2, 3], "html": "<head>"}'
IMAGE = bytes(random.Random(7).getrandbits(8) for _ in range(20000))
POLICY_PAGE_1 = b'<!doctype html><html><head><meta http-equiv="Content-Secu'
POLICY_PAGE_2 = (b'rity-Policy" content="default-src \'none\'"><title>p</title></head>'
                 b'<body><p>http-equiv="Content-Security-Policy" is how it is spelled</p></body></html>')


def pattern_chunk(i):
    return hashlib.sha256(b"%d" % i).digest() * 2048  # 64 KiB


class App(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, port=0, family=socket.AF_INET, host="127.0.0.1", tls=None):
        self.address_family = family
        super().__init__((host, port), AppHandler)
        if tls:
            # The handshake runs in the handler's thread, on its first read.
            self.socket = tls.wrap_socket(self.socket, server_side=True, do_handshake_on_connect=False)
        self.seen = []
        self.ws_eof = threading.Event()
        self.left = threading.Event()
        # A short poll keeps stop() quick; the default waits up to half a second.
        self.thread = threading.Thread(target=self.serve_forever, args=(0.05,), daemon=True)
        self.thread.start()

    @property
    def port(self):
        return self.server_address[1]

    def last(self, path_prefix):
        for item in reversed(self.seen):
            if item["path"].startswith(path_prefix):
                return item
        return None

    def stop(self):
        self.shutdown()
        self.server_close()


class AppHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def handle_error(self, *a):
        pass

    def raw_path(self):
        return self.requestline.split(" ")[1]

    def record(self, body_len=0):
        item = {"path": self.raw_path(), "method": self.command,
                "headers": [[k, v] for k, v in self.headers.items()], "body_len": body_len}
        self.server.seen.append(item)
        return item

    def header_all(self, name):
        return [v for k, v in self.headers.items() if k.lower() == name.lower()]

    def reply(self, status, body, ctype="text/plain", extra=()):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        for k, v in extra:
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def chunk(self, data):
        self.wfile.write(b"%x\r\n" % len(data) + data + b"\r\n")
        self.wfile.flush()

    def peer_closed(self):
        try:
            r, _, _ = select.select([self.connection], [], [], 0)
            return bool(r) and self.connection.recv(1, socket.MSG_PEEK) == b""
        except OSError:
            return True

    def do_POST(self):
        self.do_GET()

    def do_GET(self):
        path = self.raw_path()
        bare = path.split("?")[0]
        if bare == "/upload":
            length = int(self.headers.get("Content-Length") or 0)
            h, n = hashlib.sha256(), 0
            while n < length:
                piece = self.rfile.read(min(65536, length - n))
                if not piece:
                    break
                h.update(piece)
                n += len(piece)
            self.record(n)
            self.reply(200, json.dumps({"n": n, "sha": h.hexdigest()}).encode(), "application/json")
            return
        if bare.startswith("/early/"):
            # Closes with the upload unread, after an answer or with none.
            self.record()
            self.close_connection = True
            if bare == "/early/413":
                self.reply(413, b"too big", "text/plain")
            return
        if bare == "/unanswered":
            # The first bytes of a TLS record: the socket looks ready and holds
            # nothing to read. Then it waits for the other side to leave.
            os.write(self.connection.fileno(), b"\x17\x03\x03")
            self.close_connection = True
            self.connection.settimeout(5)
            try:
                self.connection.recv(1)
            except socket.timeout:
                return
            except OSError:
                pass
            self.server.left.set()
            return
        length = int(self.headers.get("Content-Length") or 0)
        if bare == "/busy":
            time.sleep(1.5)
        if length:
            self.rfile.read(length)
        self.record(length)
        if bare in PAGES:
            extra = [("ETag", '"v1"'), ("Last-Modified", "Mon, 01 Jan 2024 00:00:00 GMT"),
                     ("Cache-Control", "max-age=3600")]
            self.reply(200, PAGES[bare], "text/html; charset=utf-8", extra)
        elif bare == "/page/trickle":
            body = PAGES["/page/basic"]
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            for i in range(0, 40):
                self.chunk(body[i:i + 1])
            self.chunk(body[40:])
            self.wfile.write(b"0\r\n\r\n")
        elif bare == "/fragment":
            self.reply(200, FRAGMENT, "text/html; charset=utf-8")
        elif bare == "/json":
            self.reply(200, JSON_BODY, "application/json")
        elif bare == "/image":
            self.reply(200, IMAGE, "image/png")
        elif bare == "/empty":
            self.reply(200, b"", "text/html")
        elif bare == "/gz":
            self.reply(200, gzip.compress(PAGES["/page/basic"]), "text/html", [("Content-Encoding", "gzip")])
        elif bare == "/deflate":
            self.reply(200, zlib.compress(PAGES["/page/basic"]), "text/html", [("Content-Encoding", "deflate")])
        elif bare == "/br":
            self.reply(200, b"\x1b\x00\x00not-really-brotli", "text/html", [("Content-Encoding", "br")])
        elif bare == "/policy":
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Security-Policy", "default-src 'none'")
            self.send_header("Content-Security-Policy-Report-Only", "default-src 'none'")
            self.send_header("Strict-Transport-Security", "max-age=63072000")
            self.send_header("X-Frame-Options", "DENY")
            self.send_header("X-Keep", "yes")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.chunk(POLICY_PAGE_1)
            time.sleep(0.2)
            self.chunk(POLICY_PAGE_2)
            self.wfile.write(b"0\r\n\r\n")
        elif bare == "/policy-json":
            self.reply(200, b"{}", "application/json", [("Content-Security-Policy", "default-src 'none'")])
        elif bare in ("/sse", "/sse-quiet"):
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.close_connection = True
            try:
                self.chunk(b"data: first\n\n")
                if bare == "/sse-quiet":
                    time.sleep(1.5)
                    self.chunk(b"data: second\n\n")
                    self.wfile.write(b"0\r\n\r\n")
                    return
                while not self.peer_closed():
                    time.sleep(0.1)
            except OSError:
                return
        elif bare == "/half-length":
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", "100")
            self.end_headers()
            self.wfile.write(b"x" * 40)
            self.wfile.flush()
            self.close_connection = True
            self.connection.shutdown(socket.SHUT_RDWR)
        elif bare == "/half-chunked":
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.chunk(b"y" * 40)
            self.close_connection = True
            self.connection.shutdown(socket.SHUT_RDWR)
        elif bare == "/big":
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(MB50))
            self.end_headers()
            for i in range(MB50 // 65536):
                self.wfile.write(pattern_chunk(i))
        elif bare == "/ws":
            self.close_connection = True
            conn = self.connection
            conn.sendall(b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n")
            while True:
                try:
                    data = conn.recv(65536)
                except OSError:
                    data = b""
                if not data:
                    self.server.ws_eof.set()
                    return
                if b"bye" in data:
                    conn.shutdown(socket.SHUT_RDWR)
                    return
                conn.sendall(data)
        elif bare.startswith("/redirect-"):
            where = {
                "/redirect-self": "http://localhost:%d/landing?next=1" % self.server.port,
                "/redirect-self-ip": "http://127.0.0.1:%d/landing" % self.server.port,
                "/redirect-other": "https://example.com/elsewhere",
                "/redirect-trick": "http://localhost:%d@evil.example/x" % self.server.port,
                "/redirect-relative": "/landing",
            }[bare]
            self.reply(302, b"", "text/plain", [("Location", where)])
        elif bare.endswith("/moved-to") or bare.startswith("/moved/"):
            status = 307 if bare.endswith("/moved-to") else int(bare[len("/moved/"):])
            self.reply(status, b"", "text/plain", [("Location", path.partition("?")[2])])
        elif bare == "/gone":
            self.close_connection = True
        elif bare == "/created":
            self.reply(201, b"{}", "application/json", [("Location", "/items/5")])
        elif bare == "/setcookie":
            self.send_response(200)
            self.send_header("Set-Cookie", "sid=new; Domain=%s; Path=/; HttpOnly" % OUTSIDE)
            self.send_header("Set-Cookie", "theme=dark; Path=/")
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif bare == "/setcookie-secure":
            self.send_response(200)
            self.send_header("Set-Cookie", "__Host-sid=abc; Path=/; Secure; HttpOnly")
            self.send_header("Set-Cookie", "__Secure-t=2; Path=/; Secure")
            self.send_header("Set-Cookie", "plain=3; Domain=localhost; Path=/; SameSite=Lax")
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif bare == "/clear-site-data":
            self.reply(200, b"bye", "text/plain", [("Clear-Site-Data", '"cookies", "storage"')])
        elif bare.endswith("/asks-sign-in"):
            self.reply(407, b"proxy sign-in", "text/plain", [("Proxy-Authenticate", 'Basic realm="corp"')])
        elif bare == "/sw.js":
            self.reply(200, b"self.addEventListener('fetch', () => {});", "text/javascript")
        elif bare == "/worker-gz.js":
            self.reply(200, gzip.compress(WORKER_JS), "text/javascript", [("Content-Encoding", "gzip")])
        elif bare == "/worker.js":
            self.reply(200, WORKER_JS, "text/javascript", [("ETag", '"w1"'), ("Cache-Control", "max-age=3600")])
        else:
            body = json.dumps({"path": path, "cookie": self.header_all("Cookie"),
                               "host": self.headers.get("Host"), "origin": self.headers.get("Origin"),
                               "referer": self.headers.get("Referer")}).encode()
            self.reply(200, body, "application/json")


# ---------------------------------------------------------------- the door

DOOR_RUNNER = r'''
import os, resource, socket, sys, threading
sys.path.insert(0, os.environ["SCRIPTS_DIR"])
import annotate_proxy
del sys.path[0]

real_getaddrinfo = socket.getaddrinfo
def fake_getaddrinfo(host, *args, **kwargs):
    if isinstance(host, str) and host.lower().encode("idna") in (b"craft-outside.test", b"xn--e1afmkfd.test"):
        host = "127.0.0.1"
    return real_getaddrinfo(host, *args, **kwargs)
socket.getaddrinfo = fake_getaddrinfo

def peak_bytes():
    peak = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    return peak if sys.platform == "darwin" else peak * 1024

def snippet_for(site):
    return "<script>/*craft-snippet*/</script>"

def reserved(handler, path, query):
    if path == "/__craft__/rss":
        body = str(peak_bytes()).encode()
    else:
        body = ("reserved " + path).encode()
    handler.send_response(200)
    handler.send_header("Content-Type", "text/plain")
    handler.send_header("Content-Length", str(len(body)))
    handler.end_headers()
    handler.wfile.write(body)

site, port, timeout, code = sys.argv[1], int(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
door = annotate_proxy.start_door(site, port, snippet_for, reserved, timeout, code)
print("PORT %d" % door.port, flush=True)
for line in sys.stdin:
    if line.strip() == "close":
        door.close()
        print("CLOSED", flush=True)
'''


def clean_env(extra=None):
    env = {k: v for k, v in os.environ.items()
           if k.lower() not in ("https_proxy", "http_proxy", "all_proxy", "no_proxy")}
    env.update(extra or {})
    return env


class DoorProc:
    def __init__(self, site, timeout=0.5, code=CODE, env=None):
        runner = os.path.join(WORK, "door_runner.py")
        with open(runner, "w") as fh:
            fh.write(DOOR_RUNNER)
        self.out_path = tempfile.mktemp(dir=WORK, suffix=".out")
        self.err_path = tempfile.mktemp(dir=WORK, suffix=".err")
        self.err = open(self.err_path, "wb")
        self.proc = subprocess.Popen([sys.executable, runner, site, "0", str(timeout), code],
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.err,
                                     env=clean_env(env))
        self.lines = []
        self.port = None
        deadline = time.time() + 10
        while time.time() < deadline:
            line = self.proc.stdout.readline().decode("utf-8", "replace")
            if not line:
                break
            self.lines.append(line)
            if line.startswith("PORT "):
                self.port = int(line.split()[1])
                break

    def send(self, command):
        self.proc.stdin.write((command + "\n").encode())
        self.proc.stdin.flush()
        line = self.proc.stdout.readline().decode()
        self.lines.append(line)
        return line.strip()

    def output(self):
        """Everything the door process printed, stdout and stderr, after it stops."""
        self.stop()
        with open(self.err_path, "rb") as fh:
            err = fh.read().decode("utf-8", "replace")
        return "".join(self.lines) + err

    def stop(self):
        if self.proc.poll() is None:
            try:
                self.proc.stdin.close()
            except OSError:
                pass
            try:
                self.proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait()
            rest = self.proc.stdout.read().decode("utf-8", "replace")
            self.lines.append(rest)
        self.err.close()


def need_door(door, desc):
    if door.port is None:
        check(desc, False, "the door did not start: " + door.output()[-300:])
        return False
    return True


def request(port, path, headers=None, method="GET", body=None, host=None, timeout=10):
    """(status, [(name, value)...], body) for one request with exactly these headers."""
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
    conn.putrequest(method, path, skip_host=True, skip_accept_encoding=True)
    conn.putheader("Host", host or "localhost:%d" % port)
    for k, v in (headers or {}).items():
        conn.putheader(k, v)
    if body is not None:
        conn.putheader("Content-Length", str(len(body)))
    conn.endheaders(body)
    resp = conn.getresponse()
    data = resp.read()
    conn.close()
    return resp.status, resp.getheaders(), data


def answer(port, path, headers=None, method="GET", body=None):
    """The status of the answer, or "hung up" when the door closes without one."""
    try:
        return request(port, path, headers, method, body)[0]
    except (http.client.RemoteDisconnected, ConnectionResetError):
        return "hung up"


def hdr(headers, name):
    vals = [v for k, v in headers if k.lower() == name.lower()]
    return vals[0] if vals else None


def hdr_all(headers, name):
    return [v for k, v in headers if k.lower() == name.lower()]


DOC = {"Sec-Fetch-Dest": "document", "Accept": "text/html,application/xhtml+xml,*/*;q=0.8"}


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


def curl_exit(url, host=None):
    cmd = ["curl", "-s", "-o", os.devnull, "--max-time", "5"]
    if host:
        cmd += ["-H", "Host: " + host]
    return subprocess.run(cmd + [url], env=clean_env()).returncode


# ---------------------------------------------------------------- the cases

def case_stream():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    s = socket.create_connection(("127.0.0.1", door.port))
    start = time.time()
    s.sendall(b"GET /sse HTTP/1.1\r\nHost: localhost:%d\r\nAccept: text/event-stream\r\n\r\n" % door.port)
    s.settimeout(1.0)
    got = b""
    try:
        while b"data: first" not in got:
            piece = s.recv(4096)
            if not piece:
                break
            got += piece
    except socket.timeout:
        pass
    took = time.time() - start
    check("the first event arrives through the door within a second", b"data: first" in got and took < 1.0,
          "after %.2fs got %r" % (took, got[:200]))
    status, _, body = request(door.port, "/page/basic", DOC, timeout=3)
    check("the page's other requests are answered while the stream stays open",
          status == 200 and body == EXPECTED["/page/basic"], "%d %r" % (status, body[:80]))
    s.close()
    for path in ("/half-length", "/half-chunked"):
        direct = curl_exit("http://127.0.0.1:%d%s" % (app.port, path))
        via_door = curl_exit("http://127.0.0.1:%d%s" % (door.port, path), "localhost:%d" % door.port)
        check("%s fails through the door as it does direct (curl exit %d)" % (path, direct),
              direct != 0 and via_door == direct, "direct %d, door %d" % (direct, via_door))
    door.stop()
    app.stop()


def placed(path):
    return PAGES[path]


EXPECTED = {
    "/page/basic": b'<!doctype html>\n<html lang="en">\n<head>' + SNIPB + b'\n<meta charset="utf-8"><title>Basic</title>\n</head>\n<body><p>hello</p></body>\n</html>\n',
    "/page/nohead": b"<!DOCTYPE html><html>" + SNIPB + b"<body><p>no head</p></body></html>",
    "/page/comment": b"<!-- put the sheet in <head> please -->\n<!doctype html><html><head>" + SNIPB + b"<title>c</title></head><body></body></html>",
    "/page/attr": b"<!doctype html><html data-x=\"a>b\"><head data-y='c>d'>" + SNIPB + b"<title>a</title></head><body></body></html>",
    "/page/bom": b"\xef\xbb\xbf<!doctype html><html><head>" + SNIPB + b"</head><body></body></html>",
    "/page/script-first": b"<html>" + SNIPB + b'<script>var s = "<head>";</script><head></head><body></body></html>',
    "/page/bare": SNIPB + b"<p>just a paragraph</p>",
}


def case_snippet():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    headers = dict(DOC, **{"If-None-Match": '"v1"', "If-Modified-Since": "Mon, 01 Jan 2024 00:00:00 GMT",
                           "Accept-Encoding": "gzip, deflate, br"})
    status, h, body = request(door.port, "/page/basic", headers)
    check("a page comes back 200 with the snippet right after <head>", status == 200 and body == EXPECTED["/page/basic"], body[:200])
    check("the snippet is there once", body.count(SNIPB) == 1, body.count(SNIPB))
    check("the doctype stays first", body.startswith(b"<!doctype html>"), body[:40])
    check("the page is answered Cache-Control: no-store", hdr(h, "Cache-Control") == "no-store", h)
    check("the caching validators are gone from the answer", hdr(h, "ETag") is None and hdr(h, "Last-Modified") is None, h)
    seen = app.last("/page/basic")
    seen_h = {k.lower(): v for k, v in seen["headers"]}
    check("the app is asked for uncompressed content", seen_h.get("accept-encoding") == "identity", seen_h.get("accept-encoding"))
    check("the app gets no caching validators", "if-none-match" not in seen_h and "if-modified-since" not in seen_h, seen_h)
    status, h, body = request(door.port, "/page/trickle", {"Sec-Fetch-Dest": "iframe"})
    check("a page arriving a byte at a time, asked for by an iframe, gets one snippet after <head>",
          body == EXPECTED["/page/basic"], body[:200])
    status, h, body = request(door.port, "/page/basic", {"Accept": "text/html"})
    check("a page asked for with no Sec-Fetch-Dest and an Accept naming text/html gets the snippet",
          body == EXPECTED["/page/basic"], body[:200])
    door.stop()
    app.stop()


def case_placement():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    names = {
        "/page/nohead": "a page with no head gets one snippet after <html>",
        "/page/comment": "a comment quoting <head> is passed over and the snippet follows the real <head>",
        "/page/attr": "a > inside an attribute of <html> and <head> does not end the tag early",
        "/page/bom": "a page starting with a byte-order mark keeps it first",
        "/page/script-first": "a script quoting <head> before the head is passed over",
        "/page/bare": "a page with no doctype, html or head gets the snippet at the top",
    }
    for path, desc in names.items():
        status, h, body = request(door.port, path, DOC)
        check(desc, status == 200 and body == EXPECTED[path] and body.count(SNIPB) == 1, body[:200])
    door.stop()
    app.stop()


def case_bytes():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    cases = [
        ("/fragment", {"Sec-Fetch-Dest": "empty", "Accept": "text/html"}, "a fetched HTML fragment"),
        ("/fragment", {"Accept": "*/*"}, "an HTML answer to a request whose Accept does not name text/html"),
        ("/json", DOC, "JSON, even asked for as a document"),
        ("/image", {"Sec-Fetch-Dest": "image", "Accept": "image/*"}, "an image"),
        ("/empty", DOC, "an empty page body"),
    ]
    for path, headers, desc in cases:
        _, _, direct = request(app.port, path, headers)
        status, h, body = request(door.port, path, headers)
        check(desc + " comes back byte for byte", status == 200 and body == direct and len(direct) > 0 or
              (path == "/empty" and status == 200 and body == b""), "%d %r" % (status, body[:80]))
    _, h, body = request(door.port, "/page/basic", {"Sec-Fetch-Dest": "empty"})
    check("a page the app fetches is unchanged and never kept, so opening it later asks the door",
          body == PAGES["/page/basic"] and hdr_all(h, "Cache-Control") == ["no-store"], h)
    door.stop()
    app.stop()


def case_compression():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    status, h, body = request(door.port, "/gz", DOC)
    check("a gzip page is opened and gets the snippet", status == 200 and body == EXPECTED["/page/basic"], body[:120])
    check("the opened page carries no Content-Encoding", hdr(h, "Content-Encoding") is None, h)
    status, h, body = request(door.port, "/deflate", DOC)
    check("a deflate page is opened and gets the snippet", status == 200 and body == EXPECTED["/page/basic"], body[:120])
    status, h, body = request(door.port, "/br", DOC)
    sentence = b"Craft can't add the comment sheet to this page: it is compressed as br."
    check("a page compressed as br shows the sentence naming br", sentence in body, body[:300])
    door.stop()
    app.stop()


def read_head(sock):
    data = b""
    while b"\r\n\r\n" not in data:
        piece = sock.recv(4096)
        if not piece:
            break
        data += piece
    return data


def case_upgrade():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    def open_ws():
        s = socket.create_connection(("127.0.0.1", door.port), timeout=3)
        s.sendall(b"GET /ws HTTP/1.1\r\nHost: localhost:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                  b"Origin: http://localhost:%d\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n"
                  % (door.port, door.port))
        return s, read_head(s)
    s, head = open_ws()
    check("the upgrade is answered 101", head.startswith(b"HTTP/1.1 101"), head[:80])
    seen = {k.lower(): v for k, v in app.last("/ws")["headers"]} if app.last("/ws") else {}
    check("the upgrade reaches the app with its own Host and Origin",
          seen.get("host") == "localhost:%d" % app.port and seen.get("origin") == "http://localhost:%d" % app.port, seen)
    payload = bytes(range(256)) * 4
    s.sendall(payload)
    got = b""
    try:
        while len(got) < len(payload):
            piece = s.recv(65536)
            if not piece:
                break
            got += piece
    except socket.timeout:
        pass
    check("bytes sent up come back down unchanged", got == payload, "%d of %d bytes" % (len(got), len(payload)))
    s.sendall(b"bye")
    closed = False
    try:
        closed = s.recv(10) == b""
    except (socket.timeout, OSError) as e:
        closed = isinstance(e, ConnectionResetError)
    check("when the app closes, the browser side closes", closed)
    s.close()
    app.ws_eof.clear()
    s, head = open_ws()
    s.sendall(b"hello")
    s.recv(10)
    s.close()
    check("when the browser closes, the app side closes", app.ws_eof.wait(3))
    door.stop()
    app.stop()


def door_peak(door):
    _, _, body = request(door.port, "/__craft__/rss")
    return int(body)


def case_memory():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port, timeout=5)
    if not need_door(door, "the door starts"):
        return
    request(door.port, "/echo")
    before = door_peak(door)
    up_hash = hashlib.sha256()

    class Body:
        def __init__(self):
            self.i = 0

        def read(self, n=-1):
            if self.i >= MB50 // 65536:
                return b""
            piece = pattern_chunk(self.i)
            up_hash.update(piece)
            self.i += 1
            return piece

    conn = http.client.HTTPConnection("127.0.0.1", door.port, timeout=30)
    conn.putrequest("POST", "/upload", skip_host=True, skip_accept_encoding=True)
    conn.putheader("Host", "localhost:%d" % door.port)
    conn.putheader("Content-Length", str(MB50))
    conn.putheader("Content-Type", "application/octet-stream")
    conn.endheaders()
    body = Body()
    while True:
        piece = body.read()
        if not piece:
            break
        conn.send(piece)
    resp = conn.getresponse()
    result = json.loads(resp.read() or b"{}")
    conn.close()
    check("a 50 MB upload reaches the app whole", result.get("n") == MB50 and result.get("sha") == up_hash.hexdigest(), result)
    conn = http.client.HTTPConnection("127.0.0.1", door.port, timeout=30)
    conn.putrequest("GET", "/big", skip_host=True, skip_accept_encoding=True)
    conn.putheader("Host", "localhost:%d" % door.port)
    conn.endheaders()
    resp = conn.getresponse()
    down_hash, n = hashlib.sha256(), 0
    while True:
        piece = resp.read(65536)
        if not piece:
            break
        down_hash.update(piece)
        n += len(piece)
    conn.close()
    want = hashlib.sha256()
    for i in range(MB50 // 65536):
        want.update(pattern_chunk(i))
    check("a 50 MB download reaches the browser whole", n == MB50 and down_hash.hexdigest() == want.hexdigest(), n)
    grew = door_peak(door) - before
    check("the door process did not grow by 50 MB (grew %.1f MB)" % (grew / 1048576.0), grew < MB50, grew)
    door.stop()
    app.stop()


def upload(port, path, size, chunked=False):
    """The status a POST of size bytes gets, or None when it is hung up on. Reads
    the answer only once everything is sent, as a browser does."""
    s = socket.create_connection(("127.0.0.1", port), timeout=10)
    framing = "Transfer-Encoding: chunked" if chunked else "Content-Length: %d" % size
    try:
        s.sendall(("POST %s HTTP/1.1\r\nHost: localhost:%d\r\n%s\r\n\r\n" % (path, port, framing)).encode())
        for _ in range(size // 65536):
            s.sendall(b"10000\r\n" + b"x" * 65536 + b"\r\n" if chunked else b"x" * 65536)
        if chunked:
            s.sendall(b"0\r\n\r\n")
        head = read_head(s)
    except OSError:
        head = b""
    s.close()
    return int(head.split(b" ")[1]) if head else None


def case_early_answer():
    app, api = App(), App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    size = 128 * 65536
    for where, server, way in (("the app", app, ""), ("a second local API", api, "/__craft__/via/%s/http/localhost:%d" % (CODE, api.port))):
        for chunked in (False, True):
            how = "%s, %s body" % (where, "a chunked" if chunked else "a counted")
            got = upload(door.port, way + "/early/413", size, chunked)
            check("an upload refused before it is read gets the refusal: " + how, got == 413, got)
            got = upload(door.port, way + "/early/none", size, chunked)
            check("one dropped with no answer is answered, not hung up on: " + how, got == 502, got)
        check("and %s is asked once for each" % where, len(server.seen) == 4, [x["path"] for x in server.seen])
    got = upload(door.port, "/busy", size)
    item = app.last("/busy")
    check("an app busy for longer than the socket timeout still gets the whole upload",
          got == 200 and item and item["body_len"] == size, [got, item and item["body_len"]])
    door.stop()
    app.stop()
    api.stop()


def case_quiet():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port, timeout=0.5)
    if not need_door(door, "the door starts"):
        return
    s = socket.create_connection(("127.0.0.1", door.port), timeout=5)
    s.sendall(b"GET /sse-quiet HTTP/1.1\r\nHost: localhost:%d\r\nAccept: text/event-stream\r\n\r\n" % door.port)
    got = b""
    try:
        while b"data: second" not in got:
            piece = s.recv(4096)
            if not piece:
                break
            got += piece
    except socket.timeout:
        pass
    s.close()
    check("a stream quiet for three times the socket timeout still delivers its next event",
          b"data: first" in got and b"data: second" in got, got[-200:])
    door.stop()
    app.stop()


def case_host_origin():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    d = "http://localhost:%d" % door.port
    _, _, body = request(door.port, "/echo", {"Origin": d, "Referer": d + "/list?page=2"})
    seen = json.loads(body or b"{}")
    check("the app sees its own Host", seen.get("host") == "localhost:%d" % app.port, seen)
    check("the app sees its own Origin", seen.get("origin") == "http://localhost:%d" % app.port, seen)
    check("the app sees its own address as the Referer", seen.get("referer") == "http://localhost:%d/list?page=2" % app.port, seen)
    _, _, body = request(door.port, "/echo", {"Origin": "http://evil.example", "Referer": "http://evil.example/x"})
    seen = json.loads(body or b"{}")
    check("a foreign Origin reaches the app unchanged", seen.get("origin") == "http://evil.example", seen)
    check("a foreign Referer reaches the app unchanged", seen.get("referer") == "http://evil.example/x", seen)
    door.stop()
    app.stop()
    try:
        app6 = App(family=socket.AF_INET6, host="::1")
    except OSError:
        print("skip\tno ::1 on this machine, so an app listening on ::1 alone is not tried", flush=True)
        return
    door = DoorProc("http://localhost:%d" % app6.port)
    if need_door(door, "the door starts for an app on ::1"):
        status, _, body = request(door.port, "/echo")
        check("an app listening on ::1 alone is reached at localhost", status == 200 and b'"path": "/echo"' in body, body[:100])
        door.stop()
    app6.stop()


def case_redirect():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    d = "http://localhost:%d" % door.port
    status, h, _ = request(door.port, "/redirect-self")
    check("a redirect to the site's own address stays on the door",
          status == 302 and hdr(h, "Location") == d + "/landing?next=1", hdr(h, "Location"))
    _, h, _ = request(door.port, "/redirect-other")
    check("a redirect to another site is left alone", hdr(h, "Location") == "https://example.com/elsewhere", hdr(h, "Location"))
    _, h, _ = request(door.port, "/redirect-trick")
    check("an address that only starts like the site is left alone",
          hdr(h, "Location") == "http://localhost:%d@evil.example/x" % app.port, hdr(h, "Location"))
    _, h, _ = request(door.port, "/redirect-relative")
    check("a relative redirect is left alone", hdr(h, "Location") == "/landing", hdr(h, "Location"))
    door.stop()
    app.stop()


def cookie_pairs(set_cookies):
    return [c.split(";")[0].strip() for c in set_cookies]


def case_outside_cookies():
    app = App()
    door = DoorProc("http://%s:%d" % (OUTSIDE, app.port))
    if not need_door(door, "the door starts"):
        return
    p = door.port
    _, _, body = request(door.port, "/echo", {"Cookie": "mine=1; craft_99999_other=z; localsid=abc"})
    seen = json.loads(body or b"{}")
    check("an outside site reached through the door answers", seen.get("path") == "/echo", seen)
    check("the outside site receives none of the user's own localhost cookies", seen.get("cookie") == [], seen)
    _, h, _ = request(door.port, "/setcookie", {"User-Agent": SAFARI_UA})
    sets = hdr_all(h, "Set-Cookie")
    names = [c.split("=")[0] for c in cookie_pairs(sets)]
    check("the browser sees the outside site's cookies only under craft_%d_ names" % p,
          sorted(names) == sorted(["craft_%d_sid" % p, "craft_%d_theme" % p]), sets)
    check("the cookies are kept by a browser at the door (no foreign Domain)",
          all("domain" not in c.lower() for c in sets), sets)
    jar = "; ".join(cookie_pairs(sets))
    _, _, body = request(door.port, "/echo", {"Cookie": "mine=1; " + jar + "; craft_99999_other=z"})
    seen = json.loads(body or b"{}")
    got = sorted(x.strip() for c in seen.get("cookie", []) for x in c.split(";"))
    check("the outside site gets its own cookies back under its own names, and only those",
          got == ["sid=new", "theme=dark"], seen.get("cookie"))
    _, h, body = request(door.port, "/clear-site-data")
    check("Clear-Site-Data from an outside site is dropped", body == b"bye" and hdr(h, "Clear-Site-Data") is None, h)
    before = len(app.seen)
    status, _, _ = request(door.port, "/sw.js", {"Service-Worker": "script"})
    check("a service worker script for an outside site gets 404 and never reaches it",
          status == 404 and not any(x["path"] == "/sw.js" for x in app.seen[before:]), status)
    door.stop()
    local = DoorProc("http://localhost:%d" % app.port)
    if need_door(local, "the door starts for a local site"):
        status, _, body = request(local.port, "/sw.js", {"Service-Worker": "script"})
        check("a local site's service worker script still passes", status == 200 and body.endswith(b"self.addEventListener('fetch', () => {});"), "%d %r" % (status, body[-80:]))
        _, h, _ = request(local.port, "/clear-site-data")
        check("a local site's Clear-Site-Data still passes", hdr(h, "Clear-Site-Data") is not None, h)
        local.stop()
    app.stop()


def case_safari():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    _, h, _ = request(door.port, "/setcookie-secure", {"User-Agent": SAFARI_UA})
    sets = hdr_all(h, "Set-Cookie")
    attrs = [[a.strip().lower() for a in c.split(";")[1:]] for c in sets]
    names = [c.split("=")[0] for c in cookie_pairs(sets)]
    check("Safari gets three cookies", len(sets) == 3, sets)
    check("Safari's cookies carry no Secure", all("secure" not in a for a in attrs), sets)
    check("Safari's cookie names carry no __Host- or __Secure- prefix",
          all(not n.startswith(("__Host-", "__Secure-")) for n in names) and len(names) == 3, names)
    check("Safari's cookies carry no Domain", all(not any(x.startswith("domain") for x in a) for a in attrs), sets)
    _, _, body = request(door.port, "/echo", {"User-Agent": SAFARI_UA, "Cookie": "; ".join(cookie_pairs(sets))})
    seen = json.loads(body or b"{}")
    got = sorted(x.strip() for c in seen.get("cookie", []) for x in c.split(";"))
    check("the app gets Safari's cookies back under their own names",
          got == sorted(["__Host-sid=abc", "__Secure-t=2", "plain=3"]), seen.get("cookie"))
    _, h, _ = request(door.port, "/setcookie-secure", {"User-Agent": CHROME_UA})
    sets = hdr_all(h, "Set-Cookie")
    check("Chrome gets the Secure cookies unchanged",
          "__Host-sid=abc; Path=/; Secure; HttpOnly" in sets and "__Secure-t=2; Path=/; Secure" in sets, sets)
    check("Chrome's local cookie loses only its Domain", "plain=3; Path=/; SameSite=Lax" in sets, sets)
    _, _, body = request(door.port, "/echo", {"User-Agent": CHROME_UA, "Cookie": "__Host-sid=abc; plain=3"})
    seen = json.loads(body or b"{}")
    check("Chrome's cookies reach the app as they are", seen.get("cookie") == ["__Host-sid=abc; plain=3"], seen)
    door.stop()
    app.stop()


def case_via():
    app, api = App(), App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    d = "http://localhost:%d" % door.port
    path = "/__craft__/via/%s/http/localhost:%d/api/items?x=1" % (CODE, api.port)
    status, _, body = request(door.port, path, {"Origin": d})
    seen = json.loads(body or b"{}") if status == 200 else {}
    check("via reaches a second local port", status == 200 and seen.get("path") == "/api/items?x=1", "%d %r" % (status, body[:120]))
    check("via sends the site's Origin", seen.get("origin") == "http://localhost:%d" % app.port, seen)
    check("via sends the target's own Host", seen.get("host") == "localhost:%d" % api.port, seen)
    status, _, body = request(door.port, "/__craft__/via/%s/http/127.0.0.1:%d/ping" % (CODE, api.port))
    check("via with no Origin and a 127.0.0.1 target is allowed", status == 200 and b'"/ping"' in body, status)
    via = "/__craft__/via/%s/http/localhost:%d" % (CODE, api.port)

    def lands(asked):
        """Where a browser that asked for this via address goes next."""
        status, h, _ = request(door.port, asked, {"Origin": d})
        return urljoin(d + asked, hdr(h, "Location")) if status in (301, 302, 303, 307, 308) else "no redirect: %d" % status
    where = lands(via + "/redirect-relative")
    check("an API's relative redirect stays on its via address", where == d + via + "/landing", where)
    for asked, what in [
        ("/moved-to?/landing", "a 307 to a path"),
        ("/moved/301?/landing", "a 301 to a path"),
        ("/moved/303?/landing", "a 303 to a path"),
        ("/moved/308?/landing", "a 308 to a path"),
        ("/moved-to?//localhost:%d/landing" % api.port, "a // address naming the API"),
        ("/moved-to?/../landing", "a path that climbs above the root"),
        ("/moved-to?../../landing", "a relative path that climbs above the root"),
        ("/moved-to?http://localhost:%d/../../landing" % api.port, "a full address that climbs above the root"),
        ("/moved-to?/%2e%2e/%2E./landing", "a path that climbs with %2e for a dot"),
        ("/moved-to?/..\\..\\landing", "a path that climbs with backslashes"),
    ]:
        where = lands(via + asked)
        check("an API's redirect stays on its via address: %s" % what, where == d + via + "/landing", where)
    for asked, kept in [("/moved-to?d//e", "/d//e"), ("/a//b/moved-to?d", "/a//b/d")]:
        where = lands(via + asked)
        check("an API's redirect keeps its double slash: %s" % asked, where == d + via + kept, where)
    for written in ("", "//", "http://[bad/", "//["):
        try:
            _, h, _ = request(door.port, via + "/moved-to?" + written, {"Origin": d})
            got = hdr(h, "Location")
        except (http.client.RemoteDisconnected, ConnectionResetError):
            got = "hung up"
        check("a Location the door cannot resolve is passed on as written: '%s'" % written, got == written, got)
    for asked, want, why in [("/moved-to??", via + "/moved-to", "an empty ? drops the query, so a redirect to itself is not asked again"),
                             ("/moved-to?https:example.com/finish", "https:example.com/finish", "another scheme's address with no slashes is left for it to read")]:
        _, h, _ = request(door.port, via + asked, {"Origin": d})
        got = (hdr(h, "Location") or "").replace(d, "", 1)
        check("a redirect goes where a browser takes it: " + why, got == want, got)
    where = lands(via + "/moved-to?//evil.example/x")
    check("an API's // redirect to another host goes there", where == "http://evil.example/x", where)
    _, h, _ = request(door.port, via + "/redirect-self", {"Origin": d})
    where = hdr(h, "Location") or ""
    check("an API's redirect to its own full address stays on its via address", where == d + via + "/landing?next=1", where)
    status, _, body = request(door.port, where[len(d):] if where.startswith(d + "/") else "/not-on-the-door", {"Origin": d})
    check("following that address reaches the API", status == 200 and api.last("/landing?next=1") is not None, "%d %r" % (status, body[:120]))
    _, h, _ = request(door.port, via + "/moved-to?http://localhost:%d/landing" % app.port, {"Origin": d})
    check("an API's redirect to the app goes to the door", hdr(h, "Location") == d + "/landing", hdr(h, "Location"))
    _, h, _ = request(door.port, via + "/redirect-trick", {"Origin": d})
    check("an address that only starts like the API's is left alone",
          hdr(h, "Location") == "http://localhost:%d@evil.example/x" % api.port, hdr(h, "Location"))
    status, h, _ = request(door.port, via + "/created", {"Origin": d})
    check("a 201's Location, which the page reads, is left alone",
          status == 201 and hdr(h, "Location") == "/items/5", hdr(h, "Location"))
    s = socket.create_connection(("127.0.0.1", door.port), timeout=3)
    s.sendall(("GET %s/ws HTTP/1.1\r\nHost: localhost:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nOrigin: %s\r\n\r\n"
               % (via, door.port, d)).encode())
    head = read_head(s)
    seen = {k.lower(): v for k, v in api.last("/ws")["headers"]} if api.last("/ws") else {}
    s.sendall(b"hello")
    check("a WebSocket reaches the API through via with the site's Origin",
          head.startswith(b"HTTP/1.1 101") and s.recv(10) == b"hello"
          and seen.get("origin") == "http://localhost:%d" % app.port and seen.get("host") == "localhost:%d" % api.port,
          "%r %s" % (head[:60], seen))
    s.close()
    down = "/__craft__/via/%s/http/localhost:%d/items" % (CODE, free_port())
    for method, body in (("GET", None), ("POST", b"{}")):
        got = answer(door.port, down, {"Origin": d}, method, body)
        check("a %s to an API that is down hangs up, as it does without the door" % method, got == "hung up", got)
    got = answer(door.port, via + "/gone", {"Origin": d})
    check("a GET the API took and never answered hangs up", got == "hung up", got)
    got = answer(door.port, via + "/gone", {"Origin": d}, "POST", b"{}")
    check("a POST the API took and never answered gets 502, so the browser does not send it again", got == 502, got)
    before = len(api.seen)
    refusals = [
        ("/__craft__/via/%s/http/localhost:%d/api" % ("f" * 32, api.port), {"Origin": d}, "a wrong code"),
        (path, {"Origin": "http://evil.example"}, "a foreign Origin"),
        ("/__craft__/via/%s/http/%s:%d/api" % (CODE, OUTSIDE, api.port), {"Origin": d}, "an outside target"),
    ]
    for p, headers, why in refusals:
        status, _, _ = request(door.port, p, headers)
        check("via is refused with %s" % why, status == 403, status)
    check("no refused via reached the API", len(api.seen) == before, api.seen[before:])
    door.stop()
    outside = DoorProc("http://%s:%d" % (OUTSIDE, app.port))
    if need_door(outside, "the door starts for an outside site"):
        o = "http://localhost:%d" % outside.port
        status, _, _ = request(outside.port, "/__craft__/via/%s/http/localhost:%d/api" % (CODE, api.port), {"Origin": o})
        check("via is refused for an outside site", status == 403 and len(api.seen) == before, status)
        outside.stop()
    app.stop()
    api.stop()


def case_file():
    root = tempfile.mkdtemp(dir=WORK)
    site_dir = os.path.join(root, "mock")
    os.makedirs(os.path.join(site_dir, "css"))
    os.makedirs(os.path.join(site_dir, "sub"))
    os.makedirs(os.path.join(root, "outside"))
    with open(os.path.join(site_dir, "sub", "page.html"), "wb") as fh:
        fh.write(PAGES["/page/basic"])
    with open(os.path.join(site_dir, "css", "app.css"), "wb") as fh:
        fh.write(b"body { color: red; }\n")
    with open(os.path.join(site_dir, "sw.js"), "wb") as fh:
        fh.write(WORKER_JS)
    for name in ("page-v3", "home.txt"):
        with open(os.path.join(site_dir, "sub", name), "wb") as fh:
            fh.write(PAGES["/page/basic"])
    with open(os.path.join(site_dir, ".env"), "wb") as fh:
        fh.write(b"SECRET_IN_ENV=1\n")
    with open(os.path.join(root, "outside", "secret.txt"), "wb") as fh:
        fh.write(b"SECRET_OUTSIDE=1\n")
    os.symlink(os.path.join(root, "outside"), os.path.join(site_dir, "out"))
    for name, target in (("index-out", os.path.join(root, "outside", "secret.txt")), ("index-dot", os.path.join(site_dir, ".env")),
                         ("index-in", os.path.join(site_dir, "sub", "page.html")),
                         ("index-bare", os.path.join(site_dir, "sub", "page-v3")), ("index-txt", os.path.join(site_dir, "sub", "home.txt"))):
        os.makedirs(os.path.join(site_dir, name))
        os.symlink(target, os.path.join(site_dir, name, "index.html"))
    door = DoorProc("file://" + site_dir)
    if not need_door(door, "the door starts for a file site"):
        return
    base = site_dir
    status, h, body = request(door.port, base + "/sub/page.html", DOC)
    check("a file page is served at its disk path with the snippet", status == 200 and body == EXPECTED["/page/basic"], "%d %r" % (status, body[:100]))
    check("and only the door's own pages may frame it", hdr_all(h, "Content-Security-Policy") == ["frame-ancestors 'self'"], h)
    status, _, body = request(door.port, base + "/sub/../css/app.css", {"Sec-Fetch-Dest": "style"})
    check("../css/app.css from a page resolves inside the folder", status == 200 and body == b"body { color: red; }\n", "%d %r" % (status, body[:100]))
    status, _, _ = request(door.port, base + "/sw.js", {"Service-Worker": "script", "Sec-Fetch-Dest": "serviceworker"})
    check("a file page gets no service worker, as when it is opened from disk", status == 404, status)
    status, _, body = request(door.port, base + "/sw.js", {"Sec-Fetch-Dest": "script"})
    check("the same file is served to a page that loads it", status == 200 and body == WORKER_JS, status)
    status, _, body = request(door.port, base + "/index-in/", DOC)
    check("a folder whose index.html links to a page inside is served", status == 200 and body == EXPECTED["/page/basic"], "%d %r" % (status, body[:100]))
    os.symlink(os.path.join(site_dir, "sub", "page.html"), os.path.join(site_dir, "latest"))
    status, h, body = request(door.port, base + "/latest", DOC)
    check("a link with no .html name of its own opens as the page it links to", status == 200 and body == EXPECTED["/page/basic"]
          and hdr(h, "Content-Type") == "text/html; charset=utf-8", "%d %s %r" % (status, hdr(h, "Content-Type"), body[:60]))
    for path, why in [("/index-bare/", "a file with no .html name"), ("/index-bare/index.html", "a file with no .html name, asked for by name"),
                      ("/index-txt/", "a .txt file")]:
        status, h, body = request(door.port, base + path, DOC)
        check("an index.html that links to %s opens as a page" % why, status == 200 and body == EXPECTED["/page/basic"]
              and hdr(h, "Content-Type") == "text/html; charset=utf-8", "%d %s %r" % (status, hdr(h, "Content-Type"), body[:60]))
    status, h, _ = request(door.port, base + "/index-in", DOC)
    check("a folder asked for without its slash is sent to it", status == 302 and hdr(h, "Location") == base + "/index-in/", "%d %s" % (status, hdr(h, "Location")))
    status, _, _ = request(door.port, base + "/css/", DOC)
    check("a folder with no index.html is not found", status == 404, status)
    refused = [
        (base + "/index-out/", "a folder whose index.html links out of the folder"),
        (base + "/index-dot/", "a folder whose index.html links to a dot file"),
        (base + "/../outside/secret.txt", "a .. out of the folder"),
        (base + "/%2e%2e/outside/secret.txt", "an encoded .. out of the folder"),
        (base + "/out/secret.txt", "a link out of the folder"),
        (base + "/.env", "a dot file"),
        (base + "/%2eenv", "an encoded dot file"),
    ]
    for path, why in refused:
        status, _, body = request(door.port, path)
        check("a file site refuses %s" % why, status != 200 and b"SECRET" not in body, "%d %r" % (status, body[:80]))
    door.stop()


def case_own_name():
    app = App()
    door = DoorProc("http://%s:%d" % (OUTSIDE, app.port))
    if not need_door(door, "the door starts"):
        return
    at = "127.0.0.1:%d" % door.port
    own = "craft-%s.localhost:%d" % (hashlib.sha256(("http://%s:%d" % (OUTSIDE, app.port)).encode()).hexdigest()[:12], door.port)
    mine = {"Cookie": "mine=secret"}
    for browser, ua in (("Chrome", CHROME_UA), ("Firefox", FIREFOX_UA)):
        for host in (at, "localhost:%d" % door.port):
            status, h, _ = request(door.port, "/page/basic?token=x&a=b", dict(DOC, **{"User-Agent": ua}, **mine), host=host)
            check("%s's page load at %s moves to the site's own name, its ? part kept" % (browser, host.split(":")[0]),
                  status == 302 and hdr(h, "Location") == "http://%s/page/basic?token=x&a=b" % own, "%d %s" % (status, hdr(h, "Location")))
        for how, method, headers in (("a script's call", "GET", {"Sec-Fetch-Dest": "empty"}), ("an image", "GET", {"Sec-Fetch-Dest": "image"}),
                                     ("a form", "POST", DOC), ("a socket", "GET", {"Upgrade": "websocket", "Connection": "Upgrade", "Sec-Fetch-Dest": "websocket"})):
            status, _, _ = request(door.port, "/echo", dict(headers, **{"User-Agent": ua}, **mine), method=method, body=b"a=1" if method == "POST" else None, host=at)
            check("%s: %s at 127.0.0.1 is refused" % (browser, how), status == 403, status)
    # Opened by the user: the last step is the site's own, or Firefox would hold back SameSite=Strict cookies.
    status, h, _ = request(door.port, "/page/basic?a=b", dict(DOC, **{"User-Agent": FIREFOX_UA, "Sec-Fetch-Site": "none"}), host=at)
    check("a page the user opened goes by way of craft's own step at the site's name",
          status == 302 and hdr(h, "Location") == "http://%s/__craft__/enter/%s?/page/basic?a=b" % (own, CODE), "%d %s" % (status, hdr(h, "Location")))
    for code, there in ((CODE, True), ("0" * 32, False)):
        status, _, body = request(door.port, "/__craft__/enter/%s?/page/basic?a=b" % code, dict(DOC, **{"User-Agent": FIREFOX_UA}), host=own)
        check("which is there only for the door's code" if there else "and not for any other", (b"location.replace(" in body) is there, body[:120])
        check("and keeps the # part" if there else "nor its page", (b"location.hash" in body) is there, body[-120:])
    status, h, _ = request(door.port, "/page/basic", dict(DOC, **{"User-Agent": CHROME_UA}), host="127.0.0.1:9")
    check("a browser that came by a tunnel's port is sent to the name at that port", hdr(h, "Location") == "http://%s:9/page/basic" % own.split(":")[0], h)
    for site in ("none", None):
        status, h, _ = request(door.port, "/page/basic?a=b", dict(DOC, **{"User-Agent": SAFARI_UA}, **mine, **({"Sec-Fetch-Site": site} if site else {})), host=own)
        check("Safari opened at the site's own name (Sec-Fetch-Site %s) goes back to 127.0.0.1" % (site or "missing"),
              status == 302 and hdr(h, "Location") == "http://%s/page/basic?a=b" % at, "%d %s" % (status, hdr(h, "Location")))
    check("and the site is never asked by any of them", app.seen == [], app.seen)
    _, h, _ = request(door.port, "/setcookie", {"User-Agent": CHROME_UA}, host=own)
    sets = hdr_all(h, "Set-Cookie")
    check("at its own name the site's cookies keep their names, and a script finds them",
          sorted(c.split("=")[0] for c in sets) == ["sid", "theme"] and all("domain" not in c.lower() for c in sets), sets)
    _, h, _ = request(door.port, "/setcookie-secure", {"User-Agent": CHROME_UA}, host=own)
    check("Secure, __Host- and __Secure- cookies among them",
          {"__Host-sid=abc; Path=/; Secure; HttpOnly", "__Secure-t=2; Path=/; Secure"} <= set(hdr_all(h, "Set-Cookie")), h)
    # Chrome's device mode names Safari from one request to the next.
    for browser, ua in (("Chrome", CHROME_UA), ("Chrome showing a phone", SAFARI_UA)):
        status, _, body = request(door.port, "/echo", {"User-Agent": ua, "Cookie": "sid=new; script=1"}, host=own)
        check("%s at the site's own name is served, every cookie passed on as it is" % browser,
              status == 200 and json.loads(body)["cookie"] == ["sid=new; script=1"], "%d %r" % (status, body[:120]))
    status, _, _ = request(door.port, "/echo", {"User-Agent": CHROME_UA}, host="craft-000000000000.localhost:%d" % door.port)
    check("another site's name is refused", status == 403, status)
    for browser, ua in (("Safari", SAFARI_UA), ("an embedded WebKit view", WEBVIEW_UA), ("a browser that does not say", None)):
        status, _, body = request(door.port, "/echo", dict(DOC, **({"User-Agent": ua} if ua else {}), **mine), host=at)
        check("%s stays at 127.0.0.1, and the site gets none of the user's cookies" % browser,
              status == 200 and json.loads(body)["cookie"] == [], "%d %r" % (status, body[:120]))
    door.stop()
    local = DoorProc("http://localhost:%d" % app.port)
    if need_door(local, "the door starts for a local site"):
        status, _, _ = request(local.port, "/echo", dict(DOC, **{"User-Agent": CHROME_UA}))
        check("the user's own app is never moved", status == 200, status)
        local.stop()
    six = socket.socket(socket.AF_INET6, socket.SOCK_STREAM)
    try:
        six.bind(("::1", 0))
    except OSError:
        print("skip\tno ::1 on this machine, so a program holding it is not tried", flush=True)
    else:
        six.listen(1)
        again = DoorProc("http://%s:%d" % (OUTSIDE, app.port))
        if need_door(again, "the door starts"):
            free = True
            try:
                with socket.socket(socket.AF_INET6, socket.SOCK_STREAM) as same:
                    same.bind(("::1", again.port))
            except OSError:
                free = False
            check("an open door leaves its port free on ::1, where Chrome on a Mac would wait for it", free)
            again.stop()
        sys.path.insert(0, SCRIPTS_DIR)
        import annotate_proxy
        taken = False
        try:
            annotate_proxy.start_door("http://" + OUTSIDE, six.getsockname()[1], None, None, 1, CODE).close()
        except OSError:
            taken = True
        check("a port another program holds on ::1 counts as taken", taken)
        with socket.socket() as four:
            check("and the door does not stay open there", four.connect_ex(("127.0.0.1", six.getsockname()[1])) != 0)
    six.close()
    app.stop()


def case_worker():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    # As browsers ask: a worker's own file, then a file a module worker imports.
    own = {"Service-Worker": "script", "Sec-Fetch-Dest": "serviceworker", "Accept-Encoding": "gzip, br",
           "If-None-Match": '"w1"'}
    imported = {"Sec-Fetch-Dest": "serviceworker"}
    status, h, body = request(door.port, "/worker.js", own)
    line = body[:-len(WORKER_JS)]
    check("a local app's worker keeps every byte of its script, after one line of craft's",
          status == 200 and body.endswith(WORKER_JS) and b"stopImmediatePropagation" in line and b"\n" not in line, body[:200])
    check("the worker script is never cached with the line in it",
          hdr(h, "Cache-Control") == "no-store" and hdr(h, "ETag") is None, h)
    _, _, again = request(door.port, "/worker.js", own)
    check("the worker script comes back the same each time, so the browser sees no new version", again == body, again[:200])
    _, _, body = request(door.port, "/worker.js", {"Service-Worker": "script"})
    check("an update check that names only Service-Worker, as older WebKit sends, gets the same bytes",
          bool(line) and body == line + WORKER_JS, body[:200])
    _, _, body = request(door.port, "/worker.js", imported)
    check("a file a module worker imports carries the line too", bool(line) and body == line + WORKER_JS, body[:200])
    _, h, body = request(door.port, "/worker-gz.js", own)
    check("a gzip worker script is opened and carries the line",
          body == line + WORKER_JS and hdr(h, "Content-Encoding") is None, body[:200])
    _, h, body = request(door.port, "/worker.js", {"Sec-Fetch-Dest": "script"})
    check("the same file loaded by a page is left alone", body == WORKER_JS and hdr(h, "ETag") == '"w1"', body[:200])
    # Firefox marks an imported file `script`, and adds Service-Worker when it checks it again.
    _, _, body = request(door.port, "/worker.js", {"Service-Worker": "script", "Sec-Fetch-Dest": "script"})
    check("Firefox's later check of an imported file gets the bytes it got first", body == WORKER_JS, body[:200])
    _, _, body = request(door.port, "/json", {"Service-Worker": "script", "Sec-Fetch-Dest": "empty"})
    check("a page's own fetch that names Service-Worker is left alone", body == JSON_BODY, body[:200])
    door.stop()
    app.stop()


def case_host_and_token():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    before = len(app.seen)
    status, _, _ = request(door.port, "/echo", host="evil.example:%d" % door.port)
    check("a foreign Host gets 403", status == 403, status)
    status, _, _ = request(door.port, "/echo", host="localhost.evil.example")
    check("a Host that only starts with localhost gets 403", status == 403, status)
    check("a refused Host never reaches the app", len(app.seen) == before, app.seen[before:])
    status, _, _ = request(door.port, "/echo", host="127.0.0.1:%d" % door.port)
    check("Host 127.0.0.1 is served", status == 200, status)
    secret = "/echo?token=x-SECRET-77&next=%2Fhome&a=b%20c"
    status, _, body = request(door.port, secret)
    seen = json.loads(body or b"{}")
    check("an address with ?token= reaches the app whole", seen.get("path") == secret, seen)
    status, _, body = request(door.port, "//double/slash?token=x-SECRET-77")
    seen = json.loads(body or b"{}")
    check("a path starting // reaches the app whole", seen.get("path") == "//double/slash?token=x-SECRET-77", seen)
    request(door.port, "/__craft__/hello?token=x-SECRET-77")
    s = socket.create_connection(("127.0.0.1", door.port))
    s.sendall(b"GET /sse?token=x-SECRET-77 HTTP/1.1\r\nHost: localhost:%d\r\n\r\n" % door.port)
    s.recv(100)
    s.close()
    s = socket.create_connection(("127.0.0.1", door.port))
    s.sendall(b"GET /half-length?token=x-SECRET-77 HTTP/1.1\r\nHost: localhost:%d\r\n\r\n" % door.port)
    s.close()
    s = socket.create_connection(("127.0.0.1", door.port))
    s.sendall(b"GET /echo?token=x-SECRET-77 HTTP/1.1\r\nHost: localhost:%d\r\nContent-Length: 50\r\n\r\npart" % door.port)
    s.close()
    time.sleep(0.5)
    dead = DoorProc("http://localhost:%d" % free_port())
    if need_door(dead, "a door to a stopped app starts"):
        request(dead.port, "/page?token=x-SECRET-77", DOC)
        out = dead.output()
        check("a door to a stopped app prints nothing but its port", "SECRET" not in out and out.strip().startswith("PORT"), out[-300:])
    out = door.output()
    check("the door printed nothing but its port line", out.strip() == "PORT %d" % door.port, out[-300:])
    check("the token appears in no output", "SECRET" not in out, out[-300:])
    app.stop()


def case_down():
    port = free_port()
    door = DoorProc("http://localhost:%d" % port)
    if not need_door(door, "the door starts"):
        return
    sentence = ("Craft can't reach http://localhost:%d. Start the app, then reload this page." % port).encode()
    status, h, body = request(door.port, "/", DOC)
    check("an app that is down gives 502", status == 502, status)
    check("the 502 page carries the exact sentence", sentence in body, body[:300])
    status, _, body = request(door.port, "/api/data", {"Sec-Fetch-Dest": "empty"})
    check("a fetch to an app that is down gives 502 with the sentence", status == 502 and sentence in body, body[:300])
    got = answer(door.port, "/events", {"Sec-Fetch-Dest": "empty", "Accept": "text/event-stream"})
    check("an event stream from an app that is down hangs up, so the browser tries again", got == "hung up", got)
    app = App(port=port)
    status, _, body = request(door.port, "/echo")
    check("once the app is up the same door works", status == 200 and b'"/echo"' in body, "%d %r" % (status, body[:100]))
    door.stop()
    app.stop()


def case_policy():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    status, h, body = request(door.port, "/policy", DOC)
    names = [k.lower() for k, _ in h]
    for name in ("content-security-policy-report-only", "strict-transport-security", "x-frame-options"):
        check("%s is dropped from the answer" % name, name not in names, names)
    check("the page's own policy gives way to the door's: only the door's pages may frame it",
          hdr_all(h, "Content-Security-Policy") == ["frame-ancestors 'self'"], h)
    check("other headers stay", hdr(h, "X-Keep") == "yes", h)

    class Metas(html.parser.HTMLParser):
        def __init__(self):
            super().__init__()
            self.csp = 0

        def handle_starttag(self, tag, attrs):
            if tag == "meta" and any(k == "http-equiv" and (v or "").strip().lower() == "content-security-policy" for k, v in attrs):
                self.csp += 1
    parser = Metas()
    parser.feed(body.decode("utf-8", "replace"))
    check("a page arriving with its policy in a meta tag split across two reads gets the snippet",
          body.count(SNIPB) == 1 and body.startswith(b"<!doctype html><html><head>" + SNIPB), body[:120])
    check("the meta policy is switched off", parser.csp == 0, body[:200])
    check("text in the body that spells the policy is left alone",
          b'<p>http-equiv="Content-Security-Policy" is how it is spelled</p>' in body, body[-160:])
    _, h, _ = request(door.port, "/policy-json")
    check("and so does a policy on a non-page answer", hdr_all(h, "Content-Security-Policy") == ["frame-ancestors 'self'"], h)
    door.stop()
    app.stop()


def case_reserved_and_close():
    app = App()
    door = DoorProc("http://localhost:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    status, _, body = request(door.port, "/__craft__/hello?code=z")
    check("a request under /__craft__/ is answered by the reserved handler",
          status == 200 and body == b"reserved /__craft__/hello", "%d %r" % (status, body[:80]))
    check("a request under /__craft__/ never reaches the app", app.last("/__craft__") is None, app.seen[-1:])
    keep = socket.create_connection(("127.0.0.1", door.port), timeout=3)
    keep.sendall(b"GET /echo HTTP/1.1\r\nHost: localhost:%d\r\n\r\n" % door.port)
    read_head(keep)
    check("close is acknowledged", door.send("close") == "CLOSED")
    refused = False
    try:
        socket.create_connection(("127.0.0.1", door.port), timeout=2).close()
    except OSError:
        refused = True
    check("a closed door takes no new connection", refused)
    # The first answer's body may still be unread; read to the end of the
    # connection and count the answers that came.
    rest, gone = b"", False
    try:
        keep.sendall(b"GET /echo HTTP/1.1\r\nHost: localhost:%d\r\n\r\n" % door.port)
        keep.settimeout(2)
        while True:
            piece = keep.recv(4096)
            if not piece:
                gone = True
                break
            rest += piece
    except socket.timeout:
        gone = False
    except OSError:
        gone = True
    check("a closed door drops a connection it was holding, answering nothing more",
          gone and b"HTTP/1.1 " not in rest, rest[:120])
    keep.close()
    door.stop()
    app.stop()


def case_non_latin():
    app = App()
    door = DoorProc("http://пример.test:%d" % app.port)
    if not need_door(door, "the door starts"):
        return
    real, own = "http://xn--e1afmkfd.test:%d" % app.port, "http://localhost:%d" % door.port
    status, _, body = request(door.port, "/echo", {"Origin": own, "Referer": own + "/page"})
    seen = json.loads(body) if status == 200 else {"status": status}
    check("the site is sent its own name as a browser writes it, in Host, Origin and Referer",
          [seen.get("host"), seen.get("origin"), seen.get("referer")] == [real[len("http://"):], real, real + "/page"], seen)
    _, h, _ = request(door.port, "/moved-to?" + real + "/next")
    check("its redirect to its own full address stays on the door", hdr(h, "Location") == own + "/next", hdr(h, "Location"))
    door.stop()
    app.stop()
    sys.path.insert(0, SCRIPTS_DIR)
    import annotate_proxy
    # What Chrome's own new URL(...).hostname gives for each.
    names = {"ПРИМЕР.test": "xn--e1afmkfd.test", "bücher.test": "xn--bcher-kva.test", "faß.test": "xn--fa-hia.test",
             "βόλος.test": "xn--nxasmm1c.test", "例え。テスト": "xn--r8jz45g.xn--zckzah", "e\u0301.test": "xn--9ca.test",
             "under_score.test": "under_score.test", "xn--e1afmkfd.test": "xn--e1afmkfd.test",
             "ΟΔΟΣ-ΑΘΗΝΑ.gr": "xn----zlbajrf0bkb4b.gr", "𝐄xample.com": "example.com", "❤\ufe0f.ws": "xn--qei.ws",
             "J\u030c.test": "xn--ska.test"}
    wrong = {n: annotate_proxy.Site("http://" + n).host for n, want in names.items()
             if annotate_proxy.Site("http://" + n).host != want}
    check("each name is written as a browser writes it, ß and a capital Σ at a word's end included", not wrong, wrong)


def case_https_proxy():
    """A CONNECT relay standing in for the user's HTTPS_PROXY, and an app of its
    own for HTTP_PROXY, which is asked for the whole address."""
    app, plain = App(), App()
    connects = []
    relay = socket.socket()
    relay.bind(("127.0.0.1", 0))
    relay.listen(8)

    def serve():
        while True:
            try:
                c, _ = relay.accept()
            except OSError:
                return
            threading.Thread(target=tunnel, args=(c,), daemon=True).start()

    def tunnel(c):
        head = read_head(c)
        target = head.split(b" ")[1].decode()
        connects.append(target)
        port = int(target.rsplit(":", 1)[1])
        u = socket.create_connection(("127.0.0.1", port))
        c.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
        socks = [c, u]
        while True:
            r, _, _ = select.select(socks, [], [], 5)
            if not r:
                break
            done = False
            for s in r:
                data = s.recv(65536)
                if not data:
                    done = True
                    break
                (u if s is c else c).sendall(data)
            if done:
                break
        c.close()
        u.close()
    threading.Thread(target=serve, daemon=True).start()
    target = "%s:%d" % (OUTSIDE, app.port)
    env = {"HTTPS_PROXY": "http://me:p%%40ss@127.0.0.1:%d" % relay.getsockname()[1],
           "HTTP_PROXY": "http://me:p%%40ss@127.0.0.1:%d" % plain.port}
    door = DoorProc("http://" + target, env=env)
    if need_door(door, "the door starts for an outside site"):
        status, _, body = request(door.port, "/echo?a=1")
        seen = json.loads(body) if status == 200 else {"status": status}
        check("an outside http site is asked of HTTP_PROXY by its whole address, with no tunnel",
              seen.get("path") == "http://%s/echo?a=1" % target and seen.get("host") == target and connects == [], [seen, connects])
        sent = dict(plain.seen[-1]["headers"]) if plain.seen else {}
        check("with the proxy's own sign-in", sent.get("Proxy-Authorization") == "Basic bWU6cEBzcw==", sent)
        sentence = ("Craft can't reach http://%s." % target).encode()
        for method, body in (("GET", None), ("POST", b"a=1")):
            asked = len(plain.seen)
            status, _, got = request(door.port, "/asks-sign-in", method=method, body=body)
            check("a %s the proxy wants a sign-in for is asked once and answered with the can't-reach page" % method,
                  status == 502 and sentence in got and len(plain.seen) == asked + 1, "%d %r" % (status, got[:120]))
        s = socket.create_connection(("127.0.0.1", door.port), timeout=3)
        s.sendall(b"GET /ws HTTP/1.1\r\nHost: localhost:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n" % door.port)
        check("its WebSocket goes through a tunnel on HTTPS_PROXY, as a browser's does",
              read_head(s).startswith(b"HTTP/1.1 101") and connects == [target], connects)
        inside = dict(app.last("/ws")["headers"]) if app.last("/ws") else {}
        check("and the site inside the tunnel is never sent the proxy's sign-in", inside and "Proxy-Authorization" not in inside, inside)
        s.close()
        door.stop()
    asked = len(plain.seen)
    del connects[:]
    for named in (OUTSIDE, target):
        excepted = DoorProc("http://" + target, env=dict(env, NO_PROXY=named))
        if need_door(excepted, "the door starts for a site NO_PROXY names"):
            status, _, body = request(excepted.port, "/echo")
            check("a site NO_PROXY names is asked directly, %s its port" % ("with" if ":" in named else "without"),
                  status == 200 and json.loads(body)["path"] == "/echo" and connects == [] and len(plain.seen) == asked, "%d %r" % (status, body[:120]))
            excepted.stop()
    silent = socket.socket()
    silent.bind(("127.0.0.1", 0))
    silent.listen(8)
    door = DoorProc("https://" + target, env={"HTTPS_PROXY": "http://127.0.0.1:%d" % silent.getsockname()[1]})
    if need_door(door, "the door starts behind a proxy that never answers"):
        try:
            status, _, _ = request(door.port, "/echo", timeout=4)
        except OSError as e:
            status = repr(e)
        check("a proxy that takes a CONNECT and never answers is given up on", status == 502, status)
        door.stop()
    silent.close()
    for scheme in ("http", "https"):
        # A sign-in for a proxy asked for over TLS: it may not go out in the clear.
        tls_env = {name: value.replace("http://", "https://") for name, value in env.items()}
        door = DoorProc("%s://%s" % (scheme, target), env=tls_env)
        if need_door(door, "the door starts behind an https proxy"):
            status, _, _ = request(door.port, "/echo")
            check("a proxy with an https address and a sign-in is sent nothing for an %s site" % scheme,
                  status == 502 and connects == [] and len(plain.seen) == asked, [status, connects, len(plain.seen) - asked])
            door.stop()
        asked = len(plain.seen)
        del connects[:]
    door = DoorProc("http://" + target, env={"HTTP_PROXY": "https://127.0.0.1:%d" % plain.port})
    if need_door(door, "the door starts behind an https proxy with no sign-in"):
        status, _, _ = request(door.port, "/echo")
        check("one with no sign-in is asked as before, in case it speaks plain http", status == 200 and len(plain.seen) == asked + 1, status)
        door.stop()
    asked = len(plain.seen)
    secure = DoorProc("https://" + target, env=env)
    if need_door(secure, "the door starts for an outside https site"):
        request(secure.port, "/echo")
        check("an outside https site goes through a tunnel on HTTPS_PROXY", connects == [target] and len(plain.seen) == asked, connects)
        secure.stop()
    local = DoorProc("http://localhost:%d" % app.port, env=env)
    if need_door(local, "the door starts for a local site"):
        before = list(connects)
        status, _, _ = request(local.port, "/echo")
        check("a local site never goes through a proxy", status == 200 and connects == before and len(plain.seen) == asked, connects)
        second = "/__craft__/via/%s/http/localhost:%d" % (CODE, app.port)
        got = [request(local.port, way + "/asks-sign-in")[::2] for way in ("", second)]
        check("a 407 of the app's own, or of a second local API, reaches the page as it is", got == [(407, b"proxy sign-in")] * 2, got)
        local.stop()
    relay.close()
    plain.stop()
    app.stop()


def case_https():
    cert, key = os.path.join(WORK, "cert.pem"), os.path.join(WORK, "key.pem")
    try:
        made = subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                               "-subj", "/CN=localhost", "-keyout", key, "-out", cert],
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    except OSError:
        made = False
    if not made:
        print("skip\tno openssl on this machine, so https sites are not tried", flush=True)
        return
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(cert, key)
    app = App(tls=tls)
    door = DoorProc("https://localhost:%d" % app.port)
    if need_door(door, "the door starts for a local https site"):
        status, _, body = request(door.port, "/page/basic", DOC)
        check("a local https site with a self-made certificate is served with the snippet",
              status == 200 and body == EXPECTED["/page/basic"], "%d %r" % (status, body[:120]))
        _, _, body = request(door.port, "/echo")
        seen = json.loads(body or b"{}")
        check("the local https app sees its own Host", seen.get("host") == "localhost:%d" % app.port, seen)
        s = socket.create_connection(("127.0.0.1", door.port))
        s.sendall(b"GET /unanswered HTTP/1.1\r\nHost: localhost:%d\r\n\r\n" % door.port)
        time.sleep(0.3)
        s.close()
        check("an https app that has not answered yet sees the browser leave", app.left.wait(3))
        door.stop()
    page_app = App()
    door = DoorProc("http://localhost:%d" % page_app.port)
    if need_door(door, "the door starts for an http site with an https API"):
        d = "http://localhost:%d" % door.port
        via = "/__craft__/via/%s/https/localhost:%d" % (CODE, app.port)
        for to, what in [("/landing", "a path"), ("//localhost:%d/landing" % app.port, "a // address")]:
            _, h, _ = request(door.port, via + "/moved-to?" + to, {"Origin": d})
            where = urljoin(d + via + "/moved-to", hdr(h, "Location") or "")
            check("an https API's redirect stays on its via address: %s" % what, where == d + via + "/landing", where)
        door.stop()
    page_app.stop()
    before = len(app.seen)
    outside = DoorProc("https://%s:%d" % (OUTSIDE, app.port))
    if need_door(outside, "the door starts for an outside https site"):
        sentence = ("Craft can't reach https://%s:%d. Start the app, then reload this page." % (OUTSIDE, app.port)).encode()
        status, _, body = request(outside.port, "/echo", DOC)
        check("an outside https site whose certificate does not check out gives 502 with the sentence",
              status == 502 and sentence in body, "%d %r" % (status, body[:200]))
        check("the outside https app is never sent the request", len(app.seen) == before, app.seen[before:])
        outside.stop()
    app.stop()


CASES = {name[5:]: fn for name, fn in globals().items() if name.startswith("case_")}

if __name__ == "__main__":
    CASES[sys.argv[1]]()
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
      skip) echo "  SKIP: $what" ;;
    esac
  done <<< "$out"
  if [ "$rc" -ne 0 ] || [ "$checks" -eq 0 ]; then
    assert_eq "the $name case ran to the end" "0" "$rc: $(tail -3 "$WORK/$name.stderr" | tr '\n' ' ')"
  fi
}

run_case stream "an endless event stream delivers its first event within a second, and a half-finished answer fails in the browser as it does direct"
run_case snippet "a page gets the snippet once, right after <head>, and keeps its doctype first"
run_case placement "a page with no head, a comment quoting <head>, or > inside an attribute still gets one snippet in the right place"
run_case bytes "a fetched HTML fragment, JSON, an image and an empty page body come back byte for byte"
run_case compression "a gzip page is opened and gets the snippet; a page compressed as br shows the sentence naming br"
run_case upgrade "an upgraded connection echoes bytes both ways and closes when either side does"
run_case memory "a 50 MB upload and a 50 MB download pass through without the process growing by 50 MB"
run_case early_answer "an upload the app answers or drops before reading it all is answered once, and a busy app is waited for"
run_case quiet "a stream that is quiet for longer than the socket timeout is not cut"
run_case host_origin "the app sees its own Host and Origin; a foreign Origin reaches it unchanged"
run_case redirect "a redirect to the site's own address stays on the door; one to another site is left alone"
run_case outside_cookies "an outside site never receives a cookie it did not set, and gets its own back under its own name"
run_case own_name "in Chrome and Firefox an outside site is moved to a name of its own, and nothing sent before the move reaches it"
run_case worker "a local app's service worker script opens with the line that keeps page loads off the worker"
run_case safari "a Safari request gets Secure cookies it can keep, a Chrome request gets them unchanged"
run_case via "via reaches a second local port with the site's Origin; refused with a wrong code, a foreign Origin, an outside target or an outside site"
run_case file "a file site refuses .., a link out of the folder and .env"
run_case host_and_token "a foreign Host gets 403; an address with ?token=x reaches the app whole and appears in no output"
run_case down "an app that is down gives 502 with the exact sentence, and works again once it is up"
run_case policy "policy headers are dropped and a policy in a meta tag is switched off"
run_case reserved_and_close "requests under /__craft__/ go to the reserved handler, and a closed door stops answering"
run_case non_latin "a site with a non-Latin name is asked for by the name a browser sends"
run_case https_proxy "outside sites go through the proxy a browser would use, spoken to as a browser does; local ones never do"
run_case https "https to a local site skips certificate checks; to an outside site it does not"

finish_tests

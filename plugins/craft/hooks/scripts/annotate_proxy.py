"""annotate_proxy.py - a door: one local address standing in front of one site.

A door listens on 127.0.0.1 and passes every request through to its site (the
app's real address) so that neither the browser nor the app can tell the
difference, with these exceptions:

  - A page (a text/html answer to a request the browser makes for a document or
    an iframe) gets the snippet the caller supplies placed right after its
    leading comments, doctype, <html> and <head> tags, and is answered
    Cache-Control: no-store, so a cached copy never carries an old run. Any
    other text/html answer is no-store too, its body untouched, so the browser
    never opens a kept copy that has no snippet.
  - Every file of a local app's service worker gets one line at the top, so
    top-level page loads and the sheet's own requests come to the door instead
    of the worker; it is answered no-store too.
    An outside site, and a page served from a file, get no service worker.
  - Page policies that could stop the snippet talking to its own address are
    dropped: the Content-Security-Policy headers, Strict-Transport-Security and
    X-Frame-Options, and a policy in a <meta http-equiv> tag is switched off.
    One of the door's own takes their place: only its own pages may frame a page.
  - Host, and an Origin or Referer naming the door, become the site's; a
    Location naming the site becomes the door's, and a redirect inside a
    forwarded API (below) stays on its via address.
  - An outside site is moved to a name of its own on this machine, so its
    cookies never meet those of the user's apps or of another site. Only in a
    browser known to keep such names apart; in any other it stays at 127.0.0.1,
    where every port shares one cookie jar: there its cookies are kept under a
    craft_<port>_ name and it receives only those.
    Safari (WebKit) refuses Secure and __Host-/__Secure- cookies over http, so
    for Safari those are made keepable on the way out and restored on the way in.
  - Everything under /__craft__/ is answered by the caller's reserved handler,
    except /__craft__/via/<code>/<scheme>/<host:port>/<path>, which forwards a
    page's call to another local port with the site's Origin, so an API that
    allows only the app's own address still answers the page, its
    own redirects included.

Bodies stream both ways and are never held whole; an answer that goes quiet is
never cut, and one the app cuts short is cut short for the browser too. An
Upgrade (WebSocket) request is passed as raw bytes both ways. Nothing is ever
logged: addresses can carry sign-in secrets after their `?`.

A file: site serves the folder it names at its own disk path, so relative links
resolve, and never a file outside it or a name starting with a dot.

Imported by the listener (snake_case for that reason). Python 3.9, standard
library only.
"""

import errno
import hashlib
import hmac
import html
import ipaddress
import mimetypes
import os
import posixpath
import re
import select
import socket
import socketserver
import ssl
import threading
import unicodedata
import zlib
from base64 import b64encode
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from types import SimpleNamespace
from urllib.parse import quote, unquote, urljoin, urlsplit, urlunsplit
from urllib.request import getproxies_environment, proxy_bypass_environment

RESERVED_PREFIX = "/__craft__/"
VIA_PREFIX = "/__craft__/via/"
ENTER_PREFIX = "/__craft__/enter/"
# Goes on to the address after the first ?, as a page of the site's own name.
ENTER_PAGE = ('<!doctype html><meta name="referrer" content="no-referrer"><title>craft</title>'
              '<script>location.replace(location.origin + location.search.slice(1) + location.hash)</script>')
RECV_BYTES = 65536
MAX_LINE = 65536
MAX_HEADERS = 256
# How much of a page may be held while the door looks for where the snippet
# goes, or waits for the rest of a tag; past it the page is let through as is.
MAX_HELD = 256 * 1024
# The first line of every service worker file a local app serves. A page load
# then comes to the door, not through the worker or its saved copy, so it gets
# the snippet; so do the sheet's own requests, which a worker that saves
# everything would answer from an old copy. The worker handles the rest: frames,
# and the page's calls through via. Chrome runs listeners in the order they were
# added, and a module worker runs its imports first, so each file carries the
# line. Firefox does not mark those imports, and there the `true` puts the
# line's listener ahead of theirs.
WORKER_LINE = (b"self.addEventListener('fetch', function (e) { if (e.request.destination === 'document' || "
               b"/^\\/__craft__\\/(?!via\\/)/.test(new URL(e.request.url).pathname)) e.stopImmediatePropagation(); }, true);")

LOCAL_NAMES = ("127.0.0.1", "localhost")
DEFAULT_PORTS = {"http": 80, "https": 443}
POLICY_HEADERS = frozenset((
    "content-security-policy", "content-security-policy-report-only",
    "strict-transport-security", "x-frame-options",
))
FRAME_POLICY = ("Content-Security-Policy", "frame-ancestors 'self'")
HOP_HEADERS = frozenset((
    "connection", "keep-alive", "proxy-connection", "proxy-authorization", "proxy-authenticate",
    "te", "trailer", "transfer-encoding", "upgrade",
))
NO_BODY_STATUSES = (204, 304)
SAFARI_RENAMES = (("__Host-", "__craft_host_"), ("__Secure-", "__craft_secure_"))
CRAFT_COOKIE = re.compile(r"^craft_[0-9]+_")
HOST_PORT_SUFFIX = re.compile(r":[0-9]+$")
# What a browser leaves out of a host name: marks that show nothing of their own,
# such as the one a Mac types after a heart.
HOST_DROPPED = re.compile("[\u00ad\u034f\u115f\u1160\u17b4\u17b5\u180b-\u180f\u200b\u2060-\u2064\u206a-\u206f\u3164"
                          "\ufe00-\ufe0f\ufeff\uffa0\U0001bca0-\U0001bca3\U0001d173-\U0001d17a\U000e0100-\U000e01ef]")
META_POLICY = re.compile(rb"(http-equiv\s*=\s*[\"']?\s*)(content-security-policy)", re.I)
RAWTEXT_TAGS = (b"script", b"style", b"title", b"textarea", b"xmp", b"noscript", b"noembed", b"noframes", b"iframe")
SPACE = b" \t\r\n\f"
BOM = b"\xef\xbb\xbf"


class CutShort(Exception):
    """A body ended before its framing said it would."""


class BrowserGone(Exception):
    """The browser hung up while the door was waiting on the app."""


class Refused(Exception):
    """The upstream could not be reached or did not answer like HTTP."""


# ---------------------------------------------------------------- addresses

def host_is_local(header, names=LOCAL_NAMES):
    """True when a Host header names this machine: 127.0.0.1 or localhost, any
    case, with an optional :port, or whatever names says instead. A browser sends the page's own host, so a
    rebound name (evil.example resolving to 127.0.0.1) never matches."""
    if not header:
        return False
    return HOST_PORT_SUFFIX.sub("", header.strip().lower()) in names


def name_is_local(host):
    """True when a site's host name is this machine."""
    host = (host or "").strip("[]").lower()
    if host == "localhost" or host.endswith(".localhost"):
        return True
    try:
        return ipaddress.ip_address(host).is_loopback
    except ValueError:
        return False


def ascii_host(netloc):
    """The host of an address's netloc as a browser sends it: a part outside
    ASCII in its xn-- form. Python's own ways turn some letters into others,
    which names another site: its idna codec ß into ss, and lower() on a whole
    word, urlsplit's hostname included, a capital Σ at its end into ς."""
    host = HOST_DROPPED.sub("", re.sub(r":[0-9]*$", "", netloc.rpartition("@")[2]).strip("[]"))
    host = "".join(c.lower() for c in unicodedata.normalize("NFKC", host)).replace("\u3002", ".")
    # Again after lowercasing: a mark may join a small letter and no capital.
    host = unicodedata.normalize("NFC", host)
    return ".".join(part if part.isascii() else "xn--" + part.encode("punycode").decode("ascii")
                    for part in host.split("."))


def origin_tuple(url, default_scheme=None):
    """(scheme, host, port) of an absolute or protocol-relative address, or None."""
    try:
        parts = urlsplit(url)
        scheme = (parts.scheme or default_scheme or "").lower()
        host = parts.hostname
        port = parts.port
    except ValueError:
        return None
    if not parts.netloc or not host or scheme not in DEFAULT_PORTS:
        return None
    return scheme, ascii_host(parts.netloc), port or DEFAULT_PORTS[scheme]


def after_netloc(url):
    """The part of an absolute or protocol-relative address after its host."""
    parts = urlsplit(url)
    start = url.index("//") + 2 + len(parts.netloc)
    return url[start:]


def browser_join(base, address):
    """Where a browser at base goes for address. urljoin finds the host; the
    path is a browser's: a backslash is a slash, %2e is a dot, a .. never climbs
    above the root, and an empty segment is kept. An address that names no place
    to go is returned as written: guessing one, or failing here, makes the
    browser send its request again."""
    slashed = re.sub(r"^[^?#]+", lambda m: m.group().replace("\\", "/"), address)
    try:
        joined, named = urlsplit(urljoin(base, slashed)), urlsplit(slashed)
    except ValueError:
        return address
    # Without a host, another scheme's address is the browser's to read.
    no_host = not named.netloc and (named.scheme not in ("", urlsplit(base).scheme)
                                    or re.match(r"(https?:)?//", slashed, re.I))
    if not address or no_host or joined.scheme not in DEFAULT_PORTS:
        return address
    path = named.path
    if not named.netloc and not path.startswith("/"):
        asked = urlsplit(base).path
        path = asked[:asked.rindex("/") + 1] + path if path else asked
    kept = []
    segments = path.split("/")[1:]
    for i, segment in enumerate(segments):
        dots = re.sub("%2e", ".", segment, flags=re.I)
        if dots not in (".", ".."):
            kept.append(segment)
            continue
        if dots == "..":
            del kept[-1:]
        if i == len(segments) - 1:
            kept.append("")
    # An empty ? drops the base's query, where urljoin keeps it.
    query = named.query if "?" in slashed.partition("#")[0] else joined.query
    return urlunsplit(joined._replace(path="/" + "/".join(kept), query=query))


class Site:
    """The address a door stands in front of."""

    def __init__(self, site):
        self.given = site
        parts = urlsplit(site)
        self.scheme = parts.scheme.lower()
        if self.scheme == "file":
            folder = unquote(parts.path) or "/"
            self.folder = folder.rstrip("/") or "/"
            self.real = os.path.realpath(self.folder)
            self.local = True
            self.own_name = None
            self.origin = "file://" + quote(self.folder)
            return
        if self.scheme not in DEFAULT_PORTS or not parts.hostname:
            raise ValueError("a site is an http, https or file address")
        self.host = ascii_host(parts.netloc)
        self.port = parts.port or DEFAULT_PORTS[self.scheme]
        shown = "[%s]" % self.host if ":" in self.host else self.host
        self.host_header = shown if self.port == DEFAULT_PORTS[self.scheme] else "%s:%d" % (shown, self.port)
        self.origin = "%s://%s" % (self.scheme, self.host_header)
        # The same address with the name as it was typed.
        self.typed = "%s://%s" % (self.scheme, self.host_header.replace(self.host, parts.hostname, 1))
        self.local = name_is_local(self.host)
        self.tuple = (self.scheme, self.host, self.port)
        # An outside site's own name on this machine, the same at every opening.
        known = hashlib.sha256(self.origin.encode("ascii")).hexdigest()[:12]
        self.own_name = None if self.local else "craft-%s.localhost" % known


# ---------------------------------------------------------------- cookies

def is_safari(user_agent):
    """WebKit without Blink. Chrome's User-Agent names Safari too, so the test
    is the absence of Chrome."""
    ua = user_agent or ""
    return "AppleWebKit/" in ua and "Chrome/" not in ua and "Chromium/" not in ua


def keeps_names_apart(user_agent):
    """True for the engines of Chrome and Firefox: they open every .localhost
    name themselves and give each its own cookies. WebKit shares cookies between
    those names and localhost, and before macOS 26 cannot open them. A browser
    that does not say what it is counts as not known."""
    ua = user_agent or ""
    return "Chrome/" in ua or "Chromium/" in ua or ("Gecko/" in ua and "Firefox/" in ua)


def cookie_out(value, local, door_port, safari):
    """A Set-Cookie value as the browser at the door should keep it."""
    parts = value.split(";")
    name, eq, rest = parts[0].strip().partition("=")
    attrs = [p.strip() for p in parts[1:] if p.strip()]
    kept = [a for a in attrs if a.split("=", 1)[0].strip().lower() != "domain"]
    if safari:
        kept = [a for a in kept if a.split("=", 1)[0].strip().lower() != "secure"]
    new_name = name
    if not local:
        new_name = "craft_%d_%s" % (door_port, name)
    elif safari:
        for real, kept_as in SAFARI_RENAMES:
            if name.startswith(real):
                new_name = kept_as + name[len(real):]
    if new_name == name and kept == attrs:
        return value
    return "; ".join([new_name + eq + rest] + kept)


def cookie_in(value, local, door_port, safari):
    """A Cookie value as the site should receive it, or None for no cookies."""
    pairs = [p.strip() for p in value.split(";") if p.strip()]
    out = []
    prefix = "craft_%d_" % door_port
    for pair in pairs:
        name, eq, rest = pair.partition("=")
        if not local:
            if name.startswith(prefix):
                out.append(name[len(prefix):] + eq + rest)
            continue
        if CRAFT_COOKIE.match(name):
            continue
        if safari:
            for real, kept_as in SAFARI_RENAMES:
                if name.startswith(kept_as):
                    name = real + name[len(kept_as):]
        out.append(name + eq + rest)
    if not out:
        return None
    return value if out == pairs else "; ".join(out)


# ---------------------------------------------------------------- page rewriting

def tag_end(buf, start):
    """Index just past the > closing the tag opened at start, honoring quoted
    attribute values; None when the tag is not complete yet."""
    i, n, quote_char = start + 1, len(buf), None
    while i < n:
        c = buf[i:i + 1]
        if quote_char:
            if c == quote_char:
                quote_char = None
        elif c in (b'"', b"'"):
            quote_char = c
        elif c == b">":
            return i + 1
        i += 1
    return None


def tag_name(buf, start):
    """The lowercased name of the tag opened at start (after < or </)."""
    i = start + (2 if buf[start + 1:start + 2] == b"/" else 1)
    j = i
    while j < len(buf) and (buf[j:j + 1].isalnum() or buf[j:j + 1] == b"-"):
        j += 1
    return buf[i:j].lower(), j


class PageRewriter:
    """Streams a page through, adding the snippet once and switching off a
    policy in a <meta http-equiv> tag in the head.

    The snippet goes after the leading run of comments, doctype, <html> and
    <head>, matched in sequence from the start of the document, so a comment
    or script quoting <head> is never taken for it. Only the bytes that cannot
    be judged yet (an unfinished tag or comment) are held back.
    """

    def __init__(self, snippet):
        self.snippet = snippet
        self.buf = b""
        self.started = False
        self.inserted = False
        self.seen_html = False
        self.seen_head = False
        self.rawtext = None
        self.done = False

    def feed(self, data):
        if self.done:
            return data
        self.buf += data
        out = []
        pos = self._run(out)
        self.buf = self.buf[pos:]
        if not self.done and len(self.buf) > MAX_HELD:
            if not self.inserted:
                out.append(self.snippet)
                self.inserted = True
            out.append(self.buf)
            self.buf = b""
            self.done = True
        return b"".join(out)

    def finish(self):
        out = []
        if not self.inserted and (self.buf or self.started):
            out.append(self.snippet)
        out.append(self.buf)
        self.buf = b""
        self.done = True
        return b"".join(out)

    def _insert(self, out):
        out.append(self.snippet)
        self.inserted = True

    def _run(self, out):
        buf = self.buf
        pos = 0
        if not self.started:
            if len(buf) < len(BOM) and BOM.startswith(buf):
                return 0
            self.started = True
            if buf.startswith(BOM):
                out.append(BOM)
                pos = len(BOM)
        while not self.done:
            if not self.inserted:
                step = self._lead(buf, pos, out)
            else:
                step = self._head(buf, pos, out)
            if step is None:
                return pos
            pos = step
        out.append(buf[pos:])
        return len(buf)

    def _lead(self, buf, pos, out):
        """One step over the leading tokens: the position after it, or None to
        wait for more bytes. Inserts the snippet where the run ends."""
        n = len(buf)
        i = pos
        while i < n and buf[i:i + 1] in SPACE:
            i += 1
        out.append(buf[pos:i])
        wait = None if i == pos else i
        if n - i < 6:
            # Too little to tell a comment, doctype, <html> or <head> apart.
            return wait
        start = buf[i:i + 6].lower()
        if start.startswith(b"<!--"):
            end = buf.find(b"-->", i + 4)
            if end < 0:
                return wait
            out.append(buf[i:end + 3])
            return end + 3
        if start.startswith((b"<!", b"<?")):
            end = buf.find(b">", i)
            if end < 0:
                return wait
            out.append(buf[i:end + 1])
            return end + 1
        for name in (b"html", b"head"):
            seen = self.seen_head or (self.seen_html and name == b"html")
            if seen or not start.startswith(b"<" + name) or start[5:6] not in SPACE + b"/>":
                continue
            end = tag_end(buf, i)
            if end is None:
                return wait
            out.append(buf[i:end])
            if name == b"html":
                self.seen_html = True
            else:
                self.seen_head = True
                self._insert(out)
            return end
        self._insert(out)
        return i

    def _head(self, buf, pos, out):
        """One step over the head after the snippet: switches off a meta policy,
        and lets the rest through once the head ends."""
        n = len(buf)
        if self.rawtext is not None:
            close = b"</" + self.rawtext
            at = buf.lower().find(close, pos)
            if at < 0:
                keep = max(pos, n - len(close) + 1)
                out.append(buf[pos:keep])
                return None if keep == pos else keep
            out.append(buf[pos:at])
            self.rawtext = None
            return at
        lt = buf.find(b"<", pos)
        if lt < 0:
            out.append(buf[pos:])
            return None if n == pos else n
        out.append(buf[pos:lt])
        if n - lt < 4:
            return None if lt == pos else lt
        if buf.startswith(b"<!--", lt):
            end = buf.find(b"-->", lt + 4)
            if end < 0:
                return None if lt == pos else lt
            out.append(buf[lt:end + 3])
            return end + 3
        if buf[lt + 1:lt + 2] in (b"!", b"?"):
            end = buf.find(b">", lt)
            if end < 0:
                return None if lt == pos else lt
            out.append(buf[lt:end + 1])
            return end + 1
        closing = buf[lt + 1:lt + 2] == b"/"
        first = buf[lt + (2 if closing else 1):lt + (3 if closing else 2)]
        if not first.isalpha():
            out.append(b"<")
            return lt + 1
        end = tag_end(buf, lt)
        if end is None:
            return None if lt == pos else lt
        name, _ = tag_name(buf, lt)
        tag = buf[lt:end]
        if closing:
            out.append(tag)
            if name == b"head":
                self.done = True
            return end
        if name == b"body":
            out.append(tag)
            self.done = True
            return end
        if name == b"meta":
            tag = META_POLICY.sub(rb"\1x-craft-off-\2", tag)
        out.append(tag)
        if name in RAWTEXT_TAGS:
            self.rawtext = name
        return end


class Decoder:
    """Opens a gzip or deflate body as it streams."""

    def __init__(self, coding):
        self.coding = coding
        self.obj = zlib.decompressobj(16 + zlib.MAX_WBITS) if coding == "gzip" else None
        self.first = b""

    def feed(self, data):
        if self.obj is None:
            self.first += data
            if len(self.first) < 2:
                return []
            b0, b1 = self.first[0], self.first[1]
            wrapped = (b0 & 0x0F) == 8 and (b0 * 256 + b1) % 31 == 0
            self.obj = zlib.decompressobj(zlib.MAX_WBITS if wrapped else -zlib.MAX_WBITS)
            data, self.first = self.first, b""
        return self._drain(data)

    def _drain(self, data):
        pieces = []
        while data:
            piece = self.obj.decompress(data, RECV_BYTES)
            if piece:
                pieces.append(piece)
            data = self.obj.unconsumed_tail
        return pieces

    def finish(self):
        if self.obj is None or not self.obj.eof:
            raise CutShort()
        return []


# ---------------------------------------------------------------- reading and framing

class Upstream:
    """Reads the app's answer without ever timing out on a quiet stream, and
    notices the browser hanging up in the meantime."""

    def __init__(self, sock, watch):
        self.sock = sock
        self.watch = watch
        self.buf = b""

    def _fill(self):
        while True:
            pending = isinstance(self.sock, ssl.SSLSocket) and self.sock.pending()
            if not pending:
                socks = [self.sock] if self.watch is None else [self.sock, self.watch]
                readable, _, _ = select.select(socks, [], [])
                if self.sock not in readable:
                    try:
                        peeked = self.watch.recv(1, socket.MSG_PEEK)
                    except (BlockingIOError, socket.timeout, InterruptedError):
                        continue
                    except OSError:
                        raise BrowserGone()
                    if not peeked:
                        raise BrowserGone()
                    # The browser sent its next request early; stop watching.
                    self.watch = None
                    continue
            try:
                data = self.sock.recv(RECV_BYTES)
            except (ssl.SSLWantReadError, socket.timeout, BlockingIOError, InterruptedError):
                continue
            except OSError:
                data = b""
            self.buf += data
            return bool(data)

    def readline(self):
        while b"\n" not in self.buf:
            if len(self.buf) > MAX_LINE:
                raise Refused()
            if not self._fill():
                line, self.buf = self.buf, b""
                return line
        at = self.buf.index(b"\n") + 1
        line, self.buf = self.buf[:at], self.buf[at:]
        return line

    def read_some(self, limit):
        if not self.buf and not self._fill():
            return b""
        piece, self.buf = self.buf[:limit], self.buf[limit:]
        return piece


def body_pieces(readline, read_some, framing):
    """Yields the body's bytes as they arrive; raises CutShort when it ends
    before its framing said it would. framing is ("length", n), ("chunked",),
    ("close",) or ("none",)."""
    kind = framing[0]
    if kind == "none":
        return
    if kind == "length":
        left = framing[1]
        while left > 0:
            piece = read_some(min(left, RECV_BYTES))
            if not piece:
                raise CutShort()
            left -= len(piece)
            yield piece
        return
    if kind == "close":
        while True:
            piece = read_some(RECV_BYTES)
            if not piece:
                return
            yield piece
    while True:
        line = readline()
        if not line.endswith(b"\n"):
            raise CutShort()
        try:
            size = int(line.split(b";", 1)[0].strip(), 16)
        except ValueError:
            raise CutShort()
        if size == 0:
            while True:
                trailer = readline()
                if not trailer.endswith(b"\n"):
                    raise CutShort()
                if trailer in (b"\r\n", b"\n"):
                    return
        left = size
        while left > 0:
            piece = read_some(min(left, RECV_BYTES))
            if not piece:
                raise CutShort()
            left -= len(piece)
            yield piece
        if readline() not in (b"\r\n", b"\n"):
            raise CutShort()


def framing_of(headers, no_body=False):
    if no_body:
        return ("none",)
    coding = ",".join(v for k, v in headers if k.lower() == "transfer-encoding").lower()
    if coding.strip():
        return ("chunked",) if coding.split(",")[-1].strip() == "chunked" else ("close",)
    lengths = [v.strip() for k, v in headers if k.lower() == "content-length"]
    if lengths and all(x == lengths[0] for x in lengths) and lengths[0].isdigit():
        return ("length", int(lengths[0]))
    return ("close",)


def read_response_head(up, base=""):
    """(status, reason, headers) of the app's answer, after any 1xx but 101.
    base is open_upstream's: set when it was the user's proxy that was asked."""
    while True:
        line = up.readline()
        if not line:
            raise Refused()
        parts = line.decode("latin-1").rstrip("\r\n").split(" ", 2)
        if len(parts) < 2 or not parts[0].startswith("HTTP/") or not parts[1].isdigit():
            raise Refused()
        status = int(parts[1])
        reason = parts[2] if len(parts) > 2 else ""
        headers = []
        while True:
            line = up.readline()
            if not line.endswith(b"\n"):
                raise Refused()
            if line in (b"\r\n", b"\n"):
                break
            text = line.decode("latin-1").rstrip("\r\n")
            if text[:1] in (" ", "\t") and headers:
                headers[-1] = (headers[-1][0], headers[-1][1] + " " + text.strip())
                continue
            name, sep, value = text.partition(":")
            if sep and name.strip():
                headers.append((name.strip(), value.strip()))
            if len(headers) > MAX_HEADERS:
                raise Refused()
        if 100 <= status < 200 and status != 101:
            continue
        if status == 407 and base:
            # The proxy wants a sign-in, so the site was never reached, and
            # Chrome shows no page for this answer from any proxy but its own.
            raise Refused()
        return status, reason, headers


# ---------------------------------------------------------------- connecting

def open_upstream(scheme, host, port, local, timeout, upgrade=False):
    """(socket, base, sign_in) for a request to the site, through the user's
    proxy for an outside one, picked and spoken to as a browser does. https and
    a WebSocket get a tunnel. Plain http is asked of the proxy itself: base goes
    before the request's path and sign_in is a header line of its own. Both are
    empty for every other request."""
    proxy, sign_in = None, ""
    if not local and not proxy_bypass_environment("%s:%d" % (host, port)):
        proxies = getproxies_environment()
        # A browser tries the https proxy first for a WebSocket, ws: included.
        proxy = proxies.get("https") or proxies.get("http") if upgrade else proxies.get(scheme)
    if proxy:
        p = urlsplit(proxy if "://" in proxy else "http://" + proxy)
        if p.username and p.scheme != "http":
            # The door speaks no TLS or SOCKS to a proxy, and a sign-in meant for
            # one must not go out in the clear.
            raise Refused()
        sock = socket.create_connection((p.hostname, p.port or 80), timeout)
        name = "[%s]" % host if ":" in host else host
        target = "%s:%d" % (name, port)
        if p.username:
            pair = "%s:%s" % (unquote(p.username), unquote(p.password or ""))
            sign_in = "Proxy-Authorization: Basic %s\r\n" % b64encode(pair.encode("utf-8")).decode("ascii")
        if scheme == "http" and not upgrade:
            return sock, "http://" + (name if port == 80 else target), sign_in
        sock.sendall(("CONNECT %s HTTP/1.1\r\nHost: %s\r\n%s\r\n" % (target, target, sign_in)).encode("latin-1"))
        if answer_head(sock, "")[0] != 200:
            sock.close()
            raise Refused()
    else:
        sock = socket.create_connection((host, port), timeout)
    if scheme == "https":
        context = ssl.create_default_context()
        if local:
            # A local app's certificate is self-made more often than not.
            context.check_hostname = False
            context.verify_mode = ssl.CERT_NONE
        context.set_alpn_protocols(["http/1.1"])
        try:
            sock = context.wrap_socket(sock, server_hostname=host)
        except (OSError, ValueError):
            sock.close()
            raise
    return sock, "", ""


# ---------------------------------------------------------------- where a page lands

# A door stands in front of one origin, so a site that answers under its other
# name would send every page off the door: it is asked where it is first.
MAX_OPEN_HOPS = 5
REDIRECT_STATUSES = (301, 302, 303, 307, 308)


def other_name(url, target):
    """True when target is url's site under its other name: the same host with
    or without www., or https in place of http, never the other way."""
    here, there = origin_tuple(url), origin_tuple(target)
    if here is None or there is None or here == there:
        return False
    bare = [host[4:] if host.startswith("www.") else host for host in (here[1], there[1])]
    if bare[0] != bare[1]:
        return False
    if here[0] == there[0]:
        return here[2] == there[2]
    return (here[0], there[0]) == ("http", "https") and (here[2] == there[2] or (here[2], there[2]) == (80, 443))


def answer_head(sock, base):
    """read_response_head for an asking that must give up, by the socket's
    timeout: Upstream waits without limit. Unbuffered, so nothing after the head
    is taken: a tunnel's first bytes are still there for whoever reads next."""
    with sock.makefile("rb", 0) as answer:
        return read_response_head(SimpleNamespace(readline=lambda: answer.readline(MAX_LINE)), base)


def redirect_of(url, timeout):
    """The Location the page at url answers with, not followed; None when it
    answers anything else or not at all."""
    try:
        site = Site(url)
        path = quote(urlsplit(url).path or "/", safe="!$%&'()*+,/:;=@~")
        sock, base, sign_in = open_upstream(site.scheme, site.host, site.port, site.local, timeout)
    except (OSError, Refused, ValueError):
        return None
    try:
        sock.sendall(("GET %s HTTP/1.1\r\nHost: %s\r\n%sUser-Agent: Mozilla/5.0\r\nAccept: text/html\r\n"
                      "Connection: close\r\n\r\n" % (base + path, site.host_header, sign_in)).encode("latin-1"))
        status, _, headers = answer_head(sock, base)
    except (OSError, Refused, ValueError):
        return None
    finally:
        sock.close()
    if status not in REDIRECT_STATUSES:
        return None
    value = next((v for k, v in headers if k.lower() == "location"), None)
    # The header's own bytes, with anything an address cannot hold percent-encoded.
    return None if value is None else quote(value.encode("latin-1"), safe="!#$%&'()*+,/:;=?@[]~")


def landing(url, timeout):
    """Where the page at url (http or https, without its ? part) is served: url
    itself, or where its redirects reach the site's other name. A redirect within
    the site is looked past, and left to the browser when no other name follows."""
    at = url
    for _ in range(MAX_OPEN_HOPS):
        location = redirect_of(at.split("?", 1)[0], timeout)
        if location is None:
            break
        try:
            target = urljoin(at, location)
            if other_name(at, target):
                url = target
            elif origin_tuple(target) != origin_tuple(at):
                break
        except ValueError:
            break
        at = target
    return url


# ---------------------------------------------------------------- the door

class DoorServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, port, site, snippet_for, reserved, socket_timeout, code):
        self.site = site
        self.snippet_for = snippet_for
        self.reserved = reserved
        self.socket_timeout = socket_timeout
        self.code = code
        self.connections = set()
        self.connections_lock = threading.Lock()
        super().__init__(("127.0.0.1", port), DoorHandler)
        if site.own_name and self._taken_on_six():
            self.server_close()
            raise OSError(errno.EADDRINUSE, "another program has this port on ::1")

    def _taken_on_six(self):
        """True when another program has the port on ::1, which a browser tries
        first for a name: it would be shown in the site's place. Asked once and
        let go: while the port is held there unanswered, Chrome on a Mac waits
        0.3 seconds on every connection before it comes to 127.0.0.1."""
        try:
            with socket.socket(socket.AF_INET6, socket.SOCK_STREAM) as six:
                six.bind(("::1", self.server_address[1]))
        except OSError as error:
            # Any other error: this machine has no ::1 for a browser to try.
            return error.errno == errno.EADDRINUSE
        return False

    def server_bind(self):
        # HTTPServer.server_bind looks the name up in DNS, which can stall.
        socketserver.TCPServer.server_bind(self)
        self.server_name = "localhost"
        self.server_port = self.server_address[1]

    def handle_error(self, request, client_address):
        # A traceback could carry an address; nothing about a request is printed.
        pass


class Door:
    """A running door. port is where it listens; close() stops it and drops
    every connection it holds."""

    def __init__(self, server):
        self._server = server
        self.port = server.server_address[1]
        self.code = server.code
        self.site = server.site.origin
        self._thread = threading.Thread(target=server.serve_forever, daemon=True)
        self._thread.start()

    def close(self):
        self._server.shutdown()
        self._server.server_close()
        with self._server.connections_lock:
            held = list(self._server.connections)
        for conn in held:
            try:
                conn.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass


def start_door(site, port, snippet_for, reserved, socket_timeout, code):
    """Starts a door for site on 127.0.0.1:port (0 picks a free port) and
    returns it. Raises OSError when the port is taken."""
    server = DoorServer(port, Site(site), snippet_for, reserved, socket_timeout, code)
    return Door(server)


class DoorHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def setup(self):
        self.timeout = self.server.socket_timeout
        super().setup()
        with self.server.connections_lock:
            self.server.connections.add(self.connection)

    def finish(self):
        with self.server.connections_lock:
            self.server.connections.discard(self.connection)
        try:
            super().finish()
        except OSError:
            pass

    def log_message(self, format, *args):  # noqa: A002 - signature fixed by the base class
        pass

    def handle_one_request(self):
        """Every method goes to one place: the door passes them all through."""
        try:
            self.raw_requestline = self.rfile.readline(MAX_LINE + 1)
            if len(self.raw_requestline) > MAX_LINE:
                self.close_connection = True
                self._plain(414, "Request-URI Too Long")
                return
            if not self.raw_requestline:
                self.close_connection = True
                return
            if not self.parse_request():
                return
            self._serve()
            self.wfile.flush()
        except (OSError, ValueError, CutShort, BrowserGone):
            self.close_connection = True

    # -- answers the door makes itself

    def _plain(self, status, text, ctype="text/plain; charset=utf-8", close=False):
        body = text.encode("utf-8")
        self.send_response_only(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        if close:
            self.send_header("Connection", "close")
            self.close_connection = True
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _page(self, status, sentence):
        text = ('<!doctype html>\n<meta charset="utf-8">\n<title>Craft</title>\n<p>%s</p>\n'
                % html.escape(sentence, quote=False))
        self._plain(status, text, "text/html; charset=utf-8", close=True)

    def _unreachable(self, via, sent):
        """The app is down: a page saying so. A forwarded API, or any event
        stream, is hung up on instead, as it is without the door, so an
        EventSource tries again. A browser may also repeat any other request it
        is hung up on, so one that was sent and can change something is answered."""
        repeatable = not sent or self.command in ("GET", "HEAD")
        if repeatable and (via or "text/event-stream" in (self.headers.get("Accept") or "").lower()):
            self.close_connection = True
            return
        self._page(502, "Craft can't reach %s. Start the app, then reload this page." % self.server.site.origin)

    def _refuse(self):
        self._plain(403, "forbidden", close=True)

    # -- routing

    def _serve(self):
        host, own = self.headers.get("Host"), self.server.site.own_name
        self.at_own_name = host_is_local(host, (own,))
        if not self.at_own_name and not host_is_local(host):
            self._refuse()
            return
        words = self.requestline.split()
        target = words[1] if len(words) > 1 else ""
        if not target.startswith("/"):
            self._plain(400, "bad request", close=True)
            return
        # The port the browser asked for: a tunnel's may not be the door's own.
        port, came_from = self._door_tuple()[2], self.headers.get("Sec-Fetch-Site")
        if (self.at_own_name and self.command == "GET" and self._wants_page() and came_from in (None, "none")
                and is_safari(self.headers.get("User-Agent"))):
            # Safari shares its localhost cookies with this name: an address copied
            # into it goes back to 127.0.0.1, and nothing sent here to the site.
            self._redirect("http://127.0.0.1:%d%s" % (port, target))
            return
        if own and not self.at_own_name and keeps_names_apart(self.headers.get("User-Agent")):
            # Only a page load moves; nothing sent here goes on to the site.
            if self.command == "GET" and self._wants_page():
                # Firefox takes a page reached by this redirect for another site's
                # doing and holds back SameSite=Strict cookies. When the user opened
                # the address, and only then, the last step is the site's own.
                if came_from == "none":
                    target = ENTER_PREFIX + self.server.code + "?" + target
                self._redirect("http://%s:%d%s" % (own, port, target))
            else:
                self._refuse()
            return
        path, _, query = target.partition("?")
        site = self.server.site
        if path.startswith(VIA_PREFIX):
            self._via(target)
        elif self.at_own_name and hmac.compare_digest(path.encode("latin-1"), (ENTER_PREFIX + self.server.code).encode("latin-1")):
            self._plain(200, ENTER_PAGE, "text/html; charset=utf-8")
        elif path.startswith(RESERVED_PREFIX):
            self.server.reserved(self, path, query)
        elif (site.scheme == "file" or not site.local) and self._wants_worker():
            self._plain(404, "not found")
        elif site.scheme == "file":
            self._serve_file(path)
        else:
            self._forward(site.scheme, site.host, site.port, site.host_header, target, via="")

    def _door_tuple(self):
        host = self.headers.get("Host", "").strip().lower()
        match = HOST_PORT_SUFFIX.search(host)
        port = int(match.group(0)[1:]) if match else 80
        return "http", HOST_PORT_SUFFIX.sub("", host), port

    def _door_origin(self):
        return "http://" + self.headers.get("Host", "").strip().lower()

    def _via(self, target):
        """Forwards a page's call to another local port with the site's Origin."""
        site = self.server.site
        rest = target[len(VIA_PREFIX):]
        parts = rest.split("/", 3)
        if len(parts) < 3 or not site.local or site.scheme == "file":
            self._refuse()
            return
        code, scheme, hostport = parts[0], parts[1].lower(), parts[2]
        remainder = parts[3] if len(parts) > 3 else ""
        if "?" in hostport:
            hostport, _, tail = hostport.partition("?")
            remainder = "?" + tail
        if not hmac.compare_digest(code.encode("utf-8"), self.server.code.encode("utf-8")):
            self._refuse()
            return
        origin = self.headers.get("Origin")
        if origin is not None and origin_tuple(origin) != self._door_tuple():
            self._refuse()
            return
        host, sep, port_text = hostport.rpartition(":")
        if (scheme not in DEFAULT_PORTS or not sep or host.lower() not in LOCAL_NAMES
                or not port_text.isdigit() or not 0 < int(port_text) < 65536):
            self._refuse()
            return
        path = remainder if remainder.startswith("?") else "/" + remainder
        if path.startswith("?"):
            path = "/" + path
        self._forward(scheme, host.lower(), int(port_text), "%s:%s" % (host.lower(), port_text), path,
                      via=VIA_PREFIX + "/".join((code, scheme, hostport)))

    # -- passing a request through

    def _wants_page(self):
        if self.command == "HEAD":
            return False
        dest = self.headers.get("Sec-Fetch-Dest")
        if dest is not None:
            return dest.strip().lower() in ("document", "iframe")
        return "text/html" in (self.headers.get("Accept") or "").lower()

    def _wants_worker(self):
        """A service worker's own script, or a file a module worker imports. Where
        the browser says what a request is for, that decides: Service-Worker also
        comes with Firefox's later check of an imported file, which must get the
        bytes it got first, and can come with a page's own fetch. Older WebKit
        leaves Sec-Fetch-Dest out when it checks for a new version."""
        dest = self.headers.get("Sec-Fetch-Dest")
        if dest is not None:
            return dest.strip().lower() == "serviceworker"
        return (self.headers.get("Service-Worker") or "").strip().lower() == "script"

    def _request_head(self, host_header, path, via, changed, upgrade, body_framing, sign_in):
        site = self.server.site
        door = self._door_tuple()
        safari = is_safari(self.headers.get("User-Agent"))
        named = {t.strip().lower() for v in self.headers.get_all("Connection", []) for t in v.split(",")}
        lines = ["%s %s HTTP/1.1" % (self.command, path), "Host: " + host_header]
        for name, value in self.headers.items():
            low = name.lower()
            if low in HOP_HEADERS or low in named or low in ("host", "expect", "content-length"):
                continue
            if low == "origin":
                if via or origin_tuple(value) == door:
                    value = site.origin
            elif low == "referer":
                if origin_tuple(value) == door:
                    value = site.origin + after_netloc(value)
            elif low == "cookie":
                value = cookie_in(value, site.local or via or self.at_own_name, self.server.server_address[1], safari)
                if value is None:
                    continue
            elif changed and low == "accept-encoding":
                continue
            elif changed and low in ("if-none-match", "if-modified-since"):
                continue
            lines.append("%s: %s" % (name, value))
        if via and self.headers.get("Origin") is None:
            lines.append("Origin: " + site.origin)
        if changed:
            lines.append("Accept-Encoding: identity")
        if upgrade:
            lines.append("Connection: Upgrade")
            lines.append("Upgrade: " + self.headers.get("Upgrade", ""))
        else:
            lines.append("Connection: close")
            if body_framing[0] == "length" and (body_framing[1] or "Content-Length" in self.headers):
                lines.append("Content-Length: %d" % body_framing[1])
            elif body_framing[0] == "chunked":
                lines.append("Transfer-Encoding: chunked")
        return ("\r\n".join(lines) + "\r\n" + sign_in + "\r\n").encode("latin-1")

    def _forward(self, scheme, host, port, host_header, path, via):
        upgrade = (self.headers.get("Upgrade") is not None and "upgrade" in
                   {t.strip().lower() for v in self.headers.get_all("Connection", []) for t in v.split(",")})
        page = not via and not upgrade and self._wants_page()
        worker = self._wants_worker()
        if self.headers.get("Transfer-Encoding") is not None:
            body_framing = framing_of([("Transfer-Encoding", self.headers["Transfer-Encoding"])])
            if body_framing[0] != "chunked":
                self._plain(400, "bad request", close=True)
                return
        else:
            body_framing = framing_of([("Content-Length", self.headers.get("Content-Length", "0"))])
            if body_framing[0] != "length":
                self._plain(400, "bad request", close=True)
                return
        local = self.server.site.local or via
        try:
            sock, base, sign_in = open_upstream(scheme, host, port, local, self.server.socket_timeout, upgrade)
        except (OSError, Refused, ValueError):
            self._unreachable(via, sent=False)
            return
        try:
            self._send_request(sock, self._request_head(host_header, base + path, via, page or worker, upgrade,
                                                        body_framing, sign_in), body_framing)
            if upgrade:
                self._splice(sock)
                return
            self._relay_answer(sock, page, worker, via, "%s://%s%s" % (scheme, host_header, path), base)
        finally:
            try:
                sock.close()
            except OSError:
                pass

    def _send_request(self, sock, head, framing):
        """Sends the app a request. An app may answer and close before it has
        taken the whole body: the rest is read and dropped, because a browser
        that is hung up on mid-upload may miss the answer and send it all again."""
        def parts():
            yield head
            for piece in body_pieces(lambda: self.rfile.readline(MAX_LINE),
                                     lambda n: self.rfile.read1(n), framing):
                yield b"%x\r\n%s\r\n" % (len(piece), piece) if framing[0] == "chunked" else piece
            if framing[0] == "chunked":
                yield b"0\r\n\r\n"
        taking = True
        # The app sets the pace: one that is busy for a while is waited for.
        sock.settimeout(None)
        try:
            for part in parts():
                try:
                    if taking:
                        sock.sendall(part)
                except OSError:
                    taking = False
        except (CutShort, socket.timeout):
            # The browser stopped mid-upload: the app sees it stop too.
            self.close_connection = True
            raise CutShort()
        # Reading needs the limit back: over TLS a socket can look ready and hold
        # nothing for the door yet, and a browser that leaves must be noticed.
        sock.settimeout(self.server.socket_timeout)

    def _splice(self, sock):
        """Raw bytes both ways until either side closes."""
        self.close_connection = True
        browser = self.connection
        browser.setblocking(False)
        try:
            early = self.rfile.read1(RECV_BYTES) or b""
        except (BlockingIOError, OSError):
            early = b""
        finally:
            browser.settimeout(self.timeout)
        if early:
            sock.sendall(early)
        pair = {browser: sock, sock: browser}
        while True:
            pending = isinstance(sock, ssl.SSLSocket) and sock.pending()
            readable = [sock] if pending else select.select([browser, sock], [], [])[0]
            for side in readable:
                try:
                    data = side.recv(RECV_BYTES)
                except (ssl.SSLWantReadError, socket.timeout, BlockingIOError):
                    continue
                except OSError:
                    data = b""
                if not data:
                    for end in (browser, sock):
                        try:
                            end.shutdown(socket.SHUT_RDWR)
                        except OSError:
                            pass
                    return
                pair[side].sendall(data)

    def _location_out(self, value, status, via, upstream):
        """A Location as the browser at the door should have it. The site's own
        address becomes the door's; a redirect inside a forwarded API stays on
        its via address. Only a redirect: the page itself reads a 201's Location
        and calls it on the API, and that call comes through via anyway."""
        site = self.server.site
        door = self._door_origin()
        if via and status in REDIRECT_STATUSES:
            value = browser_join(upstream, value)
            if origin_tuple(value) == origin_tuple(upstream):
                return door + via + after_netloc(value)
        if origin_tuple(value, site.scheme) == site.tuple:
            return (door if not value.startswith("//") else door[len("http:"):]) + after_netloc(value)
        return value

    def _relay_answer(self, sock, page, worker, via, upstream, base):
        site = self.server.site
        up = Upstream(sock, self.connection)
        try:
            status, reason, headers = read_response_head(up, base)
        except Refused:
            self._unreachable(via, sent=True)
            return
        if status == 101:
            self._unreachable(via, sent=True)
            return
        no_body = self.command == "HEAD" or status in NO_BODY_STATUSES
        framing = framing_of(headers, no_body)
        ctype = next((v for k, v in headers if k.lower() == "content-type"), "")
        is_html = ctype.split(";")[0].strip().lower() == "text/html"
        rewrite = not no_body and (worker or page and is_html and status != 206)
        # A page the app's own code asked for has no snippet, and the browser
        # would open a kept copy of it without asking the door.
        unkept = rewrite or is_html and not via
        decoder = None
        if rewrite:
            codings = [c.strip().lower() for v in (v for k, v in headers if k.lower() == "content-encoding")
                       for c in v.split(",") if c.strip() and c.strip().lower() != "identity"]
            codings = ["gzip" if c == "x-gzip" else c for c in codings]
            if len(codings) == 1 and codings[0] in ("gzip", "deflate"):
                decoder = Decoder(codings[0])
            elif codings:
                unknown = next((c for c in codings if c not in ("gzip", "deflate")), ",".join(codings))
                self._page(502, "Craft can't add the comment sheet to this page: it is compressed as %s." % unknown)
                return
        safari = is_safari(self.headers.get("User-Agent"))
        out_headers = []
        for name, value in headers:
            low = name.lower()
            if low in POLICY_HEADERS or low in HOP_HEADERS:
                continue
            if low == "clear-site-data" and not site.local:
                continue
            if low == "set-cookie":
                value = cookie_out(value, site.local or via or self.at_own_name, self.server.server_address[1], safari)
            elif low == "location" and site.scheme != "file":
                value = self._location_out(value, status, via, upstream)
            if rewrite and low in ("content-length", "content-encoding", "etag", "last-modified"):
                continue
            if unkept and low in ("cache-control", "expires", "pragma"):
                continue
            if low == "content-length" and framing[0] not in ("length", "none"):
                continue
            out_headers.append((name, value))
        out_headers.append(FRAME_POLICY)
        chunked_out = not no_body and (rewrite or framing[0] != "length")
        if chunked_out and self.request_version < "HTTP/1.1":
            chunked_out = False
            self.close_connection = True
        if unkept:
            out_headers.append(("Cache-Control", "no-store"))
        if chunked_out:
            out_headers.append(("Transfer-Encoding", "chunked"))
        if self.close_connection:
            out_headers.append(("Connection", "close"))
        reason = reason.replace("\r", " ").replace("\n", " ")
        head = ["HTTP/1.1 %d %s" % (status, reason)] + ["%s: %s" % h for h in out_headers]
        self.wfile.write(("\r\n".join(head) + "\r\n\r\n").encode("latin-1"))
        rewriter = PageRewriter(self.server.snippet_for(site.given).encode("ascii")) if rewrite and page else None
        if rewrite and worker:
            self._emit(WORKER_LINE, chunked_out)
        try:
            for piece in body_pieces(up.readline, up.read_some, framing):
                pieces = decoder.feed(piece) if decoder else [piece]
                for one in pieces:
                    self._emit(rewriter.feed(one) if rewriter else one, chunked_out)
            if decoder:
                decoder.finish()
        except (CutShort, zlib.error):
            # Never end it cleanly: the browser must see the answer was cut.
            self.close_connection = True
            try:
                self.connection.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            return
        if rewriter:
            self._emit(rewriter.finish(), chunked_out)
        if chunked_out:
            self.wfile.write(b"0\r\n\r\n")
        if framing[0] == "close" and not chunked_out:
            self.close_connection = True

    def _emit(self, data, chunked):
        if not data:
            return
        self.wfile.write(b"%x\r\n%s\r\n" % (len(data), data) if chunked else data)

    # -- a file site

    def _serve_file(self, path):
        site = self.server.site
        if self.command not in ("GET", "HEAD"):
            self._plain(405, "method not allowed", close=True)
            return
        if path == "/" and site.folder != "/":
            self._redirect(quote(site.folder) + "/")
            return
        disk = posixpath.normpath(unquote(path))
        if "\x00" in disk:
            self._plain(404, "not found")
            return
        # A folder's address is answered with its index.html, so that is what the checks are for.
        if path.endswith("/") and os.path.isdir(disk):
            disk = posixpath.join(disk, "index.html")
        inside = site.folder.rstrip("/") + "/"
        if disk != site.folder and not disk.startswith(inside):
            self._plain(403, "forbidden")
            return
        real = os.path.realpath(disk)
        real_inside = site.real.rstrip("/") + "/"
        if real != site.real and not real.startswith(real_inside):
            self._plain(403, "forbidden")
            return
        below = disk[len(inside):].split("/") if disk != site.folder else []
        real_below = real[len(real_inside):].split("/") if real != site.real else []
        if any(part.startswith(".") for part in below + real_below if part):
            self._plain(403, "forbidden")
            return
        if os.path.isdir(real) and not path.endswith("/"):
            self._redirect(path + "/")
            return
        try:
            handle = open(real, "rb")
        except OSError:
            self._plain(404, "not found")
            return
        with handle:
            size = os.fstat(handle.fileno()).st_size
            # The name asked for says what a file is; a link's target may have any name.
            ctype = mimetypes.guess_type(disk)[0] or mimetypes.guess_type(real)[0] or "application/octet-stream"
            rewrite = ctype == "text/html" and self._wants_page()
            self.send_response_only(200)
            self.send_header("Content-Type", ctype + ("; charset=utf-8" if ctype.startswith("text/") else ""))
            self.send_header(*FRAME_POLICY)
            self.send_header("Cache-Control", "no-store")
            if rewrite:
                self.send_header("Transfer-Encoding", "chunked")
            else:
                self.send_header("Content-Length", str(size))
            self.end_headers()
            if self.command == "HEAD":
                return
            rewriter = PageRewriter(self.server.snippet_for(site.given).encode("ascii")) if rewrite else None
            while True:
                piece = handle.read(RECV_BYTES)
                if not piece:
                    break
                self._emit(rewriter.feed(piece) if rewriter else piece, rewrite)
            if rewriter:
                self._emit(rewriter.finish(), True)
                self.wfile.write(b"0\r\n\r\n")

    def _redirect(self, where):
        self.send_response_only(302)
        self.send_header("Location", where)
        self.send_header("Content-Length", "0")
        self.end_headers()

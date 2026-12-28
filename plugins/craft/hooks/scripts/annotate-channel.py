#!/usr/bin/env python3
"""annotate-channel.py - per-session capture listener for page annotations.

A page (often a file:// page, so a null origin) posts the pin set it wants
Claude to read. The listener keeps current.json, and that file only ever holds
one of two things:

  - the body of an explicit POST /pins, written wholesale, or
  - the cleared tombstone written by POST /clear.

No other request writes a pin. GET /events holds a text/event-stream
connection per page and POST /announce pushes a reload event down every held
stream; the stream registry lives in memory only and never touches the file. Nothing is merged: a write never reads the
prior file's pins, and the process remembers only the last sequence number it
wrote, so restarting it cannot bring back a set the user cleared.

Beside current.json the listener keeps history.jsonl, an append-only ledger of
every state it wrote (sets and tombstones, one JSON line each, in seq order).
Only the record writer reads it; wait, mockup and dial read current.json alone.

changes.jsonl is the change log, also append-only: each write appends one line
per pin added, edited or deleted (and one per clear), decided once against what
the log already holds, so a resent set adds nothing and a restarted listener
rebuilds that memory by folding the log. A SEND body may be the plain array or
{pins, deleted, probes}; probes are merged into probes.json before any state is
written so a reader woken by the log finds them.

GET /changes holds a stream like /events, in a registry of its own: /health does
not count it and /announce never reaches it. POST /sheet pushes a sheet-changed
event down it; the page answers with POST /applied, and GET /applied long-polls
for that report. GET /session.css serves the session's sheet.

A mockup's tweaks live in their own sheet, <session-dir>/live.css, never
session.css, because the same session may hold an annotate run's changes. A
baked page holds GET /events under its tab id and page and fetches GET
/live.css at load; POST /live sends it event: live on that stream, and it
answers on /applied with no run. Only a baked page's report counts for a live
job, and a baked page never answers for an annotate run's job.

Receipts: every page names its tab (view, an id the page keeps per browser tab),
its page and its run on /changes, on a SEND and on its report. A report counts
for a block key only when its run is the current run and its page is the page
of the pin that key names; when the tab that last sent that pin is connected,
only that tab counts. A key that is no pin takes the newest SEND of the run, or
any page of the run when the run has none. Which tab sent what, where each tab
is and its window size live in memory only, never in a file.

Dealt-with pins: a pin is true when the newest counted report holding a block
under its ts matched every rule, false when it did not, and true when a POST
/sheet body {"done": [ts, ...]} names it. A report for a change sent before the
pin last got new words says nothing, and an edited or withdrawn pin leaves. The
whole object goes down every /events and /changes stream as "event: done", at
each change and to each stream as it connects, and is kept in done.json.

GET /overlay.js serves the overlay script. The listener holds no copy of it:
every request reads the one fence in commands/references/annotate-overlay.md,
so an edit or a plugin update is served on the next load.

Every route refuses (403, the allow-origin header kept, connection closed) a
request whose `code` query value is not the one in <session-dir>/session-code or
whose Host is not 127.0.0.1 or localhost; the CORS preflight is checked for
Host alone. A request with Transfer-Encoding is answered 411, and a connection
that stalls longer than --socket-timeout is closed.

Usage: annotate-channel.py --dir <session-dir> [--socket-timeout SECONDS]
       annotate-channel.py --print-overlay
       annotate-channel.py --print-clear

--print-overlay writes the same bytes /overlay.js serves to stdout and exits;
it is how the bake command reads the fence without a second parser.
--print-clear does the same for the annotate-clear fence, so the CI browser
probe reads the canonical clear through the one fence reader.

Doors: POST /door opens a door (annotate_proxy.py) for a site, a local address
standing in front of the user's app inside this same process, and every page it
serves carries a snippet that loads the sheet from that address. Doors are kept
in <session-dir>/proxy.json (site, port, code, flow; mode 0600) and reopened on
their old ports when the listener restarts. Under /__craft__/ a door serves the
page routes above with the door's own code and no allow-origin header; the
commands' routes (/sheet, /announce, /door, /doors/*) answer only here.
POST /doors/reload tells every door page to reload (a run began) and POST
/doors/close sends them back to the real site, then closes the doors.

The hidden copy: a browser of craft's own (playwright-cli, driven by
annotate-run.sh) shows each change before the user's page gets it. Its name,
tab id and key are in <session-dir>/look.json, written by annotate-run.sh.
/__craft__/look on a door marks the browser's tab as the hidden copy and sends
it on to the page; that tab draws nothing, sends no pins and its reports never
count as a receipt. GET /look/target and POST /look/go move it to the address,
scroll and window size of the tab that sent the newest pins (the address only
ever travels over its stream); POST /look/sheet shows a trial on it alone: the
blocks of the last try (<session-dir>/tried.json) laid over the session's sheet
whenever the hidden copy fetches it. A listener told to stop (SIGTERM,
SIGINT, SIGHUP) closes that browser by its name.

The dial: a door opened with flow "dial" loads the dial page script (the
dial-source fence of commands/references/dial-inject.md, read per request like
the overlay) instead of the overlay, and its pages take no run. The dial lives
in <session-dir>/dial.json (mode 0600): the candidates, their letters, the
letter on stage and whether the comment sheet is on. Through a door a dial page
reads it at GET /dial/state, holds GET /dial/events (the state event when the
dial changes, and the questions put to it), says which letter was clicked at
POST /dial/letter and answers at POST /dial/answer. POST /dial on the
listener's own port is one command's question: it changes dial.json when the
question changes the dial, then asks the dial page that last loaded or had a
letter clicked, and waits for its answer. Which tab is which lives in memory only.

Binds 127.0.0.1 on an OS-assigned port and prints "PORT <n>" to stdout once
it is listening. Python 3.9, standard library only, plus annotate_write.py
(the one atomic write the annotate scripts share) and annotate_proxy.py (the
door) beside this file.
"""

import argparse
import hashlib
import hmac
import json
import os
import queue
import re
import select
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
from collections import OrderedDict
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import annotate_proxy  # found by this file's own directory
import annotate_write  # found by this file's own directory
del sys.path[0]

MAX_BODY_BYTES = 1024 * 1024
DEFAULT_SOCKET_TIMEOUT = 10.0

ALLOW_ORIGIN = "*"
ALLOW_HEADERS = "Content-Type"
ALLOW_METHODS = "POST, OPTIONS"

# How often a held stream checks its queue and whether the page went away.
STREAM_POLL_SECONDS = 0.25
RELOAD_EVENT = b"event: reload\ndata: reload\n\n"
# Sent to a door's page: it goes back to the app's own address (clear), or stops
# holding its stream because a newer tab of the same browser took its place.
LEAVE_EVENT = b"event: leave\ndata: leave\n\n"
PAUSED_EVENT = b"event: paused\ndata: paused\n\n"
# Queued after a last event: the stream writes what came before it, then ends.
STREAM_END = object()

# Sheet jobs held for the command that asks after their reports, and how long it may wait.
MAX_HELD_JOBS = 32
DEFAULT_REPORT_WAIT = 5.0
MAX_REPORT_WAIT = 10.0

# A tab's id, chosen by the page and kept in its sessionStorage; anything else is not one.
VIEW_PATTERN = re.compile(r"^[A-Za-z0-9_-]{8,64}$")
# How long a new stream waits for a held stream with its id to turn out closed before
# calling the id taken: a reloaded page's old connection can still be registered.
VIEW_GRACE_SECONDS = 0.5
# Longest page address or run id taken from a page; a longer one is not believed.
MAX_CLAIM_CHARS = 4096

# The hidden copy: how long a command may wait for it to arrive at an address,
# and how many moves the listener remembers.
MAX_LOOK_WAIT = 15.0
MAX_HELD_GOS = 16
LOOK_EVENT = b"event: go\ndata: "

# A style question: the property names it may ask for, how many, the longest
# selector, and the longest value a page's answer may carry. The selector and
# the names only ever reach the page as JSON data.
STYLE_PROP_PATTERN = re.compile(r"^-{0,2}[A-Za-z][A-Za-z0-9-]*$")
MAX_STYLE_PROPS = 64
MAX_STYLE_SELECTOR_CHARS = 2000
MAX_STYLE_VALUE_CHARS = 1000

# A (page, ts) entry whose pin was withdrawn; it never produces another change.
DELETED = object()

# The dial: its letters, how many a dial holds, the longest selector a node may
# name, how long a command waits for the dial page to answer, and how many
# questions the listener remembers.
DIAL_LETTER = re.compile(r"^[a-z]$")
MIN_DIAL_LETTERS = 2
MAX_DIAL_LETTERS = 26
DEFAULT_DIAL_WAIT = 5.0
MAX_DIAL_WAIT = 10.0
MAX_HELD_ASKS = 32
DIAL_STATE_EVENT = b"event: state\ndata: state\n\n"
DIAL_OPS = ("measure", "show", "letter", "read", "comments", "clear")
# The most a dial answer may carry: any script on the page can post one, so only
# these shapes are kept, each text cut to its length and each list to its count.
MAX_DIAL_RULES = 200
MAX_DIAL_ADDED = 50
MAX_DIAL_KEYFRAMES = 20
MAX_DIAL_MARKUP_CHARS = 1500
MAX_DIAL_KEYFRAME_CHARS = 4000


OVERLAY_FENCE_OPEN = "```overlay-source"
CLEAR_FENCE_OPEN = "```annotate-clear"
DIAL_FENCE_OPEN = "```dial-source"
FENCE_CLOSE = "```"
OVERLAY_REFERENCE = "annotate-overlay.md"
DIAL_REFERENCE = "dial-inject.md"


def fence_source(opener, reference=OVERLAY_REFERENCE):
    """The fence in the reference that starts at the opener line, read fresh.

    The reference sits beside this script's plugin tree: hooks/scripts and
    commands/references are siblings under the plugin root. Returns the lines
    strictly between the opener and the next bare fence, each ended with a
    newline, or None when the file or either fence line is missing.
    """
    here = os.path.dirname(os.path.abspath(__file__))
    path = os.path.join(here, "..", "..", "commands", "references", reference)
    try:
        with open(path, "r", encoding="utf-8", newline="") as fh:
            lines = fh.read().split("\n")
    except (OSError, UnicodeDecodeError):
        return None
    try:
        start = lines.index(opener) + 1
    except ValueError:
        return None
    for end in range(start, len(lines)):
        if lines[end] == FENCE_CLOSE:
            return "".join(line + "\n" for line in lines[start:end]).encode("utf-8")
    return None


def overlay_source():
    """The overlay fence, read fresh on every call."""
    return fence_source(OVERLAY_FENCE_OPEN)


def dial_source():
    """The dial page script: the dial-source fence of dial-inject.md, read fresh
    on every call, so an edit or a plugin update is served on the next load."""
    return fence_source(DIAL_FENCE_OPEN, DIAL_REFERENCE)


def _as_seq(value):
    return value if isinstance(value, int) and not isinstance(value, bool) else 0


def read_last_seq(path):
    """The last sequence number on disk, and nothing else from the file.

    Only the integer is taken so a restarted listener keeps seq monotonic for
    readers polling it; the pins in the file are never loaded.
    """
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return _as_seq(json.load(fh).get("seq", 0))
    except (OSError, ValueError, AttributeError):
        return 0


def read_history_last_seq(path):
    """The highest seq among the parsable lines of the history; a torn or
    unparsable line is skipped, so a crash mid-append never blocks a restart."""
    last = 0
    try:
        with open(path, "r", encoding="utf-8") as fh:
            for line in fh:
                try:
                    last = max(last, _as_seq(json.loads(line).get("seq", 0)))
                except (ValueError, AttributeError):
                    continue
    except OSError:
        return 0
    return last


def terminate_torn_line(path):
    """A crash can leave the last history line without its newline; end it so
    the next append starts on a line of its own instead of fusing with it."""
    try:
        with open(path, "rb") as fh:
            fh.seek(0, os.SEEK_END)
            if fh.tell() == 0:
                return
            fh.seek(-1, os.SEEK_END)
            torn = fh.read(1) != b"\n"
    except OSError:
        return
    if torn:
        with open(path, "ab") as fh:
            fh.write(b"\n")


def replace_json(path, data):
    """Writes data as JSON through the shared atomic write, synced: a temp file
    of this writer's own in the same folder, then os.replace, so a reader never
    sees it half written and a second process writing the same file never
    shares the temp."""
    annotate_write.write_atomic(path, json.dumps(data), sync=True)


def ts_text(value):
    """A pin's ts as the string every reader keys it by: an integral float
    becomes an int first, so 5, 5.0 and "5" meet. None when unusable."""
    if isinstance(value, bool):
        return None
    if isinstance(value, float) and value.is_integer():
        value = int(value)
    text = str(value) if isinstance(value, (int, str)) else ""
    return text if text.isascii() and text.isdigit() else None


def compute_changes(latest, seq, pins, deleted):
    """The changes one write makes against what was already logged.

    latest maps (page, ts_text) to the last logged text, or DELETED, and is
    updated in place. A pin not seen before is added, a different text is
    edited, an equal text is nothing; a deleted ts that names a live entry on
    any page is deleted once. The label n renumbers when a pin is deleted, so
    only the text decides an edit.
    """
    changes = []
    for one_pin in pins:
        if not isinstance(one_pin, dict) or not isinstance(one_pin.get("page"), str):
            continue
        pin_ts = ts_text(one_pin.get("ts"))
        if pin_ts is None:
            continue
        entry = (one_pin["page"], pin_ts)
        text = one_pin.get("text")
        if entry not in latest:
            kind = "added"
        elif latest[entry] is DELETED or latest[entry] == text:
            continue
        else:
            kind = "edited"
        latest[entry] = text
        changes.append({"seq": seq, "kind": kind, "page": one_pin["page"], "ts": pin_ts, "pin": one_pin})
    for raw in deleted:
        pin_ts = ts_text(raw)
        if pin_ts is None:
            continue
        for entry in [e for e in latest if e[1] == pin_ts and latest[e] is not DELETED]:
            latest[entry] = DELETED
            changes.append({"seq": seq, "kind": "deleted", "page": entry[0], "ts": pin_ts})
    return changes


def fold_changes(path, changed_at=None):
    """Rebuilds the latest-text map from the change log, in order, and into
    changed_at, when given, the seq each pin last got new words at; a line that
    does not parse is skipped."""
    latest = {}
    try:
        with open(path, "r", encoding="utf-8") as fh:
            for line in fh:
                try:
                    change = json.loads(line)
                except ValueError:
                    continue
                if not isinstance(change, dict) or not isinstance(change.get("page"), str):
                    continue
                entry = (change["page"], change.get("ts"))
                if change.get("kind") in ("added", "edited") and isinstance(change.get("pin"), dict):
                    latest[entry] = change["pin"].get("text")
                    if changed_at is not None:
                        changed_at[change.get("ts")] = _as_seq(change.get("seq"))
                elif change.get("kind") == "deleted":
                    latest[entry] = DELETED
    except OSError:
        pass
    return latest


SHEET_HEADER = re.compile(r"^/\* annotate-key ([A-Za-z0-9_-]+) \*/$")


def trial_sheet(session_dir, sheet):
    """The session's sheet with the last try laid over it: each tried block
    replaces or joins its key, each tried drop removes one. The same block
    grammar annotate-run.sh writes; a tried.json that does not read leaves the
    sheet as it is."""
    try:
        with open(os.path.join(session_dir, "tried.json"), "r", encoding="utf-8") as fh:
            tried = json.load(fh)
        incoming = [(k, c) for k, c in tried.get("blocks", []) if isinstance(k, str) and isinstance(c, str)]
        drops = [d for d in tried.get("drops", []) if isinstance(d, str)]
    except (OSError, ValueError, AttributeError, TypeError):
        return sheet
    blocks = []
    for line in sheet.decode("utf-8", "replace").splitlines(True):
        found = SHEET_HEADER.match(line.rstrip("\n"))
        if found:
            blocks.append([found.group(1), ""])
        elif blocks:
            blocks[-1][1] += line
    blocks = [b for b in blocks if b[0] not in drops]
    for key, css in incoming:
        held = next((b for b in blocks if b[0] == key), None)
        if held is None:
            blocks.append([key, css])
        else:
            held[1] = css
    out = ""
    for key, css in blocks:
        out += "/* annotate-key %s */\n%s" % (key, css if not css or css.endswith("\n") else css + "\n")
    return out.encode("utf-8")


def read_done(path):
    """done.json as {ts: bool}; a missing or half-written file is empty."""
    try:
        with open(path, "r", encoding="utf-8") as fh:
            held = json.load(fh)
    except (OSError, ValueError):
        return {}
    if not isinstance(held, dict):
        return {}
    return {ts: value for ts, value in held.items() if isinstance(value, bool)}


def landed(rules):
    """True when a block was measured and every one of its rules matched."""
    return (isinstance(rules, list) and bool(rules)
            and all(isinstance(r, dict) and isinstance(r.get("matched"), int) and r["matched"] > 0 for r in rules))


def socket_closed(conn):
    """True once the far side of a held connection has hung up (EOF or reset)."""
    try:
        readable, _, _ = select.select([conn], [], [], 0)
        return bool(readable) and conn.recv(1, socket.MSG_PEEK) == b""
    except (OSError, ValueError):
        return True


def whole_text(parsed):
    """Parsed JSON without half characters. A page that cuts its text can cut an
    emoji in two, and JSON carries the half; nothing that reads the pins later
    could print or save it."""
    return json.loads(json.dumps(parsed, ensure_ascii=False).encode("utf-8", "ignore"))


def claim(value):
    """A page or run as a page stated it, or None when it is not believable text."""
    return value if isinstance(value, str) and 0 < len(value) <= MAX_CLAIM_CHARS else None


def view_of(value):
    return value if isinstance(value, str) and VIEW_PATTERN.match(value) else None


def run_start(run):
    """The start seq of a run id ("<start_seq>@<started_at>"), or None."""
    head = run.split("@", 1)[0] if isinstance(run, str) else ""
    return int(head) if head.isdigit() else None


class Tab:
    """One browser tab holding /changes: where it is, its run, the address with its
    ? part and its window size. In memory only."""

    def __init__(self):
        self.conns = []
        self.page = None
        self.run = None
        self.at = None
        self.size = None
        self.scroll = None
        # The door the tab's stream came through, and when it connected.
        self.door = None
        self.since = 0.0


class DialTab:
    """One browser tab holding the dial stream: its connections, each with the
    queue its events go to, and when it last loaded or had a letter clicked.
    In memory only."""

    def __init__(self):
        self.streams = []
        self.touched = 0.0


class Registry:
    """The held streams of one kind: a set of queues, one per page connection."""

    def __init__(self):
        self.members = set()
        self.lock = threading.Lock()

    def add(self):
        events = queue.Queue()
        with self.lock:
            self.members.add(events)
        return events

    def add_queue(self, events):
        with self.lock:
            self.members.add(events)

    def remove(self, events):
        with self.lock:
            self.members.discard(events)

    def count(self):
        with self.lock:
            return len(self.members)

    def broadcast(self, event):
        """Queues the event for every member; returns how many got it."""
        with self.lock:
            targets = list(self.members)
        for events in targets:
            events.put(event)
        return len(targets)


DOOR_BASE = "/__craft__"
DOOR_FLOWS = ("annotate", "dial")
DOOR_CODE_PATTERN = re.compile(r"^[0-9a-f]{32}$")
# A door's port: Linux hands out temporary ports from 32768, so this range is
# never one an outgoing connection is holding.
DOOR_PORT_LOW = 20000
DOOR_PORT_HIGH = 29999
# Streams one browser may hold on one door: a browser allows 6 connections per
# address, and the app needs some of them.
MAX_TABS_PER_BROWSER = 4
# A page told to reload is still a page of its door while it comes back.
RELOAD_GRACE_SECONDS = 10.0
# How long the door waits for its pages to be told to leave before it closes.
LEAVE_WAIT_SECONDS = 2.0
# How long an app has to answer before open says nothing answers.
ANSWER_WAIT_SECONDS = 5.0

# Put at the top of every page a door serves. It stamps where the sheet talks
# (the page's own address, under the reserved base), where the page really is
# from, and the door's code; sends the page's own calls aimed at the app's real
# address to the door, and calls to other local ports through via, live updates
# (EventSource, WebSocket) and beacons too; and loads the overlay once the
# document is parsed, because React compares the page with what it rendered. In
# a frame whose parent already carries the sheet it only sends the calls. Every
# address it builds starts from location.origin, never a bare path, so a page's
# <base> cannot send it elsewhere.
SNIPPET_SOURCE = """(function () {
  var me = document.currentScript;
  if (me && me.parentNode) me.parentNode.removeChild(me);
  var framed = false;
  try { framed = window.parent !== window && !!window.parent.__craftAnnotateBase; } catch (e) { /* a parent on another origin carries no sheet of ours */ }
  if (!framed) {
    window.__craftAnnotateBase = '/__craft__';
    window.__craftAnnotateSite = @SITE@;
    window.__craftAnnotateCode = @CODE@;
    @RUN@}
  var base = '/__craft__';
  var site = @SITE@;
  var code = @CODE@;
  var door = location.origin;
  var onDisk = site.indexOf('file:') === 0;
  var local = @LOCAL@;
  var parse = function (u, from) { try { return new URL(u, from || document.baseURI); } catch (e) { return null; } };
  var toDoor = function (u, from) {
    var a = parse(u, from);
    return a && !onDisk && a.origin === site ? door + a.pathname + a.search + a.hash : null;
  };
  var viaDoor = function (u) {
    var a = parse(u);
    if (!a || !local || onDisk || a.origin === door || a.origin === site) return null;
    if ((a.protocol !== 'http:' && a.protocol !== 'https:') || (a.hostname !== 'localhost' && a.hostname !== '127.0.0.1')) return null;
    var port = a.port || (a.protocol === 'https:' ? '443' : '80');
    return door + base + '/via/' + code + '/' + a.protocol.slice(0, -1) + '/' + a.hostname + ':' + port + a.pathname + a.search;
  };
  var aimed = function (u) {
    var a = parse(u);
    if (!a) return null;
    var asHttp = a.href.replace(/^ws/, 'http');
    var to = toDoor(asHttp) || viaDoor(asHttp);
    return to && asHttp !== a.href ? to.replace(/^http/, 'ws') : to;
  };
  var realFetch = window.fetch;
  if (realFetch) {
    window.fetch = function (input, init) {
      var to = null;
      try { to = aimed(typeof input === 'string' ? input : (input && (input.url || input.href)) || String(input)); } catch (e) { to = null; }
      if (!to) return realFetch.call(window, input, init);
      if (typeof Request === 'undefined' || !(input instanceof Request)) return realFetch.call(window, to, init);
      var opts = { method: input.method, headers: input.headers, credentials: input.credentials, cache: input.cache,
        redirect: input.redirect, integrity: input.integrity, keepalive: input.keepalive, signal: input.signal };
      if (input.method === 'GET' || input.method === 'HEAD') return realFetch.call(window, new Request(to, opts), init);
      return input.blob().then(function (b) { opts.body = b; return realFetch.call(window, new Request(to, opts), init); });
    };
  }
  var X = window.XMLHttpRequest;
  if (X && X.prototype && X.prototype.open) {
    var realOpen = X.prototype.open;
    X.prototype.open = function () {
      var args = Array.prototype.slice.call(arguments);
      try { var to = aimed(String(args[1])); if (to) args[1] = to; } catch (e) { /* left as the page wrote it */ }
      return realOpen.apply(this, args);
    };
  }
  ['EventSource', 'WebSocket'].forEach(function (name) {
    if (!window[name]) return;
    window[name] = new Proxy(window[name], { construct: function (real, args, made) {
      if (args.length) args[0] = aimed(String(args[0])) || args[0];
      return Reflect.construct(real, args, made);
    } });
  });
  var realBeacon = navigator.sendBeacon;
  if (realBeacon) navigator.sendBeacon = function (u, data) { return realBeacon.call(navigator, aimed(String(u)) || u, data); };
  var follow = function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    if (!a) return;
    var to = toDoor(a.getAttribute('href'), document.baseURI);
    if (to) a.setAttribute('href', to);
  };
  document.addEventListener('click', follow, true);
  document.addEventListener('auxclick', follow, true);
  document.addEventListener('submit', function (e) {
    var f = e.target;
    var by = e.submitter;
    if (by && by.hasAttribute && by.hasAttribute('formaction')) { var b = toDoor(by.formAction); if (b) by.formAction = b; }
    if (f && typeof f.action === 'string') { var to = toDoor(f.action); if (to) f.action = to; }
  }, true);
  if (framed) return;
  var load = function () {
    if (window.__craftAnnotateInstalled) return;
    var el = document.createElement('script');
    el.src = location.origin + base + @SCRIPT@ + encodeURIComponent(code);
    el.setAttribute('data-craft-annotate-injected', '');
    (document.head || document.documentElement).appendChild(el);
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', load);
  else load();
})();"""


def js_text(value):
    """A JS string literal that is plain ASCII and cannot end the script element."""
    return json.dumps(value).replace("<", "\\u003c").replace(">", "\\u003e")


def door_name(site):
    """The door's host name: cookies belong to a name, so a sign-in kept at
    127.0.0.1 would be lost at localhost; an outside page and a file stay out
    of localhost's cookies. The door moves an outside page on to a name of its
    own in the browsers that keep names apart."""
    return "localhost" if getattr(site, "host", None) == "localhost" else "127.0.0.1"


class StreamEntry:
    def __init__(self, events, browser, conn=None, look=False):
        self.events = events
        self.browser = browser
        self.conn = conn
        self.look = look
        self.done = threading.Event()


class DoorState:
    """One door the listener keeps: its site, code, flow and the page streams
    held through it. door is the running annotate_proxy.Door, None until open."""

    def __init__(self, site, code, flow):
        self.site_obj = annotate_proxy.Site(site)
        self.site = self.site_obj.origin
        self.code = code
        self.flow = flow
        self.door = None
        self.streams = []
        self.lock = threading.Lock()
        self.reloading_until = 0.0
        # The page the door was opened for (its path and ? part), in memory only:
        # where the hidden copy goes before any tab has said where it is.
        self.first_at = None
        self.opened_at = time.time()

    @property
    def port(self):
        return self.door.port

    @property
    def address(self):
        return "http://%s:%d" % (door_name(self.site_obj), self.port)

    def page_prefix(self):
        return "file://" if self.site_obj.scheme == "file" else self.site

    def page_of(self, claimed):
        """The page a door's request is from: the door's own site, then the path
        the page names, and a hash route; never a query."""
        if not isinstance(claimed, str):
            return claimed
        try:
            parts = urlsplit(claimed.strip())
        except ValueError:
            return self.page_prefix() + "/"
        path = parts.path if parts.path.startswith("/") else "/" + parts.path
        route = ""
        if re.match(r"^!?/", parts.fragment or ""):
            route = "#" + parts.fragment.split("?", 1)[0]
        return self.page_prefix() + path + route

    def add_stream(self, events, browser, conn=None, look=False):
        """Counts a new page stream; past the limit for one browser the oldest
        of that browser's streams is told it is paused and ends. A stream whose
        page already hung up is not counted: a tab that reopens its stream (a
        reload, a route change) would otherwise push out another live tab. The
        hidden copy's stream is never counted and never pushed out."""
        entry = StreamEntry(events, browser, conn, look)
        with self.lock:
            self.streams = [one for one in self.streams if one.conn is None or not socket_closed(one.conn)]
            if look:
                self.streams.append(entry)
                return entry
            same = [one for one in self.streams if one.browser == browser and not one.look]
            while len(same) >= MAX_TABS_PER_BROWSER:
                oldest = same.pop(0)
                self.streams.remove(oldest)
                oldest.events.put(PAUSED_EVENT)
                oldest.events.put(STREAM_END)
            self.streams.append(entry)
        return entry

    def remove_stream(self, entry):
        with self.lock:
            if entry in self.streams:
                self.streams.remove(entry)
        entry.done.set()

    def connected(self):
        """The user's pages held through this door; the hidden copy is not one."""
        with self.lock:
            return len([one for one in self.streams if not one.look]) + (1 if time.time() < self.reloading_until else 0)

    def send_all(self, event, end=False):
        """Queues the event on every stream; returns the entries it reached."""
        with self.lock:
            targets = list(self.streams)
        for entry in targets:
            entry.events.put(event)
            if end:
                entry.events.put(STREAM_END)
        return targets


def preferred_port(project, site):
    """The port the same project and site get every time."""
    digest = hashlib.sha256((project + "\n" + site).encode("utf-8")).hexdigest()
    return DOOR_PORT_LOW + int(digest, 16) % (DOOR_PORT_HIGH - DOOR_PORT_LOW + 1)


def ports_from(first):
    """Every door port, starting at first and wrapping around the range."""
    span = DOOR_PORT_HIGH - DOOR_PORT_LOW + 1
    first = first if DOOR_PORT_LOW <= first <= DOOR_PORT_HIGH else DOOR_PORT_LOW
    for step in range(span):
        yield DOOR_PORT_LOW + (first - DOOR_PORT_LOW + step) % span


def site_answers(site):
    """True when asking for the site gives an HTTP answer, its own or, for plain
    http, the user's proxy's in its place; not when that proxy only wants a
    sign-in. A file site answers when its folder is there."""
    if site.scheme == "file":
        return os.path.isdir(site.folder)
    try:
        sock, base, sign_in = annotate_proxy.open_upstream(site.scheme, site.host, site.port, site.local, ANSWER_WAIT_SECONDS)
    except (OSError, annotate_proxy.Refused, ValueError):
        return False
    try:
        sock.settimeout(ANSWER_WAIT_SECONDS)
        sock.sendall(("GET %s/ HTTP/1.1\r\nHost: %s\r\n%sConnection: close\r\n\r\n"
                      % (base, site.host_header, sign_in)).encode("latin-1"))
        annotate_proxy.answer_head(sock, base)
        return True
    except (OSError, annotate_proxy.Refused, ValueError):
        return False
    finally:
        try:
            sock.close()
        except OSError:
            pass


class Channel(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, session_dir, session_code, socket_timeout=DEFAULT_SOCKET_TIMEOUT):
        super().__init__(("127.0.0.1", 0), Handler)
        self.session_dir = session_dir
        self.session_code = session_code
        self.socket_timeout = socket_timeout
        self.current_path = os.path.join(session_dir, "current.json")
        self.history_path = os.path.join(session_dir, "history.jsonl")
        self.changes_path = os.path.join(session_dir, "changes.jsonl")
        self.probes_path = os.path.join(session_dir, "probes.json")
        terminate_torn_line(self.history_path)
        terminate_torn_line(self.changes_path)
        self.seq = max(read_last_seq(self.current_path), read_history_last_seq(self.history_path))
        self.write_lock = threading.Lock()
        # Which pins are dealt with, and the seq at which each last got new
        # words; both are touched with write_lock held.
        self.done_path = os.path.join(session_dir, "done.json")
        self.done = read_done(self.done_path)
        self.changed_at = {}
        self.latest = fold_changes(self.changes_path, self.changed_at)
        self.events = Registry()
        self.change_streams = Registry()
        self.probes_lock = threading.Lock()
        self.jobs = OrderedDict()
        self.reports_ready = threading.Condition()
        self.tabs = {}
        # Baked pages holding /events, by tab id: the pages a live job is for.
        self.live_tabs = {}
        self.tabs_lock = threading.Lock()
        # pin ts -> the tab of the newest SEND that carried it (or withdrew it).
        self.sent_by = {}
        self.newest_send = self._newest_send_on_disk()
        self.proxy_path = os.path.join(session_dir, "proxy.json")
        # The session folder is <project>/.craft/annotations/<id>.
        self.project = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(session_dir))))
        self.doors = {}
        self.doors_lock = threading.Lock()
        self.moved = []
        self.doors_lost = False
        # The hidden copy's stream alone, for the events only it is sent.
        self.look_streams = Registry()
        self.look_cache = (None, {})
        # Moves of the hidden copy: id -> where it goes and where it arrived.
        self.gos = OrderedDict()
        self.look_arrived = threading.Condition()
        # The dial: its state in dial.json, the dial pages holding a stream
        # (tab id -> DialTab), and the questions put to them.
        self.dial_path = os.path.join(session_dir, "dial.json")
        self.dial_lock = threading.Lock()
        self.dial_tabs = {}
        self.dial_tabs_lock = threading.Lock()
        self.dial_asks = OrderedDict()
        self.dial_answered = threading.Condition()

    def run_id(self):
        """The current run's id, or None when no run is open."""
        try:
            with open(os.path.join(self.session_dir, "run.json"), "r", encoding="utf-8") as fh:
                run = json.load(fh)
            return "%d@%s" % (run["start_seq"], run["started_at"])
        except (OSError, ValueError, KeyError, TypeError):
            return None

    def snippet_for(self, state):
        # A dial page takes part in no annotate run: a run's mark would have its
        # comment sheet fetch that run's changes.
        dial = state.flow == "dial"
        run = None if dial else self.run_id()
        stamp = "window.__craftAnnotateRun = %s;\n  " % js_text(run) if run else ""
        text = (SNIPPET_SOURCE.replace("@SITE@", js_text(state.site))
                .replace("@CODE@", js_text(state.code))
                .replace("@LOCAL@", "true" if state.site_obj.local and state.site_obj.scheme != "file" else "false")
                .replace("@SCRIPT@", js_text("/dial.js?code=" if dial else "/overlay.js?code="))
                .replace("@RUN@", stamp))
        return "<script>" + text + "</script>"

    def _start(self, state, ports):
        """Starts the state's door on the first free port of ports."""
        for port in ports:
            try:
                state.door = annotate_proxy.start_door(
                    state.site, port, lambda site, state=state: self.snippet_for(state),
                    lambda handler, path, query, state=state: DoorRequest(handler, self, state).serve(path, query),
                    self.socket_timeout, state.code)
                return
            except OSError:
                continue
        raise OSError("no free port for a door")

    def write_doors(self):
        """proxy.json, mode 0600, written whole; call with doors_lock held."""
        doors = [{"site": d.site, "port": d.port, "code": d.code, "flow": d.flow} for d in self.doors.values()]
        annotate_write.write_atomic(self.proxy_path, json.dumps({"doors": doors}), mode=0o600, sync=True)

    def reopen_doors(self):
        """A restarted listener reopens every door on its old port with its old
        code; one whose port was taken meanwhile moves to the next free one. An
        unreadable or half-written file opens nothing; a missing one means none."""
        try:
            with open(self.proxy_path, "r", encoding="utf-8") as fh:
                text = fh.read()
        except FileNotFoundError:
            return
        except (OSError, UnicodeDecodeError):
            self.doors_lost = True
            return
        try:
            items = json.loads(text)["doors"]
            wanted = []
            for item in items:
                port = item["port"]
                if (not isinstance(port, int) or isinstance(port, bool) or not 0 < port < 65536
                        or not DOOR_CODE_PATTERN.match(item["code"]) or item["flow"] not in DOOR_FLOWS):
                    raise ValueError("a door entry is not whole")
                wanted.append((DoorState(item["site"], item["code"], item["flow"]), port))
        except (ValueError, KeyError, TypeError, AttributeError):
            self.doors_lost = True
            return
        with self.doors_lock:
            for state, port in wanted:
                if state.site in self.doors:
                    continue
                try:
                    self._start(state, [port])
                except OSError:
                    try:
                        self._start(state, ports_from(port + 1))
                    except OSError:
                        continue
                    self.moved.append([state.site, state.address])
                self.doors[state.site] = state
            if self.moved:
                self.write_doors()

    def open_door(self, site, flow, at=None):
        """The door for the site, opened when there is none. None when nothing
        answers at the site. Raises ValueError for an address that is no site.
        at, the page's path and ? part, is kept in memory for the hidden copy."""
        key = annotate_proxy.Site(site).origin
        with self.doors_lock:
            if key in self.doors:
                state = self.doors[key]
                state.first_at = at or state.first_at
                state.opened_at = time.time()
                if state.flow != flow:
                    # One door per site: asked for the other flow, the door
                    # switches, and its open pages reload into that flow's script.
                    state.flow = flow
                    self.write_doors()
                    if state.send_all(RELOAD_EVENT):
                        state.reloading_until = time.time() + RELOAD_GRACE_SECONDS
                return state
        state = DoorState(site, os.urandom(16).hex(), flow)
        state.first_at = at
        if not site_answers(state.site_obj):
            return None
        with self.doors_lock:
            if key in self.doors:
                return self.doors[key]
            self._start(state, ports_from(preferred_port(self.project, key)))
            self.doors[key] = state
            self.doors_lost = False
            self.write_doors()
        return state

    def reload_doors(self):
        """Tells every page held through a door to reload; returns how many."""
        with self.doors_lock:
            states = list(self.doors.values())
        delivered = 0
        for state in states:
            reached = state.send_all(RELOAD_EVENT)
            if reached:
                state.reloading_until = time.time() + RELOAD_GRACE_SECONDS
            delivered += len(reached)
        return delivered

    def close_doors(self):
        """Sends every door's pages back to the real site, then closes the doors
        and empties proxy.json. Returns how many doors closed."""
        with self.doors_lock:
            states = list(self.doors.values())
            self.doors = {}
            reached = []
            for state in states:
                reached += state.send_all(LEAVE_EVENT, end=True)
            deadline = time.time() + LEAVE_WAIT_SECONDS
            for entry in reached:
                entry.done.wait(max(0.0, deadline - time.time()))
            for state in states:
                state.door.close()
            self.doors_lost = False
            self.write_doors()
        return len(states)

    def doors_health(self):
        with self.doors_lock:
            return {"doors": len(self.doors), "moved": list(self.moved), "doors_lost": self.doors_lost}

    def handle_error(self, request, client_address):
        # A traceback could carry a page's address and what follows its ?, and
        # the listener's output is a file in the session folder.
        pass

    def client_count(self):
        return self.events.count()

    def broadcast(self, event):
        """Queues the event for every held /events stream; returns how many got it."""
        return self.events.broadcast(event)

    def merge_probes(self, items):
        """Merges probe items into probes.json keyed by ts; an incoming item
        replaces what that ts held. Written whole through a temp file."""
        with self.probes_lock:
            try:
                with open(self.probes_path, "r", encoding="utf-8") as fh:
                    held = json.load(fh)
            except (OSError, ValueError):
                held = {}
            if not isinstance(held, dict):
                held = {}
            for item in items:
                item_ts = ts_text(item.get("ts")) if isinstance(item, dict) else None
                if item_ts is not None:
                    held[item_ts] = item
            replace_json(self.probes_path, held)

    def _newest_send_on_disk(self):
        """After a restart the newest SEND is the set current.json holds: its page,
        with no tab, because which tab sent it was never written down."""
        try:
            with open(self.current_path, "r", encoding="utf-8") as fh:
                state = json.load(fh)
            pins = state.get("pins") if not state.get("cleared") else None
            page = pins[0].get("page") if isinstance(pins, list) and pins and isinstance(pins[0], dict) else None
            if claim(page):
                return {"seq": _as_seq(state.get("seq")), "page": page, "view": None}
        except (OSError, ValueError, AttributeError):
            pass
        return None

    # ---- tabs: who holds a stream, and where each one is

    def claim_view(self, wanted, conn, page, run, door=None, facts=None, tabs=None):
        """Registers a held /changes connection under the tab id the page asked for,
        and returns the id it holds. An id still held by an open connection (a
        duplicated tab copies its storage) gets a new one; a reloaded page keeps its
        id once its old connection is seen closed, within VIEW_GRACE_SECONDS. The
        hidden copy keeps its id always: it is one tab, and a new id would make it
        a page of the user's. facts are the address and window size the stream
        named, held in memory only. tabs is the registry the tab joins: the
        change stream's, or the baked pages' (live_tabs)."""
        tabs = self.tabs if tabs is None else tabs
        view = view_of(wanted)
        look = tabs is self.tabs and self.is_look(view)
        deadline = time.time() + VIEW_GRACE_SECONDS
        while True:
            with self.tabs_lock:
                tab = tabs.get(view) if view else None
                held = not look and tab is not None and any(not socket_closed(c) for c in tab.conns if c is not conn)
                if not held or time.time() >= deadline:
                    if held or not view:
                        view = os.urandom(16).hex()
                    tab = tabs.setdefault(view, Tab())
                    tab.conns = [c for c in tab.conns if not socket_closed(c)] + [conn]
                    tab.page, tab.run = page, run
                    tab.door, tab.since = door, time.time()
                    facts = facts or {}
                    if claim(facts.get("at")):
                        tab.at = facts["at"]
                    if isinstance(facts.get("size"), dict):
                        tab.size = facts["size"]
                    return view
            time.sleep(0.05)

    def release_view(self, view, conn, tabs=None):
        tabs = self.tabs if tabs is None else tabs
        with self.tabs_lock:
            tab = tabs.get(view)
            if tab is None:
                return
            if conn in tab.conns:
                tab.conns.remove(conn)
            if not tab.conns:
                del tabs[view]

    def note_tab(self, view, page, run, facts):
        """What a tab said about itself on a SEND or a counted-run report."""
        with self.tabs_lock:
            tab = self.tabs.get(view) if view else None
            if tab is None:
                return
            if page is not None:
                tab.page = page
            if run is not None:
                tab.run = run
            at = facts.get("at")
            if claim(at):
                tab.at = at
            size = facts.get("size")
            if isinstance(size, dict):
                tab.size = {k: size.get(k) for k in ("w", "h") if isinstance(size.get(k), (int, float))}
            scroll = facts.get("scroll")
            if isinstance(scroll, dict):
                tab.scroll = {k: scroll.get(k) for k in ("x", "y") if isinstance(scroll.get(k), (int, float))}

    def _tab_on(self, view, pages, run, tabs=None):
        """True when that tab holds a stream on one of the pages, in the run."""
        tabs = self.tabs if tabs is None else tabs
        if tabs is self.tabs and self.is_look(view):
            return False
        with self.tabs_lock:
            tab = tabs.get(view)
            return (tab is not None and tab.run == run and (pages is None or tab.page in pages)
                    and any(not socket_closed(c) for c in tab.conns))

    def _any_open(self, pages, tabs=None):
        """True when a page of the user's is open on one of the pages; the hidden
        copy is never one."""
        tabs = self.tabs if tabs is None else tabs
        look = self.look_identity().get("view") if tabs is self.tabs else None
        with self.tabs_lock:
            return any(view != look and (pages is None or tab.page in pages) and any(not socket_closed(c) for c in tab.conns)
                       for view, tab in tabs.items())

    # ---- the hidden copy

    def look_identity(self):
        """{view, key} of the hidden copy from look.json while craft's browser is
        open there, else {}. Read again only when the file changes."""
        path = os.path.join(self.session_dir, "look.json")
        try:
            info = os.stat(path)
        except OSError:
            return {}
        stamp = (info.st_ino, info.st_mtime_ns, info.st_size)
        if self.look_cache[0] == stamp:
            return self.look_cache[1]
        found = {}
        try:
            with open(path, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            if (isinstance(data, dict) and data.get("name") and view_of(data.get("view"))
                    and isinstance(data.get("key"), str) and DOOR_CODE_PATTERN.match(data["key"])):
                found = {"view": data["view"], "key": data["key"]}
        except (OSError, ValueError):
            found = {}
        self.look_cache = (stamp, found)
        return found

    def is_look(self, view):
        return view is not None and view == self.look_identity().get("view")

    def look_connected(self):
        view = self.look_identity().get("view")
        with self.tabs_lock:
            tab = self.tabs.get(view) if view else None
            return tab is not None and any(not socket_closed(c) for c in tab.conns)

    def newest_door(self):
        with self.doors_lock:
            states = sorted(self.doors.values(), key=lambda d: d.opened_at)
        return states[-1] if states else None

    def look_target(self):
        """Where the hidden copy goes: the tab that sent the newest pins, else the
        newest page of the user's held through a door, else the page the newest
        door was opened for. {door, to, page, size, scroll}, or None."""
        with self.write_lock:
            newest = dict(self.newest_send) if self.newest_send else None
        look = self.look_identity().get("view")
        chosen = None
        with self.tabs_lock:
            live = [(view, tab) for view, tab in self.tabs.items()
                    if view != look and tab.door is not None and any(not socket_closed(c) for c in tab.conns)]
            if newest and newest.get("view"):
                chosen = next((tab for view, tab in live if view == newest["view"]), None)
            if chosen is None and newest:
                same = [tab for _, tab in live if tab.page == newest.get("page")]
                chosen = max(same, key=lambda t: t.since) if same else None
            if chosen is None and live:
                chosen = max((tab for _, tab in live), key=lambda t: t.since)
            if chosen is not None:
                found = {"door": chosen.door, "page": chosen.page, "size": chosen.size, "scroll": chosen.scroll,
                         "at": chosen.at}
        if chosen is None:
            door = self.newest_door()
            if door is None:
                return None
            found = {"door": door, "page": None, "size": None, "scroll": None, "at": door.first_at}
        found["to"] = self._look_path(found)
        return found

    @staticmethod
    def _look_path(found):
        """The path, ? part and hash route the hidden copy is sent to on its door:
        always a path on the door itself, never another host."""
        at = found.get("at")
        page = found.get("page") or ""
        if not claim(at):
            prefix = found["door"].page_prefix()
            at = page[len(prefix):].split("#", 1)[0] if page.startswith(prefix) else "/"
        route = "#" + page.split("#", 1)[1] if "#" in page else ""
        to = at + route
        return to if to.startswith("/") and not to.startswith("//") else "/"

    def plan_go(self):
        """A move of the hidden copy to the target; None when there is nowhere to go."""
        target = self.look_target()
        if target is None:
            return None
        go = {"id": os.urandom(8).hex(), "door": target["door"], "to": target["to"],
              "scroll": target["scroll"] or {"x": 0, "y": 0}, "page": target["page"], "size": target["size"],
              "arrived": None, "error": None}
        with self.look_arrived:
            self.gos[go["id"]] = go
            while len(self.gos) > MAX_HELD_GOS:
                self.gos.popitem(last=False)
        return go

    def look_url(self, door, go_id=None):
        """The look route on a door, with the hidden copy's key; None while no
        browser of craft's is open."""
        key = self.look_identity().get("key")
        if not key:
            return None
        url = "%s%s/look?code=%s&key=%s" % (door.address, DOOR_BASE, door.code, key)
        return url + ("&go=" + go_id if go_id else "")

    def send_go(self, go_id, seconds):
        """Sends the hidden copy to a planned move and waits for it to say where it
        arrived. {arrived, page, error}: arrived False when it never said so in
        time; error when it is there without the sheet."""
        with self.look_arrived:
            go = self.gos.get(go_id)
        if go is None or not self.look_connected():
            return {"arrived": False, "page": None}
        data = {"id": go_id, "door": go["door"].address, "to": go["to"], "scroll": go["scroll"],
                "url": self.look_url(go["door"], go_id)}
        self.look_streams.broadcast(LOOK_EVENT + json.dumps(data).encode("utf-8") + b"\n\n")
        with self.look_arrived:
            self.look_arrived.wait_for(lambda: go["arrived"] is not None, timeout=seconds)
            return {"arrived": go["arrived"] is not None, "page": go["arrived"], "target": go["page"],
                    "error": go["error"]}

    def note_arrival(self, go_id, view, page, error=None):
        """The hidden copy says it arrived for a move; True when it was that move's."""
        if not self.is_look(view) or not claim(page):
            return False
        with self.look_arrived:
            go = self.gos.get(go_id)
            if go is None:
                return False
            go["arrived"], go["error"] = page, claim(error)
            self.look_arrived.notify_all()
        return True

    def look_landing(self, door, go_id):
        """Where the look route sends the browser on: a planned move's address
        and scroll when the move is for this door, else the target's if it is on
        this door, else the page the door was opened for, else its root."""
        with self.look_arrived:
            go = self.gos.get(go_id) if go_id else None
        if go is not None and go["door"] is door:
            return go["to"], {"id": go_id, "scroll": go["scroll"]}
        target = self.look_target()
        if target is not None and target["door"] is door:
            return target["to"], None
        return self._look_path({"door": door, "at": door.first_at, "page": None}), None

    def note_send(self, seq, pins, deleted, meta):
        """Remembers which tab sent which pins, and the newest SEND's page and tab."""
        view = view_of(meta.get("view")) if isinstance(meta, dict) else None
        if self.is_look(view):
            view = None
        page = claim(meta.get("page")) if isinstance(meta, dict) else None
        if page is None:
            page = next((claim(p.get("page")) for p in pins if isinstance(p, dict) and claim(p.get("page"))), None)
        with self.write_lock:
            for raw in [p.get("ts") for p in pins if isinstance(p, dict)] + list(deleted):
                pin_ts = ts_text(raw)
                if pin_ts is None:
                    continue
                if view:
                    self.sent_by[pin_ts] = view
                else:
                    self.sent_by.pop(pin_ts, None)
            self.newest_send = {"seq": seq, "page": page, "view": view} if page else self.newest_send
        if view and isinstance(meta, dict):
            self.note_tab(view, page, claim(meta.get("run")), meta)

    def pin_pages(self, key):
        """Every page a pin with this ts was sent from, withdrawn ones included."""
        with self.write_lock:
            return {entry[0] for entry in self.latest if entry[1] == key}

    # ---- sheet jobs and the reports that count for them

    def plan_job(self, job, look=False, live=False):
        """Holds a sheet job: its keys grouped by the page that must answer for them
        and the tab that must, when that tab is connected. Returns the job record.
        A look job (a trial) has one group, answered by the hidden copy alone. A
        live job (a mockup's tweak) has no run and is answered by baked pages
        alone: a pin's own page for a pin's key, any baked page for another."""
        run = None if live else self.run_id()
        # Words sent after these are newer than the change this job measures: per pin, the send number of the
        # line whose words it answers; for the rest, the newest send, or for a tried change the newest at its try.
        seq_sent = job["seq"] if job.get("tried") and _as_seq(job.get("seq")) else self.seq
        words = job.get("words") if isinstance(job.get("words"), dict) else {}
        words = {key: value for key, value in words.items() if _as_seq(value)}
        if look:
            group = {"sort_key": None, "pages": None, "prefer": None, "report": None, "open": self.look_connected()}
            for kind in ("measure", "drops"):
                items = job.get(kind) if isinstance(job.get(kind), list) else []
                group[kind] = [str(k) for k in items if isinstance(k, (str, int)) and not isinstance(k, bool)]
            targets = job.get("targets") if isinstance(job.get("targets"), list) else []
            group["targets"] = [ts_text(t.get("ts")) for t in targets if isinstance(t, dict) and ts_text(t.get("ts"))]
            record = {"run": run, "groups": [group], "look": True}
            with self.reports_ready:
                self.jobs[job["id"]] = record
                while len(self.jobs) > MAX_HELD_JOBS:
                    self.jobs.popitem(last=False)
            return record
        start = run_start(run)
        with self.write_lock:
            newest = dict(self.newest_send) if self.newest_send else None
            sent_by = dict(self.sent_by)
        wanted = []
        for kind in ("measure", "drops"):
            items = job.get(kind) if isinstance(job.get(kind), list) else []
            wanted += [(kind, ts_text(k) or k) for k in items if isinstance(k, (str, int)) and not isinstance(k, bool)]
        targets = job.get("targets") if isinstance(job.get("targets"), list) else []
        wanted += [("targets", ts_text(t.get("ts"))) for t in targets if isinstance(t, dict) and ts_text(t.get("ts"))]
        groups = []
        for kind, key in wanted:
            key = str(key)
            pages = self.pin_pages(key)
            if pages:
                prefer = sent_by.get(key)
            elif live:
                pages, prefer = None, None
            elif newest and start is not None and newest["seq"] > start:
                pages, prefer = {newest["page"]}, newest["view"]
            else:
                pages, prefer = None, None
            sort_key = (tuple(sorted(pages)) if pages else None, prefer)
            group = next((g for g in groups if g["sort_key"] == sort_key), None)
            if group is None:
                group = {"sort_key": sort_key, "pages": pages, "prefer": prefer, "measure": [], "drops": [],
                         "targets": [], "report": None,
                         "open": self._any_open(pages, self.live_tabs if live else None)}
                groups.append(group)
            if key not in group[kind]:
                group[kind].append(key)
        record = {"run": run, "groups": groups, "live": live, "seq": seq_sent, "words": words}
        with self.reports_ready:
            self.jobs[job["id"]] = record
            while len(self.jobs) > MAX_HELD_JOBS:
                self.jobs.popitem(last=False)
        return record

    def plan_style(self, job):
        """Holds a style question: one group, answered by the page of the newest
        SEND of this run and, while it is connected, the tab that sent it; with no
        SEND yet in this run, any page of the run. The hidden copy never answers."""
        run = self.run_id()
        start = run_start(run)
        with self.write_lock:
            newest = dict(self.newest_send) if self.newest_send else None
        if newest and start is not None and newest["seq"] > start:
            pages, prefer = {newest["page"]}, newest["view"]
        else:
            pages, prefer = None, None
        group = {"sort_key": None, "pages": pages, "prefer": prefer, "measure": [], "drops": [], "targets": [],
                 "report": None, "open": self._any_open(pages)}
        record = {"run": run, "groups": [group], "style": list(job["props"])}
        with self.reports_ready:
            self.jobs[job["id"]] = record
            while len(self.jobs) > MAX_HELD_JOBS:
                self.jobs.popitem(last=False)
        return record

    @staticmethod
    def style_answer(asked, answer):
        """A page's answer to a style question, kept only as the asked names with
        text values, or None for no match; False when it is neither. Any script on
        the page can post here, so nothing else it sends is kept."""
        if answer is None:
            return None
        if not isinstance(answer, dict):
            return False
        kept = {}
        for name in asked:
            value = answer.get(name)
            kept[name] = value[:MAX_STYLE_VALUE_CHARS] if isinstance(value, str) else ""
        return kept

    def take_report(self, report):
        """Decides which of a job's groups this report answers. True when it counts
        for at least one; a report that counts for none changes nothing."""
        with self.reports_ready:
            job = self.jobs.get(report["id"])
            if job is None:
                return False
            run = claim(report.get("run"))
            view = view_of(report.get("view"))
            live = bool(job.get("live"))
            tabs = self.live_tabs if live else None
            if live:
                # A live job is answered by a baked page holding /events, with no run.
                if report.get("run") is not None or not self._tab_on(view, None, None, tabs):
                    return False
            elif run is None or run != job["run"]:
                return False
            page = claim(report.get("page"))
            if not live:
                self.note_tab(view, page, run, report)
            if report.get("error") is not None or page is None:
                return False
            # The hidden copy answers for a trial and for nothing else; no other
            # tab answers for a trial.
            if self.is_look(view) != bool(job.get("look")):
                return False
            kept = {k: v for k, v in report.items() if k != "at"}
            if "style" in job:
                answer = self.style_answer(job["style"], report.get("style"))
                if answer is False:
                    return False
                kept = {"view": view, "page": page, "style": answer}
            counted = False
            measured = []
            for group in job["groups"]:
                if group["report"] is not None or (group["pages"] is not None and page not in group["pages"]):
                    continue
                prefer = group["prefer"]
                if prefer is not None and prefer != view and self._tab_on(prefer, group["pages"], run, tabs):
                    continue
                group["report"] = kept
                measured += group["measure"]
                counted = True
            if counted:
                # The hidden copy's trial is not the user's page.
                if not job.get("look"):
                    self.note_receipts(measured, report.get("blocks"), job.get("seq", 0), job.get("words", {}))
                self.reports_ready.notify_all()
            return counted

    # ---- which pins are dealt with

    def _live_pin(self, ts):
        """True or False for a pin sent from some page, live or withdrawn
        everywhere; None for a ts no pin had. Call with write_lock held."""
        texts = [text for entry, text in self.latest.items() if entry[1] == ts]
        return any(text is not DELETED for text in texts) if texts else None

    def done_event(self):
        return b"event: done\ndata: " + json.dumps(self.done).encode("utf-8") + b"\n\n"

    def _publish_done(self):
        """Saves the object and sends it to every page; call with write_lock
        held, so the events leave in the order the object changed."""
        replace_json(self.done_path, self.done)
        event = self.done_event()
        self.events.broadcast(event)
        self.change_streams.broadcast(event)

    def queue_done(self, events):
        """The object as it stands, for a stream that just connected."""
        with self.write_lock:
            events.put(self.done_event())

    def note_receipts(self, keys, blocks, seq, words):
        """What a counted report says of the pins among its keys. words gives a
        pin the send number of the words the change answers; seq stands for a
        pin it does not name."""
        if not isinstance(blocks, dict):
            return
        with self.write_lock:
            news = {key: landed(blocks[key]) for key in keys
                    if key in blocks and self._live_pin(key) and self.changed_at.get(key, 0) <= words.get(key, seq)}
            if any(self.done.get(key) is not value for key, value in news.items()):
                self.done.update(news)
                self._publish_done()

    def _unprinted(self):
        """The pins edited in a change line the watch has not printed yet; none
        when no watch has saved a position."""
        found = set()
        try:
            with open(os.path.join(self.session_dir, "watch.cursor"), "r", encoding="utf-8") as fh:
                offset = max(int(fh.read().strip()), 0)
            with open(self.changes_path, "rb") as fh:
                fh.seek(offset)
                lines = fh.read().split(b"\n")
        except (OSError, ValueError):
            return found
        for line in lines:
            try:
                change = json.loads(line.decode("utf-8"))
                if change.get("kind") == "edited":
                    found.add(change.get("ts"))
            except (ValueError, AttributeError):
                continue
        return found

    def name_done(self, names):
        """Marks the named pins as dealt with; for each, why it was skipped or
        None. A name is a pin's ts, or ts@send with the send number of the
        words that were answered."""
        results = []
        changed = False
        with self.write_lock:
            unprinted = self._unprinted()
            for name in names:
                send = ""
                if isinstance(name, str):
                    name, _, send = name.partition("@")
                ts = ts_text(name)
                live = None if ts is None else self._live_pin(ts)
                reason = None
                if live is None:
                    reason = "not a pin here"
                elif not live:
                    reason = "taken back"
                elif ts in unprinted or (send.isdigit() and self.changed_at.get(ts, 0) > int(send)):
                    reason = "changed since"
                elif self.done.get(ts) is not True:
                    self.done[ts] = True
                    changed = True
                results.append({"ts": name, "reason": reason})
            if changed:
                self._publish_done()
        return results

    def wait_job(self, report_id, seconds):
        """What came back for a job, once every group whose page was open has its
        report or seconds pass; None for a job this listener does not hold."""
        with self.reports_ready:
            job = self.jobs.get(report_id)
            if job is None:
                return None
            self.reports_ready.wait_for(
                lambda: all(g["report"] is not None or not g["open"] for g in job["groups"]), timeout=seconds)
            groups = []
            for g in job["groups"]:
                reason = None
                if g["report"] is None:
                    reason = "did not answer" if g["open"] else "not open"
                groups.append({"page": sorted(g["pages"])[0] if g["pages"] else None, "measure": list(g["measure"]),
                               "drops": list(g["drops"]), "targets": list(g["targets"]), "report": g["report"],
                               "reason": reason})
            return {"ok": True, "id": report_id, "groups": groups}

    # ---- the dial

    def read_dial(self):
        """dial.json as a dict, or None when it is missing or does not read whole."""
        try:
            with open(self.dial_path, "r", encoding="utf-8") as fh:
                state = json.load(fh)
        except (OSError, ValueError):
            return None
        return state if isinstance(state, dict) else None

    def write_dial(self, state):
        """dial.json written whole, or removed when state is None; call with dial_lock held."""
        if state is None:
            try:
                os.unlink(self.dial_path)
            except OSError:
                pass
            return
        annotate_write.write_atomic(self.dial_path, json.dumps(state), mode=0o600)

    @staticmethod
    def dial_letters(state):
        """The letters on the dial, in order; empty when nothing is on it."""
        positions = state.get("positions") if isinstance(state, dict) else None
        if not isinstance(positions, list):
            return []
        return [p["letter"] for p in positions if isinstance(p, dict) and isinstance(p.get("letter"), str)]

    @staticmethod
    def check_show(show):
        """A show as it will be kept, or a ValueError saying what is wrong with it.
        Words, details and the readout are kept as text; the page draws them as text."""
        if not isinstance(show, dict):
            raise ValueError("--show takes one JSON object")
        css = show.get("css", "")
        if not isinstance(css, str):
            raise ValueError("css must be text")
        positions = show.get("positions")
        if not isinstance(positions, list) or not MIN_DIAL_LETTERS <= len(positions) <= MAX_DIAL_LETTERS:
            raise ValueError("a dial takes 2 to 26 positions")
        kept, letters = [], []
        for item in positions:
            letter = item.get("letter") if isinstance(item, dict) else None
            if not isinstance(letter, str) or not DIAL_LETTER.match(letter):
                raise ValueError("each position's letter is one lowercase letter")
            if letter in letters:
                raise ValueError("letter %s is on the dial twice" % letter)
            word, detail = item.get("word", ""), item.get("detail", "")
            if not isinstance(word, str) or not (detail is None or isinstance(detail, str)):
                raise ValueError("a position's word and detail are text")
            letters.append(letter)
            kept.append({"letter": letter, "word": word, "detail": detail or ""})
        if not isinstance(show.get("nodes", []), (list, type(None))):
            raise ValueError("nodes must be a list")
        nodes = []
        for node in show.get("nodes") or []:
            if not isinstance(node, dict) or node.get("letter") not in letters:
                raise ValueError("each node's letter is one of the dial's letters")
            into, html = node.get("into"), node.get("html")
            if not isinstance(into, str) or not into.strip() or len(into) > MAX_STYLE_SELECTOR_CHARS or not isinstance(html, str):
                raise ValueError("a node has an into selector and html text")
            nodes.append({"letter": node["letter"], "into": into, "html": html})
        readout = show.get("readout")
        if not (readout is None or isinstance(readout, str)):
            raise ValueError("the readout is text or null")
        return {"css": css, "positions": kept, "nodes": nodes, "readout": readout}

    def claim_dial_view(self, wanted, conn, events):
        """Registers a dial page's stream under the tab id it asked for and returns
        the id it holds: an id still held by another open stream (a duplicated
        tab) gets a new one, a reloaded page keeps its own. The tab is the newest
        to have loaded, so it is the one that answers."""
        view = view_of(wanted)
        deadline = time.time() + VIEW_GRACE_SECONDS
        while True:
            with self.dial_tabs_lock:
                tab = self.dial_tabs.get(view) if view else None
                held = tab is not None and any(not socket_closed(c) for c, _ in tab.streams if c is not conn)
                if not held or time.time() >= deadline:
                    if held or not view:
                        view = os.urandom(16).hex()
                    tab = self.dial_tabs.setdefault(view, DialTab())
                    tab.streams = [(c, q) for c, q in tab.streams if not socket_closed(c)] + [(conn, events)]
                    tab.touched = time.time()
                    return view
            time.sleep(0.05)

    def release_dial_view(self, view, conn):
        with self.dial_tabs_lock:
            tab = self.dial_tabs.get(view)
            if tab is None:
                return
            tab.streams = [(c, q) for c, q in tab.streams if c is not conn]
            if not tab.streams:
                del self.dial_tabs[view]

    def touch_dial_view(self, view):
        """A letter clicked in that tab: it answers from now on."""
        with self.dial_tabs_lock:
            tab = self.dial_tabs.get(view_of(view)) if view_of(view) else None
            if tab is not None:
                tab.touched = time.time()

    def dial_answerer(self):
        """(view, events) of the dial page that last loaded or had a letter
        clicked, among those still holding a stream; None when none is open."""
        with self.dial_tabs_lock:
            live = []
            for view, tab in self.dial_tabs.items():
                open_streams = [q for c, q in tab.streams if not socket_closed(c)]
                if open_streams:
                    live.append((tab.touched, view, open_streams[-1]))
        if not live:
            return None
        _, view, events = max(live, key=lambda item: item[0])
        return view, events

    def dial_broadcast(self, event):
        with self.dial_tabs_lock:
            targets = [q for tab in self.dial_tabs.values() for _, q in tab.streams]
        for events in targets:
            events.put(event)

    def ask_dial(self, op, data, seconds):
        """Puts one question to the answering dial page and waits for its answer.
        {"error": "closed"} when no dial page is open, {"error": "silent"} when it
        did not answer in time, else {"answer": ...}."""
        found = self.dial_answerer()
        if found is None:
            return {"error": "closed"}
        view, events = found
        ask_id = os.urandom(8).hex()
        question = dict(data, id=ask_id, op=op)
        record = {"view": view, "answered": False, "answer": None, "question": question}
        with self.dial_answered:
            self.dial_asks[ask_id] = record
            while len(self.dial_asks) > MAX_HELD_ASKS:
                self.dial_asks.popitem(last=False)
        events.put(b"event: ask\ndata: " + json.dumps(question).encode("utf-8") + b"\n\n")
        with self.dial_answered:
            self.dial_answered.wait_for(lambda: record["answered"], timeout=seconds)
            if not record["answered"]:
                return {"error": "silent"}
            return {"answer": record["answer"]}

    @staticmethod
    def dial_answer(question, answer):
        """A dial page's answer kept in the shape its question asks for, or False
        when it is not that shape. Any script on the page can post here, so only
        the known fields are kept, as their own types, text cut short, and the
        selector and property names are the ones that were asked."""
        if not isinstance(answer, dict):
            return False

        def text(value, limit=MAX_STYLE_VALUE_CHARS):
            return value[:limit] if isinstance(value, str) else ""

        def count(value):
            return value if isinstance(value, int) and not isinstance(value, bool) and value >= 0 else 0

        def number(value):
            return value if isinstance(value, (int, float)) and not isinstance(value, bool) else 0

        def letter(value):
            return value if isinstance(value, str) and DIAL_LETTER.match(value) else None

        def letters(value):
            return [x for x in value if letter(x)][:MAX_DIAL_LETTERS] if isinstance(value, list) else []

        def flag(value):
            return value if isinstance(value, bool) else None

        op = question["op"]
        if op == "measure":
            found = count(answer.get("found"))
            if not found:
                return {"found": 0}
            values = answer.get("values") if isinstance(answer.get("values"), dict) else {}
            kept = {name: text(values.get(name)) for name in question["props"]}
            rect = answer.get("rect") if isinstance(answer.get("rect"), dict) else {}
            return {"found": found, "selector": question["selector"], "value": kept[question["props"][0]],
                    "values": kept, "rect": {k: number(rect.get(k)) for k in ("x", "y", "w", "h")}}
        if op == "show":
            return {"offered": letters(answer.get("offered")), "active": letter(answer.get("active"))}
        if op == "letter":
            return {"active": letter(answer.get("active"))}
        if op == "comments":
            return {"comments": answer.get("comments") is True}
        if op == "clear":
            return {"cleared": answer.get("cleared") is True}
        # read
        if answer.get("readable") is not True:
            return {"readable": False}
        rules = []
        for rule in answer.get("rules") if isinstance(answer.get("rules"), list) else []:
            if not isinstance(rule, dict):
                continue
            showed = rule.get("showed")
            if isinstance(showed, dict):
                showed = {text(k, 100): text(v) for k, v in list(showed.items())[:MAX_STYLE_PROPS] if isinstance(k, str)}
            else:
                showed = None
            condition = rule.get("condition")
            rules.append({"selector": text(rule.get("selector"), MAX_STYLE_SELECTOR_CHARS),
                          "condition": text(condition, MAX_STYLE_SELECTOR_CHARS) if isinstance(condition, str) else None,
                          "applies": flag(rule.get("applies")), "declarations": text(rule.get("declarations"), 4000),
                          "matched": count(rule.get("matched")), "visible": count(rule.get("visible")),
                          "showed": showed or None})
        added = []
        for node in answer.get("added") if isinstance(answer.get("added"), list) else []:
            if isinstance(node, dict):
                inside = node.get("inside")
                added.append({"markup": text(node.get("markup"), MAX_DIAL_MARKUP_CHARS), "seen": node.get("seen") is True,
                              "inside": text(inside, 200) if isinstance(inside, str) else None})
        frames = [{"name": text(f.get("name"), 200), "text": text(f.get("text"), MAX_DIAL_KEYFRAME_CHARS)}
                  for f in (answer.get("keyframes") if isinstance(answer.get("keyframes"), list) else [])
                  if isinstance(f, dict)]
        return {"readable": True, "active": letter(answer.get("active")), "offered": letters(answer.get("offered")),
                "rules": rules[:MAX_DIAL_RULES], "added": added[:MAX_DIAL_ADDED], "nested": count(answer.get("nested")),
                "unlettered": count(answer.get("unlettered")), "strays": count(answer.get("strays")),
                "keyframes": frames[:MAX_DIAL_KEYFRAMES]}

    def take_dial_answer(self, answer):
        """An answer counts only from the tab that was asked, once, and only in
        the shape its question asks for."""
        with self.dial_answered:
            record = self.dial_asks.get(answer.get("id"))
            if record is None or record["answered"] or view_of(answer.get("view")) != record["view"]:
                return False
            kept = self.dial_answer(record["question"], answer.get("answer"))
            if kept is False:
                return False
            record["answered"] = True
            record["answer"] = kept
            self.dial_answered.notify_all()
            return True

    def run_dial(self, question, seconds):
        """One dial command: changes dial.json when the question changes the dial,
        then asks the dial page. Returns the reply the command prints from."""
        op = question.get("op")
        with self.dial_lock:
            state = self.read_dial()
            letters = self.dial_letters(state)
            if op == "show":
                show = self.check_show(question.get("show"))
                new_letters = [p["letter"] for p in show["positions"]]
                gone = next((x for x in letters if x not in new_letters), None)
                if gone is not None:
                    return {"error": "missing", "letter": gone}
                show["letter"] = state.get("letter") if state and state.get("letter") in new_letters else new_letters[0]
                show["comments"] = bool(state and state.get("comments"))
                self.write_dial(show)
            elif op in ("letter", "read"):
                letter = question.get("letter")
                if not letters:
                    return {"error": "empty"}
                if letter not in letters:
                    return {"error": "missing", "letter": letter}
                if op == "letter":
                    state["letter"] = letter
                    self.write_dial(state)
            elif op == "comments":
                state = state or {}
                state["comments"] = True
                self.write_dial(state)
            elif op == "clear":
                self.write_dial(None)
        if op in ("show", "clear", "comments"):
            # Every dial page draws the dial as it now stands; one of them answers.
            self.dial_broadcast(DIAL_STATE_EVENT)
        data = {}
        if op == "measure":
            data = {"selector": question["selector"], "props": question["props"]}
        elif op in ("letter", "read"):
            data = {"letter": question["letter"]}
        return self.ask_dial(op, data, seconds)

    def click_dial(self, view, letter):
        """A letter clicked on a dial page: it goes on the dial and that tab
        answers from now on. False when the letter is not on the dial."""
        with self.dial_lock:
            state = self.read_dial()
            if letter not in self.dial_letters(state):
                return False
            state["letter"] = letter
            self.write_dial(state)
        self.touch_dial_view(view)
        return True

    def replace_state(self, cleared, pins, sent_at=None, deleted=None):
        """The only write path: append to the history, then temp file in the same
        directory and os.replace for current.json, then append the changes this
        write makes to the change log. The history and the change log are only
        ever opened for append, so no restart or write can shorten them."""
        with self.write_lock:
            self.seq += 1
            state = {"seq": self.seq, "cleared": cleared, "pins": pins}
            if sent_at is not None:
                state["sent_at"] = sent_at
            if deleted:
                state["deleted"] = deleted
            with open(self.history_path, "a", encoding="utf-8") as ledger:
                ledger.write(json.dumps(state) + "\n")
                ledger.flush()
                os.fsync(ledger.fileno())
            replace_json(self.current_path, state)
            if cleared:
                changes = [{"seq": self.seq, "kind": "cleared"}]
            else:
                changes = compute_changes(self.latest, self.seq, pins, deleted or [])
            if changes:
                with open(self.changes_path, "a", encoding="utf-8") as log:
                    log.write("".join(json.dumps(c) + "\n" for c in changes))
                    log.flush()
                    os.fsync(log.fileno())
            left = False
            for change in changes:
                kind, pin_ts = change["kind"], change.get("ts")
                if kind in ("added", "edited"):
                    self.changed_at[pin_ts] = self.seq
                if kind in ("edited", "deleted"):
                    left = self.done.pop(pin_ts, None) is not None or left
            if left:
                self._publish_done()
            return self.seq


LOCAL_HOSTS = ("127.0.0.1", "localhost")
HOST_PORT_SUFFIX = re.compile(r":[0-9]+$")


def host_is_local(header):
    """True when the Host header names this machine: 127.0.0.1 or localhost,
    any case, with an optional :port. A browser sends the page's own host, so a
    rebound name (evil.example resolving to 127.0.0.1) never matches."""
    if not header:
        return False
    return HOST_PORT_SUFFIX.sub("", header.strip().lower()) in LOCAL_HOSTS


class Routes:
    """The routes a page and the commands use. Served on the listener's own
    port by Handler, and under /__craft__/ on every door by DoorRequest.
    channel is the Channel either way; door is the DoorState a request came
    through, None on the listener's own port. A door's routes carry no
    allow-origin header (the page calls its own address) and take the door's
    code, never the session's; the commands' routes are not served there."""

    cors = True
    door = None

    def _cors(self):
        if self.cors:
            self.send_header("Access-Control-Allow-Origin", ALLOW_ORIGIN)

    def _send(self, status, payload=None):
        body = b"" if payload is None else json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self._cors()
        if payload is not None:
            self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    def _refuse(self, status, error):
        """Answers a refused request and closes the connection. The allow-origin
        header stays on the refusal: without it the page's fetch rejects and the
        page could not tell a refusal from a listener that is gone. Bytes the
        client already sent are discarded unread by the handler (never parsed),
        so closing does not reset the connection under the answer."""
        self.close_connection = True
        body = json.dumps({"ok": False, "error": error}).encode("utf-8")
        self.send_response(status)
        self._cors()
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
        self.wfile.flush()
        self._discard_declared_body()

    def _discard_declared_body(self):
        """Drops the body a refused request declared (capped), after the answer
        went out, so the close is a clean FIN rather than a reset."""
        try:
            length = int(self.headers.get("Content-Length") or 0)
            self.connection.shutdown(socket.SHUT_WR)
            remaining = min(max(length, 0), MAX_BODY_BYTES)
            while remaining > 0:
                chunk = self.rfile.read(min(remaining, 65536))
                if not chunk:
                    break
                remaining -= len(chunk)
        except (OSError, ValueError):
            pass

    def _expected_code(self):
        return self.channel.session_code if self.door is None else self.door.code

    def _admitted(self, query):
        """True when the request may be served; otherwise it has been answered.
        Checks in order, all before any body is read or any state changes: the
        Host names this machine (defeats DNS rebinding), no Transfer-Encoding
        (bodies are framed by Content-Length only), and the code query value
        equals the session's, or on a door the door's own."""
        # A door has checked the name it was asked by before it came here.
        if self.door is None and not host_is_local(self.headers.get("Host")):
            self._refuse(403, "forbidden")
            return False
        if self.headers.get("Transfer-Encoding") is not None:
            self._refuse(411, "length required")
            return False
        supplied = (parse_qs(query).get("code") or [""])[0]
        if not hmac.compare_digest(supplied.encode("utf-8"), self._expected_code().encode("utf-8")):
            self._refuse(403, "forbidden")
            return False
        return True

    def _read_body(self):
        """Body bytes, or None after answering 400/413 itself."""
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            self.close_connection = True
            self._send(400, {"ok": False, "error": "bad Content-Length"})
            return None
        if length < 0 or length > MAX_BODY_BYTES:
            self.close_connection = True
            self._send(413, {"ok": False, "error": "body too large"})
            return None
        return self.rfile.read(length) if length else b""

    def _peer_closed(self):
        """True once the page has hung up (EOF or reset on the held socket)."""
        try:
            readable, _, _ = select.select([self.connection], [], [], 0)
            return bool(readable) and self.connection.recv(1, socket.MSG_PEEK) == b""
        except (OSError, ValueError):
            return True

    def _write_chunk(self, data):
        self.wfile.write(b"%x\r\n" % len(data) + data + b"\r\n")
        self.wfile.flush()

    def _serve_stream(self, registry, query=None, live=False):
        """Holds the connection open, writing each event queued on a member of
        the registry and flushing it. Through a door the stream is also counted
        against that door, which may end it. With a query (the change stream) the
        connection is held under the tab id it names, and a tab handed a new id
        is told it first. live: a baked page's /events stream, held under its tab
        id among the baked pages when it names one (a page baked before tab ids
        names none and is only reloaded)."""
        self.send_response(200)
        self._cors()
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()
        self.close_connection = True
        view = None
        look = False
        tabs = None
        if live:
            params = parse_qs(query or "")
            wanted = (params.get("view") or [None])[0]
            if view_of(wanted):
                tabs = self.channel.live_tabs
                view = self.channel.claim_view(wanted, self.connection, claim((params.get("page") or [None])[0]),
                                               None, tabs=tabs)
        elif query is not None:
            params = parse_qs(query)
            wanted = (params.get("view") or [None])[0]
            page = claim((params.get("page") or [None])[0])
            if page is not None and self.door is not None:
                page = self.door.page_of(page)
            facts = {"at": (params.get("at") or [None])[0]}
            try:
                facts["size"] = {"w": int((params.get("w") or [""])[0]), "h": int((params.get("h") or [""])[0])}
            except ValueError:
                pass
            view = self.channel.claim_view(wanted, self.connection, page, claim((params.get("run") or [None])[0]),
                                           self.door, facts)
            look = self.door is not None and self.channel.is_look(view)
        events = registry.add()
        if look:
            self.channel.look_streams.add_queue(events)
        self.channel.queue_done(events)
        entry = None
        if self.door is not None:
            entry = self.door.add_stream(events, self.headers.get("User-Agent") or "", self.connection, look)
        try:
            self._write_chunk(b": connected\n\n")
            if view is not None and view != wanted:
                self._write_chunk(b"event: view\ndata: " + view.encode("ascii") + b"\n\n")
            while True:
                try:
                    event = events.get(timeout=STREAM_POLL_SECONDS)
                except queue.Empty:
                    if self._peer_closed():
                        return
                    continue
                if event is STREAM_END:
                    self.wfile.write(b"0\r\n\r\n")
                    self.wfile.flush()
                    return
                self._write_chunk(event)
        except (OSError, ValueError):
            return
        finally:
            registry.remove(events)
            self.channel.look_streams.remove(events)
            if entry is not None:
                self.door.remove_stream(entry)
            if view is not None:
                self.channel.release_view(view, self.connection, tabs)

    def _serve_dial_stream(self, query):
        """Holds a dial page's stream through its door: the state event when the
        dial changes, the questions put to this tab, and the door's own events
        (reload, leave, paused). The tab is told first when it was handed a new id."""
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Transfer-Encoding", "chunked")
        self.end_headers()
        self.close_connection = True
        wanted = (parse_qs(query).get("view") or [None])[0]
        events = queue.Queue()
        view = self.channel.claim_dial_view(wanted, self.connection, events)
        entry = self.door.add_stream(events, self.headers.get("User-Agent") or "", self.connection)
        try:
            self._write_chunk(b": connected\n\n")
            if view != wanted:
                self._write_chunk(b"event: view\ndata: " + view.encode("ascii") + b"\n\n")
            while True:
                try:
                    event = events.get(timeout=STREAM_POLL_SECONDS)
                except queue.Empty:
                    if self._peer_closed():
                        return
                    continue
                if event is STREAM_END:
                    self.wfile.write(b"0\r\n\r\n")
                    self.wfile.flush()
                    return
                self._write_chunk(event)
        except (OSError, ValueError):
            return
        finally:
            self.door.remove_stream(entry)
            self.channel.release_dial_view(view, self.connection)

    def _serve_dial_script(self):
        """The dial page script, read from its fence per request."""
        body = dial_source()
        if body is None:
            self._send(404, {"ok": False, "error": "dial source not found"})
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/javascript; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _serve_overlay(self):
        """The overlay fence as a script. Reads the reference per request and
        never touches current.json or history.jsonl."""
        body = overlay_source()
        if body is None:
            self._send(404, {"ok": False, "error": "overlay source not found"})
            return
        self.send_response(200)
        self._cors()
        self.send_header("Content-Type", "text/javascript; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Cross-Origin-Resource-Policy", "cross-origin")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _serve_session_css(self, query="", name="session.css"):
        """The session's sheet (or a mockup's, live.css), read per request; an
        absent sheet is empty. The hidden copy asks with look=1 and gets the last
        try's blocks laid over it; the user's pages never ask for that."""
        try:
            with open(os.path.join(self.channel.session_dir, name), "rb") as fh:
                body = fh.read()
        except OSError:
            body = b""
        if name == "session.css" and self.door is not None and (parse_qs(query).get("look") or [""])[0] == "1":
            body = trial_sheet(self.channel.session_dir, body)
        self.send_response(200)
        self._cors()
        self.send_header("Content-Type", "text/css; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Cross-Origin-Resource-Policy", "cross-origin")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    def _serve_applied(self, query):
        """Long-polls for the page report of one sheet job."""
        params = parse_qs(query)
        report_id = (params.get("id") or [""])[0]
        try:
            seconds = float((params.get("wait") or [DEFAULT_REPORT_WAIT])[0])
        except ValueError:
            seconds = DEFAULT_REPORT_WAIT
        seconds = min(max(seconds, 0.0), MAX_REPORT_WAIT)
        answer = self.channel.wait_job(report_id, seconds)
        if answer is None:
            self._send(404, {"ok": False, "error": "no report"})
        else:
            self._send(200, answer)

    def route_get(self, path, query):
        if not self._admitted(query):
            return
        own_port = self.door is None
        if path == "/applied":
            self._serve_applied(query)
        elif path == "/overlay.js":
            self._serve_overlay()
        elif path == "/health":
            health = {
                "ok": True,
                "port": self.channel.server_address[1],
                "clients": self.channel.client_count(),
            }
            if own_port:
                health.update(self.channel.doors_health())
            self._send(200, health)
        elif path == "/session.css":
            self._serve_session_css(query)
        elif path == "/events" and own_port:
            self._serve_stream(self.channel.events, query, live=True)
        elif path == "/live.css" and own_port:
            self._serve_session_css(query, "live.css")
        elif path == "/changes":
            self._serve_stream(self.channel.change_streams, query)
        elif path == "/look" and not own_port:
            self._serve_look_route(query)
        elif path == "/dial.js" and not own_port:
            self._serve_dial_script()
        elif path == "/dial/state" and not own_port:
            self._send(200, {"ok": True, "state": self.channel.read_dial()})
        elif path == "/dial/events" and not own_port:
            self._serve_dial_stream(query)
        elif path == "/look/target" and own_port:
            go = self.channel.plan_go()
            if go is None:
                self._send(200, {"ok": False})
            else:
                self._send(200, {"ok": True, "id": go["id"], "size": go["size"], "page": go["page"]})
        elif path == "/look/door" and own_port:
            target = self.channel.look_target()
            door = target["door"] if target else None
            url = self.channel.look_url(door) if door else None
            self._send(200, {"ok": url is not None, "url": url})
        elif path == "/look/state" and own_port:
            self._send(200, {"ok": True, "connected": self.channel.look_connected()})
        else:
            self._send(404, {"ok": False, "error": "not found"})

    def _serve_look_route(self, query):
        """Marks the browser's tab as the hidden copy and sends it on to the page.
        Only craft's own browser holds the key; any other request is refused, so a
        page cannot make itself the hidden copy and be sent another tab's address.
        The tab id and the move ride in a JSON element the inline script reads;
        both are written into the tab's sessionStorage, which survives the move
        and every reload."""
        identity = self.channel.look_identity()
        params = parse_qs(query)
        supplied = (params.get("key") or [""])[0]
        if not identity or not hmac.compare_digest(supplied.encode("utf-8"), identity["key"].encode("utf-8")):
            self._refuse(403, "forbidden")
            return
        to, go = self.channel.look_landing(self.door, (params.get("go") or [None])[0])
        data = js_text({"view": identity["view"], "to": to, "go": go})
        body = ("<!doctype html><meta charset=\"utf-8\"><title>craft</title>\n"
                "<script id=\"ca-look\" type=\"application/json\">%s</script>\n"
                "<script>(function () { var d = JSON.parse(document.getElementById('ca-look').textContent);\n"
                "try { sessionStorage.setItem('ca-look', '1'); sessionStorage.setItem('ca-view', d.view);\n"
                "if (d.go) sessionStorage.setItem('ca-look-go', JSON.stringify(d.go)); else sessionStorage.removeItem('ca-look-go'); }\n"
                "catch (e) { /* no storage: the page loads as a page of the user's would, and never counts */ }\n"
                "location.replace(location.origin + d.to); })();</script>\n" % data).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _json_body(self, body):
        """The body parsed as JSON, or None after answering 400."""
        try:
            return whole_text(json.loads(body.decode("utf-8")))
        except (ValueError, UnicodeDecodeError):
            self._send(400, {"ok": False, "error": "body is not JSON"})
            return None

    @staticmethod
    def _done_names(body):
        """The list of a {"done": [...]} body, else None."""
        try:
            parsed = whole_text(json.loads(body.decode("utf-8")))
        except (ValueError, UnicodeDecodeError):
            return None
        names = parsed.get("done") if isinstance(parsed, dict) else None
        return names if isinstance(names, list) else None

    def _json_object_with_id(self, body):
        """The body as a dict with a string id, or None after answering 400."""
        try:
            parsed = whole_text(json.loads(body.decode("utf-8")))
        except (ValueError, UnicodeDecodeError):
            self._send(400, {"ok": False, "error": "body is not JSON"})
            return None
        if not isinstance(parsed, dict) or not isinstance(parsed.get("id"), str):
            self._send(400, {"ok": False, "error": "body must be an object with a string id"})
            return None
        return parsed

    def _style_question(self, body):
        """{id, selector, props} from the body, or None after answering 400."""
        question = self._json_object_with_id(body)
        if question is None:
            return None
        selector, props = question.get("selector"), question.get("props")
        if not isinstance(selector, str) or not selector.strip() or len(selector) > MAX_STYLE_SELECTOR_CHARS:
            self._send(400, {"ok": False, "error": "selector must be text"})
            return None
        if (not isinstance(props, list) or not props or len(props) > MAX_STYLE_PROPS
                or not all(isinstance(name, str) and STYLE_PROP_PATTERN.match(name) for name in props)):
            self._send(400, {"ok": False, "error": "props must be CSS property names"})
            return None
        return {"id": question["id"], "selector": selector, "props": props}

    def _from_this_door(self, items):
        """Through a door, the site part of each item's page is the door's own:
        the page can claim anything, the door knows where it came from."""
        if self.door is None:
            return
        for item in items:
            if isinstance(item, dict) and "page" in item:
                item["page"] = self.door.page_of(item["page"])

    def route_post(self, path, query):
        if not self._admitted(query):
            return
        body = self._read_body()
        if body is None:
            return
        own_port = self.door is None
        if path == "/pins":
            pins = self._json_body(body)
            if pins is None:
                return
            deleted, probes, meta = [], [], None
            if isinstance(pins, dict) and isinstance(pins.get("pins"), list):
                meta = pins
                pins = meta["pins"]
                deleted = meta["deleted"] if isinstance(meta.get("deleted"), list) else []
                probes = meta["probes"] if isinstance(meta.get("probes"), list) else []
            elif not isinstance(pins, list):
                self._send(400, {"ok": False, "error": "body must be a JSON array of pins or an object with a pins array"})
                return
            if meta is not None and self.channel.is_look(view_of(meta.get("view"))):
                self._send(403, {"ok": False, "error": "the hidden copy sends no pins"})
                return
            self._from_this_door(pins)
            self._from_this_door(probes)
            if meta is not None and claim(meta.get("page")) is not None:
                self._from_this_door([meta])
            if probes:
                self.channel.merge_probes(probes)
            sent_at = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            # Only the pins and the withdrawn ts are written; the tab, its address
            # and its window size stay in memory.
            seq = self.channel.replace_state(False, pins, sent_at, deleted)
            self.channel.note_send(seq, pins, deleted, meta)
            # A resend of words already logged publishes nothing, so the reply carries what is done.
            with self.channel.write_lock:
                done = dict(self.channel.done)
            self._send(200, {"ok": True, "seq": seq, "count": len(pins), "done": done})
        elif path == "/sheet" and own_port:
            names = self._done_names(body)
            if names is not None:
                # No sheet changed, so the pages hear nothing but the object.
                self._send(200, {"ok": True, "results": self.channel.name_done(names)})
                return
            job = self._json_object_with_id(body)
            if job is not None:
                self.channel.plan_job(job)
                delivered = self.channel.change_streams.broadcast(
                    b"event: sheet\ndata: " + json.dumps(job).encode("utf-8") + b"\n\n")
                self._send(200, {"ok": True, "delivered": delivered})
        elif path == "/style" and own_port:
            question = self._style_question(body)
            if question is not None:
                record = self.channel.plan_style(question)
                delivered = self.channel.change_streams.broadcast(
                    b"event: style\ndata: " + json.dumps(question).encode("utf-8") + b"\n\n")
                self._send(200, {"ok": True, "delivered": delivered, "open": record["groups"][0]["open"]})
        elif path == "/applied":
            report = self._json_object_with_id(body)
            if report is not None:
                if claim(report.get("page")) is not None:
                    self._from_this_door([report])
                if isinstance(report.get("probes"), list):
                    self._from_this_door(report["probes"])
                self._send(200, {"ok": True, "counted": self.channel.take_report(report)})
        elif path == "/clear":
            seq = self.channel.replace_state(True, [])
            self._send(200, {"ok": True, "seq": seq, "cleared": True})
        elif path == "/live" and own_port:
            job = self._json_object_with_id(body)
            if job is not None:
                self.channel.plan_job(job, live=True)
                delivered = self.channel.events.broadcast(
                    b"event: live\ndata: " + json.dumps(job).encode("utf-8") + b"\n\n")
                self._send(200, {"ok": True, "delivered": delivered})
        elif path == "/announce" and own_port:
            delivered = self.channel.broadcast(RELOAD_EVENT)
            self._send(200, {"ok": True, "delivered": delivered})
        elif path == "/door" and own_port:
            self._open_door(body)
        elif path == "/doors/reload" and own_port:
            self._send(200, {"ok": True, "delivered": self.channel.reload_doors()})
        elif path == "/doors/close" and own_port:
            self._send(200, {"ok": True, "closed": self.channel.close_doors()})
        elif path == "/look/here" and not own_port:
            here = self._json_body(body)
            if not isinstance(here, dict):
                if here is not None:
                    self._send(400, {"ok": False, "error": "body must be an object"})
                return
            page = self.door.page_of(here.get("page")) if claim(here.get("page")) else None
            view = view_of(here.get("view"))
            if self.channel.is_look(view):
                self.channel.note_tab(view, page, None, here)
            go_id = here.get("go") if isinstance(here.get("go"), str) else ""
            self._send(200, {"ok": True, "counted": self.channel.note_arrival(go_id, view, page, here.get("error"))})
        elif path == "/look/go" and own_port:
            params = parse_qs(query)
            try:
                seconds = float((params.get("wait") or [MAX_LOOK_WAIT])[0])
            except ValueError:
                seconds = MAX_LOOK_WAIT
            seconds = min(max(seconds, 0.0), MAX_LOOK_WAIT)
            self._send(200, dict(self.channel.send_go((params.get("id") or [""])[0], seconds), ok=True))
        elif path == "/dial" and own_port:
            self._dial_command(query, body)
        elif path == "/dial/letter" and not own_port:
            click = self._json_body(body)
            if click is None:
                return
            letter = click.get("letter") if isinstance(click, dict) else None
            if not isinstance(letter, str) or not self.channel.click_dial(click.get("view"), letter):
                self._send(400, {"ok": False, "error": "that letter is not on the dial"})
                return
            self._send(200, {"ok": True})
        elif path == "/dial/answer" and not own_port:
            answer = self._json_object_with_id(body)
            if answer is not None:
                self._send(200, {"ok": True, "counted": self.channel.take_dial_answer(answer)})
        elif path == "/look/sheet" and own_port:
            job = self._json_object_with_id(body)
            if job is not None:
                record = self.channel.plan_job(job, look=True)
                delivered = self.channel.look_streams.broadcast(
                    b"event: sheet\ndata: " + json.dumps(job).encode("utf-8") + b"\n\n")
                self._send(200, {"ok": True, "delivered": delivered, "open": record["groups"][0]["open"]})
        else:
            self._send(404, {"ok": False, "error": "not found"})

    def _dial_command(self, query, body):
        """One dial command from annotate-run.sh: {op, ...}. A malformed question
        is answered 400 with what is wrong; anything else 200 with the reply."""
        question = self._json_body(body)
        if question is None:
            return
        op = question.get("op") if isinstance(question, dict) else None
        if op not in DIAL_OPS:
            self._send(400, {"ok": False, "error": "a dial question names one of: " + ", ".join(DIAL_OPS)})
            return
        if op == "measure":
            selector, props = question.get("selector"), question.get("props")
            if not isinstance(selector, str) or not selector.strip() or len(selector) > MAX_STYLE_SELECTOR_CHARS:
                self._send(400, {"ok": False, "error": "--measure takes a CSS selector of at most 2000 characters"})
                return
            if (not isinstance(props, list) or not props or len(props) > MAX_STYLE_PROPS
                    or not all(isinstance(n, str) and STYLE_PROP_PATTERN.match(n) for n in props)):
                self._send(400, {"ok": False, "error": "--props takes CSS property names separated by commas, at most 64"})
                return
        if op in ("letter", "read") and not isinstance(question.get("letter"), str):
            self._send(400, {"ok": False, "error": "a letter is required"})
            return
        try:
            seconds = float((parse_qs(query).get("wait") or [DEFAULT_DIAL_WAIT])[0])
        except ValueError:
            seconds = DEFAULT_DIAL_WAIT
        try:
            reply = self.channel.run_dial(question, min(max(seconds, 0.0), MAX_DIAL_WAIT))
        except ValueError as error:
            self._send(400, {"ok": False, "error": str(error)})
            return
        self._send(200, dict(reply, ok="error" not in reply))

    def _open_door(self, body):
        """Opens the door for {site, flow}, or answers with the one it already has."""
        wanted = self._json_body(body)
        if wanted is None:
            return
        site = wanted.get("site") if isinstance(wanted, dict) else None
        flow = wanted.get("flow", "annotate") if isinstance(wanted, dict) else None
        at = wanted.get("at") if isinstance(wanted, dict) and claim(wanted.get("at")) else None
        if not isinstance(site, str) or flow not in DOOR_FLOWS:
            self._send(400, {"ok": False, "error": "body must be {site, flow}"})
            return
        try:
            state = self.channel.open_door(site, flow, at)
        except ValueError:
            self._send(400, {"ok": False, "error": "not a site address"})
            return
        except OSError:
            self._send(503, {"ok": False, "error": "no port is free for the door"})
            return
        if state is None:
            self._send(502, {"ok": False, "error": "nothing answers"})
            return
        self._send(200, {"ok": True, "site": state.site, "port": state.port, "address": state.address,
                         "connected": state.connected()})


class Handler(Routes, BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    @property
    def channel(self):
        return self.server

    def setup(self):
        # A stalled client frees its thread: reads and writes on the accepted
        # connection give up after the server's socket timeout.
        self.timeout = self.server.socket_timeout
        super().setup()

    def log_message(self, format, *args):  # noqa: A002 - signature fixed by the base class
        pass

    def do_OPTIONS(self):
        # The preflight URL carries the page's query, but the browser sends no
        # code on a preflight, so only the Host is checked.
        if not host_is_local(self.headers.get("Host")):
            self._refuse(403, "forbidden")
            return
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", ALLOW_ORIGIN)
        self.send_header("Access-Control-Allow-Headers", ALLOW_HEADERS)
        self.send_header("Access-Control-Allow-Methods", ALLOW_METHODS)
        self.send_header("Access-Control-Allow-Private-Network", "true")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        route = urlsplit(self.path)
        self.route_get(route.path, route.query)

    def do_POST(self):
        route = urlsplit(self.path)
        self.route_post(route.path, route.query)


class DoorRequest(Routes):
    """One request a door handed over under /__craft__/, answered by the same
    routes as the listener's own port. Reads and writes go through the door's
    own handler, so its connection handling (keep-alive, close) stays its own."""

    cors = False

    def __init__(self, handler, channel, door):
        self.handler = handler
        self.channel = channel
        self.door = door
        self.headers = handler.headers
        self.rfile = handler.rfile
        self.wfile = handler.wfile
        self.connection = handler.connection
        self.command = handler.command

    @property
    def close_connection(self):
        return self.handler.close_connection

    @close_connection.setter
    def close_connection(self, value):
        self.handler.close_connection = value

    def send_response(self, code, message=None):
        self.handler.send_response(code, message)

    def send_header(self, keyword, value):
        self.handler.send_header(keyword, value)

    def end_headers(self):
        self.handler.end_headers()

    def serve(self, path, query):
        route = path[len(DOOR_BASE):]
        if self.command != "POST" and self.headers.get("Content-Length") not in (None, "0"):
            # A body the routes never read would be taken for the next request.
            self.close_connection = True
        if self.command == "GET":
            self.route_get(route, query)
        elif self.command == "POST":
            self.route_post(route, query)
        else:
            self.close_connection = True
            self._send(404, {"ok": False, "error": "not found"})


SESSION_CODE_FILE = "session-code"
SESSION_CODE_PATTERN = re.compile(r"^[0-9a-f]{32}$")


def load_or_create_session_code(session_dir):
    """Return the session's code, creating the file when it does not exist.

    The file is 32 lowercase hex characters, mode 0600, and lives as long as
    the session folder, so a re-armed listener keeps the code that pages and
    baked mockups already carry. A malformed file is replaced atomically.

    A new code is written to a temp file first and only then put at the
    path, so the path never exists half-written: a reader racing a creator
    sees no file or the whole code, never an empty file it would replace."""
    path = os.path.join(session_dir, SESSION_CODE_FILE)
    for _ in range(3):
        try:
            with open(path, "r", encoding="utf-8") as handle:
                existing = handle.read().strip()
            if SESSION_CODE_PATTERN.match(existing):
                return existing
            replace = True
        except FileNotFoundError:
            replace = False
        except OSError:
            replace = True
        session_code = os.urandom(16).hex()
        # A malformed file is replaced; a missing one gets the exclusive create,
        # which returns False when another caller put its code there first,
        # and the loop then reads that one.
        if not annotate_write.write_atomic(path, session_code + "\n", exclusive=not replace):
            continue
        return session_code
    raise OSError("could not settle the session code file")


def close_look_browser(session_dir):
    """Closes the hidden copy's browser by the name in look.json, and only that
    name. Run from its looks folder, as every playwright-cli call is; what it
    prints is dropped, because it can repeat the page's whole address."""
    try:
        with open(os.path.join(session_dir, "look.json"), "r", encoding="utf-8") as fh:
            name = json.load(fh).get("name")
    except (OSError, ValueError, AttributeError):
        return
    tool = shutil.which("playwright-cli")
    if not isinstance(name, str) or not re.match(r"^ca[0-9a-f]{8}$", name) or not tool:
        return
    folder = os.path.join(session_dir, "looks")
    try:
        subprocess.run([tool, "-s=" + name, "close"], cwd=folder if os.path.isdir(folder) else session_dir,
                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
    except (OSError, subprocess.SubprocessError):
        pass


def stop_listening(signum, frame):
    """A stop (Claude Code ending the background command, or a kill without -9)
    ends serve_forever in the main thread, so the browser is closed on the way out."""
    raise KeyboardInterrupt


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--dir", help="the session directory holding current.json")
    parser.add_argument("--socket-timeout", type=float, default=DEFAULT_SOCKET_TIMEOUT, metavar="SECONDS",
                        help="seconds a connection may stall before it is closed (default %(default)s)")
    parser.add_argument("--print-overlay", action="store_true", help="print the overlay script and exit")
    parser.add_argument("--print-clear", action="store_true", help="print the canonical annotate clear and exit")
    args = parser.parse_args()

    if args.print_overlay:
        body = overlay_source()
        if body is None:
            sys.stderr.write("annotate-channel: overlay source not found in annotate-overlay.md\n")
            return 1
        sys.stdout.buffer.write(body)
        sys.stdout.buffer.flush()
        return 0
    if args.print_clear:
        body = fence_source(CLEAR_FENCE_OPEN)
        if body is None:
            sys.stderr.write("annotate-channel: annotate-clear fence not found in annotate-overlay.md\n")
            return 1
        sys.stdout.buffer.write(body)
        sys.stdout.buffer.flush()
        return 0
    if not args.dir:
        parser.error("--dir is required unless --print-overlay or --print-clear is given")

    os.makedirs(args.dir, exist_ok=True)
    # The session-code file exists before the port is announced, so the arm that reads
    # the port can stamp the code at once. Callers read it from the file.
    session_code = load_or_create_session_code(args.dir)
    server = Channel(args.dir, session_code, args.socket_timeout)
    # Doors open before the port is announced: a command that waits for the
    # port then reads which doors moved or were lost.
    server.reopen_doors()
    port = server.server_address[1]
    # A listener started as a background command prints to its own log, so the
    # session folder carries the port for every command that needs it.
    annotate_write.write_atomic(os.path.join(args.dir, "port"), "%d\n" % port)
    print("PORT %d" % port, flush=True)
    for signum in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(signum, stop_listening)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        close_look_browser(args.dir)
    return 0


if __name__ == "__main__":
    sys.exit(main())

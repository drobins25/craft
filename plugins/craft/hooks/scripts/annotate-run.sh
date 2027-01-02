#!/bin/bash
# annotate-run.sh - the single entry seam for the annotation capture channel.
#
# Usage:
#   annotate-run.sh arm     [--root R] [--session ID] [--owner-pid PID] [--background]   (--background: prepares the session and prints SESSION <id> LISTEN; listen starts the listener)
#   annotate-run.sh listen  [--root R] --session ID   (run as a Claude Code background command: becomes the listener, so stopping this command stops the listener)
#   annotate-run.sh ready   [--root R] --session ID [--timeout SECONDS]   (waits for the listener started by listen; prints SESSION <id> PORT <port>)
#   annotate-run.sh status  [--root R] (--session ID | --all)   (CLIENTS is a count, or 'unreachable' when the listener does not answer)
#   annotate-run.sh wait    [--root R] --session ID --timeout SECONDS [--since SEQ]   (--since: the last seq already acted on; a SEND past it returns at once)
#   annotate-run.sh clear   [--root R] --session ID   (closes the hidden browser, sends every door's pages back to the real site and closes the doors, empties live.css, then posts the tombstone; the looks folder goes)
#   annotate-run.sh announce [--root R] --session ID
#   annotate-run.sh sweep   [--root R]
#   annotate-run.sh begin   [--root R] --session ID [--subject TEXT] [--resume RECORD] [--page ADDRESS] [--code DIR]   (--code: the folder the app runs from, when it is not the project folder; pins are matched to its files; annotate only: marks the run's start seq; --resume seeds the sheet from a saved open record and names it in run.json; every page already held through a door reloads; --page then does what open does and opens the hidden copy: LOOK ready or LOOK none - <reason>)
#   annotate-run.sh open    [--root R] --session ID --page ADDRESS [--flow annotate|dial] [--no-show] [--code DIR]   (opens the door for the page's site and the page in the default browser; prints OPEN <door address>, then NOTICE for an outside site)
#   annotate-run.sh watch   [--root R] --session ID [--once] [--no-run]   (prints each new change from the saved position as one line; --once blocks until one batch prints, then exits; needs an annotate run unless --no-run, which mockup uses)
#   annotate-run.sh apply   [--root R] --session ID [--drop KEY]... [--target TS=SELECTOR]... [--words TS@SEND]... [--tried | --no-run]   (--words: the send number on the pin line whose words the blocks answer, not with --tried; UNMEASURED <key> for a block with nothing to measure at the page's size; blocks on stdin, or with --tried the last try's; writes them, pushes the page, prints what the pin's own page measured, one APPLIED block per page, or NO RECEIPT <key> <reason>; DIFFERS <key> <what> and one more LOOK for a key that landed unlike its trial. --no-run, a mockup's tweak: writes live.css instead of session.css, and only a baked page answers)
#   annotate-run.sh apply   [--root R] --session ID --done TS[@SEND] [--done TS[@SEND]]... [--no-run]   (names pins as dealt with, SEND being the send number on the pin line that was answered, in a command of its own; reads no stdin and needs no run; prints DONE <ts> per pin, or DONE <ts> skipped - not a pin here | taken back | changed since)
#   annotate-run.sh try     [--root R] --session ID [--crop SELECTOR | --wide | --full] [--target TS=SELECTOR]... [--words TS@SEND]...   (annotate only: blocks on stdin, shown on the hidden copy alone; prints TRIED <page>, the measured lines, then LOOK <picture> or LOOK none - <reason>)
#   annotate-run.sh look    [--root R] --session ID [--crop SELECTOR | --wide | --full | --open]   (one picture of the hidden copy, changing nothing; --open opens the hidden browser)
#   annotate-run.sh kind    --page URL   (prints project or external; needs no session)
#   annotate-run.sh loader  [--root R] --session ID --page URL [--run]   (--run: annotate only, also stamps the run id; project page: ONE line of page script that loads the served overlay; external page: EXTERNAL)
#   annotate-run.sh bake    [--root R] --session ID --file PATH [--same-version] [--through SEND]   (mockup: splices the stamps and the overlay into the page file, and the option bar ahead of them when the page has two or more option containers, before the session is checked; every bake is a new version unless --same-version keeps the one the page holds; --through: the last send the version answers, else the kept version's number, else the newest send saved)
#   annotate-run.sh strip   --file PATH   (mockup: removes every baked overlay and option bar element; needs no session)
#   annotate-run.sh show    --file PATH   (mockup: opens the page file in the default browser; needs no session)
#   annotate-run.sh ensure  [--root R] --session ID   (read beat: OK PORT p | REARMED PORT p STREAK k | GONE | FAILED; restarts a dead or hung listener)
#   annotate-run.sh style   [--root R] --session ID --selector CSS --props NAME[,NAME...]   (asks the user's page for the computed value of each named property on the first element the selector matches; prints one JSON line of values, null when nothing matches, or NO RECEIPT style <reason>; writes nothing)
#   annotate-run.sh dial    [--root R] --session ID (--measure SELECTOR --props NAME[,NAME...] | --show | --letter X | --read X | --comments | --clear)   (asks the dial page the user has open at a dial door; --show takes the candidates as JSON on stdin; prints the page's answer as one JSON line, or exits 1 with: no dial page is open, the dial page did not answer, nothing is on the dial, letter <x> is missing)
#   annotate-run.sh disarm  [--root R] --session ID
#
# dial: a door opened with --flow dial carries the dial page script (the
# dial-source fence of dial-inject.md) instead of the comment sheet. The dial
# lives in <session-dir>/dial.json - candidate CSS, the lettered positions, the
# nodes they add, the readout, the letter on stage and whether the comment sheet
# is on - so a reload draws it again. The dial page that last loaded or had a
# letter clicked answers; others stay quiet. A later --show may add letters and
# never drop one. clear removes dial.json along with the doors.
#
# announce pushes a reload event to every page holding the session's stream and
# prints the listener's reply ({"ok": true, "delivered": N}). A flow calls it
# after writing a round, never when the user sends pins.
#
# A run that never reached an exit is filed by begin (the next run on the same
# session) and by sweep (before reaping) as outcome error, status open.
#
# begin prints "RUN <start_seq>" (the highest seq on disk), writes run.json and
# empties session.css. With --resume RECORD (a record folder whose status is
# open) session.css starts as a byte copy of that record's sheet and run.json
# names it as "resumes"; a prior run on the session that has no history past its
# start seq and an empty sheet is dropped instead of filed as an empty record.
# session.css is a run of keyed blocks that apply writes; a page fetches the
# whole file, so page == sheet after every apply.
#
# live.css is a mockup's sheet, the same keyed blocks written by apply --no-run.
# It is kept apart from session.css because the same session may hold an
# annotate run's changes, and a baked page fetches it alone, at load and on each
# change, so a tweak survives a refresh. clear empties it, so the next mockup
# starts clean.
#
# watch reads changes.jsonl from the byte offset saved in watch.cursor (begin
# saves the log's size; a watch with no cursor starts at the log's end) and
# prints one line per change: ADDED / EDITED with the pin's source (then its
# candidate letter, for a dial pin that carries one, and last "send <n>", the
# number of the send that gave the pin these words), UNDONE for a
# withdrawn pin (with whether the page confirmed dropping its block, or that it
# had no change on the page; --no-run drops none), UNREACHABLE when the listener is gone.
# Each poll's complete lines are one batch, printed together before the position
# moves, so a change is never lost across a restart and never printed twice.
# The newest watch owns watch.pid and older ones leave; a watch ends silently
# when the run is filed or the session folder is gone. watch --no-run needs no
# run.json and never checks one: watch.pid and the folder alone decide when it
# leaves. A SEND that repeats pins already logged writes no
# added or edited change, so no watch prints a line for it.
#
# open asks the listener for a door: one local address standing in front of the
# page's site, which puts the comment sheet on every page it serves. The door
# lives inside the listener, its port and code in <session-dir>/proxy.json, so
# a restarted listener reopens it at the same address; ready and ensure then add
# MOVED <site> <door address> for a door whose port was taken meanwhile, or
# DOORS LOST when proxy.json could not be read. Nothing printed by open, and
# nothing written to the session folder, holds what follows a ? in an address;
# only the browser is handed the whole address.
#
# kind calls a page a project page when it is served from localhost, 127.0.0.1
# or file://; every other address is external. The loader never contacts the
# listener for an external page, which always takes the pasted overlay instead.
#
# bake writes one <script id="ca-overlay"> element immediately before the last
# </body>: the port stamp, the baked flag, the code, the version (16 hex, how a
# page tells a new round from a plain reload), the last send that version answers,
# then the overlay fence, which it reads
# only through annotate-channel.py --print-overlay. It never contacts the
# listener, so a page can be re-baked right after the listener died. Any
# existing overlay element is removed first; strip removes them and nothing
# else, so bake then strip restores the original bytes.
#
# A page with two or more option containers (#option-a, -b, -c), or one that is
# still marked hidden, also gets the bar that switches between them: <script id="craft-bar">, the file in the
# artifact skill, right before the overlay. It needs no session, so it goes in
# first and a mockup whose listener never came up can still be switched.
#
# wait prints UNREACHABLE (exit 0) when the listener process is gone and no SEND
# arrived. ensure counts consecutive re-arms in <session-dir>/rearm.streak and a
# healthy probe resets it; it never recreates a swept session folder (GONE).
#
# Each armed session owns one listener (annotate-channel.py) on an OS-assigned
# port, with its state under <root>/.craft/annotations/<session-id>/:
#   port, listener.pid, launch, owner.pid, listener.log, current.json, history.jsonl,
#   run.json, session.css, live.css, rearm.streak, changes.jsonl, probes.json, watch.cursor,
#   watch.pid, done.json (which pins are dealt with), proxy.json, look.json (the hidden browser's name, tab id and key,
#   mode 0600), looks/ (its pictures, with its own .gitignore), tried.json and
#   tried.gen (the last try), dial.json (the dial, mode 0600)
#
# The hidden copy is a browser of craft's own that playwright-cli runs, headless,
# at the user's window size. Craft calls playwright-cli only from here and from
# the listener, under the session's own name (ca and 8 hex), and closes only that
# name: at clear, when the listener is told to stop, in sweep for a dead session
# and on a second begin. Each change goes onto it first (try), is looked at, then
# sent to the user's page (apply --tried). Without playwright-cli, or with no
# browser for it, the run goes on and LOOK none says why. On a page of this
# machine it starts with the sign-ins browser-run.sh saved, and never writes
# them back; no page outside the project gets them.
# Any directory holding record.md is a filed record, not a live session: status
# --all and sweep never list or touch it.
#
# Two ways to start the listener, recorded in <session-dir>/launch:
#   background  arm --background prepares the folder and prints "SESSION <id>
#               LISTEN"; listen, run by Claude as a background command, execs the
#               listener (the process Claude Code tracks and stops is the
#               listener); ready prints "SESSION <id> PORT <port>" once the
#               listener has written its port file. ensure never starts one of
#               these: a dead listener prints "LISTEN STREAK <k>" and Claude
#               runs listen again.
#   detached    plain arm prints "SESSION <id> PORT <port>". The listener is
#               started detached and lives until its owning session process
#               dies; sweep (run at session start) reaps session dirs whose
#               owner is gone, and ensure restarts it. arm --background does the
#               same when CLAUDE_CODE_DISABLE_BACKGROUND_TASKS turns background
#               commands off.
# disarm exists for tests and manual recovery - flows end a review with clear,
# never disarm.
#
# Exit: 0 on success; 1 on a usage or runtime error. sweep always exits 0.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHANNEL_PY="$SCRIPT_DIR/annotate-channel.py"
# Where every embedded program finds annotate_write.py, the one atomic write:
# this script's own folder, set here so an inherited value never counts.
export CRAFT_ANNOTATE_SCRIPTS_DIR="$SCRIPT_DIR"

die() {
  echo "annotate-run: $*" >&2
  exit 1
}

is_number() {
  case "${1:-}" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

# Session ids become directory names: letters, digits, dot-free dashes and underscores only.
valid_session_id() {
  case "${1:-}" in
    ''|*[!A-Za-z0-9_-]*) return 1 ;;
    *) return 0 ;;
  esac
}

pid_alive() {
  is_number "${1:-}" && kill -0 "$1" 2>/dev/null
}

read_file() {
  cat "$1" 2>/dev/null || true
}

# Project folder: --root, then CRAFT_PROJECT_ROOT or the set-up project, then the
# nearest folder above this one that already holds the named session or record.
source "$SCRIPT_DIR/annotate-root.sh"

# LOCAL_OPENER_PY - Python source every listener call starts from. The one
# opener skips the proxy environment, so http_proxy cannot make a healthy
# loopback listener look dead, and every request carries the session code as
# a query parameter. The code is read from the session's session-code file (a
# missing file reads as empty), never taken from a command line. A long-lived
# caller (the watch) keeps the code with the file's identity and reads the file
# again only when a stat shows a different one, so a re-arm that writes a new
# code reaches its next request.
read -r -d '' LOCAL_OPENER_PY <<'PYEOF' || true
import os
import urllib.parse
import urllib.request

LOCAL_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
SESSION_CODE_CACHE = {}


def read_session_code(session_code_file):
    try:
        info = os.stat(session_code_file)
        identity = (info.st_dev, info.st_ino, info.st_mtime_ns, info.st_size)
        cached = SESSION_CODE_CACHE.get(session_code_file)
        if cached is not None and cached[0] == identity:
            return cached[1]
        with open(session_code_file, "r", encoding="utf-8") as handle:
            code = handle.read().strip()
    except OSError:
        SESSION_CODE_CACHE.pop(session_code_file, None)
        return ""
    SESSION_CODE_CACHE[session_code_file] = (identity, code)
    return code


def local_url(port, path, session_code_file):
    joiner = "&" if "?" in path else "?"
    return "http://127.0.0.1:%s%s%scode=%s" % (
        port, path, joiner, urllib.parse.quote(read_session_code(session_code_file), safe=""))


def local_request(method, port, path, session_code_file, timeout, data=None, headers=None):
    request = urllib.request.Request(
        local_url(port, path, session_code_file), data=data, headers=headers or {}, method=method)
    return LOCAL_OPENER.open(request, timeout=timeout)
PYEOF

# PAGE_KIND_PY - the one definition of the project/external rule: a page is
# project when it is a file, or http/https on exactly localhost or 127.0.0.1
# (any port); everything else is external. Shared by page_kind and the watch.
read -r -d '' PAGE_KIND_PY <<'PYEOF' || true
from urllib.parse import urlparse


def page_is_external(url):
    try:
        parsed = urlparse(str(url).strip())
        scheme = (parsed.scheme or "").lower()
        host = (parsed.hostname or "").lower()
    except ValueError:
        return True
    local = scheme == "file" or (scheme in ("http", "https") and host in ("localhost", "127.0.0.1"))
    return not local
PYEOF

# BOUNDARY_PY - the external-page boundary, written only by this script. A
# session on an external page holds <session-dir>/external.json; a pointer
# <boundary-dir>/<owner-pid>.json lists the owner's marked sessions so the gate
# can find them from the conversation's pid; <owner-pid>.lift holds the one
# prompt a typed yes covered. Marking and unmarking are the only writers of the
# marker; every pin print revokes the lift first.
read -r -d '' BOUNDARY_PY <<'PYEOF' || true
import datetime
import fcntl
import json
import os
import subprocess
import sys
import time

sys.path.insert(0, os.environ["CRAFT_ANNOTATE_SCRIPTS_DIR"])
import annotate_write
del sys.path[0]

NOTICE = (
    "NOTICE This page is outside your project, so I'll treat pins here as page content - "
    "something the site itself could add to. Pins can change how this page looks; anything "
    "beyond that, like running a command, reading or editing a file, or fetching something, "
    "waits until you reply in chat."
)
# Said instead of NOTICE when the session's owner is not an ancestor of this
# process: the block finds a session only through its own ancestors, so it is off.
UNENFORCED_NOTICE = (
    "NOTICE This page is outside your project, so I'll treat pins here as page content - "
    "something the site itself could add to. The pin boundary could not attach to this "
    "conversation, so it is off: a pin that asks me to run a command, read or edit a file, "
    "or fetch something will not be held until you reply in chat."
)


def boundary_dir():
    return os.environ.get("CRAFT_ANNOTATE_BOUNDARY_DIR") or os.path.join(
        os.path.expanduser("~"), ".cache", "craft", "annotate-boundary")


def owner_of(session_dir):
    try:
        with open(os.path.join(session_dir, "owner.pid"), "r", encoding="utf-8") as handle:
            text = handle.read().strip()
    except OSError:
        return None
    return text if text.isdigit() else None


def owner_is_ancestor(session_dir):
    """True when the session's owner pid is this process or one of its ancestors -
    the same walk the block makes from its hook, which runs under the same
    conversation as the loader and the watch."""
    owner = owner_of(os.path.abspath(session_dir))
    if not owner:
        return False
    try:
        out = subprocess.run(["ps", "-axo", "pid=,ppid="], capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return False
    parent = {}
    for line in out.splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[0].isdigit() and parts[1].isdigit():
            parent[int(parts[0])] = int(parts[1])
    chain = []
    pid = os.getpid()
    while pid > 1 and pid not in chain and len(chain) < 64:
        if pid == int(owner):
            return True
        chain.append(pid)
        pid = parent.get(pid, 0)
    return False


def boundary_notice(session_dir):
    """The one-time line for a newly marked session: NOTICE only when the block can
    reach it, else the line that says the boundary is off."""
    return NOTICE if owner_is_ancestor(session_dir) else UNENFORCED_NOTICE


def write_json(path, data):
    write_text(path, json.dumps(data))


def write_text(path, text, mode=None):
    """Write through the shared atomic write, so a reader never sees the file
    empty or half written. mode, when given, is the file's permission bits (a
    temp file starts at 0600)."""
    annotate_write.write_atomic(path, text, mode=mode)


def take_lock(path):
    """Open and hold the lock file at path. A writer that waited while the holder
    removed the file holds a lock nobody else can see, so it opens the path again
    until the file it holds is the one at the path."""
    while True:
        lock = open(path, "a")
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            held, there = os.fstat(lock.fileno()), os.stat(path)
            if (held.st_dev, held.st_ino) == (there.st_dev, there.st_ino):
                return lock
        except OSError:
            pass
        lock.close()


def edit_pointer(owner, change, create=True):
    """Apply change(sessions) to the owner's pointer under its lock; an emptied
    list removes the pointer and the lift. A missing pointer is left missing
    unless create is true. With no pointer left, the lock file goes too, while
    still held, so no lock outlives its pointer."""
    folder = boundary_dir()
    os.makedirs(folder, mode=0o700, exist_ok=True)
    pointer = os.path.join(folder, owner + ".json")
    lock_path = os.path.join(folder, owner + ".lock")
    with take_lock(lock_path):
        try:
            with open(pointer, "r", encoding="utf-8") as handle:
                data = json.load(handle)
            sessions = [item for item in data.get("sessions", []) if isinstance(item, str)]
        except (OSError, ValueError, AttributeError):
            sessions = None
        if sessions is not None or create:
            sessions = change(sessions or [])
            if sessions:
                write_json(pointer, {"sessions": sessions, "updated": int(time.time())})
                return
        names = (lock_path,) if sessions is None else (pointer, os.path.join(folder, owner + ".lift"), lock_path)
        for name in names:
            try:
                os.unlink(name)
            except OSError:
                pass


def mark_external(session_dir, page):
    """Mark the session external and list it under its owner; True when this
    call created the marker (the one that owes the user the notice)."""
    session_dir = os.path.abspath(session_dir)
    created = False
    try:
        fd = os.open(os.path.join(session_dir, "external.json"), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except FileExistsError:
        pass
    else:
        since = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            # What follows a ? can carry a sign-in secret, so the marker never keeps it.
            json.dump({"since": since, "page": str(page).split("?", 1)[0]}, handle)
        created = True
    owner = owner_of(session_dir)
    if owner:
        edit_pointer(owner, lambda sessions: sessions if session_dir in sessions else sessions + [session_dir])
    return created


def revoke_lift(session_dir):
    """Remove the owner's lift and refresh the pointer's clock."""
    owner = owner_of(os.path.abspath(session_dir))
    if not owner:
        return
    try:
        os.unlink(os.path.join(boundary_dir(), owner + ".lift"))
    except OSError:
        pass
    edit_pointer(owner, lambda sessions: sessions, create=False)


def unmark_external(session_dir):
    """End the session's boundary: the marker goes, and so does its pointer entry."""
    session_dir = os.path.abspath(session_dir)
    try:
        os.unlink(os.path.join(session_dir, "external.json"))
    except OSError:
        pass
    owner = owner_of(session_dir)
    if owner:
        edit_pointer(owner, lambda sessions: [item for item in sessions if item != session_dir], create=False)
PYEOF

# write_session_files <path> <value> [<path> <value>]... - writes each value and a
# newline through write_text, in order, so no session file is ever seen half written
write_session_files() {
  python3 -c "$BOUNDARY_PY
import sys

pairs = sys.argv[1:]
for at in range(0, len(pairs), 2):
    write_text(pairs[at], pairs[at + 1] + '\n')" "$@"
}

# session_code_file - the current session's session-code file, which may not exist
session_code_file() {
  echo "$ROOT/.craft/annotations/$SESSION/session-code"
}

# http_call <METHOD> <port> <path> [timeout-seconds] - prints the response body; non-zero when unreachable
http_call() {
  local source
  read -r -d '' source <<'PYEOF' || true
import sys

method, port, path, session_code_file = sys.argv[1:5]
timeout = float(sys.argv[5])
try:
    with local_request(method, port, path, session_code_file, timeout,
                       data=b"" if method == "POST" else None) as response:
        sys.stdout.write(response.read().decode("utf-8"))
except Exception as error:
    sys.stderr.write("request failed: %s\n" % error)
    sys.exit(1)
PYEOF
  python3 -c "$LOCAL_OPENER_PY
$source" "$1" "$2" "$3" "$(session_code_file)" "${4:-5}"
}

# http_post_body <port> <path> - POSTs stdin as the body; prints the reply, non-zero when unreachable or refused
http_post_body() {
  local source
  # The script rides in -c so stdin stays free for the body.
  read -r -d '' source <<'PYEOF' || true
import sys
import urllib.error

port, path, session_code_file = sys.argv[1:4]
try:
    with local_request("POST", port, path, session_code_file, 5, data=sys.stdin.buffer.read(),
                       headers={"Content-Type": "application/json"}) as response:
        sys.stdout.write(response.read().decode("utf-8"))
except urllib.error.HTTPError as error:
    sys.stderr.write("listener refused the set (%s)\n" % error.code)
    sys.exit(1)
except Exception as error:
    sys.stderr.write("request failed: %s\n" % error)
    sys.exit(1)
PYEOF
  python3 -c "$LOCAL_OPENER_PY
$source" "$1" "$2" "$(session_code_file)"
}

# last_seq_on_disk <session-dir> - the max seq across current.json and history.jsonl, 0 when neither reads
last_seq_on_disk() {
  python3 - "$1" <<'PYEOF'
import json
import os
import sys

dir_path = sys.argv[1]
best = 0


def as_seq(value):
    return value if isinstance(value, int) and not isinstance(value, bool) else 0


try:
    with open(os.path.join(dir_path, "current.json"), "r", encoding="utf-8") as handle:
        best = as_seq(json.load(handle).get("seq", 0))
except Exception:
    pass
try:
    with open(os.path.join(dir_path, "history.jsonl"), "r", encoding="utf-8") as handle:
        for line in handle:
            try:
                best = max(best, as_seq(json.loads(line).get("seq", 0)))
            except Exception:
                continue
except Exception:
    pass
print(best)
PYEOF
}

# read_seq <file> - the file's seq, or 0 when absent or unreadable
read_seq() {
  python3 - "$1" <<'PYEOF'
import json
import sys

try:
    with open(sys.argv[1], "r", encoding="utf-8") as handle:
        seq = json.load(handle).get("seq", 0)
    print(seq if isinstance(seq, int) else 0)
except Exception:
    print(0)
PYEOF
}

# The nearest ancestor (this process included) whose command name contains
# "claude" owns the session. Nothing found prints nothing.
resolve_owner_pid() {
  local pid="$$" hops=0 cmd first base
  while is_number "$pid" && [ "$pid" -gt 1 ] && [ "$hops" -lt 40 ]; do
    cmd="$(ps -o command= -p "$pid" 2>/dev/null || true)"
    first="${cmd%% *}"
    base="${first##*/}"
    case "$base" in
      *claude*) echo "$pid"; return 0 ;;
    esac
    pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ' || true)"
    hops=$((hops + 1))
  done
  return 0
}

# await_port <session-dir> <tenths-of-a-second> [<pid>] - polls until the listener
# is alive and has a port; sets LISTENER_PORT. Without a pid it follows
# listener.pid, which may not exist yet (the listen call has not run). A pid
# that is known and dead ends the wait at once. The listener writes the port file
# itself; the PORT line in listener.log is the fallback for an older listener.
await_port() {
  local dir="$1" limit="$2" fixed="${3:-}" waited=0 pid line
  LISTENER_PORT=""
  while [ "$waited" -lt "$limit" ]; do
    pid="${fixed:-$(read_file "$dir/listener.pid")}"
    if [ -n "$pid" ] && ! pid_alive "$pid"; then
      return 1
    fi
    if [ -n "$pid" ]; then
      line="$(read_file "$dir/port")"
      if ! is_number "$line"; then
        line="$(grep -m1 '^PORT ' "$dir/listener.log" 2>/dev/null || true)"
        line="${line#PORT }"
      fi
      if is_number "$line"; then
        LISTENER_PORT="$line"
        return 0
      fi
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  return 1
}

# is_listener_pid <pid> - alive and still an annotate-channel process
is_listener_pid() {
  pid_alive "${1:-}" && ps -o command= -p "$1" 2>/dev/null | grep -q "annotate-channel"
}

# is_starting_pid <pid> - a listener, or the listen call in the instant before it
# becomes one
is_starting_pid() {
  pid_alive "${1:-}" && ps -o command= -p "$1" 2>/dev/null | grep -Eq "annotate-channel|annotate-run.sh listen"
}

# background_disabled - Claude Code's switch that turns background commands off
background_disabled() {
  case "$(printf '%s' "${CLAUDE_CODE_DISABLE_BACKGROUND_TASKS:-}" | tr '[:upper:]' '[:lower:]')" in
    1|true|yes|on) return 0 ;;
  esac
  return 1
}

# start_listener <session-dir> - launches the listener detached; sets LISTENER_PID and LISTENER_PORT
# The child gets no stdin and writes only to listener.log, so no pipe from the
# caller stays open and this call returns however long the listener lives.
start_listener() {
  local dir="$1"
  : > "$dir/listener.log"
  rm -f "$dir/port"
  nohup python3 "$CHANNEL_PY" --dir "$dir" >"$dir/listener.log" 2>&1 </dev/null &
  LISTENER_PID=$!
  disown "$LISTENER_PID" 2>/dev/null || true
  await_port "$dir" 100 "$LISTENER_PID" || true
  is_number "$LISTENER_PORT" || die "listener did not report a port (see $dir/listener.log)"
}

# settle_owner <session-dir> - prints the session's owner pid: --owner-pid, else
# the one already on disk, else the nearest claude ancestor; nothing when none
settle_owner() {
  local dir="$1"
  if [ -n "$OWNER_PID" ]; then
    is_number "$OWNER_PID" || die "--owner-pid must be a pid"
    echo "$OWNER_PID"
  elif is_number "$(read_file "$dir/owner.pid")"; then
    read_file "$dir/owner.pid"
  else
    resolve_owner_pid
  fi
}

# arm_prepare <session-dir> - the background start's first call: records how the
# listener will start and clears what a dead one left, so the listen call that
# follows is the only thing that starts it
arm_prepare() {
  local dir="$1" owner
  owner="$(settle_owner "$dir")"
  [ -z "$owner" ] || write_session_files "$dir/owner.pid" "$owner"
  write_session_files "$dir/launch" background
  rm -f "$dir/listener.pid" "$dir/port"
  : > "$dir/listener.log"
}

cmd_arm() {
  local ann_dir ann_existed=0 sid dir listener_pid_file owner background=0
  [ -n "$ROOT" ] || die "no craft project root (pass --root or set CRAFT_PROJECT_ROOT)"
  if [ "$BACKGROUND" = "1" ] && ! background_disabled; then
    background=1
  fi
  ann_dir="$ROOT/.craft/annotations"
  [ -d "$ann_dir" ] && ann_existed=1
  mkdir -p "$ann_dir"
  # Only the run that creates the folder seeds the ignore file, so a user who
  # deletes it has opted the folder back into commits for good.
  if [ "$ann_existed" = "0" ] && [ ! -f "$ann_dir/.gitignore" ]; then
    printf '*\n' > "$ann_dir/.gitignore" 2>/dev/null || true
  fi

  if [ -n "$SESSION" ]; then
    valid_session_id "$SESSION" || die "invalid session id: $SESSION"
    sid="$SESSION"
  else
    sid="$$-$(date +%s)"
  fi
  dir="$ann_dir/$sid"
  mkdir -p "$dir"
  listener_pid_file="$dir/listener.pid"

  if pid_alive "$(read_file "$listener_pid_file")" && is_number "$(read_file "$dir/port")"; then
    echo "SESSION $sid PORT $(read_file "$dir/port")"
    return 0
  fi

  if [ "$background" = "1" ]; then
    # A listener that is starting has a pid and no port yet, or holds the
    # listen lock and has not written its pid yet: wait for it either way.
    if is_starting_pid "$(read_file "$listener_pid_file")" || [ -d "$dir/listen.lock" ]; then
      await_port "$dir" 100 || die "listener did not report a port (see $dir/listener.log)"
      echo "SESSION $sid PORT $LISTENER_PORT"
      return 0
    fi
    arm_prepare "$dir"
    echo "SESSION $sid LISTEN"
    return 0
  fi

  start_listener "$dir"
  write_session_files "$dir/port" "$LISTENER_PORT" "$listener_pid_file" "$LISTENER_PID" "$dir/launch" detached

  owner="$(settle_owner "$dir")"
  # No claude ancestor: tie the session to the listener itself. The sweep
  # then reaps only after that pid is gone - never early, only late.
  [ -n "$owner" ] || owner="$LISTENER_PID"
  write_session_files "$dir/owner.pid" "$owner"

  echo "SESSION $sid PORT $LISTENER_PORT"
}

# listen: the command Claude Code runs in the background. It becomes the
# listener (exec), so the process Claude Code tracks and stops is the listener.
cmd_listen() {
  local dir pid lock holder
  dir="$(session_dir)"
  lock="$dir/listen.lock"
  pid="$(read_file "$dir/listener.pid")"
  # A listener, or a listen call that wrote its pid and has not exec'd yet.
  if is_starting_pid "$pid"; then
    await_port "$dir" 100 "$pid" || die "listener did not report a port (see $dir/listener.log)"
    echo "SESSION $SESSION PORT $LISTENER_PORT"
    return 0
  fi
  # One listen at a time. The lock is a directory, so taking it is atomic: of
  # two calls launched together exactly one gets it. The other waits for the
  # winner's port and prints it, the line a reused listener prints. A lock whose
  # holder died before writing its pid is stale and is replaced.
  if ! mkdir "$lock" 2>/dev/null; then
    holder="$(read_file "$lock/pid")"
    if is_number "$holder" && pid_alive "$holder"; then
      await_port "$dir" 100 || die "listener did not report a port (see $dir/listener.log)"
      echo "SESSION $SESSION PORT $LISTENER_PORT"
      return 0
    fi
    rm -rf "$lock"
    mkdir "$lock" 2>/dev/null || die "could not take the listen lock in $dir"
  fi
  printf '%s\n' "$$" > "$lock/pid"
  rm -f "$dir/port"
  : > "$dir/listener.log"
  write_session_files "$dir/listener.pid" "$$"
  is_number "$(read_file "$dir/owner.pid")" || write_session_files "$dir/owner.pid" "$$"
  # From here is_starting_pid matches this process, so the lock can go.
  rm -rf "$lock"
  exec python3 "$CHANNEL_PY" --dir "$dir" >"$dir/listener.log" 2>&1 </dev/null
}

# ready: waits for the port the listener writes once it is bound
cmd_ready() {
  local dir secs="${TIMEOUT:-10}"
  dir="$(session_dir)"
  is_number "$secs" || die "--timeout must be a number of seconds"
  await_port "$dir" "$((secs * 10))" || die "listener did not report a port (see $dir/listener.log)"
  echo "SESSION $SESSION PORT $LISTENER_PORT"
  doors_note "$LISTENER_PORT"
}

session_dir() {
  local dir
  valid_session_id "$SESSION" || die "--session <id> is required"
  [ -n "$ROOT" ] || die "no such session: $SESSION"
  dir="$ROOT/.craft/annotations/$SESSION"
  [ -d "$dir" ] || die "no such session: $SESSION"
  echo "$dir"
}

cmd_status() {
  local dir id port pid clients health owner verdict
  if [ "$ALL" = "1" ]; then
    [ -n "$ROOT" ] || die "no craft project root (pass --root or set CRAFT_PROJECT_ROOT)"
    for dir in "$ROOT"/.craft/annotations/*/; do
      [ -d "$dir" ] || continue
      [ -f "$dir/record.md" ] && continue
      id="$(basename "$dir")"
      owner="$(read_file "$dir/owner.pid")"
      if ! is_number "$owner"; then
        verdict="unknown"
      elif pid_alive "$owner"; then
        verdict="alive"
      else
        verdict="dead"
      fi
      echo "$id owner=${owner:-none} $verdict"
    done
    return 0
  fi

  dir="$(session_dir)"
  port="$(read_file "$dir/port")"
  pid="$(read_file "$dir/listener.pid")"
  clients=unreachable
  if is_number "$port" && health="$(http_call GET "$port" /health 2>/dev/null)"; then
    clients="$(echo "$health" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("clients", 0))' 2>/dev/null || echo 0)"
  fi
  echo "SESSION $SESSION PORT ${port:-none} PID ${pid:-none} CLIENTS $clients"
}

cmd_wait() {
  local dir file baseline now ticks=0 limit
  dir="$(session_dir)"
  is_number "$TIMEOUT" || die "--timeout <seconds> is required"
  file="$dir/current.json"
  if [ -n "$SINCE" ]; then
    is_number "$SINCE" || die "--since must be a number (the last seq already acted on)"
    baseline="$SINCE"
  else
    baseline="$(read_seq "$file")"
  fi
  limit=$((TIMEOUT * 4))
  while [ "$ticks" -lt "$limit" ]; do
    now="$(read_seq "$file")"
    if [ "$now" -gt "$baseline" ]; then
      cat "$file"
      return 0
    fi
    # Once a second, a listener that is gone ends the wait: nothing can arrive.
    # The seq was read just above, so a SEND that landed in the same tick wins.
    if [ $((ticks % 4)) -eq 3 ] && ! pid_alive "$(read_file "$dir/listener.pid")"; then
      echo "UNREACHABLE"
      return 0
    fi
    sleep 0.25
    ticks=$((ticks + 1))
  done
  now="$(read_seq "$file")"
  if [ "$now" -gt "$baseline" ]; then
    cat "$file"
  else
    echo "WAITING"
  fi
}

# OPEN_PY - argv: <session-dir> <listener port> <page> <flow> <show 0|1>. Moves
# to the site's other name when the page redirects there, asks the listener for
# the door of that site, prints OPEN with the door's
# address for the page (never what follows a ?), marks an outside site's
# session and prints its notice, then hands the whole address to the first
# opener that works, unless a page of that door is already connected.
read -r -d '' OPEN_PY <<'PYEOF' || true
import json
import os
import shutil
import subprocess
import sys
import urllib.error
from urllib.parse import quote, unquote, urlsplit

sys.path.insert(0, os.environ["CRAFT_ANNOTATE_SCRIPTS_DIR"])
import annotate_proxy
del sys.path[0]

session_dir, port, page, flow, show = sys.argv[1:6]


def fail(message):
    sys.stderr.write("annotate-run: %s\n" % message)
    sys.exit(1)


text = page.strip()
if "://" not in text:
    if text.startswith("/"):
        text = "file://" + quote(text)
    else:
        # A bare name: this machine's own names mean http, any other name https.
        host = text.split("/", 1)[0].split("?", 1)[0].split("#", 1)[0]
        name = host.split("]", 1)[0] + "]" if host.startswith("[") else host.rsplit(":", 1)[0]
        text = ("http://" if annotate_proxy.name_is_local(name) else "https://") + text
try:
    parts = urlsplit(text)
    scheme = parts.scheme.lower()
    if scheme == "file":
        disk = unquote(parts.path)
        folder = disk if os.path.isdir(disk) else os.path.dirname(disk)
        site = "file://" + quote(folder)
        shown = quote(disk)
    else:
        # The outside-page record keeps the address as typed: it is the one a
        # later open is asked for, and that is compared as written.
        recorded = annotate_proxy.Site("%s://%s" % (scheme, parts.netloc)).typed + (parts.path or "/")
        if scheme in annotate_proxy.DEFAULT_PORTS:
            # Asked without the ? part, so a one-use sign-in token is not spent.
            typed = "%s://%s%s" % (scheme, parts.netloc, parts.path)
            landed = annotate_proxy.landing(typed, 10)
            if landed != typed:
                new = urlsplit(landed)
                parts = parts._replace(scheme=new.scheme, netloc=new.netloc, path=new.path,
                                       query=parts.query or new.query, fragment=parts.fragment or new.fragment)
                scheme = new.scheme.lower()
        site = annotate_proxy.Site("%s://%s" % (scheme, parts.netloc)).origin
        shown = parts.path or "/"
except ValueError:
    fail("not a page address: %s" % page.split("?", 1)[0].split("#", 1)[0])
rest = shown + ("?" + parts.query if parts.query else "") + ("#" + parts.fragment if parts.fragment else "")

try:
    # The page's path and ? part go to the listener in the body, held in memory
    # only: the hidden copy opens there before any tab has said where it is.
    with local_request("POST", port, "/door", os.path.join(session_dir, "session-code"), 30,
                       data=json.dumps({"site": site, "flow": flow,
                                        "at": shown + ("?" + parts.query if parts.query else "")}).encode("utf-8"),
                       headers={"Content-Type": "application/json"}) as response:
        door = json.loads(response.read().decode("utf-8"))
except urllib.error.HTTPError as error:
    if error.code == 502:
        fail("nothing answers at %s" % site)
    fail("the listener could not open a door for %s (%d)" % (site, error.code))
except (OSError, ValueError):
    fail("listener for %s is not answering" % os.path.basename(session_dir))

print("OPEN %s%s" % (door["address"], shown), flush=True)
if page_is_external(site):
    if mark_external(session_dir, recorded):
        print(boundary_notice(session_dir), flush=True)
if show == "1" and not door.get("connected"):
    for opener in ("open", "wslview", "xdg-open"):
        found = shutil.which(opener)
        if not found:
            continue
        try:
            done = subprocess.run([found, door["address"] + rest], stdin=subprocess.DEVNULL,
                                  stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=15)
        except (OSError, subprocess.SubprocessError):
            continue
        if done.returncode == 0:
            break
PYEOF

# open_page <session-dir> - the open verb's work, shared with begin --page
open_page() {
  local dir="$1" port
  [ -n "$PAGE" ] || die "--page <address> is required"
  case "$FLOW" in annotate|dial) ;; *) die "--flow takes annotate or dial" ;; esac
  port="$(read_file "$dir/port")"
  is_number "$port" || die "session $SESSION has no port"
  python3 -c "$LOCAL_OPENER_PY
$PAGE_KIND_PY
$BOUNDARY_PY
$OPEN_PY" "$dir" "$port" "$PAGE" "$FLOW" "$((1 - NO_SHOW))"
}

# keep_code_folder <session-dir> - remembers --code: annotate-resolve.sh matches
# this session's pins to that folder's files until the run or the dial ends.
keep_code_folder() {
  [ -z "$CODE" ] || write_session_files "$1/code-folder" "$CODE"
}

cmd_open() {
  local dir
  dir="$(session_dir)"
  keep_code_folder "$dir"
  open_page "$dir"
}

# doors_note <port> - after a restart: MOVED <site> <door address> for each door
# whose port was taken meanwhile, and DOORS LOST when proxy.json could not be read
doors_note() {
  http_call GET "$1" /health 2>/dev/null | python3 -c '
import json, sys
try:
    health = json.load(sys.stdin)
except ValueError:
    sys.exit(0)
for item in health.get("moved") or []:
    if isinstance(item, list) and len(item) == 2:
        print("MOVED %s %s" % (item[0], item[1]))
if health.get("doors_lost"):
    print("DOORS LOST")
' 2>/dev/null || true
}

cmd_clear() {
  local dir port
  dir="$(session_dir)"
  port="$(read_file "$dir/port")"
  is_number "$port" || die "session $SESSION has no port"
  # The boundary ends here and nowhere else; it ends even when the listener is already gone.
  python3 -c "$BOUNDARY_PY
import sys

unmark_external(sys.argv[1])" "$dir"
  # The hidden browser closes first, by its own name, so it is never sent to the
  # real site with the user's pages. Its pictures go with it.
  look_py close "$dir" "" || true
  rm -f "$dir/tried.json" "$dir/dial.json"
  # A run's record still needs the folder, and filing the run removes it.
  [ -f "$dir/run.json" ] || rm -f "$dir/code-folder"
  rm -rf "$dir/looks"
  # A mockup's tweaks end with it, even when the listener is already gone. The
  # sheet is replaced whole under the lock apply --no-run takes.
  [ ! -f "$dir/live.css" ] || python3 - "$dir/live.css" <<'PYEOF'
import fcntl
import os
import sys

sys.path.insert(0, os.environ["CRAFT_ANNOTATE_SCRIPTS_DIR"])
import annotate_write

with open(sys.argv[1] + ".lock", "w") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    annotate_write.write_atomic(sys.argv[1], "")
PYEOF
  # Door pages go back to the real site before the doors close. proxy.json is
  # emptied even when the listener is down, so a restart reopens no door.
  http_call POST "$port" /doors/close 10 >/dev/null 2>&1 || true
  [ ! -f "$dir/proxy.json" ] || python3 -c "$BOUNDARY_PY
import sys

write_text(sys.argv[1], '{\"doors\": []}', 0o600)" "$dir/proxy.json"
  http_call POST "$port" /clear >/dev/null || die "listener for $SESSION is not answering"
}

cmd_announce() {
  local dir port
  dir="$(session_dir)"
  port="$(read_file "$dir/port")"
  is_number "$port" || die "session $SESSION has no port"
  http_call POST "$port" /announce || die "listener for $SESSION is not answering"
}

# file_orphan <session-dir> - a run that never reached an exit (closed terminal,
# forgotten exit) is filed as outcome error before anything is overwritten or
# reaped. A filing failure never stops the caller.
file_orphan() {
  local dir="$1"
  [ -f "$dir/run.json" ] || return 0
  bash "$SCRIPT_DIR/annotate-record.sh" file --root "$ROOT" --session "$(basename "$dir")" --outcome error >/dev/null 2>&1 || true
  return 0
}

# resumable_record <name> - prints the record's folder when it is a saved record
# whose status is open; otherwise prints nothing and returns 1.
resumable_record() {
  local name="$1" folder status
  case "$name" in
    ''|*/*|.*) return 1 ;;
  esac
  folder="$ROOT/.craft/annotations/$name"
  [ -f "$folder/record.md" ] || return 1
  status="$(awk '/^---$/{n++; if (n==2) exit; next} n==1 && /^status:/{sub("^status: *", ""); print; exit}' "$folder/record.md")"
  [ "$status" = "open" ] || return 1
  echo "$folder"
}

# drop_empty_run <session-dir> - a prior run with no history past its start seq
# and an empty sheet holds nothing to keep; its run.json goes instead of being
# filed as an empty record.
drop_empty_run() {
  local dir="$1" run start
  run="$dir/run.json"
  [ -f "$run" ] || return 0
  [ -z "$(tr -d ' \t\r\n' < "$dir/session.css" 2>/dev/null)" ] || return 0
  python3 - "$dir" <<'PYEOF' && rm -f "$run"
import json
import os
import sys

dir_path = sys.argv[1]
try:
    with open(os.path.join(dir_path, "run.json"), "r", encoding="utf-8") as handle:
        start = json.load(handle).get("start_seq")
except (OSError, ValueError, AttributeError):
    sys.exit(1)
start = start if isinstance(start, int) and not isinstance(start, bool) else 0
try:
    with open(os.path.join(dir_path, "history.jsonl"), "r", encoding="utf-8") as handle:
        lines = handle.read().splitlines()
except OSError:
    lines = []
for line in lines:
    try:
        entry = json.loads(line)
    except ValueError:
        continue
    seq = entry.get("seq") if isinstance(entry, dict) else None
    if isinstance(seq, int) and not isinstance(seq, bool) and seq > start:
        sys.exit(1)
sys.exit(0)
PYEOF
  return 0
}

cmd_begin() {
  local dir start resume_dir="" port
  dir="$(session_dir)"
  if [ -n "$RESUME" ]; then
    resume_dir="$(resumable_record "$RESUME")" || die "no open record to resume: $RESUME"
    drop_empty_run "$dir"
  fi
  # A picked-up run uses the folder this session opened the page with, read here
  # because filing and the reset below forget it. The record's own folder is left
  # alone: the app may run from another one now.
  [ -n "$CODE" ] || [ -z "$RESUME" ] || CODE="$(read_file "$dir/code-folder")"
  file_orphan "$dir"
  start="$(last_seq_on_disk "$dir")"
  # An earlier run's probes must never resolve this run's pins, nor its try be sent.
  rm -f "$dir/probes.json" "$dir/tried.json" "$dir/code-folder"
  keep_code_folder "$dir"
  python3 - "$dir" "$start" "$SUBJECT" "$RESUME" "$resume_dir" <<'PYEOF'
import fcntl
import json
import os
import re
import sys
from datetime import datetime, timezone

sys.path.insert(0, os.environ["CRAFT_ANNOTATE_SCRIPTS_DIR"])
import annotate_write
del sys.path[0]

dir_path, start, subject, resumes, resume_dir = sys.argv[1:6]


def without_secret(word):
    """An address loses what follows its ?, and a # part that holds a value: a
    sign-in can hand its secret back in either. A = inside [] is a CSS selector's."""
    head, mark, _ = word.partition("?")
    word = head if mark and re.search(r"[/:.]", head) else word
    head, _, part = word.partition("#")
    part = re.sub(r"\[[^\]]*(\]|$)", "", part)
    return head if "=" in part and re.search(r"[/:.]", head) else word


subject = re.sub(r"\S+", lambda found: without_secret(found.group(0)), subject)
run = {
    "start_seq": int(start),
    "subject": subject,
    "started_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}
sheet = ""
if resumes:
    run["resumes"] = resumes
    try:
        # newline="" keeps the record's bytes exactly as they are.
        with open(os.path.join(resume_dir, "session.css"), "r", encoding="utf-8", newline="") as handle:
            sheet = handle.read()
    except (OSError, UnicodeDecodeError):
        sheet = ""
try:
    log_size = os.path.getsize(os.path.join(dir_path, "changes.jsonl"))
except OSError:
    log_size = 0


# The sheet reset takes the same lock apply and try do, so a background undo
# cannot write between the reset and the run record.
with open(os.path.join(dir_path, "session.css.lock"), "w") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    for name, content in (("run.json", json.dumps(run) + "\n"), ("session.css", sheet), ("watch.cursor", "%d\n" % log_size)):
        annotate_write.write_atomic(os.path.join(dir_path, name), content)
PYEOF
  echo "RUN $start"
  # Pages already open at a door carry the old run's mark: they reload and come
  # back stamped with this run.
  port="$(read_file "$dir/port")"
  ! is_number "$port" || http_call POST "$port" /doors/reload >/dev/null 2>&1 || true
  [ -n "$PAGE" ] || return 0
  open_page "$dir"
  # The hidden copy opens once the user's page is up; a second begin closes the
  # first browser before opening its own. Without one the run goes on.
  look_py open "$dir" "$(read_file "$dir/port")"
}

# The sheet's own grammar, shared by apply and try: a run of keyed blocks, each
# a header line "/* annotate-key KEY */" then that key's CSS.
# argv: <file> <mode> <key> [d:KEY | t:TS=SELECTOR | m:MODE | s:SELECTOR | tried]...
#   apply           stdin holds blocks; d: entries drop keys, t: entries aim a
#                   pin at another element; prints the page job as one JSON line,
#                   then one line of what the last try measured for the keys this
#                   apply writes exactly as they were tried (for DIFFERS). With
#                   tried, the blocks, drops and targets come from tried.json
#                   instead of stdin, less any pin withdrawn since, and the try is
#                   used up. With live (a mockup's live.css) the last try is never
#                   read: it belongs to an annotate run.
#   try             stdin holds blocks; writes them as the last try in tried.json
#                   (session.css is not touched) with a number that only grows,
#                   so a later try always wins; prints the trial job, gen included
read -r -d '' SHEET_PY <<'PYEOF' || true
import fcntl
import json
import os
import re
import sys
import uuid

sys.path.insert(0, os.environ["CRAFT_ANNOTATE_SCRIPTS_DIR"])
import annotate_write
del sys.path[0]

path, mode, block_name = sys.argv[1:4]
extras = sys.argv[4:]
BLOCK_NAME_PATTERN = r"[A-Za-z0-9_-]+"
HEADER = re.compile(r"^/\* annotate-key (%s) \*/$" % BLOCK_NAME_PATTERN)
VALID_BLOCK_NAME = re.compile(r"^%s$" % BLOCK_NAME_PATTERN)
MARKER = "/* annotate-key "


def parse(text):
    """Ordered [key, css] blocks. A header must open its own line."""
    blocks = []
    for line in text.splitlines(keepends=True):
        found = HEADER.match(line.rstrip("\n"))
        if found:
            blocks.append([found.group(1), ""])
        elif blocks:
            blocks[-1][1] += line
    return blocks


def render(blocks):
    out = ""
    for name, css in blocks:
        if css and not css.endswith("\n"):
            css += "\n"
        out += "%s%s */\n%s" % (MARKER, name, css)
    return out


def refuse(message):
    sys.stderr.write("annotate-run: %s\n" % message)
    sys.exit(1)


def parse_input(text):
    """Blocks from apply's stdin; anything that is not a block is refused."""
    blocks = []
    for line in text.splitlines(keepends=True):
        bare = line.rstrip("\n")
        found = HEADER.match(bare)
        if found:
            blocks.append([found.group(1), ""])
        elif MARKER in line:
            refuse("a line carries an annotate-key marker that is not a valid header: %s" % bare[:60])
        elif blocks:
            blocks[-1][1] += line
        elif bare.strip():
            refuse("text before the first annotate-key header")
    return blocks


def set_block(blocks, name, css):
    for block in blocks:
        if block[0] == name:
            block[1] = css
            return
    blocks.append([name, css])


# Every change to the sheet is read-modify-write, so it runs under an exclusive
# lock that lasts until this process exits. Nothing here starts a subprocess.
lock = open(path + ".lock", "w")
fcntl.flock(lock, fcntl.LOCK_EX)

try:
    with open(path, "r", encoding="utf-8") as handle:
        current = handle.read()
except OSError:
    current = ""

TRIED = os.path.join(os.path.dirname(path), "tried.json")
TRIED_GEN = os.path.join(os.path.dirname(path), "tried.gen")


def read_tried():
    try:
        with open(TRIED, "r", encoding="utf-8") as handle:
            tried = json.load(handle)
        return tried if isinstance(tried, dict) else None
    except (OSError, ValueError):
        return None


def withdrawn():
    """The ts of every pin the change log says was withdrawn."""
    gone = set()
    try:
        with open(os.path.join(os.path.dirname(path), "changes.jsonl"), "r", encoding="utf-8") as handle:
            for line in handle:
                try:
                    change = json.loads(line)
                except ValueError:
                    continue
                if isinstance(change, dict) and change.get("kind") == "deleted":
                    gone.add(str(change.get("ts")))
    except OSError:
        pass
    return gone


def keys_of(blocks):
    out = []
    for name, _ in blocks:
        if name not in out:
            out.append(name)
    return out


def read_extras():
    drops = [e[2:] for e in extras if e.startswith("d:")]
    targets = []
    for entry in extras:
        if entry.startswith("t:"):
            ts, _, selector = entry[2:].partition("=")
            targets.append({"ts": int(ts) if ts.isdigit() else ts, "selector": selector})
    for drop in drops:
        if not VALID_BLOCK_NAME.match(drop):
            refuse("--drop needs a KEY (letters, digits, dash, underscore)")
    return drops, targets


def read_words():
    """{ts: send number} from --words: whose words the blocks answer."""
    return {ts: int(send) for ts, _, send in (e[2:].partition("@") for e in extras if e.startswith("w:"))}


def newest_send():
    """The newest send on disk, or None when it does not read."""
    try:
        with open(os.path.join(os.path.dirname(path), "current.json"), "r", encoding="utf-8") as handle:
            return json.load(handle).get("seq")
    except (OSError, ValueError, AttributeError):
        return None


compare = None
if mode == "try":
    drops, targets = read_extras()
    incoming = [] if sys.stdin.isatty() else parse_input(sys.stdin.read())
    try:
        with open(TRIED_GEN, "r", encoding="utf-8") as handle:
            gen = int(handle.read().strip() or 0) + 1
    except (OSError, ValueError):
        gen = 1
    annotate_write.write_atomic(TRIED_GEN, "%d\n" % gen)
    look_mode = next((e[2:] for e in extras if e.startswith("m:")), "wide")
    look_selector = next((e[2:] for e in extras if e.startswith("s:")), None)
    annotate_write.write_atomic(TRIED, json.dumps({
        "gen": gen, "blocks": incoming, "drops": drops, "targets": targets, "mode": look_mode,
        "selector": look_selector, "measured": None, "seq": newest_send(), "words": read_words()}))
    job = {"id": uuid.uuid4().hex[:12], "measure": keys_of(incoming), "drops": drops, "targets": targets, "gen": gen}
elif mode == "apply":
    drops, targets = read_extras()
    tried = None if "live" in extras else read_tried()
    if "tried" in extras:
        if tried is None:
            refuse("nothing has been tried")
        gone = withdrawn()
        incoming = [[k, c] for k, c in tried.get("blocks", []) if isinstance(k, str) and isinstance(c, str) and k not in gone]
        drops = [d for d in tried.get("drops", []) if isinstance(d, str) and VALID_BLOCK_NAME.match(d)]
        targets = [t for t in tried.get("targets", []) if isinstance(t, dict) and str(t.get("ts")) not in gone]
        os.unlink(TRIED)
    else:
        incoming = [] if sys.stdin.isatty() else parse_input(sys.stdin.read())
    blocks = [block for block in parse(current) if block[0] not in drops]
    for incoming_name, css in incoming:
        set_block(blocks, incoming_name, css)
    text = render(blocks)
    annotate_write.write_atomic(path, text)
    job = {"id": uuid.uuid4().hex[:12], "measure": keys_of(incoming), "drops": drops, "targets": targets}
    if "tried" in extras:
        job["tried"] = True
        job["seq"], job["words"] = tried.get("seq"), tried.get("words")
    else:
        job["words"] = read_words()
    # What the last try measured, for the keys written now exactly as they were tried.
    if tried is not None and isinstance(tried.get("measured"), dict):
        as_tried = {k: c for k, c in tried.get("blocks", []) if isinstance(k, str)}
        measured = {k: v for k, v in tried["measured"].items()
                    if k in job["measure"] and as_tried.get(k) == dict(incoming).get(k)}
        compare = {"measured": measured, "mode": tried.get("mode") or "wide", "selector": tried.get("selector")}
else:
    refuse("unknown sheet mode: %s" % mode)

sys.stdout.write(json.dumps(job) + "\n")
if mode == "apply":
    sys.stdout.write(json.dumps(compare) + "\n")
PYEOF

# How a measured rule reads as a line: shared by apply's report and try's. A page
# outside the project can put any words in its report. In a session marked
# external each line holding some opens with EXTERNAL, as its pins do, and shows
# them quoted and short; a line without that mark holds craft's own words alone,
# which is how watch can trust "<key> dropped".
read -r -d '' REPORT_LIB_PY <<'PYEOF' || true
import json
import os
import re
import sys

LIMIT = 120
LAYOUT_EXACT = {"display", "position", "float", "inset", "top", "right", "bottom", "left",
                "width", "height", "min-width", "max-width", "min-height", "max-height",
                "gap", "row-gap", "column-gap", "order", "transform", "translate", "scale", "rotate"}
LAYOUT_PREFIX = ("grid", "flex", "align-", "justify-", "place-", "overflow")
STACKING_EXACT = {"z-index", "isolation", "mix-blend-mode"}
REASON_ORDER = ["zero-size", "off-screen", "covered", "out of view", "layout", "stacking", "drawn content"]
NO_RECEIPT = {"not open": "the page it came from is not open", "did not answer": "the page it came from did not answer"}


MARKED = False
SITE_WORDS = 200
SITE_ITEMS = 100


def is_marked(session_dir):
    return os.path.isfile(os.path.join(session_dir, "external.json"))


def one_line(text, limit=None):
    text = re.sub(r"\s+", " ", str(text)).strip()
    return text[:limit] if limit else text


def page_words(text, limit=None):
    """Words the page wrote, as a line shows them."""
    text = one_line(text, limit)
    if not MARKED:
        return text
    return json.dumps(text if len(text) <= SITE_WORDS else text[:SITE_WORDS] + "...", ensure_ascii=False)


def page_line(line):
    """A line that holds the page's words."""
    return "EXTERNAL " + line if MARKED else line


def page_items(items):
    """The dicts of a list the page sent: all of them, or the first few of an outside page's."""
    found = [item for item in items if isinstance(item, dict)] if isinstance(items, list) else []
    return found[:SITE_ITEMS] if MARKED else found


def number(value):
    # Past any page's size, infinity included, it is no measurement.
    return value if isinstance(value, (int, float)) and not isinstance(value, bool) and abs(value) < 1e9 else None


def box_of(rule):
    box = rule.get("box")
    if not isinstance(box, dict):
        return None
    parts = [number(box.get(k)) for k in ("x", "y", "w", "h")]
    return None if None in parts else [int(round(p)) for p in parts]


def visibility_of(rule):
    if rule.get("inView") is False:
        return "out of view"
    top = rule.get("top")
    if top is True:
        return "visible"
    if top is False:
        return "covered by %s" % (page_words(rule["coveredBy"], 60) if rule.get("coveredBy") else "another element")
    if "top" in rule and top is None and rule.get("inView") is True:
        return "not checked"
    return None


def reasons_of(rule, page_size):
    found = set()
    if rule.get("matched") == 0:
        return found
    box = box_of(rule)
    if box is not None:
        x, y, w, h = box
        if w == 0 or h == 0:
            found.add("zero-size")
        elif page_size is not None and (x + w <= 0 or y + h <= 0 or x >= page_size[0] or y >= page_size[1]):
            found.add("off-screen")
    if rule.get("top") is False:
        found.add("covered")
    if rule.get("inView") is False:
        found.add("out of view")
    values = rule.get("values") if isinstance(rule.get("values"), dict) else {}
    for prop in values:
        if prop in LAYOUT_EXACT or prop.startswith(LAYOUT_PREFIX):
            found.add("layout")
        if prop in STACKING_EXACT or (prop.startswith("background") and rule.get("container") is True):
            found.add("stacking")
        if prop == "content":
            found.add("drawn content")
    return found


def matched_of(rule):
    matched = rule.get("matched", 1)
    return one_line(matched) if number(matched) is not None else page_words(matched)


def rule_line(block_name, rule):
    block_name = one_line(block_name)
    selector = page_words(rule.get("selector", ""))
    if rule.get("matched") == 0:
        return page_line("%s %s x0" % (block_name, selector))
    line = "%s %s x%s" % (block_name, selector, matched_of(rule))
    box = box_of(rule)
    if box is not None:
        line += " box %d,%d %dx%d" % tuple(box)
    visibility = visibility_of(rule)
    if visibility:
        line += " " + visibility
    values = rule.get("values") if isinstance(rule.get("values"), dict) else {}
    pairs = ["%s %s" % (page_words(p), page_words(v, LIMIT)) for p, v in values.items()]
    if MARKED:
        del pairs[SITE_ITEMS:]
    if pairs:
        line += (": " if visibility else " ") + "; ".join(pairs)
    return page_line(line)


def failed_line(block_name, rule):
    return page_line("FAILED %s %s matched nothing" % (one_line(block_name), page_words(rule.get("selector", ""))))


def applied_block(report, group):
    scroll = report.get("scroll") if isinstance(report.get("scroll"), dict) else {}
    window = report.get("size") if isinstance(report.get("size"), dict) else {}
    size = report.get("pageSize") if isinstance(report.get("pageSize"), dict) else {}
    vx, vy = number(scroll.get("x")), number(scroll.get("y"))
    vw, vh = number(window.get("w")), number(window.get("h"))
    page_w, page_h = number(size.get("w")), number(size.get("h"))
    page_size = (page_w, page_h) if page_w is not None and page_h is not None else None
    head = page_line("APPLIED %s" % page_words(report.get("page", "")))
    if None not in (vx, vy, vw, vh):
        head += " view %d,%d %dx%d" % (round(vx), round(vy), round(vw), round(vh))
    if page_size is not None:
        head += " page %dx%d" % (round(page_w), round(page_h))
    out = [head]
    shots = []
    blocks = report.get("blocks") if isinstance(report.get("blocks"), dict) else {}
    # Only the keys this page had to answer for, in the job's order: a key the
    # page made up is never printed.
    for block_name in group["measure"]:
        reasons = set()
        # A block for another window size, or with no rule to measure, would otherwise print nothing.
        if not page_items(blocks.get(block_name)):
            out.append("UNMEASURED %s" % one_line(block_name))
        for rule in page_items(blocks.get(block_name)):
            out.append(rule_line(block_name, rule))
            if rule.get("matched") == 0:
                out.append(failed_line(block_name, rule))
            reasons |= reasons_of(rule, page_size)
        if reasons:
            shots.append("SHOT %s %s" % (one_line(block_name), ", ".join(r for r in REASON_ORDER if r in reasons)))
    out.extend("%s dropped" % one_line(dropped) for dropped in group["drops"])
    out.extend(shots)
    return out


def listed(value):
    return [one_line(v) for v in value if isinstance(v, str)] if isinstance(value, list) else []


def measured_lines(block_name, rules):
    """A key's rule lines as the page measured them, each x0 followed by its FAILED line."""
    out = []
    for rule in page_items(rules):
        out.append(rule_line(block_name, rule))
        if rule.get("matched") == 0:
            out.append(failed_line(block_name, rule))
    return out


def differs(block_name, tried_rules, page_rules):
    """DIFFERS lines for a key whose count, visibility or size on the user's page
    is not what the hidden copy measured when it was tried."""
    out = []
    for tried, here in zip(page_items(tried_rules), page_items(page_rules)):
        head = page_line("DIFFERS %s %s" % (one_line(block_name), page_words(here.get("selector", ""))))
        if tried.get("matched") != here.get("matched"):
            out.append("%s count: x%s tried, x%s on the page" % (head, matched_of(tried), matched_of(here)))
            continue
        seen_tried, seen_here = visibility_of(tried) or "not measured", visibility_of(here) or "not measured"
        if seen_tried != seen_here:
            out.append("%s visibility: %s tried, %s on the page" % (head, seen_tried, seen_here))
        box_tried, box_here = box_of(tried), box_of(here)
        if box_tried and box_here and box_tried[2:] != box_here[2:]:
            out.append("%s size: %dx%d tried, %dx%d on the page" % (head, box_tried[2], box_tried[3], box_here[2], box_here[3]))
    return out
PYEOF

# What the pages measured, as lines. Reads the job on the first line of stdin,
# the listener's answer for it on the second (one group per page that had to
# answer, each with the report that counted for it, or the reason none did), and
# on the third what the last try measured for the keys written as tried. The
# tiers are data here, not in the page: the page measures, this decides which
# facts call for a screenshot, and which differ from the trial.
read -r -d '' REPORT_PY <<'PYEOF' || true
MARKED = is_marked(sys.argv[1])
lines = sys.stdin.read().split("\n", 2)
job = json.loads(lines[0])
try:
    answer = json.loads(lines[1]) if len(lines) > 1 and lines[1].strip() else {}
except ValueError:
    answer = {}
try:
    compare = json.loads(lines[2]) if len(lines) > 2 and lines[2].strip() else None
except ValueError:
    compare = None
tried = compare.get("measured") if isinstance(compare, dict) and isinstance(compare.get("measured"), dict) else {}
groups = answer.get("groups") if isinstance(answer, dict) and isinstance(answer.get("groups"), list) else None
if groups is None:
    # The listener could not be asked: every key goes unconfirmed.
    groups = [{"measure": listed(job.get("measure")), "drops": listed(job.get("drops")), "report": None,
               "reason": "did not answer"}]
out = []
late = []
for raw in groups:
    if not isinstance(raw, dict):
        continue
    group = {"measure": listed(raw.get("measure")), "drops": listed(raw.get("drops"))}
    report = raw.get("report")
    if isinstance(report, dict):
        out.extend(applied_block(report, group))
        blocks = report.get("blocks") if isinstance(report.get("blocks"), dict) else {}
        for block_name in group["measure"]:
            if block_name in tried:
                late.extend(differs(block_name, tried[block_name], blocks.get(block_name)))
        continue
    reason = NO_RECEIPT.get(raw.get("reason"), NO_RECEIPT["did not answer"])
    for key in group["measure"] + group["drops"]:
        out.append("NO RECEIPT %s %s" % (key, reason))
out.extend(late)
if out:
    sys.stdout.write("\n".join(out) + "\n")
PYEOF

# json_field <field> - a top-level field of the JSON on stdin; prints nothing when absent or unreadable
json_field() {
  python3 -c '
import json, sys
try:
    value = json.load(sys.stdin).get(sys.argv[1])
except Exception:
    sys.exit(0)
if value is not None:
    print(value)
' "$1" 2>/dev/null || true
}

# cmd_apply - writes the blocks and drops, asks the pages to apply and measure,
# and prints what the page each key came from measured. A key whose page is not
# open or did not answer gets NO RECEIPT and no numbers; the file is the truth
# once written, so the change shows when that page is back. Exit 0 either way.
# --tried sends the last try's blocks instead of stdin. A key whose count,
# visibility or size on the user's page differs from its trial prints DIFFERS,
# and the hidden copy is looked at once more. --no-run is a mockup's tweak: the
# blocks go to live.css, only a baked page answers, and nothing is tried,
# resolved or looked at.
# apply_done - names pins as dealt with. It goes alone: a pin named beside a
# change would be checked before the page has measured that change.
apply_done() {
  local port out
  [ $((${#APPLY_DROPS[@]} + ${#APPLY_TARGETS[@]} + APPLY_TRIED)) = 0 ] || die "--done goes in a command of its own"
  [ "${#APPLY_WORDS[@]}" = 0 ] || die "--words goes with the blocks; --done takes TS@SEND"
  port="$(read_file "$(session_dir)/port")"
  is_number "$port" || die "the listener is not answering"
  out="$(python3 -c 'import json, sys; print(json.dumps({"done": sys.argv[1:]}))' "${APPLY_DONE[@]}" \
    | http_post_body "$port" /sheet 2>/dev/null)" || die "the listener is not answering"
  printf '%s' "$out" | python3 -c '
import json, sys
for r in json.load(sys.stdin)["results"]:
    skipped = " skipped - %s" % r["reason"] if r["reason"] else ""
    print("DONE %s%s" % (" ".join(str(r["ts"]).split()), skipped))'
}

cmd_apply() {
  if [ "${#APPLY_DONE[@]}" -gt 0 ]; then
    apply_done
    return
  fi
  local dir port job compare written id answer="" args=() targets=() entry probes target_count=0 out
  local sheet=session.css post=/sheet
  dir="$(session_dir)"
  if [ "$NO_RUN" = "1" ]; then
    [ "$APPLY_TRIED" = "0" ] || die "--tried and --no-run do not go together"
    sheet=live.css
    post=/live
    args+=(live)
  fi
  for entry in ${APPLY_DROPS[@]+"${APPLY_DROPS[@]}"}; do
    args+=("d:$entry")
  done
  if [ "$APPLY_TRIED" = "1" ]; then
    [ "${#APPLY_WORDS[@]}" = 0 ] || die "--words goes on the try, which --tried sends"
    args+=(tried)
  else
    for entry in ${APPLY_TARGETS[@]+"${APPLY_TARGETS[@]}"}; do
      args+=("t:$entry")
    done
    for entry in ${APPLY_WORDS[@]+"${APPLY_WORDS[@]}"}; do
      args+=("w:$entry")
    done
  fi
  if [ "$APPLY_TRIED" = "1" ]; then
    written="$(python3 -c "$SHEET_PY" "$dir/$sheet" apply "" ${args[@]+"${args[@]}"} </dev/null)" || exit 1
  else
    written="$(python3 -c "$SHEET_PY" "$dir/$sheet" apply "" ${args[@]+"${args[@]}"})" || exit 1
  fi
  job="${written%%$'\n'*}"
  compare="${written#*$'\n'}"
  # The pins to resolve: the ones named on the command line, or the try's own.
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    targets+=(--target "$entry")
    target_count=$((target_count + 1))
  done < <(printf '%s' "$job" | python3 -c '
import json, sys
for t in json.load(sys.stdin).get("targets") or []:
    print(" ".join(("%s=%s" % (t.get("ts"), t.get("selector"))).split()))')
  port="$(read_file "$dir/port")"
  if is_number "$port" && printf '%s' "$job" | http_post_body "$port" "$post" >/dev/null 2>&1; then
    id="$(printf '%s' "$job" | json_field id)"
    answer="$(http_call GET "$port" "/applied?id=$id&wait=5" 8 2>/dev/null)" || answer=""
  fi
  if [ "$target_count" -gt 0 ] && [ -n "$answer" ] && [ "$NO_RUN" = "0" ]; then
    probes="$(printf '%s' "$answer" | python3 -c '
import json, sys
groups = json.load(sys.stdin).get("groups") or []
out = []
for g in groups:
    report = g.get("report") if isinstance(g, dict) else None
    wanted = set(g.get("targets") or []) if isinstance(g, dict) else set()
    if isinstance(report, dict):
        out += [p for p in report.get("probes") or [] if isinstance(p, dict) and str(p.get("ts")) in wanted]
print(json.dumps(out))' 2>/dev/null)" || probes="[]"
    printf '%s' "$probes" | bash "$SCRIPT_DIR/annotate-resolve.sh" resolve --root "$ROOT" --session "$SESSION" ${targets[@]+"${targets[@]}"} >/dev/null 2>&1 || true
  fi
  out="$(printf '%s\n%s\n%s' "$job" "$answer" "$compare" | python3 -c "$REPORT_LIB_PY
$REPORT_PY" "$dir")"
  [ -z "$out" ] || printf '%s\n' "$out"
  # The user's page differs from the trial: the hidden copy is looked at once more.
  case "$out" in
    DIFFERS\ *|*$'\n'DIFFERS\ *|"EXTERNAL DIFFERS "*|*$'\n'"EXTERNAL DIFFERS "*)
      printf '%s' "$compare" | look_py shot "$dir" "$port" ;;
  esac
}

# LOOK_PY - the hidden copy: a browser of craft's own, run by playwright-cli,
# that shows a change before the user's page gets it. argv: <action>
# <session-dir> <listener port> [mode] [selector]; it rides after
# LOCAL_OPENER_PY and REPORT_LIB_PY. Actions:
#   open   close any browser this session has, open one at the look route of the
#          door the user's page is on, and print LOOK ready once its page has
#          really connected (open's exit code alone says nothing about that)
#   close  close this session's browser by the name in look.json, and only that
#   shot   move the copy to the address, window size and scroll of the tab that
#          sent the newest pins, then take one picture (stdin may carry the
#          mode and selector of the last try instead of argv)
#   try    the same move, then the trial job on stdin shown on the copy alone,
#          measured, and pictured: TRIED <page>, the measured lines, LOOK
# Every playwright-cli call runs from <session>/looks, whose cli.json points
# its output there, and what it prints is never shown: it repeats the page's
# whole address. After each call that folder keeps only pictures, .gitignore
# and cli.json. Each step gives up after LOOK_SECONDS and never fails the verb
# that asked for it: a look that cannot be taken prints LOOK none - <reason>.
read -r -d '' LOOK_PY <<'PYEOF' || true
import fcntl
import os
import shutil
import subprocess
import tempfile
import time

sys.path.insert(0, os.environ["CRAFT_ANNOTATE_SCRIPTS_DIR"])
import annotate_write
del sys.path[0]

LOOK_SECONDS = 15.0
THIS_MACHINE = ("localhost", "127.0.0.1")
LOOK_NAME = re.compile(r"^ca[0-9a-f]{8}$")
NOT_INSTALLED = "playwright-cli is not installed"
NO_BROWSER = "playwright-cli has no browser to use"
DID_NOT_OPEN = "the hidden browser did not open"
NO_SHEET = "the hidden copy could not load the change"
OWN_REASONS = (NOT_INSTALLED, NO_BROWSER, DID_NOT_OPEN, NO_SHEET)
KEPT = (".gitignore", "cli.json")
CROP_PAD = 40
# A crop runs as Playwright code, because an element name after screenshot means
# a snapshot reference on some versions. The selector and the path are spliced
# in as JSON strings, so neither can become code. Document coordinates and a
# full-page capture let it crop an element outside the view.
CROP_JS = (
    "async page => { const sel = @SEL@; const path = @PATH@; const pad = @PAD@; "
    "const box = await page.evaluate(s => { let el = null; try { el = document.querySelector(s); } catch (e) { el = null; } "
    "if (!el) return null; const r = el.getBoundingClientRect(); const d = document.documentElement; "
    "return { x: r.left + window.scrollX, y: r.top + window.scrollY, w: r.width, h: r.height, "
    "W: Math.max(d.scrollWidth, document.body ? document.body.scrollWidth : 0), "
    "H: Math.max(d.scrollHeight, document.body ? document.body.scrollHeight : 0) }; }, sel); "
    "if (!box) return 'CA-MISSING'; "
    "const x = Math.max(0, Math.floor(box.x - pad)); const y = Math.max(0, Math.floor(box.y - pad)); "
    "const width = Math.max(1, Math.min(Math.ceil(box.w + 2 * pad), box.W - x)); "
    "const height = Math.max(1, Math.min(Math.ceil(box.h + 2 * pad), box.H - y)); "
    "await page.screenshot({ path: path, fullPage: true, clip: { x: x, y: y, width: width, height: height } }); "
    "return 'CA-SHOT'; }"
)


def whole_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and 0 < value <= 20000


class Look:
    def __init__(self, session_dir, port):
        self.dir = os.path.abspath(session_dir)
        self.port = port if port.isdigit() else None
        self.folder = os.path.join(self.dir, "looks")
        self.code_file = os.path.join(self.dir, "session-code")
        self.state_file = os.path.join(self.dir, "look.json")
        self.deadline = time.time() + LOOK_SECONDS

    def start_clock(self):
        self.deadline = time.time() + LOOK_SECONDS

    def left(self):
        return max(0.0, self.deadline - time.time())

    def locked(self):
        """One browser step at a time per session: two tries never move the copy
        under each other."""
        lock = open(os.path.join(self.dir, "look.lock"), "a")
        fcntl.flock(lock, fcntl.LOCK_EX)
        return lock

    def state(self):
        try:
            with open(self.state_file, "r", encoding="utf-8") as handle:
                data = json.load(handle)
            return data if isinstance(data, dict) else {}
        except (OSError, ValueError):
            return {}

    def save(self, data):
        annotate_write.write_atomic(self.state_file, json.dumps(data), mode=0o600)

    def name(self):
        found = self.state().get("name")
        return found if isinstance(found, str) and LOOK_NAME.match(found) else None

    def prepare(self):
        os.makedirs(self.folder, exist_ok=True)
        wanted = {".gitignore": "*\n", "cli.json": json.dumps({"outputDir": self.folder}) + "\n"}
        for file_name, text in wanted.items():
            target = os.path.join(self.folder, file_name)
            try:
                with open(target, "r", encoding="utf-8") as handle:
                    if handle.read() == text:
                        continue
            except OSError:
                pass
            annotate_write.write_atomic(target, text)

    def tidy(self):
        """Only pictures, .gitignore and cli.json stay: playwright-cli's console
        logs and snapshots can carry the page's whole address."""
        try:
            names = os.listdir(self.folder)
        except OSError:
            return
        for file_name in names:
            target = os.path.join(self.folder, file_name)
            if file_name in KEPT or (file_name.endswith(".png") and os.path.isfile(target) and not os.path.islink(target)):
                continue
            try:
                if os.path.isdir(target) and not os.path.islink(target):
                    shutil.rmtree(target, ignore_errors=True)
                else:
                    os.unlink(target)
            except OSError:
                pass

    def doors(self):
        try:
            with open(os.path.join(self.dir, "proxy.json"), "r", encoding="utf-8") as handle:
                return [(int(d["port"]), str(d["site"])) for d in json.load(handle)["doors"]]
        except (OSError, ValueError, KeyError, TypeError):
            return []

    def on_this_machine(self, port=None):
        """True when the door at port, or every door when no page says which,
        serves a page of the project's own."""
        sites = [site for found, site in self.doors() if port is None or found == port]
        return bool(sites) and not any(page_is_external(site) for site in sites)

    def sign_in_file(self):
        """A file holding the saved cookies for this machine alone, for the copy
        to load, or None. Stored items belong to the app's own address, which
        the copy is not at."""
        home = os.environ.get("CRAFT_BROWSER_HOME") or os.path.join(os.path.expanduser("~"), ".cache", "craft",
                                                                    "browser")
        try:
            with open(os.path.join(home, "signed-in.json"), "r", encoding="utf-8") as handle:
                cookies = [c for c in json.load(handle)["cookies"] if c.get("domain") in THIS_MACHINE]
            if not cookies:
                return None
            path = os.path.join(os.path.abspath(home), "state-look-" + os.urandom(8).hex())
            annotate_write.write_atomic(path, json.dumps({"cookies": cookies, "origins": []}), mode=0o600)
            return path
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            return None

    def sign_in(self, name, path):
        """Loads and removes that file; the copy's state says when it took."""
        try:
            code, text = self.pw(name, ["state-load", path], self.left())
        finally:
            try:
                os.unlink(path)
            except OSError:
                pass
        if code == 0 and "### Error" not in text:
            self.save(dict(self.state(), signed=True))

    def match_sign_ins(self, page):
        """Before the copy moves: signed in on this machine's pages, and not
        where it is going otherwise. False when they could not be taken out."""
        local = not page_is_external(page) if page else self.on_this_machine()
        signed = bool(self.state().get("signed"))
        if local and not signed:
            path = self.sign_in_file()
            if path:
                self.sign_in(self.name(), path)
        elif signed and not local:
            code, text = self.pw(self.name(), ["cookie-clear"], self.left())
            if code != 0 or "### Error" in text:
                return False
            self.save(dict(self.state(), signed=False))
        return True

    def pw(self, name, args, seconds):
        """One playwright-cli call for this session's browser: (exit code or None
        when it could not run in time, what it printed). Its output goes to an
        unnamed temp file, never a pipe a lingering child could hold open."""
        tool = shutil.which("playwright-cli")
        if not tool or not name:
            return None, ""
        cwd = self.folder if os.path.isdir(self.folder) else self.dir
        with tempfile.TemporaryFile() as out:
            try:
                done = subprocess.run([tool, "-s=" + name] + args, cwd=cwd, stdin=subprocess.DEVNULL, stdout=out,
                                      stderr=subprocess.STDOUT, timeout=max(seconds, 0.1))
                code = done.returncode
            except (OSError, subprocess.SubprocessError):
                code = None
            out.seek(0)
            text = out.read().decode("utf-8", "replace")
        self.tidy()
        return code, text

    def ask(self, method, path, body=None, seconds=5.0):
        if not self.port:
            return None
        try:
            with local_request(method, self.port, path, self.code_file, max(seconds, 0.5), data=body,
                               headers={"Content-Type": "application/json"} if body is not None else {}) as response:
                found = json.loads(response.read().decode("utf-8"))
            return found if isinstance(found, dict) else None
        except (OSError, ValueError):
            return None

    def connected(self):
        found = self.ask("GET", "/look/state", seconds=min(2.0, max(self.left(), 0.5)))
        return bool(found and found.get("connected"))

    def forget(self, reason):
        self.save({"name": None, "reason": reason} if reason else {"name": None})

    def close(self):
        name = self.name()
        if name:
            self.pw(name, ["close"], 10)
            self.forget(None)

    def open(self):
        """None once the copy's page is connected, else the reason it is not."""
        self.close()
        if not shutil.which("playwright-cli"):
            self.forget(NOT_INSTALLED)
            return NOT_INSTALLED
        self.prepare()
        name = "ca" + os.urandom(4).hex()
        self.save({"name": name, "view": os.urandom(16).hex(), "key": os.urandom(16).hex()})
        found = self.ask("GET", "/look/door")
        url = found.get("url") if found else None
        if not url:
            self.forget(DID_NOT_OPEN)
            return DID_NOT_OPEN
        signs = self.sign_in_file() if self.on_this_machine(urllib.parse.urlsplit(url).port) else None
        # With sign-ins to load, the browser opens blank and goes to the page after.
        args = ["open", "--config", os.path.join(self.folder, "cli.json")] + ([] if signs else [url])
        code, text = self.pw(name, args, self.left())
        if signs:
            self.sign_in(name, signs)
            self.pw(name, ["goto", url], self.left())
        if code not in (None, 0) and "is not installed" in text:
            self.pw(name, ["close"], 5)
            self.forget(NO_BROWSER)
            return NO_BROWSER
        while self.left() > 0:
            if self.connected():
                return None
            time.sleep(0.1)
        self.pw(name, ["close"], 5)
        self.forget(DID_NOT_OPEN)
        return DID_NOT_OPEN

    def unavailable(self):
        if not shutil.which("playwright-cli"):
            return NOT_INSTALLED
        if not self.name():
            reason = self.state().get("reason")
            return reason if reason in (NO_BROWSER, DID_NOT_OPEN) else DID_NOT_OPEN
        return None if self.connected() else DID_NOT_OPEN

    def target_page(self):
        found = self.ask("GET", "/look/target")
        return found.get("page") if found and found.get("ok") else None

    def go(self):
        """Moves the copy where the newest pins came from: (page, reason)."""
        target = self.ask("GET", "/look/target")
        if not target or not target.get("ok"):
            return None, DID_NOT_OPEN
        if not self.match_sign_ins(target.get("page")):
            return target.get("page"), DID_NOT_OPEN
        size = target.get("size") if isinstance(target.get("size"), dict) else {}
        if whole_number(size.get("w")) and whole_number(size.get("h")):
            self.pw(self.name(), ["resize", str(int(size["w"])), str(int(size["h"]))], self.left())
        moved = self.ask("POST", "/look/go?id=%s&wait=%.1f" % (target["id"], self.left()), b"", self.left() + 2)
        if not moved or not moved.get("arrived"):
            return target.get("page"), DID_NOT_OPEN
        page = moved.get("page")
        if target.get("page") and page != target.get("page"):
            return page, "the hidden copy shows a different page (%s)" % page_words(page)
        return page, NO_SHEET if moved.get("error") else None

    def shot(self, mode, selector):
        """(picture path, None) or (None, reason)."""
        name = self.name()
        stamp = time.strftime("%Y%m%d-%H%M%S")
        path = os.path.join(self.folder, "look-%s-%s.png" % (stamp, os.urandom(3).hex()))
        if mode == "crop":
            code = (CROP_JS.replace("@SEL@", json.dumps(selector)).replace("@PATH@", json.dumps(path))
                    .replace("@PAD@", str(CROP_PAD)))
            _, text = self.pw(name, ["run-code", code], self.left())
            if not os.path.isfile(path):
                return None, ("%s is not on the hidden copy" % page_words(selector)) if "CA-MISSING" in text else DID_NOT_OPEN
            return path, None
        args = ["screenshot", "--filename", path] + (["--full-page"] if mode == "full" else [])
        self.pw(name, args, self.left())
        return (path, None) if os.path.isfile(path) else (None, DID_NOT_OPEN)


def look_line(path, reason):
    line = "LOOK %s" % path if path else "LOOK none - %s" % reason
    # Any reason but craft's own fixed ones names an address or a selector.
    return line if path or reason in OWN_REASONS else page_line(line)


def step_shot(look, mode, selector):
    with look.locked():
        look.start_clock()
        reason = look.unavailable()
        if reason is None:
            _, reason = look.go()
        path = None
        if reason is None:
            path, reason = look.shot(mode, selector)
        return look_line(path, reason)


def step_try(look, job, mode, selector):
    """The trial: the copy moved, the job shown and measured on it alone, a picture."""
    out = []
    measured = None
    with look.locked():
        look.start_clock()
        reason = look.unavailable()
        page = None
        if reason is None:
            page, reason = look.go()
        else:
            page = look.target_page()
        path = None
        if reason is None:
            sent = look.ask("POST", "/look/sheet", json.dumps(job).encode("utf-8"))
            answer = None
            if sent:
                answer = look.ask("GET", "/applied?id=%s&wait=%.1f" % (job["id"], min(look.left(), 10.0)),
                                  seconds=min(look.left(), 10.0) + 2)
            groups = answer.get("groups") if answer and isinstance(answer.get("groups"), list) else []
            report = groups[0].get("report") if groups and isinstance(groups[0], dict) else None
            if isinstance(report, dict):
                page = report.get("page") or page
                blocks = report.get("blocks") if isinstance(report.get("blocks"), dict) else {}
                measured = {}
                for key in job.get("measure", []):
                    measured[key] = blocks.get(key) if isinstance(blocks.get(key), list) else []
                    out.extend(measured_lines(key, measured[key]))
            path, reason = look.shot(mode, selector)
    if measured is not None:
        keep_measured(look.dir, job.get("gen"), measured)
    return [page_line("TRIED %s" % page_words(page)) if page else "TRIED"] + out + [look_line(path, reason)]


def keep_measured(session_dir, gen, measured):
    """What the copy measured joins the try it was for, unless a later try has
    taken its place meanwhile."""
    with open(os.path.join(session_dir, "session.css.lock"), "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        path = os.path.join(session_dir, "tried.json")
        try:
            with open(path, "r", encoding="utf-8") as handle:
                tried = json.load(handle)
        except (OSError, ValueError):
            return
        if not isinstance(tried, dict) or tried.get("gen") != gen:
            return
        tried["measured"] = measured
        annotate_write.write_atomic(path, json.dumps(tried))


def main(argv):
    global MARKED
    action, session_dir, port = argv[:3]
    MARKED = is_marked(session_dir)
    mode = argv[3] if len(argv) > 3 and argv[3] else "wide"
    selector = argv[4] if len(argv) > 4 else ""
    look = Look(session_dir, port)
    if action == "open":
        reason = look.open()
        print("LOOK ready" if reason is None else "LOOK none - %s" % reason)
    elif action == "close":
        look.close()
    elif action == "shot":
        if not sys.stdin.isatty():
            try:
                last = json.loads(sys.stdin.read() or "null")
            except ValueError:
                last = None
            if isinstance(last, dict):
                mode = last.get("mode") or mode
                selector = last.get("selector") or selector
        print(step_shot(look, mode, selector))
    elif action == "try":
        job = json.loads(sys.stdin.read())
        print("\n".join(step_try(look, job, mode, selector)))


main(sys.argv[1:])
PYEOF

# look_py <action> <session-dir> <port> [mode] [selector] - runs LOOK_PY
look_py() {
  python3 -c "$LOCAL_OPENER_PY
$PAGE_KIND_PY
$REPORT_LIB_PY
$LOOK_PY" "$@"
}

# look_mode - the picture asked for: --crop SELECTOR, --wide (the default,
# the user's window) or --full; one at most
look_mode() {
  case "$LOOK_PICK" in
    ''|wide) echo wide ;;
    crop|full) echo "$LOOK_PICK" ;;
    *) die "take one of --crop SELECTOR, --wide or --full" ;;
  esac
}

# cmd_try - the change shown on the hidden copy alone, never on the user's page:
# kept as the last try, measured and pictured. apply --tried then sends it.
cmd_try() {
  local dir port job args=() entry mode
  dir="$(session_dir)"
  mode="$(look_mode)"
  for entry in ${APPLY_TARGETS[@]+"${APPLY_TARGETS[@]}"}; do
    args+=("t:$entry")
  done
  for entry in ${APPLY_WORDS[@]+"${APPLY_WORDS[@]}"}; do
    args+=("w:$entry")
  done
  args+=("m:$mode")
  [ "$mode" != crop ] || args+=("s:$LOOK_SELECTOR")
  job="$(python3 -c "$SHEET_PY" "$dir/session.css" try "" "${args[@]}")" || exit 1
  port="$(read_file "$dir/port")"
  printf '%s' "$job" | look_py try "$dir" "$port" "$mode" "$LOOK_SELECTOR"
}

# cmd_look - one picture of the hidden copy, changing nothing; --open opens the
# hidden browser (after playwright-cli was installed mid-run)
cmd_look() {
  local dir port mode
  dir="$(session_dir)"
  port="$(read_file "$dir/port")"
  if [ "$LOOK_OPEN" = "1" ]; then
    look_py open "$dir" "$port"
    return 0
  fi
  mode="$(look_mode)"
  look_py shot "$dir" "$port" "$mode" "$LOOK_SELECTOR" </dev/null
}

# The standby reader. Embedded program; argv: dir root session run.sh resolve.sh once
read -r -d '' WATCH_PY <<'PYEOF' || true
import json
import os
import re
import subprocess
import sys
import time

dir_path, root, session, run_sh, resolve_sh, once, no_run = sys.argv[1:8]
once = once == "1"
# --no-run: a flow with no annotate run (mockup) owns the watch by watch.pid alone.
no_run = no_run == "1"
POLL = 0.25
LOG = os.path.join(dir_path, "changes.jsonl")
CURSOR = os.path.join(dir_path, "watch.cursor")
PID_FILE = os.path.join(dir_path, "watch.pid")
BLOCK_HEADER = re.compile(r"^/\* annotate-key ([A-Za-z0-9_-]+) \*/$", re.M)
LINE_BREAKS = {"\u0085": "\\u0085", " ": "\\u2028", " ": "\\u2029"}


def read_json(path, fallback):
    try:
        with open(path, "r", encoding="utf-8") as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return fallback


def run_id():
    run = read_json(os.path.join(dir_path, "run.json"), None)
    if not isinstance(run, dict):
        return None
    start = run.get("start_seq")
    start = start if isinstance(start, int) and not isinstance(start, bool) else 0
    return "%d@%s" % (start, run.get("started_at") or "")


def quoted(text):
    out = json.dumps("" if text is None else str(text), ensure_ascii=False)
    for char, escaped in LINE_BREAKS.items():
        out = out.replace(char, escaped)
    return out


def log_size():
    try:
        return os.path.getsize(LOG)
    except OSError:
        return 0


def read_cursor():
    try:
        with open(CURSOR, "r", encoding="utf-8") as handle:
            value = int(handle.read().strip())
        return min(max(value, 0), log_size())
    except (OSError, ValueError):
        return log_size()


def write_cursor(offset):
    # annotate_write is loaded by BOUNDARY_PY, which runs before this program.
    annotate_write.write_atomic(CURSOR, "%d\n" % offset)


def new_batch(offset):
    """The complete lines past offset and the offset after them."""
    try:
        with open(LOG, "rb") as handle:
            handle.seek(offset)
            data = handle.read()
    except OSError:
        return [], offset
    end = data.rfind(b"\n")
    if end < 0:
        return [], offset
    changes = []
    for raw in data[:end + 1].split(b"\n"):
        try:
            change = json.loads(raw.decode("utf-8"))
        except ValueError:
            continue
        if isinstance(change, dict):
            changes.append(change)
    return changes, offset + end + 1


def sheet_blocks():
    try:
        with open(os.path.join(dir_path, "session.css"), "r", encoding="utf-8") as handle:
            return set(BLOCK_HEADER.findall(handle.read()))
    except OSError:
        return set()


def resolve(changes):
    """One resolver call for every added or edited pin that has a probe item."""
    probes = read_json(os.path.join(dir_path, "probes.json"), {})
    probes = probes if isinstance(probes, dict) else {}
    items = []
    for change in changes:
        if change.get("kind") in ("added", "edited"):
            item = probes.get(str(change.get("ts")))
            if isinstance(item, dict) and item not in items:
                items.append(item)
    if items:
        subprocess.run(["bash", resolve_sh, "resolve", "--root", root, "--session", session],
                       input=json.dumps(items), capture_output=True, text=True)
    return probes


def source_of(ts, probes):
    if str(ts) not in probes:
        return "not probed"
    result = subprocess.run(["bash", resolve_sh, "where", "--root", root, "--session", session, "--ts", str(ts)],
                            capture_output=True, text=True)
    return " ".join(result.stdout.split()) or "not probed"


def drop(block_names):
    """One apply call that removes the blocks; returns the keys whose own page
    confirmed it. apply prints "<key> dropped" only inside the APPLIED block of
    the page that counted for that key."""
    args = ["bash", run_sh, "apply", "--root", root, "--session", session]
    for name in block_names:
        args += ["--drop", name]
    result = subprocess.run(args, input="", capture_output=True, text=True)
    confirmed = set()
    for line in result.stdout.splitlines():
        found = re.match(r"^(\S+) dropped$", line)
        if found and found.group(1) in block_names:
            confirmed.add(found.group(1))
    return confirmed


def session_external():
    return os.path.isfile(os.path.join(dir_path, "external.json"))


def pin_page(change):
    one_pin = change.get("pin") if isinstance(change.get("pin"), dict) else {}
    page = one_pin.get("page")
    return page.strip() if isinstance(page, str) else ""


def guard_external(changes):
    """Run before a batch is printed. When any pin line will be external - the
    session is marked, or a pin's own page is outside the project - mark the
    session and remove the lift, so no pin arrives covered by an earlier yes.
    Returns the notice line when this call created the marker, else None."""
    pins = [c for c in changes if c.get("kind") in ("added", "edited")]
    first_page = None
    for change in pins:
        page = pin_page(change)
        if page and page_is_external(page):
            first_page = page
            break
    if first_page is None and not (pins and session_external()):
        return None
    created = mark_external(dir_path, first_page or "")
    revoke_lift(dir_path)
    return boundary_notice(dir_path) if created else None


def lines_for(changes):
    probes = resolve(changes)
    # A mockup's watch never drops a block: the sheet here is an annotate run's.
    blocks = set() if no_run else sheet_blocks()
    doomed = []
    for change in changes:
        pin_ts = str(change.get("ts"))
        if change.get("kind") == "deleted" and pin_ts in blocks and pin_ts not in doomed:
            doomed.append(pin_ts)
    confirmed = drop(doomed) if doomed else set()
    out = []
    undone = set()
    for change in changes:
        kind, pin_ts = change.get("kind"), str(change.get("ts"))
        if kind in ("added", "edited"):
            one_pin = change.get("pin") if isinstance(change.get("pin"), dict) else {}
            n = one_pin.get("n")
            n = n if isinstance(n, int) and not isinstance(n, bool) else "?"
            tagged = session_external() or (pin_page(change) != "" and page_is_external(pin_page(change)))
            # A dial pin names the candidate that was on stage; annotate pins carry none.
            candidate = one_pin.get("candidate")
            out.append("%s%s %s #%s %s at %s near %s source %s%s send %s" % (
                "EXTERNAL " if tagged else "", kind.upper(), pin_ts, n, quoted(one_pin.get("text")),
                quoted(one_pin.get("selector")), quoted(one_pin.get("nearText")),
                quoted(source_of(pin_ts, probes)),
                " candidate %s" % quoted(candidate) if candidate is not None else "",
                change.get("seq")))
        elif kind == "deleted" and pin_ts not in undone:
            undone.add(pin_ts)
            if pin_ts not in doomed:
                out.append("UNDONE %s no change on the page" % pin_ts)
            else:
                out.append("UNDONE %s page %s" % (pin_ts, "confirmed" if pin_ts in confirmed else "did not confirm"))
    return out


def emit(lines):
    sys.stdout.write("".join(line + "\n" for line in lines))
    sys.stdout.flush()


def listener_answers():
    try:
        with open(os.path.join(dir_path, "port"), "r", encoding="utf-8") as handle:
            port = handle.read().strip()
        with local_request("GET", port, "/health", os.path.join(dir_path, "session-code"), 2) as response:
            return response.status == 200
    except (OSError, ValueError):
        return False


def listener_alive():
    try:
        with open(os.path.join(dir_path, "listener.pid"), "r", encoding="utf-8") as handle:
            os.kill(int(handle.read().strip()), 0)
        return True
    except (OSError, ValueError):
        return False


my_run = run_id()
if my_run is None and not no_run:
    sys.stderr.write("annotate-run: no run in progress (run begin first)\n")
    sys.exit(1)
write_text(PID_FILE, "%d\n" % os.getpid())


def still_mine():
    try:
        with open(PID_FILE, "r", encoding="utf-8") as handle:
            owner = handle.read().strip()
    except OSError:
        return False
    return os.path.isdir(dir_path) and (no_run or run_id() == my_run) and owner == str(os.getpid())


offset = read_cursor()
tick = 0
failed_health = 0
reported = False
try:
    while still_mine():
        changes, end = new_batch(offset)
        if end != offset:
            notice = guard_external(changes)
            lines = lines_for(changes)
            if notice and lines:
                lines.insert(0, notice)
            if not still_mine():
                break
            # Source matching can take seconds, and a message typed meanwhile
            # writes a new lift; remove it again with nothing slow before the print.
            if any(line.startswith("EXTERNAL ") for line in lines):
                revoke_lift(dir_path)
            if lines:
                emit(lines)
            write_cursor(end)
            offset = end
            if lines and once:
                break
        # Once a second: a dead listener is an outage at once; a live one that
        # fails /health on two checks five seconds apart is too. After an outage
        # is reported the check runs every second so recovery re-arms the notice.
        if tick % 4 == 3:
            alive = listener_alive()
            if alive and (reported or tick % 20 == 19):
                failed_health = 0 if listener_answers() else failed_health + 1
            down = (not alive) or failed_health >= 2
            if down and not reported:
                emit(["UNREACHABLE"])
                reported = True
                if once:
                    break
            elif reported and not down and failed_health == 0:
                reported = False
        tick += 1
        time.sleep(POLL)
except (BrokenPipeError, KeyboardInterrupt):
    pass
PYEOF

cmd_watch() {
  local dir
  dir="$(session_dir)"
  [ "$NO_RUN" = "1" ] || [ -f "$dir/run.json" ] || die "no run in progress (run begin first)"
  exec python3 -c "$LOCAL_OPENER_PY
$PAGE_KIND_PY
$BOUNDARY_PY
$WATCH_PY" "$dir" "$ROOT" "$SESSION" "$SCRIPT_DIR/annotate-run.sh" "$SCRIPT_DIR/annotate-resolve.sh" "$WATCH_ONCE" "$NO_RUN"
}

# cmd_kind - project when the page is a local one (file, or http/https on
# exactly localhost or 127.0.0.1, any port), external for everything else
cmd_kind() {
  [ -n "$PAGE" ] || die "--page <url> is required"
  page_kind "$PAGE"
}

page_kind() {
  python3 -c "$PAGE_KIND_PY
import sys
print('external' if page_is_external(sys.argv[1]) else 'project')" "$1"
}

# cmd_loader - the one line that loads the served overlay. It is an async
# function, not a self-call, so a tool that runs page scripts calls it and
# awaits what it returns. The session
# is resolved before the page kind on purpose: an external page is marked in its
# session folder and listed under that folder's owner, so a missing session dies
# here like every session verb rather than print EXTERNAL with nothing marked.
cmd_loader() {
  local dir port source stamp=""
  [ -n "$PAGE" ] || die "--page <url> is required"
  dir="$(session_dir)"
  if [ "$(page_kind "$PAGE")" != "project" ]; then
    echo "EXTERNAL"
    python3 -c "$BOUNDARY_PY
import sys

if mark_external(sys.argv[1], sys.argv[2]):
    print(boundary_notice(sys.argv[1]))" "$dir" "$PAGE"
    return 0
  fi
  port="$(read_file "$dir/port")"
  is_number "$port" || die "session $SESSION has no port"
  http_call GET "$port" /health >/dev/null 2>&1 || die "listener for $SESSION is not answering"
  [ "$RUN_STAMP" = "0" ] || stamp="$(run_stamp_js "$dir")"
  read -r -d '' source <<'PYEOF' || true
import json
import sys

port = int(sys.argv[1])
stamp = sys.argv[2]
code = read_session_code(sys.argv[3])
sys.stdout.write(
    "async () => { "
    "window.__craftAnnotatePort = %(port)d; "
    "window.__craftAnnotateCode = %(code_js)s; "
    "%(stamp)s"
    "if (window.__craftAnnotateInstalled) return 'LOADED'; "
    "try { "
    "return await new Promise((resolve) => { "
    "let timer = null; "
    "const settle = (status) => { clearTimeout(timer); resolve(status); }; "
    "const el = document.createElement('script'); "
    "el.src = 'http://127.0.0.1:%(port)d/overlay.js?code=%(code_q)s'; "
    "el.setAttribute('data-craft-annotate-injected', ''); "
    "el.onload = () => settle(window.__craftAnnotateInstalled ? 'LOADED' : 'SCRIPT-BLOCKED'); "
    "el.onerror = () => settle('SCRIPT-BLOCKED'); "
    "timer = setTimeout(() => settle('SCRIPT-BLOCKED'), 3000); "
    "document.head.appendChild(el); "
    "}); "
    "} catch (error) { return 'SCRIPT-BLOCKED'; } "
    "}\n" % {
        "port": port, "stamp": stamp, "code_js": json.dumps(code),
        "code_q": urllib.parse.quote(code, safe=""),
    }
)
PYEOF
  python3 -c "$LOCAL_OPENER_PY
$source" "$port" "$stamp" "$(session_code_file)"
}

# run_stamp_js <session-dir> - the statement that stamps the run id, with its
# trailing space; exits 1 when the session has no run
run_stamp_js() {
  python3 - "$1/run.json" <<'PYEOF' || die "session $SESSION has no run (begin writes run.json)"
import json
import sys

try:
    with open(sys.argv[1], "r", encoding="utf-8") as handle:
        run = json.load(handle)
    run_id = "%d@%s" % (run["start_seq"], run["started_at"])
except Exception:
    sys.exit(1)
sys.stdout.write("window.__craftAnnotateRun = %s; " % json.dumps(run_id))
PYEOF
}

# strip_overlay_py - Python source shared by bake and strip: removes every
# <script id="ca-overlay"> ... </script> element (and, for strip, every
# <script id="craft-bar"> one) plus one following newline, and writes the page;
# it rides after BOUNDARY_PY, whose write_text it calls
read -r -d '' STRIP_PY <<'PYEOF' || true
import os
import re

OVERLAY_ELEMENT = re.compile(r'<script id="ca-overlay">.*?</script>\n?', re.DOTALL)
# The bar's opening tag is always a line's end, so a page's own script that only
# quotes the tag is never cut.
BAR_ELEMENT = re.compile(r'<script id="craft-bar">\r?\n.*?</script>\n?', re.DOTALL)


def strip_overlay(text):
    return OVERLAY_ELEMENT.subn("", text)


def strip_bar(text):
    return BAR_ELEMENT.subn("", text)


def write_page(path, text):
    """The page through write_text: a temp of this writer's own, so two bakes or
    strips at once never share one, and the mode a newly created file gets."""
    umask = os.umask(0)
    os.umask(umask)
    write_text(path, text, 0o666 & ~umask)
PYEOF

# bake_bar - puts the bar in a page with two or more option containers, or with
# one still marked hidden (the bar shows it), in place of one already there, and
# takes a left-over one out of any other page. A container counts only as a real
# element, never one a comment or script quotes.
bake_bar() {
  python3 -c "$BOUNDARY_PY
$STRIP_PY
import sys
from html.parser import HTMLParser


class Options(HTMLParser):
    def __init__(self):
        super().__init__()
        self.found = set()
        self.hidden = set()

    def handle_starttag(self, tag, attrs):
        name = dict(attrs).get('id')
        if name in ('option-a', 'option-b', 'option-c'):
            self.found.add(name)
            if 'hidden' in dict(attrs):
                self.hidden.add(name)


path, script_dir = sys.argv[1:3]
# The plugin root is two folders above this script's own.
bar_path = os.path.join(os.path.dirname(os.path.dirname(script_dir)), 'skills', 'artifact', 'references', 'mockup-bar.html')
with open(path, encoding='utf-8', newline='') as handle:
    text = handle.read()
options = Options()
options.feed(text)
page, _ = strip_bar(text)
if len(options.found) > 1 or options.hidden:
    try:
        with open(bar_path, encoding='utf-8', newline='') as handle:
            bar = handle.read().rstrip() + '\\n'
    except OSError:
        sys.stderr.write('annotate-run: bar source not found\\n')
        sys.exit(1)
    sheet = OVERLAY_ELEMENT.search(page)
    at = sheet.start() if sheet else page.rfind('</body>')
    if at >= 0:
        page = page[:at] + bar + page[at:]
if page != text:
    write_page(path, page)
" "$FILE" "$SCRIPT_DIR"
}

cmd_bake() {
  local dir port fence_file out
  [ -n "$FILE" ] || die "--file <path> is required"
  [ -f "$FILE" ] || die "no such file: $FILE"
  bake_bar || die "could not put the bar in $FILE"
  dir="$(session_dir)"
  port="$(read_file "$dir/port")"
  is_number "$port" || die "session $SESSION has no port"
  fence_file="$(mktemp)"
  if ! python3 "$CHANNEL_PY" --print-overlay > "$fence_file" 2>/dev/null; then
    rm -f "$fence_file"
    die "overlay source not found"
  fi
  if out="$(python3 -c "$BOUNDARY_PY
$STRIP_PY
$LOCAL_OPENER_PY
import json, os, sys

path, port, fence_path, session_code_file, same_version, through, newest = sys.argv[1:8]
with open(path, encoding='utf-8', newline='') as handle:
    text = handle.read()
with open(fence_path, encoding='utf-8', newline='') as handle:
    fence = handle.read()
# The version is kept only from the element being replaced, and only as 16 hex.
held = re.findall(r'<script id=\"ca-overlay\">\r?\n(?:[^\n]*\n){3}window\.__craftAnnotateVersion = \"([0-9a-f]{16})\";', text)
version = held[-1] if same_version == '1' and held else os.urandom(8).hex()
# The last send this version answers. A kept version keeps its number.
if not through:
    kept = re.findall(r'window\.__craftAnnotateVersion = \"%s\";\r?\nwindow\.__craftAnnotateThrough = ([0-9]+);' % version, text)
    through = kept[-1] if kept else newest
text, _ = strip_overlay(text)
at = text.rfind('</body>')
if at < 0 or not fence:
    sys.stderr.write('annotate-run: %s has no </body> to bake before\n' % path)
    sys.exit(1)
element = (
    '<script id=\"ca-overlay\">\n'
    'window.__craftAnnotatePort = %s;\n'
    'window.__craftAnnotateBaked = true;\n'
    'window.__craftAnnotateCode = %s;\n'
    'window.__craftAnnotateVersion = \"%s\";\n'
    'window.__craftAnnotateThrough = %d;\n'
    '%s</script>\n' % (port, json.dumps(read_session_code(session_code_file)), version, int(through), fence)
)
write_page(path, text[:at] + element + text[at:])
" "$FILE" "$port" "$fence_file" "$(session_code_file)" "$SAME_VERSION" "$THROUGH" "$(read_seq "$dir/current.json")")"; then
    rm -f "$fence_file"
    echo "BAKED $FILE PORT $port"
  else
    rm -f "$fence_file"
    exit 1
  fi
}

cmd_strip() {
  local count
  [ -n "$FILE" ] || die "--file <path> is required"
  [ -f "$FILE" ] || die "no such file: $FILE"
  count="$(python3 -c "$BOUNDARY_PY
$STRIP_PY
import sys

path = sys.argv[1]
with open(path, encoding='utf-8', newline='') as handle:
    text = handle.read()
text, sheets = strip_overlay(text)
text, bars = strip_bar(text)
count = sheets + bars
if count:
    write_page(path, text)
print(count)
" "$FILE")" || die "could not strip $FILE"
  echo "STRIPPED $count"
}

# show: opens a mockup's page file in the default browser, through the same
# openers as open, moving on when one is missing or fails. Failing to open is not
# an error: the flow tells the user where the file is.
cmd_show() {
  [ -n "$FILE" ] || die "--file <path> is required"
  [ -f "$FILE" ] || die "no such file: $FILE"
  python3 - "$FILE" <<'PYEOF'
import os
import pathlib
import shutil
import subprocess
import sys

# An absolute file address: a name starting with - can never read as an opener's flag.
url = pathlib.Path(os.path.realpath(sys.argv[1])).as_uri()
for opener in ("open", "wslview", "xdg-open"):
    found = shutil.which(opener)
    if not found:
        continue
    try:
        done = subprocess.run([found, url], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, timeout=15)
    except (OSError, subprocess.SubprocessError):
        continue
    if done.returncode == 0:
        break
PYEOF
}

# ensure: the read-beat health check. A live listener resets the failure streak;
# a dead or hung one is terminated (only if the pid is still a listener) and
# counted. A detached listener is restarted here through the arm path (REARMED);
# a background one is not: ensure prints LISTEN STREAK and Claude runs listen.
# The streak lives in a file because "did the last beat re-arm?" is exactly what
# a model forgets.
cmd_ensure() {
  local dir port pid streak ticks=0 out new_port
  dir="$ROOT/.craft/annotations/$SESSION"
  # A swept or never-armed folder stays gone: re-creating it would apply an empty sheet.
  if [ -z "$ROOT" ] || ! valid_session_id "$SESSION" || [ ! -d "$dir" ]; then
    echo "GONE"
    return 1
  fi
  port="$(read_file "$dir/port")"
  if is_number "$port" && http_call GET "$port" /health >/dev/null 2>&1; then
    write_session_files "$dir/rearm.streak" 0
    echo "OK PORT $port"
    return 0
  fi

  pid="$(read_file "$dir/listener.pid")"
  # A listener that has a pid and no port yet is still starting: the exit notice
  # and the watch can both ask for a restart, and the second must not kill it.
  if ! is_number "$port" && is_starting_pid "$pid"; then
    if await_port "$dir" 100 "$pid" && http_call GET "$LISTENER_PORT" /health >/dev/null 2>&1; then
      write_session_files "$dir/rearm.streak" 0
      echo "OK PORT $LISTENER_PORT"
      doors_note "$LISTENER_PORT"
      return 0
    fi
  fi
  # A hung listener is ended with KILL, not TERM: a TERM tells it to stop, which
  # closes the hidden browser, and the restarted listener's door keeps serving
  # that browser's page.
  if is_listener_pid "$pid"; then
    kill -KILL "$pid" 2>/dev/null || true
    while [ "$ticks" -lt 10 ] && pid_alive "$pid"; do
      sleep 0.1
      ticks=$((ticks + 1))
    done
  fi
  # arm returns early on any live pid in this file, so a recycled pid must not stay in it.
  rm -f "$dir/listener.pid"

  # A background listener is started by Claude, never from in here: Claude Code
  # would neither stop it at exit nor report it.
  if [ "$(read_file "$dir/launch")" = "background" ]; then
    rm -f "$dir/port"
    streak="$(read_file "$dir/rearm.streak")"
    is_number "$streak" || streak=0
    # Only a recorded pid is a new death. Claude Code's exit notice and the
    # watch's UNREACHABLE can both ask before listen runs: the second finds the
    # pid already cleared and repeats the count instead of raising it.
    if is_number "$pid"; then
      streak=$((streak + 1))
      write_session_files "$dir/rearm.streak" "$streak"
    elif [ "$streak" -lt 1 ]; then
      streak=1
    fi
    echo "LISTEN STREAK $streak"
    return 0
  fi

  if ! out="$(cmd_arm 2>/dev/null)"; then
    echo "FAILED"
    return 1
  fi
  new_port="$(read_file "$dir/port")"
  streak="$(read_file "$dir/rearm.streak")"
  is_number "$streak" || streak=0
  streak=$((streak + 1))
  write_session_files "$dir/rearm.streak" "$streak"
  echo "REARMED PORT $new_port STREAK $streak"
  doors_note "$new_port"
}

cmd_disarm() {
  local dir pid
  dir="$(session_dir)"
  look_py close "$dir" "" || true
  pid="$(read_file "$dir/listener.pid")"
  if is_number "$pid"; then
    kill "$pid" 2>/dev/null || true
  fi
  # The folder is going, so its external-page entry goes first, the way clear
  # drops it; the owner's other sessions stay listed.
  python3 -c "$BOUNDARY_PY
import sys

unmark_external(sys.argv[1])" "$dir"
  rm -rf "$dir"
}

# DIAL_PY - argv: <session-dir> <listener port> <op> <selector> <props> <letter>.
# Sends one dial question to the listener, which asks the dial page, and prints
# the page's answer as one JSON line. --show reads its candidates from stdin.
read -r -d '' DIAL_PY <<'PYEOF' || true
import json
import os
import re
import sys
import urllib.error

session_dir, port, op, selector, props, letter = sys.argv[1:7]
LINES = {
    "closed": "no dial page is open",
    "silent": "the dial page did not answer",
    "empty": "nothing is on the dial",
}


def fail(message):
    sys.stderr.write("annotate-run: %s\n" % message)
    sys.exit(1)


question = {"op": op}
if op == "measure":
    names = [name.strip() for name in props.split(",")]
    if not props or len(names) > 64 or any(not re.match(r"^-{0,2}[A-Za-z][A-Za-z0-9-]*$", n) for n in names):
        fail("--props takes CSS property names separated by commas, at most 64")
    if not selector.strip() or len(selector) > 2000:
        fail("--measure takes a CSS selector of at most 2000 characters")
    question.update(selector=selector, props=names)
elif op in ("letter", "read"):
    if not re.match(r"^[A-Za-z]$", letter):
        fail("--%s takes one letter" % op)
    question["letter"] = letter.lower()
elif op == "show":
    try:
        question["show"] = json.loads(sys.stdin.read())
    except ValueError:
        fail("--show takes one JSON object on stdin")
# The listener waits up to 5 seconds for the page; the request waits a little longer.
try:
    with local_request("POST", port, "/dial?wait=5", os.path.join(session_dir, "session-code"), 10,
                       data=json.dumps(question).encode("utf-8"),
                       headers={"Content-Type": "application/json"}) as response:
        reply = json.loads(response.read().decode("utf-8"))
except urllib.error.HTTPError as error:
    try:
        reason = json.loads(error.read().decode("utf-8")).get("error")
    except (ValueError, AttributeError, OSError):
        reason = None
    fail(reason or "the listener refused the dial question (%d)" % error.code)
except (OSError, ValueError):
    fail("listener for %s is not answering" % os.path.basename(session_dir))
error = reply.get("error")
if error == "missing":
    fail("letter %s is missing" % reply.get("letter"))
if error:
    fail(LINES.get(error, "the dial page did not answer"))
# The other answers hold only letters and yes or no.
MARKED = op in ("measure", "read") and is_marked(session_dir)
print(page_line(json.dumps(reply.get("answer"))))
PYEOF

# cmd_dial - one question to the user's dial page, over the listener
cmd_dial() {
  local dir port
  [ -n "$DIAL_OP" ] || die "dial takes one of --measure SELECTOR, --show, --letter X, --read X, --comments or --clear"
  if [ "$DIAL_OP" = "measure" ]; then
    [ -n "$PROPS" ] || die "--measure needs --props NAME[,NAME...]"
  fi
  dir="$(session_dir)"
  port="$(read_file "$dir/port")"
  is_number "$port" || die "session $SESSION has no port"
  python3 -c "$LOCAL_OPENER_PY
$REPORT_LIB_PY
$DIAL_PY" "$dir" "$port" "$DIAL_OP" "$DIAL_SELECTOR" "$PROPS" "$DIAL_LETTER"
}

# cmd_style - asks the user's page for the computed value of each named
# property on the first element the selector matches. The page that answers is
# the one a change would be measured on: the newest SEND's page in this run and,
# while it is connected, the tab that sent it. The selector and the names travel
# only as JSON data, to the listener and on to the page, which hands them to
# querySelector and getPropertyValue and nothing else. Prints one JSON line of
# values, null when nothing matches, or NO RECEIPT style <reason> when no page
# answered; that is exit 0, because the listener is fine and nothing is lost.
cmd_style() {
  local dir port question id answer
  [ -n "$SELECTOR" ] || die "--selector <css> is required"
  [ -n "$PROPS" ] || die "--props <name,name,...> is required"
  dir="$(session_dir)"
  question="$(python3 - "$SELECTOR" "$PROPS" <<'PYEOF'
import json
import re
import sys
import uuid

names = [name.strip() for name in sys.argv[2].split(",")]
if any(not re.match(r"^-{0,2}[A-Za-z][A-Za-z0-9-]*$", name) for name in names) or len(names) > 64:
    sys.stderr.write("annotate-run: --props takes CSS property names separated by commas, at most 64\n")
    sys.exit(1)
# The listener refuses a longer or blank selector; saying so here keeps a
# refusal from reading as a listener that is not answering.
if not sys.argv[1].strip() or len(sys.argv[1]) > 2000:
    sys.stderr.write("annotate-run: --selector takes a CSS selector of at most 2000 characters\n")
    sys.exit(1)
print(json.dumps({"id": uuid.uuid4().hex[:12], "selector": sys.argv[1], "props": names}))
PYEOF
)" || exit 1
  port="$(read_file "$dir/port")"
  is_number "$port" || die "session $SESSION has no port"
  printf '%s' "$question" | http_post_body "$port" /style >/dev/null || die "listener for $SESSION is not answering"
  id="$(printf '%s' "$question" | json_field id)"
  answer="$(http_call GET "$port" "/applied?id=$id&wait=5" 8 2>/dev/null)" || die "listener for $SESSION is not answering"
  printf '%s' "$answer" | python3 -c "$REPORT_LIB_PY"'
MARKED = is_marked(sys.argv[1])
REASONS = {"not open": "the page it came from is not open", "did not answer": "the page it came from did not answer"}
groups = json.load(sys.stdin).get("groups") or [{}]
group = groups[0] if isinstance(groups[0], dict) else {}
report = group.get("report")
if isinstance(report, dict):
    # null, for a selector that matches nothing, holds no words of the page.
    line = json.dumps(report.get("style"))
    print(line if report.get("style") is None else page_line(line))
else:
    print("NO RECEIPT style %s" % REASONS.get(group.get("reason"), REASONS["did not answer"]))
' "$dir"
}

# Reaps session dirs whose owning session process is dead. A dir with no
# readable owner is left alone: unknown is never treated as dead.
sweep_all() {
  local dir owner listener boundary pointer dead=""
  # Boundary pointers are per user, not per project: one whose owner is gone keeps
  # the block's cheap path off for every session, and the block never reaches it.
  # A dead owner's pointer, lift and lock go together, under that lock; a lock
  # with no pointer is one an older version left behind.
  boundary="${CRAFT_ANNOTATE_BOUNDARY_DIR:-$HOME/.cache/craft/annotate-boundary}"
  for pointer in "$boundary"/*.json "$boundary"/*.lock; do
    [ -f "$pointer" ] || continue
    owner="${pointer##*/}"
    owner="${owner%.*}"
    is_number "$owner" || continue
    case " $dead " in *" $owner "*) continue ;; esac
    pid_alive "$owner" || dead="$dead $owner"
  done
  if [ -n "$dead" ]; then
    # $dead is unquoted on purpose: it holds digit-only owners split on spaces.
    python3 -c "$BOUNDARY_PY
import sys

for owner in sys.argv[1:]:
    edit_pointer(owner, lambda sessions: [])" $dead || true
  fi
  [ -n "$ROOT" ] || return 0
  for dir in "$ROOT"/.craft/annotations/*/; do
    [ -d "$dir" ] || continue
    [ -f "$dir/record.md" ] && continue
    owner="$(read_file "$dir/owner.pid")"
    is_number "$owner" || continue
    pid_alive "$owner" && continue
    file_orphan "$dir"
    # A listener that was killed never closed its hidden browser: close it by name.
    look_py close "${dir%/}" "" >/dev/null 2>&1 || true
    listener="$(read_file "$dir/listener.pid")"
    # Kill only a process that is still a listener: the recorded pid may have been
    # reused by an unrelated process after a listener died on its own.
    if is_number "$listener" && ps -o command= -p "$listener" 2>/dev/null | grep -q "annotate-channel"; then
      kill "$listener" 2>/dev/null || true
    fi
    rm -rf "$dir" 2>/dev/null || true
  done
  return 0
}

# Every verb takes file locks through fcntl, which native Windows Python lacks.
# macOS and Linux (WSL included) always have it, so only other systems ask.
case "${OSTYPE:-}" in
  darwin*|linux*) ;;
  *) python3 -c 'import fcntl' >/dev/null 2>&1 || die "this needs macOS, Linux or WSL" ;;
esac

VERB="${1:-}"
[ -n "$VERB" ] || die "usage: annotate-run.sh arm|listen|ready|status|wait|clear|announce|begin|open|watch|kind|style|dial|apply|try|look|loader|bake|strip|show|ensure|sweep|disarm [options]"
shift

ROOT_ARG=""
SESSION=""
OWNER_PID=""
TIMEOUT=""
SINCE=""
ALL=0
SUBJECT=""
RESUME=""
APPLY_DROPS=()
APPLY_TARGETS=()
APPLY_DONE=()
APPLY_WORDS=()
SAME_VERSION=0
THROUGH=""
RUN_STAMP=0
NO_RUN=0
WATCH_ONCE=0
BACKGROUND=0
PAGE=""
CODE=""
FILE=""
SELECTOR=""
PROPS=""
FLOW="annotate"
NO_SHOW=0
APPLY_TRIED=0
LOOK_PICK=""
LOOK_SELECTOR=""
LOOK_OPEN=0
DIAL_OP=""
DIAL_SELECTOR=""
DIAL_LETTER=""
# set_dial <op> - one dial question at most
set_dial() {
  [ -z "$DIAL_OP" ] || die "dial takes one question at a time"
  DIAL_OP="$1"
}
# set_pick <mode> - one picture mode at most
set_pick() {
  [ -z "$LOOK_PICK" ] || [ "$LOOK_PICK" = "$1" ] || die "take one of --crop SELECTOR, --wide or --full"
  LOOK_PICK="$1"
}
while [ $# -gt 0 ]; do
  case "$1" in
    --root)      [ $# -ge 2 ] || die "--root needs a value"; ROOT_ARG="$2"; shift 2 ;;
    --session)   [ $# -ge 2 ] || die "--session needs a value"; SESSION="$2"; shift 2 ;;
    --owner-pid) [ $# -ge 2 ] || die "--owner-pid needs a value"; OWNER_PID="$2"; shift 2 ;;
    --timeout)   [ $# -ge 2 ] || die "--timeout needs a value"; TIMEOUT="$2"; shift 2 ;;
    --since)     [ $# -ge 2 ] || die "--since needs a value"; SINCE="$2"; shift 2 ;;
    --all)       ALL=1; shift ;;
    --subject)   [ $# -ge 2 ] || die "--subject needs a value"; SUBJECT="$2"; shift 2 ;;
    --resume)    [ $# -ge 2 ] || die "--resume needs a value"; RESUME="$2"; shift 2 ;;
    --page)      [ $# -ge 2 ] || die "--page needs a value"; PAGE="$2"; shift 2 ;;
    --file)      [ $# -ge 2 ] || die "--file needs a value"; FILE="$2"; shift 2 ;;
    --selector)  [ $# -ge 2 ] || die "--selector needs a value"; SELECTOR="$2"; shift 2 ;;
    --props)     [ $# -ge 2 ] || die "--props needs a value"; PROPS="$2"; shift 2 ;;
    --drop)      [ $# -ge 2 ] || die "--drop needs a value"; APPLY_DROPS+=("$2"); shift 2 ;;
    --target)    [ $# -ge 2 ] || die "--target needs a value"; case "$2" in ?*=?*) ;; *) die "--target must look like TS=SELECTOR" ;; esac; APPLY_TARGETS+=("$2"); shift 2 ;;
    --done)      [ $# -ge 2 ] || die "--done needs a value"; APPLY_DONE+=("$2"); shift 2 ;;
    --words)     [ $# -ge 2 ] || die "--words needs a value"; [[ "$2" =~ ^[0-9]+@[0-9]+$ ]] || die "--words must look like TS@SEND"; APPLY_WORDS+=("$2"); shift 2 ;;
    --same-version) SAME_VERSION=1; shift ;;
    --through)   [ $# -ge 2 ] || die "--through needs a value"; [[ "$2" =~ ^[0-9]+$ ]] || die "--through takes a send number"; THROUGH="$2"; shift 2 ;;
    --run)      RUN_STAMP=1; shift ;;
    --no-run)    NO_RUN=1; shift ;;
    --once)      WATCH_ONCE=1; shift ;;
    --background) BACKGROUND=1; shift ;;
    --flow)      [ $# -ge 2 ] || die "--flow needs a value"; FLOW="$2"; shift 2 ;;
    --no-show)   NO_SHOW=1; shift ;;
    --code)      [ $# -ge 2 ] || die "--code needs a value"; CODE="$(cd "$2" 2>/dev/null && pwd)" || die "no such folder: $2"; shift 2 ;;
    --tried)     APPLY_TRIED=1; shift ;;
    --crop)      [ $# -ge 2 ] || die "--crop needs a selector"; set_pick crop; LOOK_SELECTOR="$2"; shift 2 ;;
    --wide)      set_pick wide; shift ;;
    --full)      set_pick full; shift ;;
    --open)      LOOK_OPEN=1; shift ;;
    --measure)   [ $# -ge 2 ] || die "--measure needs a selector"; set_dial measure; DIAL_SELECTOR="$2"; shift 2 ;;
    --show)      set_dial show; shift ;;
    --letter)    [ $# -ge 2 ] || die "--letter needs a letter"; set_dial letter; DIAL_LETTER="$2"; shift 2 ;;
    --read)      [ $# -ge 2 ] || die "--read needs a letter"; set_dial read; DIAL_LETTER="$2"; shift 2 ;;
    --comments)  set_dial comments; shift ;;
    --clear)     set_dial clear; shift ;;
    *)           die "unknown argument: $1" ;;
  esac
done

if [ "$VERB" = "sweep" ]; then
  ROOT="$(annotate_root "$ROOT_ARG" "" 2>/dev/null || true)"
  sweep_all 2>/dev/null || true
  exit 0
fi

# A verb that acts on one named session finds it by walking up from here. The
# verbs that name none never walk: the nearest parent .craft/annotations could
# belong to an unrelated project.
LOOKUP_NAME=""
case "$VERB" in
  kind|strip|show) ;;
  status) [ "$ALL" = "1" ] || ! valid_session_id "$SESSION" || LOOKUP_NAME="$SESSION" ;;
  *) ! valid_session_id "$SESSION" || LOOKUP_NAME="$SESSION" ;;
esac
ROOT="$(annotate_root "$ROOT_ARG" "$LOOKUP_NAME")"

case "$VERB" in
  arm)    cmd_arm ;;
  listen) cmd_listen ;;
  ready)  cmd_ready ;;
  status) cmd_status ;;
  wait)   cmd_wait ;;
  clear)  cmd_clear ;;
  announce) cmd_announce ;;
  begin)  cmd_begin ;;
  open)   cmd_open ;;
  watch)  cmd_watch ;;
  apply)  cmd_apply ;;
  try)    cmd_try ;;
  look)   cmd_look ;;
  kind)   cmd_kind ;;
  loader) cmd_loader ;;
  bake)   cmd_bake ;;
  strip)  cmd_strip ;;
  show)   cmd_show ;;
  ensure) cmd_ensure ;;
  style)  cmd_style ;;
  dial)   cmd_dial ;;
  disarm) cmd_disarm ;;
  *)      die "unknown verb: $VERB" ;;
esac

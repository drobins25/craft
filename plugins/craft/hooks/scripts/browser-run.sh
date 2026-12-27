#!/bin/bash
# browser-run.sh - opens, tracks and closes a browser of craft's own for the
# flows where Claude drives it with playwright-cli.
#
# Usage:
#   browser-run.sh ready                                     (READY, or NONE - <reason>)
#   browser-run.sh open  --url ADDRESS [--fresh] [--root DIR]
#       BROWSER <name>
#       SHOTS <folder the run's pictures go in>
#       PAGE <address it landed on, nothing after a ?, and of a # part only a route>
#       NOTICE <line>                                        (only when it opened without the saved sign-ins)
#     or only NONE - <reason>, with no browser and no folder left.
#     --fresh skips the saved profile.
#   browser-run.sh signin [--name N] --url ADDRESS [--url ADDRESS]...
#       BROWSER <name>
#       SIGN-IN OPEN
#       NOTICE <line>                                        (only when a sign-in made there will not be kept)
#     one visible window with a tab per address; --name reopens that run in it.
#     NONE - <reason> instead when there is no screen or nothing could open.
#   browser-run.sh hide  --name N            (the run goes hidden again on its first signin address: PAGE <address>)
#   browser-run.sh stop  --name N            (ends the browser, leaves the pictures)
#   browser-run.sh close --name N [--keep]   (also deletes the pictures: CLOSED; --keep moves them: KEPT <folder>)
#
# Every verb exits 0, a second stop or close included. Wrong usage exits 1.
#
# Each browser craft has open is one key=value file, live/<name>, under
# ~/.cache/craft/browser (CRAFT_BROWSER_HOME moves it): folder, from (the folder
# every call for the run is made from), owner_pid, started, keep (where --keep
# puts the pictures), cli_dir (1 when that folder already had a .playwright-cli
# folder), saved (1 while it holds the saved profile), fresh, url (the first
# signin address) and loaded (the process of the browser that was given the saved
# sign-ins, empty when there were none to give). The record sits outside the
# project because the session's own folder goes when the session ends, while its
# browser may still be running.
# Craft closes only the names it recorded.
#
# Sign-ins: the saved profile keeps what a site stores on disk but loses cookies
# with no end date, so they are written to signed-in.json (mode 0600) whenever a
# saved-profile browser stops, closes or switches, and loaded back before the
# next one opens its page. Loading replaces every cookie, so after a browser that
# ended without saving (the file named unsaved marks that one) it is skipped while
# the profile still has what was loaded. A browser that dies in its first seconds
# leaves a profile without it, and some versions then start another browser on
# that. So one cookie of craft's own goes in last with the sign-ins, for a site
# that cannot exist: gone from the profile means load again, and gone from a
# browser that is not the one craft opened means never save it over the file.
# What that gives up: after every cookie in the saved browser was wiped, a new
# sign-in is lost if that browser then ends without saving.
# While the profile is open the file unsaved names the browser that has it, and a
# run that finds it held copies the sign-ins from there into a separate browser that
# saves nothing.
#
# Runs on macOS, Linux and Git Bash, so no flock, ps or timeout.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/session-dir.sh"

OPEN_SECONDS=30
CLOSE_SECONDS=10
MAX_AGE_SECONDS=43200

NOT_INSTALLED="playwright-cli is not installed"
NO_BROWSER="playwright-cli has no browser to use"
DID_NOT_OPEN="the hidden browser did not open"
NO_SCREEN="this session has no screen to sign in on"
NOTICE_HELD="NOTICE Another session has craft's saved browser open, so this one starts fresh - you may need to sign in there."
NOTICE_BROKEN="NOTICE Craft's saved browser would not open, so this one starts fresh - you may need to sign in there."
NOT_KEPT_HELD="NOTICE Another session is using Craft's saved browser, so this sign-in only lasts for this check."
NOT_KEPT_BROKEN="NOTICE Craft's saved browser wouldn't open, so this sign-in only lasts for this check."

HOME_B="${CRAFT_BROWSER_HOME:-${HOME:-}/.cache/craft/browser}"
case "$HOME_B" in /*|[A-Za-z]:*) ;; *) HOME_B="$PWD/$HOME_B" ;; esac
LIVE="$HOME_B/live"
SIGNED="$HOME_B/signed-in.json"
UNSAVED="$HOME_B/unsaved"
MARK="loaded.craft.invalid"

OUT=""
PW_PID=""

die() {
  echo "browser-run: $*" >&2
  exit 1
}

# A path as playwright-cli takes it: on Windows it needs the drive-letter form.
tool_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}

valid_name() {
  [[ "$1" =~ ^cb[0-9a-f]{8}$ ]]
}

have_tool() {
  command -v playwright-cli >/dev/null 2>&1
}

# What the tool prints repeats whole addresses, so it goes to a private file that
# is removed on the way out and is never shown.
make_out() {
  [ -n "$OUT" ] && return 0
  OUT="$(mktemp "$HOME_B/out.XXXXXX" 2>/dev/null)" || OUT=""
  [ -n "$OUT" ]
}
# Copies of sign-ins on their way into a browser go on the way out too.
trap '[ -z "$OUT" ] || rm -f "$OUT"; rm -f "$HOME_B/state-$$."* 2>/dev/null' EXIT

new_temp() { mktemp "$HOME_B/state-$$.XXXXXX" 2>/dev/null; }

kill_client() {
  [ -n "$PW_PID" ] || return 0
  kill -TERM -- "-$PW_PID" 2>/dev/null || kill -TERM "$PW_PID" 2>/dev/null
  sleep 0.2
  kill -KILL -- "-$PW_PID" 2>/dev/null
  wait "$PW_PID" 2>/dev/null
  PW_PID=""
}

# pw <folder to run from> <seconds> <args...> - one playwright-cli call, its
# output in $OUT. Returns 124 when it did not finish in time. The tool finds a
# browser by the folder it runs from, so every call for a run uses the same one.
pw() {
  local from="$1" deadline=$((SECONDS + $2))
  shift 2
  [ -d "$from" ] || from="$HOME_B"
  # Its own process group, so giving up takes whatever it started with it.
  # A shell that may not set the group says so on stderr, which is not this
  # script's output.
  {
    set -m
    (cd "$from" 2>/dev/null; exec playwright-cli "$@") </dev/null >"${OUT:-/dev/null}" 2>&1 &
    PW_PID=$!
    set +m
  } 2>/dev/null
  while kill -0 "$PW_PID" 2>/dev/null; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      kill_client
      return 124
    fi
    sleep 0.1
  done
  wait "$PW_PID" 2>/dev/null
  PW_PID=""
  return 0
}

close_browser() { # <name> <from>
  have_tool || return 0
  make_out
  pw "$2" "$CLOSE_SECONDS" "-s=$1" close
}

# running <name> <from> - only an open browser is ever asked for its sign-ins:
# some versions answer for a closed one by starting it again, empty.
running() {
  have_tool && make_out && pw "$2" "$CLOSE_SECONDS" list || return 1
  tr -d '\r' < "$OUT" | awk -v want="- $1:" '$0 == want { mine = 1; next } /^- / { mine = 0 }
    mine && /^ *- status: open$/ { found = 1 } END { exit !found }'
}

# state_copy <from> <to> <cookies|all> - a checked copy of a storage-state file.
# 0 written, 3 valid with nothing in it, 4 not a storage state at all; anything
# else means it could not be copied this time. The saved profile
# gets cookies only: its stored items are already on disk, and loading an
# origin's items empties that origin's IndexedDB. craft's own cookie is added to
# that copy, last, and left out of every other one.
state_copy() {
  python3 - "$1" "$2" "$MARK" "$3" <<'PY' 2>/dev/null
import json, sys, time
try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        data = json.load(handle)
    cookies = data["cookies"]
    origins = data.get("origins", [])
    if not isinstance(cookies, list) or not isinstance(origins, list):
        raise ValueError
except (ValueError, KeyError, TypeError, AttributeError):
    sys.exit(4)
mark, for_profile = sys.argv[3], sys.argv[4] == "cookies"
if for_profile:
    origins = []
cookies = [c for c in cookies if not (isinstance(c, dict) and c.get("domain") == mark)]
nothing = not cookies and not origins
if for_profile and not nothing:
    # With an end date, or a window closed by hand would lose it and keep the rest.
    cookies.append({"name": "craft", "value": "1", "domain": mark, "path": "/", "httpOnly": False,
                    "secure": False, "sameSite": "Lax", "expires": int(time.time()) + 31536000})
with open(sys.argv[2], "w", encoding="utf-8") as handle:
    json.dump({"cookies": cookies, "origins": origins}, handle)
if nothing:
    sys.exit(3)
PY
}

# snapshot_state <name> <from> <file> - what that browser is signed in to. Sets
# MARKED, 1 when it has the cookie that went in with the saved sign-ins.
snapshot_state() {
  running "$1" "$2" || return 1
  pw "$2" "$CLOSE_SECONDS" "-s=$1" state-save "$(tool_path "$3")" || return 1
  # It closed between the two calls and this answer is from a new, empty one.
  if grep -q "^### Browser \`$1\` opened with pid" "$OUT"; then
    close_browser "$1" "$2"
    return 1
  fi
  grep -q '^### Error' "$OUT" && return 1
  chmod 600 "$3" 2>/dev/null
  [ -s "$3" ] || return 1
  MARKED=0
  ! grep -qF "\"$MARK\"" "$3" || MARKED=1
  state_copy "$3" "$3" all
  case $? in 0|3) return 0 ;; esac
  return 1
}

forget_unsaved() { # <name>
  [ "$(cat "$UNSAVED" 2>/dev/null)" = "$1" ] && rm -f "$UNSAVED"
  return 0
}

# sees_processes - a command that cannot see its own conversation (Git Bash, a
# sandbox with its own process list) cannot tell which other process is alive.
sees_processes() {
  case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) return 1 ;; esac
  [ -z "${CLAUDE_PID:-}" ] || kill -0 "$CLAUDE_PID" 2>/dev/null
}

# still_whole - whether the browser just asked still has what it was given, or is
# the very one it was given to: cookies can be cleared during a run. Where that
# cannot be seen it counts as the one.
still_whole() {
  [ -z "$R_LOADED" ] || [ "$MARKED" = 1 ] || kill -0 "$R_LOADED" 2>/dev/null || ! sees_processes
}

# save_sign_ins <name> <from> <saved> - replaces the file only with a good one,
# for the run read_record read last
save_sign_ins() {
  local tmp
  [ "$3" = 1 ] || return 0
  make_out && tmp="$(new_temp)" || return 0
  if snapshot_state "$1" "$2" "$tmp" && still_whole && mv -f "$tmp" "$SIGNED" 2>/dev/null; then
    forget_unsaved "$1"
  fi
  rm -f "$tmp"
}

# holder_state <file> - the sign-ins of the run that holds the saved profile,
# written to <file>. Returns 1 when they could not be copied, and when another
# conversation's run has none: the user hears about that one.
holder_state() {
  local name
  name="$(cat "$UNSAVED" 2>/dev/null)"
  read_record "$name" && snapshot_state "$name" "$R_FROM" "$1" || return 1
  [ "$R_OWNER" = "${CLAUDE_PID:-none}" ] || state_copy "$1" /dev/null all || return 1
}

# held_elsewhere - whether another conversation's run has the saved browser open
# right now. A holder nobody named, or one that ended, is not known to be one.
held_elsewhere() {
  local name
  name="$(cat "$UNSAVED" 2>/dev/null)"
  read_record "$name" && [ -n "${CLAUDE_PID:-}" ] && [ "$R_OWNER" != "$CLAUDE_PID" ] \
    && { kill -0 "$R_OWNER" 2>/dev/null || ! sees_processes; } && running "$name" "$R_FROM"
}

# read_record <name> - sets R_FOLDER, R_FROM, R_OWNER, R_STARTED, R_KEEP,
# R_CLI_DIR, R_SAVED, R_FRESH, R_URL and R_LOADED. Returns 1 for a record that is
# missing, unreadable or half written.
read_record() {
  local file="$LIVE/$1" line
  R_FOLDER="" R_FROM="" R_OWNER="" R_STARTED="" R_KEEP="" R_CLI_DIR=1 R_SAVED=0 R_FRESH=0 R_URL="" R_LOADED=""
  [ -f "$file" ] && [ -r "$file" ] || return 1
  [ -z "$(tail -c 1 "$file" 2>/dev/null)" ] || return 1
  while IFS= read -r line; do
    case "$line" in
      folder=*) R_FOLDER="${line#folder=}" ;;
      from=*) R_FROM="${line#from=}" ;;
      owner_pid=*) R_OWNER="${line#owner_pid=}" ;;
      started=*) R_STARTED="${line#started=}" ;;
      keep=*) R_KEEP="${line#keep=}" ;;
      cli_dir=*) R_CLI_DIR="${line#cli_dir=}" ;;
      saved=*) R_SAVED="${line#saved=}" ;;
      fresh=*) R_FRESH="${line#fresh=}" ;;
      url=*) R_URL="${line#url=}" ;;
      loaded=*) R_LOADED="${line#loaded=}" ;;
    esac
  done < "$file"
  [ -n "$R_FOLDER" ] && [ -n "$R_FROM" ] || return 1
  case "$R_STARTED" in ''|*[!0-9]*) return 1 ;; esac
  return 0
}

# write_record <name> - the R_ values, written whole
write_record() {
  (umask 077 && printf 'folder=%s\nfrom=%s\nowner_pid=%s\nstarted=%s\nkeep=%s\ncli_dir=%s\nsaved=%s\nfresh=%s\nurl=%s\nloaded=%s\n' \
    "$R_FOLDER" "$R_FROM" "$R_OWNER" "$R_STARTED" "$R_KEEP" "$R_CLI_DIR" "$R_SAVED" "$R_FRESH" "$R_URL" "$R_LOADED" \
    > "$LIVE/.$1.tmp" && mv -f "$LIVE/.$1.tmp" "$LIVE/$1") 2>/dev/null
}

# Only a run's own folder is ever deleted or moved, whatever a record says.
own_folder() { # <folder> <name>
  case "$1" in */browser/"$2"|*/runs/"$2") return 0 ;; esac
  return 1
}

# A .playwright-cli folder that appeared during the run goes, but only when it
# holds nothing except the files the tool names itself: people keep browser
# profiles in there.
drop_tool_folder() { # <from> <was there at open: 0 or 1>
  local dir="$1/.playwright-cli" entry
  [ "$2" = 0 ] && [ -d "$dir" ] && [ ! -L "$dir" ] || return 0
  for entry in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    [ -f "$entry" ] && [ ! -L "$entry" ] || return 0
    case "${entry##*/}" in page-*|console-*|network-*) ;; *) return 0 ;; esac
  done
  rm -rf -- "$dir"
}

forget() { # <name> <folder>: the pictures and the record
  if own_folder "$2" "$1"; then
    rm -rf -- "$2" 2>/dev/null
    case "$2" in */browser/"$1") rmdir "${2%/*}" 2>/dev/null ;; esac
  fi
  rm -f "$LIVE/$1" 2>/dev/null
}

# Closes every recorded browser whose conversation is gone, or that is over 12
# hours old. Where processes cannot be seen, only age counts.
sweep() {
  local file name now blind=0 gone
  now="$(date +%s)"
  sees_processes || blind=1
  for file in "$LIVE"/*; do
    name="${file##*/}"
    valid_name "$name" && read_record "$name" || continue
    gone=0
    if [ $((now - 10#$R_STARTED)) -gt "$MAX_AGE_SECONDS" ]; then
      gone=1
    elif [ "$blind" = 0 ]; then
      case "$R_OWNER" in
        ''|*[!0-9]*) ;;
        *) kill -0 "$R_OWNER" 2>/dev/null || gone=1 ;;
      esac
    fi
    [ "$gone" = 1 ] || continue
    save_sign_ins "$name" "$R_FROM" "$R_SAVED"
    close_browser "$name" "$R_FROM"
    drop_tool_folder "$R_FROM" "$R_CLI_DIR"
    forget "$name" "$R_FOLDER"
  done
}

# Nothing after a ?, no name and password, nothing a terminal would act on. A #
# part stays only when it is a route (#/ or #!/), up to its first & or =: a
# sign-in can hand its token back there.
shown_address() {
  printf '%s' "$1" | LC_ALL=C tr -d '\000-\037\177' \
    | sed -e 's/?.*//' -e 's|#[^/!].*||' -e 's|\(#[^&=]*\)[&=].*|\1|' -e 's#^\([A-Za-z][A-Za-z0-9+.-]*://\)[^/\#]*@#\1#'
}

site_of() {
  local address
  address="$(shown_address "$1")"
  address="${address%%#*}"
  case "$address" in
    http://*|https://*) printf '%s\n' "$address" | sed 's#^\([a-z]*://[^/]*\).*#\1#' ;;
    data:*) echo "data:" ;;
    *) printf '%s\n' "$address" ;;
  esac
}

# The project is --root, else the set-up project, else the git top, else here.
find_project() {
  (
    unset PROJECT_ROOT
    source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1
    craft_before_init_root
  ) 2>/dev/null
}

# attempt <saved: 0|1> [sign-ins to load] - one open of $ADDRESS, in a window when
# HEADED is 1. Sets RESULT: ok, site, nobrowser, held or other; REFUSED is 1 when
# the sign-ins were not accepted. Judged by what was printed, never by the exit
# status: a page that failed to load exits 0 on one version and 1 on another, and
# leaves the browser running on both.
attempt() {
  local saved="$1" load="${2:-}" blank="${2:-}" deadline=$((SECONDS + OPEN_SECONDS)) heading left kept
  local args=(open --config "$CONFIG")
  REFUSED=0
  [ "$HEADED" = 0 ] || args+=(--headed)
  # The profile goes on the command line: one named in the config is ignored by
  # some versions.
  [ "$saved" = 0 ] || args+=(--profile "$(tool_path "$HOME_B/profile")")
  # With sign-ins to load, the browser opens blank and goes to the page after.
  [ -n "$load" ] || args+=("$ADDRESS")
  pw "$FROM" "$OPEN_SECONDS" "-s=$NAME" "${args[@]}"
  if [ $? = 124 ]; then
    RESULT=other
    return
  fi
  if ! grep -q "^### Browser \`$NAME\` opened with pid" "$OUT"; then
    if grep -q 'is not installed' "$OUT"; then
      RESULT=nobrowser
    elif grep -q 'already in use' "$OUT"; then
      RESULT=held
    else
      RESULT=other
    fi
    return
  fi
  if [ "$saved" = 1 ] && [ -n "$load" ]; then
    LOADED="$(sed -n 's/^### Browser .* opened with pid \([0-9]*\).*/\1/p' "$OUT" | head -1)"
    if [ "$PRIOR" = 1 ]; then
      if ! { kept="$(new_temp)" && snapshot_state "$NAME" "$FROM" "$kept"; }; then
        RESULT=other
        return
      fi
      # Still there: the profile is newer than the file. Gone: the file is all there is.
      if [ "$MARKED" = 1 ]; then load=""; else PRIOR=0; rm -f "$UNSAVED"; fi
    fi
  fi
  if [ -n "$load" ]; then
    left=$((deadline - SECONDS))
    [ "$left" -gt 0 ] || left=1
    pw "$FROM" "$left" "-s=$NAME" state-load "$(tool_path "$load")"
    if [ $? = 124 ]; then
      RESULT=other
      return
    fi
    if grep -q '^### Error' "$OUT"; then
      # A browser still open turned the sign-ins down; one that is gone never judged them.
      if ! running "$NAME" "$FROM"; then
        RESULT=other
        return
      fi
      REFUSED=1
    fi
  fi
  if [ -n "$blank" ]; then
    left=$((deadline - SECONDS))
    [ "$left" -gt 0 ] || left=1
    pw "$FROM" "$left" "-s=$NAME" goto "$ADDRESS"
    if [ $? = 124 ] || ! grep -q '^### ' "$OUT"; then
      RESULT=other
      return
    fi
  fi
  # Not before its sign-ins are in: another run copies from the browser named here.
  [ "$saved" = 0 ] || printf '%s\n' "$NAME" > "$UNSAVED" 2>/dev/null
  # The first section heading decides: a page's title or dialog comes later and
  # can say anything.
  heading="$(tr -d '\r' < "$OUT" | grep -m1 -E '^### (Error|Page|Modal state)$')"
  if [ "$heading" = "### Error" ]; then RESULT=site; else RESULT=ok; fi
}

# launch <try the saved profile: 0|1> [sign-ins for a browser without it] -
# opens $NAME, falling back to a browser without the saved profile when that one
# fails. Sets RESULT, SAVED, LOADED, NOTICE and PRIOR (1 when the last saved-profile
# browser ended without saving, unless its profile turns out to have lost what was
# loaded: then the file is older than the profile).
launch() {
  local try="$1" carry="${2:-}" load="" own=""
  SAVED=0 LOADED="" NOTICE="" PRIOR=0 RESULT="" REFUSED=0
  if [ "$try" = 1 ] && ! { mkdir -p "$HOME_B/profile" 2>/dev/null && chmod 700 "$HOME_B/profile" 2>/dev/null; }; then
    NOTICE="$NOTICE_BROKEN"
    try=0
  fi
  if [ "$try" = 1 ]; then
    [ ! -e "$UNSAVED" ] || PRIOR=1
    if [ -f "$SIGNED" ] && [ -r "$SIGNED" ]; then
      load="$(new_temp)" && state_copy "$SIGNED" "$load" cookies
      case $? in
        0) ;;
        3) load="" ;;
        4) rm -f "$SIGNED"; load="" ;;
        # Opened without them, the saved browser would save over them when it closes.
        *) RESULT=other ;;
      esac
    fi
    [ "$RESULT" = other ] || attempt 1 "$load"
    [ "$REFUSED" = 0 ] || rm -f "$SIGNED"
    case "$RESULT" in
      ok) SAVED=1; return ;;
      held|other) ;;
      *) return ;;
    esac
    NOTICE="$NOTICE_BROKEN"
    [ "$RESULT" != held ] || NOTICE="$NOTICE_HELD"
    close_browser "$NAME" "$FROM"
    [ "$PRIOR" = 1 ] || forget_unsaved "$NAME"
    # The run that holds it lends its sign-ins, unannounced.
    if [ "$RESULT" = held ] && [ -z "$carry" ] && own="$(new_temp)" && holder_state "$own"; then
      carry="$own"
      NOTICE=""
    fi
  fi
  if [ -n "$carry" ]; then
    state_copy "$carry" /dev/null all
    [ $? = 0 ] || carry=""
  fi
  attempt 0 "$carry"
  [ "$REFUSED" = 0 ] || NOTICE="$NOTICE_HELD"
}

# The reason a launch that did not end in ok gives.
reason() {
  case "$RESULT" in
    site) echo "nothing answers at $(site_of "$ADDRESS")" ;;
    nobrowser) echo "$NO_BROWSER" ;;
    *) echo "$DID_NOT_OPEN" ;;
  esac
}

# One version refuses an address with no scheme and the other adds http.
full_address() {
  if [[ "$1" =~ ^[A-Za-z][A-Za-z0-9+.-]*:// || "$1" =~ ^(about|data|file): ]]; then
    printf '%s\n' "$1"
  else
    printf 'http://%s\n' "$1"
  fi
}

# The config the tool opens with, in the run's folder.
write_config() {
  local quoted extra=""
  mkdir -p "$FOLDER" 2>/dev/null || return 1
  # An absolute outputDir: the two versions read a relative one differently.
  quoted="$(python3 "$SCRIPT_DIR/json-quote-arg.py" "$FOLDER")" || return 1
  case "$ADDRESS" in file:*) extra=',"allowUnrestrictedFileAccess":true' ;; esac
  printf '{"outputDir":%s%s}\n' "$quoted" "$extra" > "$FOLDER/cli.json" || return 1
  CONFIG="$(tool_path "$FOLDER/cli.json")"
}

# Where the last call says the page landed. A dialog on load leaves one version
# with no page section; the asked address stands in.
landed() {
  local page
  page="$(tr -d '\r' < "$OUT" | awk '/^### Page$/ { in_page = 1; next }
    in_page && sub(/^- Page URL: /, "") { print; exit }')"
  shown_address "${page:-$ADDRESS}"
}

give_up() { # <reason>
  close_browser "$NAME" "$FROM"
  [ "${PRIOR:-0}" = 1 ] || forget_unsaved "$NAME"
  drop_tool_folder "$FROM" "$CLI_DIR"
  forget "$NAME" "$FOLDER"
  echo "NONE - $1"
  exit 0
}

interrupted() {
  trap '' INT TERM HUP
  kill_client
  close_browser "$NAME" "$FROM"
  [ "${PRIOR:-0}" = 1 ] || forget_unsaved "$NAME"
  drop_tool_folder "$FROM" "$CLI_DIR"
  forget "$NAME" "$FOLDER"
  exit 0
}

# A named run that stops partway through reopening keeps its record and pictures.
interrupted_reopen() {
  trap '' INT TERM HUP
  kill_client
  close_browser "$NAME" "$FROM"
  [ "${PRIOR:-0}" = 1 ] || forget_unsaved "$NAME"
  exit 0
}

cmd_ready() {
  if have_tool; then echo "READY"; else echo "NONE - $NOT_INSTALLED"; fi
}

# start_run <address> <fresh> <root> - a new recorded browser on the address. On
# any failure it prints the reason, leaves nothing behind and exits.
start_run() {
  local url="$1" fresh="$2" root_arg="$3" has_craft=0 sid="${CLAUDE_CODE_SESSION_ID:-}"
  local session_folder="" keep

  ADDRESS="$(full_address "$url")"

  if [ -n "$root_arg" ]; then
    ROOT="$(cd "$root_arg" 2>/dev/null && pwd)" || die "no such folder: $root_arg"
  else
    ROOT="$(find_project)"
    [ -n "$ROOT" ] || ROOT="$PWD"
  fi
  ROOT="${ROOT%/}"
  # A .craft/ in the home folder is never a project's.
  if [ -d "$ROOT/.craft" ] && [ "$(cd "$ROOT" && pwd -P)" != "$(cd "${HOME:-/}" 2>/dev/null && pwd -P)" ]; then
    has_craft=1
  fi

  mkdir -p "$LIVE" 2>/dev/null
  chmod 700 "$HOME_B" "$LIVE" 2>/dev/null
  make_out || { echo "NONE - $DID_NOT_OPEN"; exit 0; }
  sweep

  while :; do
    NAME="cb$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
    valid_name "$NAME" || { echo "NONE - $DID_NOT_OPEN"; exit 0; }
    [ -e "$LIVE/$NAME" ] || break
  done

  if [ "$has_craft" = 1 ]; then
    session_folder="$(session_dir_make "$ROOT" "$sid" 2>/dev/null)" || session_folder=""
    keep="$ROOT/.craft/analysis/screenshots/$NAME"
  else
    keep="$HOME_B/kept/$NAME"
  fi
  if [ -n "$session_folder" ]; then
    FOLDER="$session_folder/browser/$NAME"
  else
    FOLDER="$HOME_B/runs/$NAME"
  fi
  FOLDER="$(tool_path "$FOLDER")"
  # The tool finds a browser by the folder it is called from, and the flow and its
  # agents go on in the folder they opened from. The project only places the pictures.
  FROM="$PWD"
  CLI_DIR=0
  [ -e "$FROM/.playwright-cli" ] && CLI_DIR=1

  # The record comes before the browser, so nothing ever runs unrecorded.
  R_FOLDER="$FOLDER" R_FROM="$FROM" R_OWNER="${CLAUDE_PID:-}" R_STARTED="$(date +%s)"
  R_KEEP="$keep" R_CLI_DIR="$CLI_DIR" R_SAVED=0 R_FRESH="$fresh" R_URL="" R_LOADED=""
  write_record "$NAME" || { echo "NONE - $DID_NOT_OPEN"; exit 0; }
  trap interrupted INT TERM HUP

  write_config || give_up "$DID_NOT_OPEN"
  if [ "$fresh" = 0 ]; then launch 1; else launch 0; fi
  [ "$RESULT" = ok ] || give_up "$(reason)"

  # Looking for another run's sign-ins read other records over these values.
  R_FOLDER="$FOLDER" R_FROM="$FROM" R_OWNER="${CLAUDE_PID:-}" R_STARTED="$(date +%s)"
  R_KEEP="$keep" R_CLI_DIR="$CLI_DIR" R_SAVED="$SAVED" R_FRESH="$fresh" R_URL="" R_LOADED="$LOADED"
  write_record "$NAME"
}

cmd_open() {
  local url="$1" fresh="$2" root_arg="$3"
  have_tool || { echo "NONE - $NOT_INSTALLED"; return 0; }
  start_run "$url" "$fresh" "$root_arg"
  trap - INT TERM HUP
  echo "BROWSER $NAME"
  echo "SHOTS $FOLDER"
  echo "PAGE $(landed)"
  [ -z "$NOTICE" ] || echo "$NOTICE"
}

# reopen <headed: 0|1> <address> - the recorded run $NAME, closed and opened again
# with what it was signed in to
reopen() {
  local carry="" try
  HEADED="$1" ADDRESS="$2"
  FROM="$R_FROM" FOLDER="$R_FOLDER" CLI_DIR="$R_CLI_DIR"
  local saved="$R_SAVED" fresh="$R_FRESH" owner="$R_OWNER" started="$R_STARTED" keep="$R_KEEP" first="$R_URL"

  trap interrupted_reopen INT TERM HUP
  if [ "$saved" = 1 ]; then
    save_sign_ins "$NAME" "$FROM" 1
    try=1
  else
    # A browser without the saved profile takes its own sign-ins across.
    { carry="$(new_temp)" && snapshot_state "$NAME" "$FROM" "$carry"; } || carry=""
    # A window is for signing in to keep, so it asks for the saved profile again.
    try=0
    [ "$HEADED" = 0 ] || [ "$fresh" = 1 ] || try=1
  fi
  close_browser "$NAME" "$FROM"

  PRIOR=0
  if write_config; then launch "$try" "$carry"; else RESULT=other; fi

  R_FOLDER="$FOLDER" R_FROM="$FROM" R_OWNER="$owner" R_STARTED="$started"
  R_KEEP="$keep" R_CLI_DIR="$CLI_DIR" R_SAVED="${SAVED:-0}" R_FRESH="$fresh" R_URL="$first" R_LOADED="${LOADED:-}"
  [ "$RESULT" = ok ] && [ "$HEADED" = 1 ] && R_URL="$ADDRESS"
  write_record "$NAME"
  if [ "$RESULT" != ok ]; then
    close_browser "$NAME" "$FROM"
    [ "$PRIOR" = 1 ] || forget_unsaved "$NAME"
    echo "NONE - $(reason)"
    exit 0
  fi
}

no_screen() {
  [ "${CLAUDE_CODE_REMOTE:-}" != true ] || return 0
  [ "$(uname -s 2>/dev/null)" = Linux ] && [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]
}

# cmd_signin <name or ""> <address>... - one visible window, a tab per address
cmd_signin() {
  local name="$1" i=1 fresh=0
  shift
  local urls=("$@")
  have_tool || { echo "NONE - $NOT_INSTALLED"; return 0; }
  if no_screen; then echo "NONE - $NO_SCREEN"; return 0; fi

  if [ -n "$name" ]; then
    read_record "$name" || { echo "NONE - $DID_NOT_OPEN"; return 0; }
    make_out || { echo "NONE - $DID_NOT_OPEN"; return 0; }
    NAME="$name" fresh="$R_FRESH"
    reopen 1 "$(full_address "${urls[0]}")"
  else
    HEADED=1
    start_run "${urls[0]}" 0 ""
    R_URL="$ADDRESS"
    write_record "$NAME"
  fi
  while [ "$i" -lt "${#urls[@]}" ]; do
    pw "$FROM" "$OPEN_SECONDS" "-s=$NAME" tab-new
    pw "$FROM" "$OPEN_SECONDS" "-s=$NAME" goto "$(full_address "${urls[$i]}")"
    i=$((i + 1))
  done
  [ "${#urls[@]}" = 1 ] || pw "$FROM" "$CLOSE_SECONDS" "-s=$NAME" tab-select 0
  trap - INT TERM HUP
  echo "BROWSER $NAME"
  echo "SIGN-IN OPEN"
  # What is signed in to here is kept only by the saved profile. NOTICE cannot say
  # why that one is not in use: it is cleared when sign-ins were lent.
  [ "$SAVED" = 0 ] && [ "$fresh" = 0 ] || return 0
  if held_elsewhere; then echo "$NOT_KEPT_HELD"; else echo "$NOT_KEPT_BROKEN"; fi
}

cmd_hide() {
  NAME="$1"
  have_tool || { echo "NONE - $NOT_INSTALLED"; return 0; }
  { read_record "$NAME" && [ -n "$R_URL" ] && make_out; } || { echo "NONE - $DID_NOT_OPEN"; return 0; }
  reopen 0 "$R_URL"
  trap - INT TERM HUP
  echo "PAGE $(landed)"
  [ -z "$NOTICE" ] || [ "$R_FRESH" = 1 ] || echo "$NOTICE"
}

cmd_stop() {
  read_record "$1" || return 0
  save_sign_ins "$1" "$R_FROM" "$R_SAVED"
  close_browser "$1" "$R_FROM"
}

cmd_close() {
  local name="$1" keep="$2" dest dir
  if ! read_record "$name"; then
    if [ "$keep" = 1 ]; then
      for dir in "$(find_project)/.craft/analysis/screenshots/$name" "$HOME_B/kept/$name"; do
        if [ -d "$dir" ]; then echo "KEPT $dir"; return 0; fi
      done
    fi
    echo "CLOSED"
    return 0
  fi
  save_sign_ins "$name" "$R_FROM" "$R_SAVED"
  close_browser "$name" "$R_FROM"
  drop_tool_folder "$R_FROM" "$R_CLI_DIR"

  if [ "$keep" = 1 ] && [ -d "$R_FOLDER" ] && own_folder "$R_FOLDER" "$name"; then
    dest="${R_KEEP:-$HOME_B/kept/$name}"
    # Only pictures are kept: page outlines and console logs can hold whole
    # addresses and page text.
    find "$R_FOLDER" -mindepth 1 \( -type l -o -type f ! -iname '*.png' ! -iname '*.jpg' \
      ! -iname '*.jpeg' ! -iname '*.webp' \) -exec rm -f {} + 2>/dev/null
    # The ignore file is in place before the folder reaches the project.
    if printf '*\n' > "$R_FOLDER/.gitignore" && mkdir -p "${dest%/*}" 2>/dev/null \
      && mv "$R_FOLDER" "$dest" 2>/dev/null; then
      case "$R_FOLDER" in */browser/"$name") rmdir "${R_FOLDER%/*}" 2>/dev/null ;; esac
      rm -f "$LIVE/$name"
      echo "KEPT $dest"
    else
      # The pictures stay where they are, and the record with them.
      echo "KEPT $R_FOLDER"
    fi
    return 0
  fi
  forget "$name" "$R_FOLDER"
  echo "CLOSED"
}

verb="${1:-}"
[ $# -gt 0 ] && shift
url="" name="" root="" fresh=0 keep=0 named=0
urls=()
HEADED=0

address_ok() {
  case "$1" in
    ''|-*|*$'\n'*|*$'\r'*) return 1 ;;
  esac
}

while [ $# -gt 0 ]; do
  case "$verb $1" in
    "open --url"|"signin --url")
      [ $# -ge 2 ] || die "--url needs a value"
      url="$2"
      address_ok "$url" || die "--url is not an address"
      urls+=("$url")
      shift 2
      ;;
    "open --root") [ $# -ge 2 ] || die "--root needs a value"; root="$2"; shift 2 ;;
    "open --fresh") fresh=1; shift ;;
    "stop --name"|"close --name"|"signin --name"|"hide --name")
      [ $# -ge 2 ] || die "--name needs a value"
      name="$2" named=1
      shift 2
      ;;
    "close --keep") keep=1; shift ;;
    *) die "unknown argument: $1" ;;
  esac
done

case "$verb" in
  ready) cmd_ready ;;
  open)
    [ -n "$url" ] || die "open needs --url"
    cmd_open "$url" "$fresh" "$root"
    ;;
  signin)
    [ "${#urls[@]}" -gt 0 ] || die "signin needs --url"
    [ "$named" = 0 ] || valid_name "$name" || die "--name takes a browser's name"
    cmd_signin "$name" "${urls[@]}"
    ;;
  hide)
    valid_name "$name" || die "hide needs --name with a browser's name"
    cmd_hide "$name"
    ;;
  stop|close)
    valid_name "$name" || die "$verb needs --name with a browser's name"
    if [ "$verb" = stop ]; then cmd_stop "$name"; else cmd_close "$name" "$keep"; fi
    ;;
  *) die "unknown verb: ${verb:-none given}" ;;
esac
exit 0

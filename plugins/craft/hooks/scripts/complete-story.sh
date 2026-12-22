#!/bin/bash
# complete-story.sh — Transition: Mark a story as complete
# Usage: complete-story.sh [--no-commit] <story-file> [< commit list]
#
# Updates:
# - Story: status = complete (via frontmatter)
# - This session's write gate gives the story up; no other story's state moves
#
# In a git repository the story is committed first, from the commit list on
# standard input, and only a story whose commit is made (or has nothing left to
# commit) is marked complete. The list comes in the same call, so no other
# session can change it. Every refusal changes nothing: the story stays active
# and its gate stays held, the same call with the same list is the retry, and
# the exit says why:
#   4  the files to commit changed after the last full run, or no run of this
#      story is on record: run it again, then complete again
#   5  anything else that keeps the commit from being made: no list, a
#      malformed one or one for another story, a line that is not a plain
#      project-relative path, a check that cannot be made, a path git cannot
#      stage, a repository git cannot read, a signature that cannot be made, a
#      failed commit, another session taking the story over, or HEAD moving
#      to another branch
# --no-commit completes the story with no commit and no list (the manual path
# in CONTRIBUTING). Outside a git repository there is never a commit. Neither
# reads standard input.
# Craft's runtime files and build logs are never committed, whatever the list
# says: .global-state, .pinned-project, the commit and cycle locks, anything
# under .gate/, .session/ or .intake/, a cycle's .state, the full-run record, and
# the .events logs in a cycle folder or the backlog (and the .usage logs older
# versions wrote there) are dropped from the list. Once the commit is made (or nothing was left to commit),
# the story's own event log is deleted: nothing reads it after the commit. A
# refused commit keeps it, so the retry still has the story's start snapshot.
# Exit 1 is a bad call, or the story is committed but a later step failed (a
# decision record that could not be flipped, or the story's commit lock that
# could not be removed); every later step still runs, and each failure is named.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

NO_COMMIT=0
if [ "${1:-}" = "--no-commit" ]; then
  NO_COMMIT=1
  shift
fi
STORY_FILE="$1"

# The commit list. git and the scripts run below inherit fd 0, so the list moves
# to fd 3 now and fd 0 reads nothing; it is read only when the story commits. A
# terminal is never waited on: no list. Run by hand (CONTRIBUTING's manual path)
# with standard input closed, the copy fails quietly and there is no list, so the
# script's own refusal is what prints, not "Bad file descriptor".
LIST_FD=""
if [ "$NO_COMMIT" = "0" ] && [ ! -t 0 ]; then
  if { exec 3<&0; } 2>/dev/null; then LIST_FD=3; fi
  exec </dev/null
fi

if [ -z "$STORY_FILE" ]; then
  echo "Usage: complete-story.sh [--no-commit] <story-file>"
  exit 1
fi

# A relative path is this terminal's project's story (story-root.sh, the one rule
# for that): never a story found by climbing past the project.
if [[ "$STORY_FILE" != /* ]]; then
  _where=$(bash "$SCRIPT_DIR/story-root.sh" "$STORY_FILE") || { printf '%s\n' "$_where"; exit 1; }
  STORY_FILE="${_where%%$'\n'*}"
fi

if [ ! -f "$STORY_FILE" ]; then
  echo "Error: Story file not found: $STORY_FILE"
  exit 1
fi

# Derive project root from story file path
PROJECT_ROOT=$(echo "$STORY_FILE" | sed 's|/.craft/.*||')
if [ -d "${PROJECT_ROOT}/.craft" ]; then
  PROJECT_ROOT="${PROJECT_ROOT}/"
else
  PROJECT_ROOT=""
fi

# --- The commit comes first, and nothing changes unless it is made ---
#
# The commit is a receipt of validated work, not a working-tree snapshot.
# Staging is driven entirely by the commit list (sent by the build's Commit step
# on standard input): first line is a "story: <name>" identity header, then one
# project-relative path per line. It is built in a separate index that starts
# from HEAD, so the commit holds the list's paths and nothing else: a file
# someone else staged is neither committed nor unstaged. Every refusal below
# exits before the story's status, the cycle, the global state or the gate is
# touched.

STORY_NAME=$(basename "$STORY_FILE" .md)

# Whether a project-relative path sits behind a link inside the project. Git
# addresses nothing under a linked folder ("beyond a symbolic link"), so such a
# path can never be staged from this repository: a .craft/ linked from another
# checkout keeps its files in the repository the link points to.
beyond_link() { # <project-relative path>
  local d
  d=$(dirname "$1")
  while [ "$d" != "." ] && [ "$d" != "/" ]; do
    [ -L "${PROJECT_ROOT%/}/$d" ] && return 0
    d=$(dirname "$d")
  done
  return 1
}
link_warning() { # <path>
  echo "Warning: skipping commit list entry behind a link: $1 (it belongs to the repository the link points to)" >&2
}

refuse() { # <exit> <line>...: print why, say nothing changed, exit
  local code="$1"
  shift
  printf '%s\n' "$@"
  echo "Nothing was marked complete or committed. The story is still active."
  exit "$code"
}

# The story's lock (story-lock.sh), the file .craft/.commit-lock.<story name>
# holding its holder's process id, held from the gate check below until the gate
# is closed: write-gate.sh refuses to take the story over while it is held, so the story
# cannot change hands in the middle of its commit or its state cleanup. A
# takeover holds the same lock for the moment it edits the gate files, so this
# waits a few seconds for one. A lock whose process is gone was left by a crash.
COMMIT_LOCK=""
INDEX_LOCK=""   # git's index.lock while this run holds it (sync_shared_index), so an exit releases it
# shellcheck source=story-lock.sh
source "$SCRIPT_DIR/story-lock.sh"
release_index_lock() { # drop git's index.lock if this run still holds it
  [ -z "$INDEX_LOCK" ] || rm -f "$INDEX_LOCK"
  INDEX_LOCK=""
}
release_locks() { # on exit: both locks go; a commit lock that cannot be removed is named
  local rc=$? lock_rc=0
  if [ -n "$COMMIT_LOCK" ] && ! lock_release "$COMMIT_LOCK"; then
    echo "Error: the story's commit lock could not be removed: $COMMIT_LOCK" >&2
    lock_rc=1
  fi
  release_index_lock
  # A run that would have exited 0 exits 1 instead; any other exit keeps its code.
  if [ "$rc" = 0 ] && [ "$lock_rc" != 0 ]; then exit 1; fi
}
take_commit_lock() { # holds the story's commit lock, or refuses
  local lock="${PROJECT_ROOT}.craft/.commit-lock.${STORY_NAME}" tries=0 rc
  while :; do
    rc=0; lock_try "$lock" || rc=$?
    case "$rc" in
      0) COMMIT_LOCK="$lock"; trap release_locks EXIT; return 0 ;;
      2) refuse 5 "refused: could not take the story's commit lock ($lock)" ;;
      3) ;;
      1) sleep 0.5 ;;
    esac
    tries=$((tries + 1))
    [ "$tries" -lt 10 ] || refuse 5 "refused: another session is committing or taking over this story right now; try again in a moment"
  done
}
[ -z "$PROJECT_ROOT" ] || take_commit_lock

# A story another session took over is that session's to finish. When the gate
# names the story for another session and not this one, nothing here may change
# it. "free" (no session names it, or the project has no gate) and a gate this
# script cannot read (no session id, as on the manual path) are the cases
# without a gate in play, and go on as before.
if [ -n "$PROJECT_ROOT" ]; then
  GATE_ANSWER=$("$SCRIPT_DIR/write-gate.sh" --root "${PROJECT_ROOT%/}" check story "$STORY_FILE" 2>/dev/null || true)
  [ "$GATE_ANSWER" != "other" ] \
    || refuse 5 "refused: another session holds this story's write gate (it was taken over), so it finishes the story"
fi

COMMIT_PLAN=none
if [ "$NO_COMMIT" = "1" ] || [ -z "$PROJECT_ROOT" ]; then
  :
elif ! GIT_PROBE=$(git -C "$PROJECT_ROOT" rev-parse --is-inside-work-tree 2>&1 >/dev/null); then
  # No .git here or above: a project outside git, which never commits. A .git that
  # git cannot read (a worktree whose metadata is gone, a damaged repository) is a
  # repository the story cannot be committed to.
  _dir="${PROJECT_ROOT%/}"
  while [ -n "$_dir" ] && [ ! -e "$_dir/.git" ]; do
    [ "$_dir" = "/" ] && _dir="" || _dir=$(dirname "$_dir")
  done
  [ -z "$_dir" ] || refuse 5 "refused: git cannot read this repository: $(printf '%s' "$GIT_PROBE" | tail -1)"
  echo "not a git repository, no commit made"
else
  COMMIT_LIST=""
  [ -z "$LIST_FD" ] || COMMIT_LIST=$(cat <&3)
  [ -n "$(printf '%s' "$COMMIT_LIST" | LC_ALL=C tr -d '[:space:]')" ] \
    || refuse 5 "refused: no commit list was given for this story"
  LIST_HEADER=$(printf '%s\n' "$COMMIT_LIST" | head -1)
  LIST_STORY="${LIST_HEADER#story: }"
  LIST_BODY=$(printf '%s\n' "$COMMIT_LIST" | tail -n +2)
  [ "$LIST_STORY" = "$STORY_NAME" ] \
    || refuse 5 "refused: the commit list is for story '$LIST_STORY', not '$STORY_NAME'"
  # A comma means an unsplit comma-joined file list leaked in.
  ! grep -q ',' <<< "$LIST_BODY" || refuse 5 "refused: malformed commit list (a line holds a comma)"

  # The exact paths the commit will take: the commit list's lines minus gitignored
  # ones, plus the old name of a rename staged in the shared index whose new name
  # is listed, so the commit carries the rename and not a copy.
  COMMIT_PATHS=""
  RENAMES=$(git -C "$PROJECT_ROOT" diff --cached --name-status -M 2>/dev/null \
    | awk -F'\t' '$1 ~ /^R/ {print $2 "\t" $3}')
  while IFS= read -r entry; do
    [ -z "$entry" ] && continue
    # One form per path, for the freshness check and the commit alike: "./a.txt"
    # is a.txt. Anything else that is not a plain project-relative path is refused.
    while [ "${entry#./}" != "$entry" ]; do entry="${entry#./}"; done
    case "/$entry/" in
      //*|*/../*|*/./*|*//*) refuse 5 "refused: the commit list line '$entry' is not a plain project-relative path" ;;
    esac
    # Never committed: Craft's own runtime state (files every session writes,
    # and per-session or per-story working files), the full-run record, and any
    # build log (a story's event or usage log, its own or another's). None of
    # them is this story's work, and nothing reads one from a commit.
    case "$entry" in
      .craft/.global-state|.craft/.pinned-project|.craft/.commit-lock.*|.craft/.cycle-lock|.craft/.cycle-lock.*) continue ;;
      .craft/.gate/*|.craft/.session/*|.craft/.intake/*|.craft/cycles/*/.state|.craft/backlog/.state) continue ;;
      .craft/.full-run|.craft/.full-run.*) continue ;;
      .craft/cycles/*/.events/*|.craft/backlog/.events/*|.craft/cycles/*/.usage/*|.craft/backlog/.usage/*) continue ;;
    esac
    # TEMPORARY - REMOVE ON 2027-03-14 (delete these lines; the test "A leftover
    # commit-manifest or chunk-not-done file named in the list is not committed"
    # in tests/test-complete-story.sh goes with them).
    # Craft 3.0.0 and earlier wrote these two list files. /reload-plugins moves a
    # running session to this version with no session start, so a leftover can
    # still sit in .craft/ and reach the commit list through the changed-files call.
    case "$entry" in .craft/.commit-manifest|.craft/.chunk-not-done.txt) continue ;; esac
    # END TEMPORARY legacy list files skip
    # TEMPORARY - REMOVE ON 2027-03-18 (delete these lines with session-start.sh's
    # "TEMPORARY legacy hand-off note cleanup" block; the test "A hand-off note an
    # older Craft left, named in the list, is not committed" in
    # tests/test-complete-story.sh goes with them).
    # Craft 3.1.0 and earlier wrote .craft/.continuation. /reload-plugins moves a
    # running session to this version with no session start, so a leftover can
    # still sit in .craft/ and be named in the list.
    case "$entry" in .craft/.continuation) continue ;; esac
    # END TEMPORARY legacy hand-off note skip
    # Craft's own files behind a link are committed where the link points. A
    # product file behind one is not skipped: staging it fails and refuses, so the
    # user's work is never left out unnoticed.
    case "$entry" in .craft/*) if beyond_link "$entry"; then link_warning "$entry"; continue; fi ;; esac
    if git -C "$PROJECT_ROOT" check-ignore -q -- "$entry" 2>/dev/null; then
      echo "Warning: skipping gitignored commit list entry: $entry" >&2
      continue
    fi
    COMMIT_PATHS="${COMMIT_PATHS}${entry}"$'\n'
    while IFS=$'\t' read -r old new; do
      [ -n "$new" ] && [ "$new" = "$entry" ] && COMMIT_PATHS="${COMMIT_PATHS}${old}"$'\n'
    done <<< "$RENAMES"
  done <<< "$LIST_BODY"
  # The story's own file is always this story's: this script marks it complete
  # just before the commit, so it goes in whatever the list says. A path the list
  # already holds is staged once.
  STORY_REL="${STORY_FILE#"${PROJECT_ROOT%/}"/}"
  if beyond_link "$STORY_REL"; then
    link_warning "$STORY_REL"
  elif ! git -C "$PROJECT_ROOT" check-ignore -q -- "$STORY_REL" 2>/dev/null; then
    COMMIT_PATHS="${COMMIT_PATHS}${STORY_REL}"$'\n'
  fi

  # The full run must cover every one of those paths: check-packet.sh fresh
  # compares the record the last full run left with them now.
  FRESH_LIST=$(mktemp)
  printf 'story: %s\n%s' "$STORY_NAME" "$COMMIT_PATHS" > "$FRESH_LIST"
  FRESH_RC=0
  FRESH_OUT=$(bash "$SCRIPT_DIR/check-packet.sh" fresh "$STORY_FILE" "${PROJECT_ROOT%/}" "$FRESH_LIST" 2>&1) || FRESH_RC=$?
  # Temporary files: one that cannot be deleted never interrupts a refusal or a rollback.
  [ "$FRESH_RC" = 0 ] || rm -f "$FRESH_LIST" 2>/dev/null || true
  case "$FRESH_RC" in
    0) ;;
    4) refuse 4 "$FRESH_OUT" ;;
    5) refuse 5 "$FRESH_OUT" ;;
    *) refuse 5 "cannot verify: the full-run check did not finish: $FRESH_OUT" ;;
  esac
  COMMIT_PLAN=commit
fi

COMMIT_ERROR=""
COMMIT_EXIT=5
COMMIT_MADE=""
ZERO_OID=0000000000000000000000000000000000000000

commit_attempt() { # <scratch-dir>: one try at the story's commit on top of HEAD as it is now
  # Returns 0 when committed (or nothing to commit), 2 when the branch moved
  # before the commit could be published, 1 on any other failure (COMMIT_ERROR).
  local index="$1/index" base base_tree tree commit entry seen=$'\n'
  local lit="GIT_LITERAL_PATHSPECS=1"   # paths are file names, never patterns
  rm -f "$index"
  base=$(git rev-parse -q --verify "$COMMIT_REF" 2>/dev/null || true)
  if [ -n "$base" ]; then
    GIT_INDEX_FILE="$index" git read-tree "$base" 2>/dev/null
  else
    GIT_INDEX_FILE="$index" git read-tree --empty 2>/dev/null
  fi || { COMMIT_ERROR="refused: could not read HEAD into a fresh index"; return 1; }

  # Each path takes its working-tree state: new, changed, deleted or renamed.
  # A path git has no record of anywhere is a bad commit list line.
  while IFS= read -r entry; do
    [ -z "$entry" ] && continue
    case "$seen" in *$'\n'"$entry"$'\n'*) continue ;; esac
    seen="$seen$entry"$'\n'
    # Gone from the folder and from the fresh index, but in the base commit: its
    # deletion is already in the index.
    if [ -n "$base" ] && [ ! -e "$entry" ] && [ ! -L "$entry" ] \
       && [ -z "$(env "$lit" GIT_INDEX_FILE="$index" git ls-files -- "$entry" 2>/dev/null)" ] \
       && git cat-file -e "$base:./$entry" 2>/dev/null; then
      continue
    fi
    if ! env "$lit" GIT_INDEX_FILE="$index" git add -A -- "$entry" >/dev/null 2>&1; then
      COMMIT_ERROR="refused: failed to stage commit list entry '$entry'"
      return 1
    fi
  done <<< "$COMMIT_PATHS"

  tree=$(GIT_INDEX_FILE="$index" git write-tree 2>/dev/null) \
    || { COMMIT_ERROR="refused: could not write the story's tree"; return 1; }
  if [ -n "$base" ]; then
    base_tree=$(git rev-parse "$base^{tree}")
    if [ "$tree" = "$base_tree" ]; then
      COMMIT_MADE="nothing to commit"
      return 0
    fi
  fi

  # The commit holds exactly what the full run checked: the index about to be
  # published is compared with the run's record, so a file saved after the
  # freshness check above is caught here, on every try.
  local fresh_rc=0 fresh_out
  fresh_out=$(bash "$SCRIPT_DIR/check-packet.sh" fresh "$STORY_FILE" "${PROJECT_ROOT%/}" "$FRESH_LIST" "$index" 2>&1) || fresh_rc=$?
  if [ "$fresh_rc" != 0 ]; then
    [ "$fresh_rc" = 4 ] && COMMIT_EXIT=4
    COMMIT_ERROR="$fresh_out"
    return 1
  fi

  # Signed like any commit in this repository: commit-tree does not read
  # commit.gpgSign itself. A signature that cannot be made is a failed commit.
  local out sign=()
  [ "$(git config --type=bool --get commit.gpgSign 2>/dev/null)" != "true" ] || sign=(-S)
  if [ -n "$base" ]; then
    out=$(git commit-tree ${sign[@]+"${sign[@]}"} "$tree" -p "$base" -m "$COMMIT_MESSAGE" 2>&1) || commit=""
  else
    out=$(git commit-tree ${sign[@]+"${sign[@]}"} "$tree" -m "$COMMIT_MESSAGE" 2>&1) || commit=""
  fi
  commit=$(printf '%s' "$out" | tail -1)
  if ! git cat-file -e "$commit^{commit}" 2>/dev/null; then
    COMMIT_ERROR="refused: git commit failed: $(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
    return 1
  fi

  # Right before publishing: the story is still this session's, and HEAD is still
  # on the branch the commit was built for.
  local gate_now
  gate_now=$("$SCRIPT_DIR/write-gate.sh" --root "${PROJECT_ROOT%/}" check story "$STORY_FILE" 2>/dev/null || true)
  if [ "$gate_now" = "other" ]; then
    COMMIT_ERROR="refused: another session took this story over while it was being committed"
    return 1
  fi
  if [ "$(git symbolic-ref -q HEAD 2>/dev/null || echo HEAD)" != "$COMMIT_REF" ]; then
    COMMIT_ERROR="refused: HEAD moved to another branch while the story was being committed"
    return 1
  fi
  # Publish only if the branch still points where the index was built from: a
  # commit another session made in the meantime is never overwritten.
  if ! git update-ref -m "commit: $COMMIT_MESSAGE_TITLE" "$COMMIT_REF" "$commit" "${base:-$ZERO_OID}" 2>/dev/null; then
    return 2
  fi
  COMMIT_OID="$commit"
  COMMIT_MADE=$(git rev-parse --short "$commit")
  return 0
}

seed_index() { # <index> <copy>: start from the current index, or from no file
  # A repo where nothing was ever staged has no index. Git reads a missing
  # index as empty and rejects a zero-byte one.
  if [ -f "$1" ]; then cp "$1" "$2"; else rm -f "$2"; fi
}

sync_shared_index() { # the shared index takes the story's commit for its paths
  # Done the way git itself writes the index: under git's own index.lock, so no
  # one can stage in the middle of it. HEAD is checked while the lock is held:
  # when it moved to another branch after the commit, what is staged there is
  # someone's work on that branch, and the index is left as they have it.
  local real lock new line reset_paths=()
  real=$(git rev-parse --git-path index 2>/dev/null) || return 1
  case "$real" in /*) ;; *) real="$PWD/$real" ;; esac
  lock="$real.lock"
  if ! ( set -C; : > "$lock" ) 2>/dev/null; then
    echo "Warning: committed as $COMMIT_MADE, but git's index is in use, so the shared index was left as you have it" >&2
    return 1
  fi
  INDEX_LOCK="$lock"
  if [ "$(git symbolic-ref -q HEAD 2>/dev/null || echo HEAD)" != "$COMMIT_REF" ]; then
    release_index_lock
    echo "Warning: committed as $COMMIT_MADE on ${COMMIT_REF#refs/heads/}; HEAD moved, so the shared index was left as you have it" >&2
    return 1
  fi
  while IFS= read -r line; do [ -n "$line" ] && reset_paths+=("$line"); done <<< "$COMMIT_PATHS"
  new=$(mktemp "$real.craft.XXXXXX" 2>/dev/null) || { release_index_lock; return 1; }
  if seed_index "$real" "$new" \
     && env GIT_LITERAL_PATHSPECS=1 GIT_INDEX_FILE="$new" git reset -q "$COMMIT_OID" -- "${reset_paths[@]}" 2>/dev/null \
     && cat "$new" > "$lock" && mv -f "$lock" "$real"; then
    INDEX_LOCK=""   # the lock has become the index
    rm -f "$new"
    return 0
  fi
  rm -f "$new"
  release_index_lock
  echo "Warning: committed, but the shared index could not be updated for the story's paths" >&2
  return 1
}

commit_story() { # makes the story's commit from its own index; sets COMMIT_ERROR on failure
  local scratch rc tries=0 line desc chunk_body="" title
  cd "${PROJECT_ROOT}"
  title=$(grep "^title:" "$STORY_FILE" 2>/dev/null | sed 's/title: *//' | tr -d '"' | tr -d '\r')
  while IFS= read -r line; do
    desc=$(echo "$line" | sed 's/### Chunk [0-9]*: //')
    chunk_body="${chunk_body}
- ${desc}"
  done < <(grep "^### Chunk [0-9]" "$STORY_FILE" 2>/dev/null)
  COMMIT_MESSAGE_TITLE="feat: ${title:-$STORY_NAME}"
  COMMIT_MESSAGE="$COMMIT_MESSAGE_TITLE"
  [ -z "$chunk_body" ] || COMMIT_MESSAGE="${COMMIT_MESSAGE}
${chunk_body}"

  # The branch the commit is for, fixed before anything is staged.
  COMMIT_REF=$(git symbolic-ref -q HEAD 2>/dev/null || echo HEAD)
  scratch=$(mktemp -d) || { COMMIT_ERROR="refused: could not create a scratch folder"; return 1; }
  # Another session committing meanwhile moves the branch: build again on top of
  # its commit, once. A branch that keeps moving is refused, with nothing changed.
  while :; do
    rc=0
    commit_attempt "$scratch" || rc=$?
    [ "$rc" = 2 ] || break
    tries=$((tries + 1))
    if [ "$tries" -ge 2 ]; then
      COMMIT_ERROR="refused: the branch moved while the story was being committed, twice; nothing was committed"
      rc=1
      break
    fi
  done
  rm -rf "$scratch"
  [ "$rc" = 0 ] || return 1

  # The shared index now matches the new commit for the story's paths; whatever
  # else was staged there stays staged.
  if [ "$COMMIT_MADE" != "nothing to commit" ] && [ -n "$COMMIT_PATHS" ]; then
    sync_shared_index || true
  fi
  return 0
}

# The story is marked complete just before its commit, so a tracked story file
# is committed as complete. If the commit is not made, the file is put back.
STORY_BACKUP=$(mktemp)
cp "$STORY_FILE" "$STORY_BACKUP"
"$SCRIPT_DIR/update-story-status.sh" "$STORY_FILE" complete
STORY_COMMITTED=0
if [ "$COMMIT_PLAN" = "commit" ]; then
  if commit_story; then
    STORY_COMMITTED=1
    rm -f "$FRESH_LIST" 2>/dev/null || true
  else
    rm -f "$FRESH_LIST" 2>/dev/null || true
    # Put the story file back before anything else; a copy that fails is said out
    # loud, because the story would read as complete while it is not.
    if ! cp "$STORY_BACKUP" "$STORY_FILE" 2>/dev/null; then
      printf '%s\n' "${COMMIT_ERROR:-refused: the commit was not made}"
      echo "Nothing was committed, but the story file could not be put back: it reads 'status: complete' while the story is still active. Its earlier copy is $STORY_BACKUP"
      exit "$COMMIT_EXIT"
    fi
    rm -f "$STORY_BACKUP" 2>/dev/null || true
    refuse "$COMMIT_EXIT" "${COMMIT_ERROR:-refused: the commit was not made}"
  fi
fi
rm -f "$STORY_BACKUP" 2>/dev/null || true

# From here on the story is committed. A step that fails after that point warns
# and the rest still run, so one unwritable file never strands the others.

# The story's own build folder, from its path (story-cycle.sh): its cycle's, or
# the backlog's for a backlog story, which is built where it is.
# shellcheck source=story-cycle.sh
source "$SCRIPT_DIR/story-cycle.sh"
build_dir=$(story_build_dir "$STORY_FILE")

# Aggregate knowledge-gap failures for reflect pipeline, from the story's own folder
[ -z "$build_dir" ] || python3 "$SCRIPT_DIR/aggregate-failures.py" "$build_dir" 2>/dev/null || true

# --- The flip: mark every decision record this story carries as crafted ---
#
# A missing/empty `decisions:` field is a byte-identical no-op: no transition
# call, no warning, no buffered line. A failing slug never exits the loop -
# it warns and moves on, so one bad slug can never strand the state
# transitions (cycle/global/event) that still have to run below. The flip
# never stages anything; it only writes into .craft/decisions.

DECISIONS_FLIP_FAILED=0
DECISIONS_FAIL_COUNT=0
CRAFTED_LINES=""

DECISIONS_NAME=$(grep "^name:" "$STORY_FILE" 2>/dev/null | head -1 | sed 's/^name: *//' | tr -d '"' | tr -d '\r')
if [ -z "$DECISIONS_NAME" ]; then
  DECISIONS_NAME=$(basename "$STORY_FILE" .md | sed -E 's/^[0-9]+[a-z]?-//')
fi

DECISIONS_RAW=$(grep "^decisions:" "$STORY_FILE" 2>/dev/null | head -1 | sed 's/^decisions: *//' | tr -d '\r')
DECISIONS_RAW="${DECISIONS_RAW#\[}"
DECISIONS_RAW="${DECISIONS_RAW%\]}"

if [ -n "$DECISIONS_RAW" ]; then
  IFS=',' read -ra DECISIONS_SLUGS <<< "$DECISIONS_RAW"
  for decisions_slug in "${DECISIONS_SLUGS[@]}"; do
    decisions_slug="$(echo "$decisions_slug" | sed 's/^ *//; s/ *$//')"
    [ -z "$decisions_slug" ] && continue

    if ! DECISIONS_TRANSITION_OUT=$(CRAFT_PROJECT_ROOT="${PROJECT_ROOT%/}" "$SCRIPT_DIR/decisions-transition.sh" "$decisions_slug" craft --story="$DECISIONS_NAME" 2>&1); then
      decisions_reason=$(echo "$DECISIONS_TRANSITION_OUT" | tail -1 | sed 's/^Error: *//')
      echo "Warning: decision record '$decisions_slug' could not be flipped to crafted - $decisions_reason - continuing" >&2
      DECISIONS_FLIP_FAILED=1
      DECISIONS_FAIL_COUNT=$((DECISIONS_FAIL_COUNT + 1))
      continue
    fi

    decisions_title=$(echo "$DECISIONS_TRANSITION_OUT" | sed -n 's/^TITLE=//p')
    decisions_changed=$(echo "$DECISIONS_TRANSITION_OUT" | sed -n 's/^CHANGED=//p')
    if [ "$decisions_changed" = "1" ]; then
      CRAFTED_LINES="${CRAFTED_LINES}Crafted: ${decisions_title}"$'\n'
    fi
  done
fi

# Give up only this session's hold on the story; a holder it replaced gets the
# gate back. A close never fails a story end.
"$SCRIPT_DIR/write-gate.sh" --root "${PROJECT_ROOT:-.}" close story "$STORY_FILE" >/dev/null || true

# The story is committed: its own event log has no reader now (start-story,
# story-snapshot, a resume and the readiness script read it only during the
# build), so it goes. Only this story's file, by its name; one git tracks is left
# alone, because deleting it would leave a change in the next story's commit. So is
# one behind a link: this repository cannot tell whether the one the link points to
# tracks it.
if [ "$STORY_COMMITTED" = 1 ] && [ -n "$build_dir" ] && ! beyond_link "${STORY_REL:-}"; then
  STORY_LOG="$build_dir/.events/$STORY_NAME.jsonl"
  case "$STORY_LOG" in
    */.events/"$STORY_NAME".jsonl)
      if [ -f "$STORY_LOG" ] && ! git -C "$PROJECT_ROOT" ls-files --error-unmatch -- "$STORY_LOG" >/dev/null 2>&1; then
        rm -f -- "$STORY_LOG" || echo "Warning: committed, but the story's event log could not be removed: $STORY_LOG" >&2
      fi
      ;;
  esac
fi

# TEMPORARY - REMOVE ON 2027-03-14 (delete these lines, the "TEMPORARY legacy
# checkpoint files" block in complete-cycle.sh, and the checkpoint lines of the
# test "Finishing one of two active stories" in tests/test-complete-story.sh).
# Craft 3.1.0 and earlier wrote a YAML checkpoint per chunk under
# .craft/checkpoints/. A story mid-build at the upgrade still has its own; they go
# when it completes, so they never reach a later story's commit list.
rm -f "${PROJECT_ROOT}.craft/checkpoints/${STORY_NAME}-chunk-"*.yaml 2>/dev/null || true
# END TEMPORARY legacy checkpoint files
rm -f "${PROJECT_ROOT}.craft/.full-run.${STORY_NAME}" 2>/dev/null || echo "Warning: ${PROJECT_ROOT}.craft/.full-run.${STORY_NAME} could not be removed" >&2

# Refresh the dashboard graph data - before the deferred flip-failure exit,
# because the story's state did change. Silenced so callers still read this
# script's own output; guarded so a missing wrapper never fails a flow.
bash "${SCRIPT_DIR%/hooks/scripts}/scripts/dashboard/dashboard-run.sh" --root "$PROJECT_ROOT" >/dev/null 2>&1 || true

# The Crafted: lines are buffered from the flip above and print here, right
# before the deferred flip-failure exit, so they are present whenever the flip
# ran. A refused commit exits before the flip, so it prints none.
printf '%s' "$CRAFTED_LINES"

# Deferred exit: the story is committed, so what failed after the commit is
# reported last, each failure with its own message.
if [ "${DECISIONS_FLIP_FAILED:-0}" = "1" ]; then
  echo "Error: story state transitions completed, but ${DECISIONS_FAIL_COUNT} decision record(s) could not be flipped to crafted - see messages above" >&2
  exit 1
fi

# The user has never opened the graph page - surface it once, right when
# the project's story data just grew, so the next turn can mention it.
# Once the page exists this never fires again; no counter or state needed.
if [ -n "$PROJECT_ROOT" ] && [ ! -f "${PROJECT_ROOT}.craft/dashboard.html" ]; then
  echo "DASHBOARD_OFFER=1"
fi

[ -z "$COMMIT_MADE" ] || echo "commit: $COMMIT_MADE"
echo "Story completed: $STORY_FILE"

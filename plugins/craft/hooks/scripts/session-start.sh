#!/bin/bash
# SessionStart: Initialize craft context at session start
# Validates state, outputs welcome context for Claude

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/read-key.sh"

# Resolve project root (handles monorepo with multiple .craft/ dirs)
# Sourcing returns 1 when no project is set up, but the functions it defines
# are still available. Ended annotate sessions on such a folder are still swept,
# and the branch exits before anything is created or persisted, so a folder that
# never ran init is not marked as set up.
if ! source "$SCRIPT_DIR/find-workshop.sh" 2>/dev/null; then
  _before_init_root=$(craft_before_init_root 2>/dev/null) || _before_init_root=""
  if [ -n "$_before_init_root" ] && [ -d "$_before_init_root/.craft/annotations" ]; then
    "$SCRIPT_DIR/annotate-run.sh" sweep --root "$_before_init_root" 2>/dev/null || true
  fi
  exit 0
fi

# No .craft/ found anywhere - not a craft project
if [ -z "$PROJECT_ROOT" ] || [ ! -d "${PROJECT_ROOT}.craft" ]; then
  exit 0
fi

# This session's id arrives on stdin, read once here (never from a terminal),
# only once a Craft project is found, so other folders never pay for it. At a
# monorepo top the project this terminal picked is found by its id, so the
# lookup runs again with it.
SESSION_ID=""
if [ ! -t 0 ]; then
  SESSION_ID=$(python3 "$SCRIPT_DIR/read-valid-session-id.py" 2>/dev/null || true)
fi
if [ "$CRAFT_MULTI_PROJECT" = "true" ] && [ -n "$SESSION_ID" ]; then
  unset PROJECT_ROOT CRAFT_MULTI_PROJECT
  CRAFT_SESSION_ID="$SESSION_ID" source "$SCRIPT_DIR/find-workshop.sh" 2>/dev/null || true
fi

# shellcheck source=session-dir.sh
source "$SCRIPT_DIR/session-dir.sh"

# TEMPORARY - REMOVE ON 2027-03-18 (delete this whole block, and delete
# tests/test-legacy-shared-pin.sh with it; nothing else depends on either).
# Craft 3.0.0 and earlier kept one project pick for every terminal in
# .craft/.pinned-project at the git top. Each terminal now keeps its own, so
# nothing here reads that file. It was the last pick some terminal made, so it
# becomes the last-pick note that /craft:project recommends, unless a note
# exists already. The file itself stays: a terminal still running an older Craft
# in the same repository reads it in its hooks.
_legacy_top=$(git rev-parse --show-toplevel 2>/dev/null) || _legacy_top=""
if [ -n "$_legacy_top" ] && [ -f "$_legacy_top/.craft/.pinned-project" ] \
   && [ ! -e "$_legacy_top/.craft/.session/last-picked-project" ] \
   && session_dir_base "$_legacy_top" >/dev/null; then
  cp "$_legacy_top/.craft/.pinned-project" "$_legacy_top/.craft/.session/last-picked-project" 2>/dev/null || true
fi
# END TEMPORARY legacy shared pin

# TEMPORARY - REMOVE ON 2027-03-18 (delete this whole block, the "TEMPORARY legacy
# hand-off note skip" lines in complete-story.sh, and
# tests/test-legacy-hand-off-note-cleanup.sh with them; nothing else depends on them).
# Craft 3.1.0 and earlier wrote a hand-off note, .craft/.continuation, before
# handing off to an agent or a skill, and the stop hook deleted it. A session that
# was interrupted mid-hand-off when Craft was updated leaves one behind; nothing
# reads it now, so remove it.
rm -f "${PROJECT_ROOT}.craft/.continuation"
# END TEMPORARY legacy hand-off note cleanup

# TEMPORARY - REMOVE ON 2027-03-18 (delete this whole block together with the
# "TEMPORARY legacy cycle state files" block below; the build stopped carry, which
# also reads it, goes earlier).
# The cycle .state files git tracks. Both blocks below leave a tracked one exactly
# as it is: complete-story.sh never commits a .state, so any change to a tracked
# one would sit in the working tree for good. Read once, and only when a cycle
# has a .state.
_tracked_states=""
for _state in "${PROJECT_ROOT}".craft/cycles/*/.state; do
  if [ -f "$_state" ]; then
    _tracked_states=$(git -C "$PROJECT_ROOT" ls-files -z -- '.craft/cycles/*/.state' 2>/dev/null | tr '\0' '\n') || _tracked_states=""
    break
  fi
done
_state_tracked() { # <.state path>
  local _c
  _c=$(basename "$(dirname "$1")")
  case $'\n'"$_tracked_states"$'\n' in *$'\n'".craft/cycles/$_c/.state"$'\n'*) return 0 ;; esac
  return 1
}
# END TEMPORARY tracked cycle state files

# TEMPORARY - REMOVE ON 2027-03-14 (delete this whole block, the "TEMPORARY legacy
# build stopped line" block in build-stopped.sh, and
# tests/test-legacy-build-stopped-carry.sh with them; nothing else depends on them).
# Craft 3.0.0 and earlier kept a stopped build's record as a BUILD_STOPPED line in
# the cycle's .state, one per cycle. It now lives on the story as build_stopped,
# which is all the progress band reads. Carry an old record onto the story it
# names, then drop the line. A resume left an empty one, and a story deleted or
# finished with --no-commit after its stop leaves one that names no build: those
# lines just go. A record that could not be carried keeps its line for the next
# start, and the removal below keeps its file. A .state git tracks is never
# carried from or rewritten.
for _state in "${PROJECT_ROOT}".craft/cycles/*/.state; do
  [ -f "$_state" ] && grep -q '^BUILD_STOPPED=' "$_state" 2>/dev/null || continue
  if _state_tracked "$_state"; then continue; fi
  _stopped=$(sed -n 's/^BUILD_STOPPED="\{0,1\}\([^"]*\)"\{0,1\}[[:space:]]*$/\1/p' "$_state" | tail -1)
  _story="$(dirname "$_state")/stories/${_stopped}.md"
  if [ -n "$_stopped" ] && [ -f "$_story" ] \
     && [ "$(grep -m1 '^status:' "$_story" | sed 's/^status: *//' | tr -d '\r"')" != "complete" ]; then
    "$SCRIPT_DIR/build-stopped.sh" "$_story" set >/dev/null 2>&1 || continue
  fi
  # The working copy sits in .craft/.session/, which is never committed.
  _base=$(session_dir_base "$PROJECT_ROOT") || continue
  _tmp=$(mktemp "$_base/cycle-state.XXXXXX" 2>/dev/null) || continue
  _rc=0; grep -v '^BUILD_STOPPED=' "$_state" > "$_tmp" 2>/dev/null || _rc=$?
  if [ "$_rc" -le 1 ]; then mv -f "$_tmp" "$_state" 2>/dev/null || true; fi
  rm -f "$_tmp"
done
# END TEMPORARY legacy build stopped carry

# TEMPORARY - REMOVE ON 2027-03-18 (delete this whole block, and delete
# tests/test-legacy-cycle-state-files.sh with it; nothing else depends on either).
# Craft 3.0.0 kept a .state file in each cycle beside cycle.yaml. Nothing here
# reads it; cycle.yaml says the cycle's status. Remove each one, after the
# build-stopped carry above, except while it may still be needed:
#   - it still holds a BUILD_STOPPED line the carry could not move;
#   - a story in its cycle is active: a terminal still on Craft 3.0.0 may be
#     building it, and that version's complete-chunk.sh refuses without the file.
#     A later start removes it once no story there is active;
#   - git tracks it (the tracked list above).
for _state in "${PROJECT_ROOT}".craft/cycles/*/.state; do
  [ -f "$_state" ] || continue
  if _state_tracked "$_state"; then continue; fi
  if grep -q '^BUILD_STOPPED=' "$_state" 2>/dev/null; then continue; fi
  _cy=$(dirname "$_state")
  _busy=""
  for _st in "$_cy"/stories/*.md; do
    if [ -f "$_st" ] && [ "$(read_field "$_st" status)" = "active" ]; then _busy=1; break; fi
  done
  if [ -n "$_busy" ]; then continue; fi
  rm -f "$_state"
done
# END TEMPORARY legacy cycle state files

# TEMPORARY - REMOVE ON 2027-03-18 (delete this whole block, and delete
# tests/test-legacy-global-state-keys.sh with it; nothing else depends on either).
# Craft 3.0.0 kept which cycle and story were current, which cycle was being
# planned, and some timestamps, as lines in .global-state that every session
# shared. Each terminal now keeps its own, so nothing reads them, and nothing
# sets a key any more that would drop them. A file is rewritten only when it
# holds one of them.
_gs="${PROJECT_ROOT}.craft/.global-state"
if [ -f "$_gs" ] && grep -qE '^(ACTIVE_CYCLE|PLANNING_CYCLE|CURRENT_STORY|LAST_ACTIVITY|HARNESS_CHECKED|CURRENT_WORKFLOW_SESSION)=' "$_gs" 2>/dev/null \
   && _base=$(session_dir_base "$PROJECT_ROOT"); then
  # The working copy sits in .craft/.session/, which is never committed.
  _tmp=$(mktemp "$_base/global-state.XXXXXX" 2>/dev/null) && {
    _rc=0; grep -vE '^(ACTIVE_CYCLE|PLANNING_CYCLE|CURRENT_STORY|LAST_ACTIVITY|HARNESS_CHECKED|CURRENT_WORKFLOW_SESSION)=' "$_gs" > "$_tmp" 2>/dev/null || _rc=$?
    if [ "$_rc" -le 1 ]; then mv -f "$_tmp" "$_gs" 2>/dev/null || true; fi
    rm -f "$_tmp"
  }
fi
# END TEMPORARY legacy global state keys

# TEMPORARY - REMOVE ON 2027-03-14 (delete this whole block, and delete
# tests/test-legacy-list-files-cleanup.sh with it; nothing else depends on either).
# Craft 3.0.0 and earlier wrote a chunk's open-box list and a story's commit list
# as files. A build that was mid-chunk or mid-commit when Craft was updated leaves
# one behind; nothing reads either now, so remove them.
rm -f "${PROJECT_ROOT}.craft/.commit-manifest" "${PROJECT_ROOT}.craft/.chunk-not-done.txt"
# END TEMPORARY legacy list files cleanup

# Reap annotation listeners whose owning session has ended
"$SCRIPT_DIR/annotate-run.sh" sweep 2>/dev/null || true

# Each terminal's own folder, .craft/.session/<session id>/, under this project
# and the git top: remove the ones whose owner has ended (a crash leaves its
# folder behind), then record this session as the owner of its own folder again,
# so a resume or a compaction keeps it.
_session_roots="${PROJECT_ROOT%/}"
_top=$(git rev-parse --show-toplevel 2>/dev/null) || _top=""
[ -z "$_top" ] || [ "$_top" = "${PROJECT_ROOT%/}" ] || _session_roots="$_session_roots
$_top"
while IFS= read -r _r; do
  session_dir_sweep "$_r" "$SESSION_ID"
  session_dir_own "$_r" "$SESSION_ID"
done <<< "$_session_roots"

# This session's story comes from the one lookup.
source "$SCRIPT_DIR/session-story.sh"

# This session's gates can sit in other roots (monorepo sub-projects this
# terminal picked earlier), and other terminals judge each by the record beside
# it: every one is refreshed too, so after a resume they see this session's new
# process, not the one that ended.
while IFS= read -r _r; do
  session_dir_own "$_r" "$SESSION_ID"
done < <(session_gate_all_roots "$SESSION_ID")

# Persist project root for this session, only when the folder resolved it. At a
# monorepo top with no pick there is nothing to export, and a pick is not
# exported either: /craft:project can change it later, and Claude Code gives no
# way to change this terminal's environment after a start, so Claude's own calls
# read the pick each time through CLAUDE_CODE_SESSION_ID.
if [ -n "$CLAUDE_ENV_FILE" ] && [ -n "$PROJECT_ROOT" ] && [ "$CRAFT_MULTI_PROJECT" != "true" ] && [ "$CRAFT_PROJECT_PICKED" != "true" ]; then
  echo "export CRAFT_PROJECT_ROOT=\"${PROJECT_ROOT%/}\"" >> "$CLAUDE_ENV_FILE"
  [ -n "$CRAFT_PROJECT_NAME" ] && echo "export CRAFT_PROJECT_NAME=\"$CRAFT_PROJECT_NAME\"" >> "$CLAUDE_ENV_FILE"
fi

# A terminal started inside a monorepo's sub-project needs no pick: its folder
# names the project. That is recorded as this terminal's own pick at the git top,
# so its hooks find the same project from the top. No last-pick note is written.
# Only a project inside this repository is recorded: a CRAFT_PROJECT_ROOT
# inherited from another repository's terminal is never a pick here.
_project_real=$(cd "${PROJECT_ROOT%/}" 2>/dev/null && pwd -P) || _project_real=""
if [ -n "$_top" ] && [ -n "$_project_real" ] && [ "$CRAFT_MULTI_PROJECT" != "true" ] \
   && [ "$CRAFT_PROJECT_PICKED" != "true" ] && _has_sub_projects; then
  case "$_project_real/" in
    "$_top"/?*)
      if _own_dir=$(session_dir_make "$_top" "$SESSION_ID"); then
        printf '%s\n%s\n' "${PROJECT_ROOT%/}" "${CRAFT_PROJECT_NAME:-}" > "$_own_dir/pinned-project" 2>/dev/null || true
      fi
      ;;
  esac
fi

# Handle multi-project ambiguity
if [ "$CRAFT_MULTI_PROJECT" = "true" ]; then
  # List available projects for Claude to present
  projects=$("$SCRIPT_DIR/discover-projects.sh" 2>/dev/null)
  echo "Craft: Multiple projects detected. Use /craft:project to select:"
  echo "$projects" | while IFS='|' read -r name path status pm; do
    echo "  - $name ($status)"
  done
  exit 0
fi

# A set-up project (project.md) gets its global state when it has none. A
# folder whose .craft/ init never set up stays as it is: writing the state here
# would mark it set up and arm the write gate just because a session opened.
if [ ! -f "${PROJECT_ROOT}.craft/.global-state" ] && [ -f "${PROJECT_ROOT}.craft/project.md" ]; then
  printf '# Craft Global State\n' > "${PROJECT_ROOT}.craft/.global-state"
fi

# Detect package manager from project.md
PM=""
if [ -f "${PROJECT_ROOT}.craft/project.md" ]; then
  PM=$(grep "^package_manager:" "${PROJECT_ROOT}.craft/project.md" 2>/dev/null | sed 's/package_manager: *//' | tr -d '"' | tr -d "'")
fi

# Build context summary for Claude
context=""

# Project name prefix (only in monorepo mode)
project_prefix=""
if [ -n "$CRAFT_PROJECT_NAME" ]; then
  project_prefix="[$CRAFT_PROJECT_NAME] "
fi

# This session's own story, in whatever cycle it is or in the backlog (a resume
# or a compaction keeps its gate), with its own numbers and its place: its
# cycle's title, or the backlog.
own_file=""
own_entry=""
own_cycle_dir=""
if session_story "$SESSION_ID"; then
  own_file="$SS_FILE"
  own_cycle_dir="$SS_CYCLE_DIR"
  own_entry="$SS_NAME ($(ss_position 'chunk %s/%s' "$SS_DONE" "$SS_TOTAL"))"
  if [ -z "$SS_CYCLE_DIR" ]; then
    own_entry="$own_entry in the backlog"
  else
    own_entry="$own_entry in $SS_CYCLE_TITLE"
  fi
fi

# Every cycle that is not complete, from the one list (open-cycles.sh). Rows are
# read with a separator that is not whitespace: a row's touched field can be empty.
# shellcheck source=open-cycles.sh
source "$SCRIPT_DIR/open-cycles.sh"
US=$'\037'
CYCLE_ROWS=$(craft_cycle_rows "${PROJECT_ROOT}.craft" | tr '\t' "$US")
open_count=0
newest_open=""
active_dirs=()
while IFS="$US" read -r _g _t _folder _done _total _planning _status _title; do
  case "$_g" in
    open)
      open_count=$((open_count + 1))
      [ -n "$newest_open" ] || newest_open="$_title ($_done of $_total done)"
      active_dirs+=("${PROJECT_ROOT}.craft/cycles/$_folder/stories")
      ;;
    finished) active_dirs+=("${PROJECT_ROOT}.craft/cycles/$_folder/stories") ;;
  esac
done <<< "$CYCLE_ROWS"
active_dirs+=("${PROJECT_ROOT}.craft/backlog")

# Stories in progress, each with its own numbers: this session's own first, then
# every other story at status: active in a cycle whose cycle.yaml says active, or
# in the backlog.
in_work="$own_entry"
in_work_count=0
[ -z "$own_entry" ] || in_work_count=1
for _dir in "${active_dirs[@]}"; do
  # Resolved the way a gate line names it, so the own story is recognized.
  _dir=$(cd "$_dir" 2>/dev/null && pwd -P) || continue
  for story_file in "$_dir"/*.md; do
    [ -f "$story_file" ] || continue
    [ "$story_file" = "$own_file" ] && continue
    [ "$(read_field "$story_file" status)" = "active" ] || continue
    story_counts "$story_file"
    in_work="${in_work:+$in_work, }$(basename "$story_file" .md) ($(ss_position 'chunk %s/%s' "$SC_DONE" "$SC_TOTAL"))"
    in_work_count=$((in_work_count + 1))
  done
done

if [ "$open_count" -gt 0 ]; then
  context="${project_prefix}Open cycles: $open_count, newest $newest_open"
  if [ "$in_work_count" -gt 1 ]; then
    context="$context | Stories in progress: $in_work"
  elif [ "$in_work_count" -eq 1 ]; then
    context="$context | Story in progress: $in_work"
  fi
else
  # No open cycle: the waiting backlog stories (a finished one stays in the
  # backlog, not counted) and the cycle folders.
  backlog_count=$(bash "$SCRIPT_DIR/backlog-waiting.sh" count "${PROJECT_ROOT%/}" 2>/dev/null || echo 0)
  cycle_count=$(ls -1d "${PROJECT_ROOT}.craft/cycles/"*/ 2>/dev/null | wc -l | tr -d '[:space:]')

  if [ "$backlog_count" -gt 0 ] || [ "$cycle_count" -gt 0 ]; then
    context="${project_prefix}No open cycle"
    [ "$backlog_count" -gt 0 ] && context="$context | Backlog: $backlog_count stories"
    [ "$cycle_count" -gt 0 ] && context="$context | Cycles: $cycle_count"
    [ -n "$own_entry" ] && context="$context | Story in progress: $own_entry"
  else
    context="${project_prefix}Craft initialized but empty. Run /craft to get started."
  fi
fi

# Package manager info
if [ -n "$PM" ]; then
  context="$context | Package manager: $PM"
fi

# Check for pending learnings
if [ -f "${PROJECT_ROOT}.craft/.learnings.yaml" ]; then
  unprocessed=$(grep -c "status: pending" "${PROJECT_ROOT}.craft/.learnings.yaml" 2>/dev/null) || true
  unprocessed="${unprocessed:-0}"
  if [ "$unprocessed" -gt 0 ]; then
    context="$context | $unprocessed unprocessed learnings"
  fi
fi

# Check for stale docs (> 30 days)
if [ -f "${PROJECT_ROOT}.craft/project.md" ]; then
  last_updated=$(grep "^last_updated:" "${PROJECT_ROOT}.craft/project.md" 2>/dev/null | sed 's/last_updated: *//')
  if [ -n "$last_updated" ]; then
    last_epoch=$(date -j -f "%Y-%m-%d" "$last_updated" "+%s" 2>/dev/null || echo "0")
    now_epoch=$(date "+%s")
    days_old=$(( (now_epoch - last_epoch) / 86400 ))
    if [ "$days_old" -gt 30 ]; then
      context="$context | project.md is ${days_old}d old"
    fi
  fi
fi

# Check for pending requests
if [ -d "${PROJECT_ROOT}.craft/requests" ]; then
  requests_count=$(find "${PROJECT_ROOT}.craft/requests" -maxdepth 1 -name "*.md" -type f 2>/dev/null | wc -l | tr -d ' ')
  if [ "$requests_count" -gt 0 ]; then
    context="$context | $requests_count pending request(s)"
  fi
fi

# Check for active/ready workflow sessions
if [ -d "${PROJECT_ROOT}.craft/workflows" ]; then
  wf_active=0
  wf_ready=0
  wf_active_names=""
  wf_ready_names=""
  for wf_dir in "${PROJECT_ROOT}.craft/workflows"/*/; do
    [ -d "$wf_dir/sessions" ] || continue
    wf_name=$(basename "$wf_dir")
    [ "$wf_name" = ".archived" ] && continue
    for sess_dir in "$wf_dir/sessions"/*/; do
      [ -f "$sess_dir/session.md" ] || continue
      sess_status=$(awk '/^status:/{print $2; exit}' "$sess_dir/session.md" 2>/dev/null)
      sess_name=$(awk '/^name:/{gsub(/^name: */, ""); print; exit}' "$sess_dir/session.md" 2>/dev/null)
      if [ "$sess_status" = "active" ]; then
        wf_active=$((wf_active + 1))
        wf_active_names="${wf_active_names}${sess_name}, "
      elif [ "$sess_status" = "ready" ]; then
        wf_ready=$((wf_ready + 1))
        wf_ready_names="${wf_ready_names}${sess_name}, "
      fi
    done
  done
  if [ "$wf_active" -gt 0 ]; then
    context="$context | Workflow: ${wf_active} active (${wf_active_names%, })"
  fi
  if [ "$wf_ready" -gt 0 ]; then
    context="$context | Workflow: ${wf_ready} ready"
  fi
fi

# Check for open mockups (converged/parked - awaiting a destination); absent entirely at zero
if [ -d "${PROJECT_ROOT}.craft/mockups" ]; then
  mockup_count=0
  mockup_names=""
  for rec in "${PROJECT_ROOT}.craft/mockups"/*/record.md; do
    [ -f "$rec" ] || continue
    rec_status=$(awk '/^status:/{print $2; exit}' "$rec" 2>/dev/null)
    if [ "$rec_status" = "converged" ] || [ "$rec_status" = "parked" ]; then
      mockup_count=$((mockup_count + 1))
      mockup_names="${mockup_names}$(basename "$(dirname "$rec")"), "
    fi
  done
  if [ "$mockup_count" -gt 0 ]; then
    context="$context | Mockups: ${mockup_count} awaiting destination (${mockup_names%, })"
  fi
fi

# Check for open annotate records: finished runs awaiting a destination, and runs cut short
# (open with outcome error); each half is absent at zero
if [ -d "${PROJECT_ROOT}.craft/annotations" ]; then
  annotation_count=0
  annotation_names=""
  cutshort_count=0
  cutshort_names=""
  for rec in "${PROJECT_ROOT}.craft/annotations"/*/record.md; do
    [ -f "$rec" ] || continue
    rec_fields=$(awk '/^status:/{s=$2} /^outcome:/{o=$2} END{print s, o}' "$rec" 2>/dev/null)
    rec_status="${rec_fields%% *}"
    rec_outcome="${rec_fields#* }"
    if [ "$rec_status" = "open" ]; then
      if [ "$rec_outcome" = "error" ]; then
        cutshort_count=$((cutshort_count + 1))
        cutshort_names="${cutshort_names}$(basename "$(dirname "$rec")"), "
      else
        annotation_count=$((annotation_count + 1))
        annotation_names="${annotation_names}$(basename "$(dirname "$rec")"), "
      fi
    fi
  done
  annotation_segment=""
  if [ "$annotation_count" -gt 0 ]; then
    annotation_segment="${annotation_count} awaiting destination (${annotation_names%, })"
  fi
  if [ "$cutshort_count" -gt 0 ]; then
    [ -n "$annotation_segment" ] && annotation_segment="${annotation_segment}, "
    annotation_segment="${annotation_segment}${cutshort_count} cut short (${cutshort_names%, })"
  fi
  if [ -n "$annotation_segment" ]; then
    context="$context | Annotations: ${annotation_segment}"
  fi
fi

# Taste sweep: surface when loved tweaks have accrued past the effective threshold.
# Passive line only (a hook cannot run an AUQ) - the orchestrator turns it into the
# one-line offer next turn. Both calls are guarded (2>/dev/null || echo <default>) so
# a non-zero script exit never truncates the rest of the banner; the numeric compare
# sits in an if-condition, exempt from set -e.
taste_enabled=""
if [ -f "${PROJECT_ROOT}.craft/settings.yaml" ]; then
  taste_enabled=$(grep -m1 '^taste_pass_enabled:' "${PROJECT_ROOT}.craft/settings.yaml" 2>/dev/null | sed -e 's/^taste_pass_enabled:[[:space:]]*//' -e 's/[[:space:]][[:space:]]*#.*$//' | tr -d '"' | tr -d "'")
fi
if [ "$taste_enabled" != "false" ]; then
  taste_threshold=$(CRAFT_PROJECT_ROOT="${PROJECT_ROOT%/}" "$SCRIPT_DIR/taste-pass-state.sh" effective-threshold 2>/dev/null || echo 3)
  taste_count=$(CRAFT_PROJECT_ROOT="${PROJECT_ROOT%/}" "$SCRIPT_DIR/count-loved-tweaks.sh" "$taste_threshold" 2>/dev/null || echo 0)
  if [ "${taste_count:-0}" -ge "${taste_threshold:-3}" ]; then
    context="$context | Taste: >=${taste_threshold} loved tweaks ripe for a pass"
  fi
fi

# Open bugs: reuse the list script's own header so the wording never drifts. The
# script never fails by design; the guard and the shape check keep the banner intact
# even if it does. Absent at zero.
bugs_header=$(CRAFT_PROJECT_ROOT="${PROJECT_ROOT%/}" "$SCRIPT_DIR/bugs-list.sh" --summary 2>/dev/null | head -1 || true)
if printf '%s' "$bugs_header" | grep -qE '^Bugs: [1-9][0-9]* open$'; then
  context="$context | ${bugs_header}"
fi

# Report orchestration index status (one-time, SessionStart only)
ORCH_INDEX="${SCRIPT_DIR%/hooks/scripts}/reference/orchestration-index.min"
if [ -f "$ORCH_INDEX" ]; then
  IDX_SIZE=$(wc -c < "$ORCH_INDEX" | tr -d ' ')
  context="$context | Routing index: loaded (${IDX_SIZE} bytes)"
fi

# Output context as system message if we have anything
if [ -n "$context" ]; then
  echo "Craft: $context"
fi

# A cycle whose copied Go says Craft answers its own prompts: name the rule file
# so the run can find it again. Compaction drops it from context (this hook also
# fires after compaction), and a later manual session on the same cycle must not
# adopt it, hence the conditional wording. The cycle is this session's own
# story's when its gate names one (a build keeps its Go while another cycle is
# being planned), and nothing else when that story is in the backlog. With no
# story of its own, it is every cycle being planned, ready or active whose
# cycle.yaml names a tracker issue (source_issue); the check for that runs first,
# so python3 runs only for tracker cycles.
go_line() { # <cycle dir>
  local verdict stage_out stage issue_ref
  verdict=$(python3 "$SCRIPT_DIR/go-brief.py" "$1" 2>/dev/null | sed -n 's/^prompts=//p' || true)
  [ "$verdict" = "answer" ] || return 0
  stage_out=$(bash "$SCRIPT_DIR/cycle-stage.sh" "$1" 2>/dev/null || true)
  stage=$(printf '%s\n' "$stage_out" | sed -n 's/^stage=//p')
  issue_ref=$(printf '%s\n' "$stage_out" | sed -n 's/^source_issue=//p')
  if [ -n "$issue_ref" ] && [ -n "$stage" ]; then
    echo "Go on $issue_ref: its run rules say Craft answers its own prompts up to stage $stage. If this conversation was running that Go, re-read ${SCRIPT_DIR%/hooks/scripts}/commands/references/go-run.md before the next prompt."
  fi
  return 0
}
if [ -n "$own_file" ]; then
  [ -z "$own_cycle_dir" ] || go_line "$own_cycle_dir"
else
  while IFS="$US" read -r _g _t _folder _done _total _planning _status _title; do
    case "$_status" in planning|ready|active) ;; *) continue ;; esac
    _cy="${PROJECT_ROOT}.craft/cycles/$_folder"
    [ -n "$(read_field "$_cy/cycle.yaml" source_issue)" ] || continue
    go_line "$_cy"
  done <<< "$CYCLE_ROWS"
fi

# Surface the durable-notes index (the "index in" half of hybrid recall).
# The generator no-ops when there are no notes, so projects without notes see
# zero added output. Full note bodies are read on demand at recall time.
NOTES_INDEX=$("$SCRIPT_DIR/notebook-notes-index.sh" 2>/dev/null || true)
if [ -n "$NOTES_INDEX" ]; then
  echo ""
  echo "$NOTES_INDEX"
fi

exit 0

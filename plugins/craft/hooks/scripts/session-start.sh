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

# TEMPORARY - REMOVE ON 2027-03-18 (delete this whole block, the "TEMPORARY legacy
# hand-off note skip" lines in complete-story.sh, and
# tests/test-legacy-hand-off-note-cleanup.sh with them; nothing else depends on them).
# Craft 3.1.0 and earlier wrote a hand-off note, .craft/.continuation, before
# handing off to an agent or a skill, and the stop hook deleted it. A session that
# was interrupted mid-hand-off when Craft was updated leaves one behind; nothing
# reads it now, so remove it.
rm -f "${PROJECT_ROOT}.craft/.continuation"
# END TEMPORARY legacy hand-off note cleanup

# TEMPORARY - REMOVE ON 2027-03-14 (delete this whole block, the "TEMPORARY legacy
# build stopped line" block in build-stopped.sh, and
# tests/test-legacy-build-stopped-carry.sh with them; nothing else depends on them).
# Craft 3.0.0 and earlier kept a stopped build's record as a BUILD_STOPPED line in
# the cycle's .state, one per cycle. It now lives on the story as build_stopped,
# which is all the progress band reads. Carry an old record onto the story it
# names, then drop the line. A resume left an empty one, and a story deleted or
# finished with --no-commit after its stop leaves one that names no build: those
# lines just go.
for _state in "${PROJECT_ROOT}".craft/cycles/*/.state; do
  [ -f "$_state" ] && grep -q '^BUILD_STOPPED=' "$_state" 2>/dev/null || continue
  _stopped=$(sed -n 's/^BUILD_STOPPED="\{0,1\}\([^"]*\)"\{0,1\}[[:space:]]*$/\1/p' "$_state" | tail -1)
  _story="$(dirname "$_state")/stories/${_stopped}.md"
  if [ -n "$_stopped" ] && [ -f "$_story" ] \
     && [ "$(grep -m1 '^status:' "$_story" | sed 's/^status: *//' | tr -d '\r"')" != "complete" ]; then
    "$SCRIPT_DIR/build-stopped.sh" "$_story" set >/dev/null 2>&1 || true
  fi
  _rc=0; grep -v '^BUILD_STOPPED=' "$_state" > "$_state.carry" 2>/dev/null || _rc=$?
  if [ "$_rc" -le 1 ]; then mv -f "$_state.carry" "$_state" 2>/dev/null || true; fi
  rm -f "$_state.carry"
done
# END TEMPORARY legacy build stopped carry

# TEMPORARY - REMOVE ON 2027-03-17 (delete this whole block, and delete the cycle
# half of tests/test-legacy-dead-stamps-cleanup.sh with it; nothing else depends
# on either).
# Craft 3.1.0 and earlier wrote TOUCHED_FILES (every path a session edited),
# LAST_CHECKPOINT and LAST_VALIDATION into a cycle's .state. Nothing reads them,
# and a cycle that never starts again would keep them forever, so drop them at
# session start. A file is rewritten only when it holds one of them.
for _state in "${PROJECT_ROOT}".craft/cycles/*/.state; do
  [ -f "$_state" ] && grep -qE '^(TOUCHED_FILES|LAST_CHECKPOINT|LAST_VALIDATION)=' "$_state" 2>/dev/null || continue
  # Each start writes its own copy, so two sessions starting at once never share one.
  _tmp=$(mktemp "${_state}.XXXXXX" 2>/dev/null) || continue
  _rc=0; grep -vE '^(TOUCHED_FILES|LAST_CHECKPOINT|LAST_VALIDATION)=' "$_state" > "$_tmp" 2>/dev/null || _rc=$?
  if [ "$_rc" -le 1 ]; then mv -f "$_tmp" "$_state" 2>/dev/null || true; fi
  rm -f "$_tmp"
done
# END TEMPORARY legacy dead stamps cleanup

# TEMPORARY - REMOVE ON 2027-03-14 (delete this whole block, and delete
# tests/test-legacy-list-files-cleanup.sh with it; nothing else depends on either).
# Craft 3.0.0 and earlier wrote a chunk's open-box list and a story's commit list
# as files. A build that was mid-chunk or mid-commit when Craft was updated leaves
# one behind; nothing reads either now, so remove them.
rm -f "${PROJECT_ROOT}.craft/.commit-manifest" "${PROJECT_ROOT}.craft/.chunk-not-done.txt"
# END TEMPORARY legacy list files cleanup

# Reap annotation listeners whose owning session has ended
"$SCRIPT_DIR/annotate-run.sh" sweep 2>/dev/null || true

# Persist project root for this session
if [ -n "$CLAUDE_ENV_FILE" ] && [ -n "$PROJECT_ROOT" ]; then
  echo "export CRAFT_PROJECT_ROOT=\"${PROJECT_ROOT%/}\"" >> "$CLAUDE_ENV_FILE"
  [ -n "$CRAFT_PROJECT_NAME" ] && echo "export CRAFT_PROJECT_NAME=\"$CRAFT_PROJECT_NAME\"" >> "$CLAUDE_ENV_FILE"

  # Also write persistent pin file so hooks (which don't get CLAUDE_ENV_FILE) can resolve
  _repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || true
  if [ -n "$_repo_root" ] && [ -d "$_repo_root/.craft" ] && [ "$CRAFT_MULTI_PROJECT" != "true" ]; then
    printf '%s\n%s\n' "${PROJECT_ROOT%/}" "${CRAFT_PROJECT_NAME:-}" > "$_repo_root/.craft/.pinned-project"
  fi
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
  cat > "${PROJECT_ROOT}.craft/.global-state" << 'EOF'
ACTIVE_CYCLE=""
PLANNING_CYCLE=""
EOF
fi

ACTIVE_CYCLE=""
PLANNING_CYCLE=""
[ ! -f "${PROJECT_ROOT}.craft/.global-state" ] || source "${PROJECT_ROOT}.craft/.global-state"

# This session's id arrives on stdin (never read from a terminal); its story
# comes from the one lookup.
SESSION_ID=""
if [ ! -t 0 ]; then
  SESSION_ID=$(python3 "$SCRIPT_DIR/read-valid-session-id.py" 2>/dev/null || true)
fi
source "$SCRIPT_DIR/session-story.sh"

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
# or a compaction keeps its gate), with its own numbers; its cycle is named when
# it is not the active one, and a backlog story always says so.
own_file=""
own_entry=""
own_cycle_dir=""
if session_story "$SESSION_ID"; then
  own_file="$SS_FILE"
  own_cycle_dir="$SS_CYCLE_DIR"
  own_entry="$SS_NAME ($(ss_position 'chunk %s/%s' "$SS_DONE" "$SS_TOTAL"))"
  if [ -z "$SS_CYCLE_DIR" ]; then
    own_entry="$own_entry in the backlog"
  elif [ "$SS_CYCLE" != "$ACTIVE_CYCLE" ]; then
    own_entry="$own_entry in $SS_CYCLE_TITLE"
  fi
fi

# Active cycle info
if [ -n "$ACTIVE_CYCLE" ]; then
  cycle_title=""
  if [ -f "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/cycle.yaml" ]; then
    cycle_title=$(read_field "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/cycle.yaml" title)
  fi
  cycle_display="${cycle_title:-$ACTIVE_CYCLE}"
  context="${project_prefix}Active cycle: $cycle_display"

  # Stories in work, each with its own numbers: this session's own first, then
  # every other story the active cycle has at status: active.
  in_work="$own_entry"
  in_work_count=0
  [ -z "$own_entry" ] || in_work_count=1
  add_in_work() { # <name> <done> <total>
    in_work="${in_work:+$in_work, }$1 ($(ss_position 'chunk %s/%s' "$2" "$3"))"
    in_work_count=$((in_work_count + 1))
  }
  # The stories folder once, resolved the way a gate line names it.
  stories_dir=$(cd "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/stories" 2>/dev/null && pwd -P) || stories_dir=""
  for story_file in "$stories_dir"/*.md; do
    [ -n "$stories_dir" ] && [ -f "$story_file" ] || continue
    [ "$story_file" = "$own_file" ] && continue
    [ "$(read_field "$story_file" status)" = "active" ] || continue
    story_counts "$story_file"
    add_in_work "$(basename "$story_file" .md)" "$SC_DONE" "$SC_TOTAL"
  done
  if [ "$in_work_count" -gt 1 ]; then
    context="$context | Stories in progress: $in_work"
  elif [ "$in_work_count" -eq 1 ]; then
    context="$context | Story in progress: $in_work"
  else
    # Count stories in cycle by status
    story_count=$(ls -1 "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/stories/"*.md 2>/dev/null | wc -l | tr -d ' ')
    complete_count=$(grep -l "^status: complete" "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/stories/"*.md 2>/dev/null | wc -l | tr -d ' ')
    ready_count=$(grep -l "^status: ready" "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/stories/"*.md 2>/dev/null | wc -l | tr -d ' ')
    planning_count=$(grep -l "^status: planning" "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/stories/"*.md 2>/dev/null | wc -l | tr -d ' ')
    context="$context | Stories: $complete_count done, $ready_count ready, $planning_count planning ($story_count total)"
  fi
else
  # No active cycle - check backlog
  # Waiting backlog stories only: a finished one stays in the backlog, not counted.
  backlog_count=$(bash "$SCRIPT_DIR/backlog-waiting.sh" count "${PROJECT_ROOT%/}" 2>/dev/null || echo 0)
  cycle_count=$(ls -1d "${PROJECT_ROOT}.craft/cycles/"*/ 2>/dev/null | wc -l | tr -d '[:space:]')

  if [ "$backlog_count" -gt 0 ] || [ "$cycle_count" -gt 0 ]; then
    context="${project_prefix}No active cycle"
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
# being planned); otherwise the cycle being planned, then the active one.
GO_CYCLE_DIR="$own_cycle_dir"
if [ -z "$GO_CYCLE_DIR" ]; then
  GO_CYCLE="${PLANNING_CYCLE:-$ACTIVE_CYCLE}"
  [ -z "$GO_CYCLE" ] || GO_CYCLE_DIR="${PROJECT_ROOT}.craft/cycles/$GO_CYCLE"
fi
if [ -n "$GO_CYCLE_DIR" ]; then
  GO_VERDICT=$(python3 "$SCRIPT_DIR/go-brief.py" "$GO_CYCLE_DIR" 2>/dev/null | sed -n 's/^prompts=//p' || true)
  if [ "$GO_VERDICT" = "answer" ]; then
    GO_STAGE_OUT=$(bash "$SCRIPT_DIR/cycle-stage.sh" "$GO_CYCLE_DIR" 2>/dev/null || true)
    GO_STAGE=$(printf '%s\n' "$GO_STAGE_OUT" | sed -n 's/^stage=//p')
    GO_ISSUE_REF=$(printf '%s\n' "$GO_STAGE_OUT" | sed -n 's/^source_issue=//p')
    if [ -n "$GO_ISSUE_REF" ] && [ -n "$GO_STAGE" ]; then
      GO_RUN_MD="${SCRIPT_DIR%/hooks/scripts}/commands/references/go-run.md"
      echo "Go on $GO_ISSUE_REF: its run rules say Craft answers its own prompts up to stage $GO_STAGE. If this conversation was running that Go, re-read $GO_RUN_MD before the next prompt."
    fi
  fi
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

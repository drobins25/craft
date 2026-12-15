#!/bin/bash
# Inject-craft-context: Add Craft state to user prompts
# Gives Claude awareness of current story/cycle without user typing it

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/read-key.sh"
ORCH_INDEX="${SCRIPT_DIR%/hooks/scripts}/reference/orchestration-index.min"
COLD_INDEX="${SCRIPT_DIR%/hooks/scripts}/reference/cold-start-index.min"

# Uninitialized project: emit the cold-start index instead of going silent,
# so Claude knows craft exists and can route to what works before /craft:init.
# Fires on find-workshop failure, which covers BOTH "no .craft/ at all" and
# "bare .craft/ without .global-state/project.md" (a cold notebook or mockup
# capture creates that shape, and the index must keep injecting after it).
emit_cold_index() {
  if [ -f "$COLD_INDEX" ]; then
    cat "$COLD_INDEX"
  fi
}

# Resolve project root (handles monorepo with multiple .craft/ dirs).
# The if-form consumes find-workshop's non-zero return so set -e survives it.
if ! source "$SCRIPT_DIR/find-workshop.sh" 2>/dev/null; then
  emit_cold_index
  exit 0
fi

# Defensive: resolution succeeded but root is unusable — treat as uninitialized
if [ -z "$PROJECT_ROOT" ] || [ ! -d "${PROJECT_ROOT}.craft" ]; then
  emit_cold_index
  exit 0
fi

# Multi-project ambiguity — remind user to select
if [ "$CRAFT_MULTI_PROJECT" = "true" ]; then
  echo "[Craft: No project selected — use /craft:project to choose]"
  exit 0
fi

# Detect package manager from project.md
PM=""
if [ -f "${PROJECT_ROOT}.craft/project.md" ]; then
  PM=$(grep "^package_manager:" "${PROJECT_ROOT}.craft/project.md" 2>/dev/null | sed 's/package_manager: *//' | tr -d '"' | tr -d "'")
fi

# This session's id arrives on stdin, read once here (never from a terminal),
# and its story comes from the one lookup: the story its own gate names, with
# that story's own cycle and chunk numbers. A missing id means no story.
SESSION_ID=""
if [ ! -t 0 ]; then
  SESSION_ID=$(python3 "$SCRIPT_DIR/read-valid-session-id.py" 2>/dev/null || true)
fi
source "$SCRIPT_DIR/session-story.sh"
story_tag=""
story_root=""
if session_story "$SESSION_ID"; then
  story_tag=", Story '$SS_NAME', $(ss_position 'Chunk %s/%s' "$SS_DONE" "$SS_TOTAL")"
  story_root="$SS_ROOT"
fi

# Build context string
context=""

# Project name prefix for monorepo mode; a line naming this session's story
# carries the story's own project. In a monorepo its gate can sit under another
# root than this hook's: that root's registry name, or none at the top level.
project_tag=""
if [ -n "$CRAFT_PROJECT_NAME" ]; then
  project_tag="${CRAFT_PROJECT_NAME} "
fi
story_project_tag="$project_tag"
if [ -n "$story_root" ] && [ "$story_root" != "${PROJECT_ROOT%/}" ]; then
  story_project_tag=$(ss_project_name "$story_root")
  story_project_tag="${story_project_tag:+$story_project_tag }"
fi

if [ -f "${PROJECT_ROOT}.craft/.global-state" ]; then
  source "${PROJECT_ROOT}.craft/.global-state"

  # Planning a cycle takes priority - stories go to THIS cycle
  if [ -n "$PLANNING_CYCLE" ]; then
    plan_title=""
    if [ -f "${PROJECT_ROOT}.craft/cycles/$PLANNING_CYCLE/cycle.yaml" ]; then
      plan_title=$(read_field "${PROJECT_ROOT}.craft/cycles/$PLANNING_CYCLE/cycle.yaml" title)
    fi
    plan_display="${plan_title:-$PLANNING_CYCLE}"
    context="[Craft:${project_tag}PLANNING cycle '$plan_display' — stories go to ${PROJECT_ROOT}.craft/cycles/$PLANNING_CYCLE/stories/]"
    # A story this session builds meanwhile gets its own line, in its own cycle.
    if [ -n "$story_tag" ]; then
      context="$context
[Craft:${story_project_tag}Cycle '$SS_CYCLE_TITLE'${story_tag}]"
    fi

  elif [ -n "$ACTIVE_CYCLE" ] || [ -n "$story_tag" ]; then
    # The cycle shown is this session's story's own cycle, else the active one.
    if [ -n "$story_tag" ]; then
      cycle_display="$SS_CYCLE_TITLE"
    else
      cycle_title=""
      if [ -f "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/cycle.yaml" ]; then
        cycle_title=$(read_field "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE/cycle.yaml" title)
      fi
      cycle_display="${cycle_title:-$ACTIVE_CYCLE}"
    fi

    pm_tag=""
    [ -n "$PM" ] && pm_tag=" ($PM)"
    if [ -n "$story_tag" ]; then line_tag="$story_project_tag"; else line_tag="$project_tag"; fi
    context="[Craft:${line_tag}Cycle '$cycle_display'${pm_tag}${story_tag}]"

    # Unread implementer observations for the active cycle (only when count > 0),
    # never for planning or backlog contexts. The count helper is pure bash/grep
    # (hot path - runs every prompt).
    if [ -n "$ACTIVE_CYCLE" ]; then
      obs_count=$(bash "$SCRIPT_DIR/observations-count.sh" "${PROJECT_ROOT}.craft/cycles/$ACTIVE_CYCLE" 2>/dev/null || true)
      if [ -n "$obs_count" ]; then
        context="$context
[Craft observations: $obs_count - review at story/cycle complete]"
      fi
    fi
  else
    # No active cycle
    backlog_count=$(ls -1 "${PROJECT_ROOT}.craft/backlog/"*.md 2>/dev/null | wc -l | tr -d ' ')
    pm_tag=""
    [ -n "$PM" ] && pm_tag=" ($PM)"

    # Check for cycles with ready stories that could be activated
    ready_cycle=""
    for cycle_dir in "${PROJECT_ROOT}.craft/cycles"/*/; do
      if [ -d "$cycle_dir" ] && [ -f "$cycle_dir/cycle.yaml" ]; then
        ready_stories=$(grep -l "^status: ready" "$cycle_dir/stories/"*.md 2>/dev/null | wc -l | tr -d ' ')
        if [ "$ready_stories" -gt 0 ]; then
          ready_cycle=$(basename "$cycle_dir")
          break
        fi
      fi
    done

    if [ -n "$ready_cycle" ]; then
      context="[Craft:${project_tag}No active cycle${pm_tag} — use /craft:cycle-start to activate '$ready_cycle']"
    elif [ "$backlog_count" -gt 0 ]; then
      context="[Craft:${project_tag}$backlog_count stories in backlog${pm_tag}]"
    fi
  fi
fi

# Active workflow session (can coexist with cycle context)
if [ -n "$CURRENT_WORKFLOW_SESSION" ] && [ -d "$CURRENT_WORKFLOW_SESSION" ]; then
  wf_session_file="$CURRENT_WORKFLOW_SESSION/session.md"
  if [ -f "$wf_session_file" ]; then
    wf_status=$(awk '/^---$/{n++; next} n==1 && /^status:/{print $2; exit}' "$wf_session_file")
    if [ "$wf_status" = "active" ]; then
      wf_name=$(awk '/^name:/{gsub(/^name: */, ""); print; exit}' "$wf_session_file")
      wf_stage=$(awk '/^current_stage:/{gsub(/^current_stage: */, ""); print; exit}' "$wf_session_file")
      wf_workflow=$(awk '/^workflow:/{gsub(/^workflow: */, ""); print; exit}' "$wf_session_file")
      # Count stages from Progress table (stages-v1 format)
      wf_total=$(awk '/^\| [0-9]/' "$wf_session_file" 2>/dev/null | wc -l | tr -d ' ')
      [ -z "$wf_total" ] || [ "$wf_total" = "0" ] && wf_total="?"
      # "writes allowed" is true only in the session whose gate names this workflow;
      # a missing or unusable session id counts as not holding the gate.
      wf_hold=$(CLAUDE_CODE_SESSION_ID="$SESSION_ID" "$SCRIPT_DIR/write-gate.sh" --root "$PROJECT_ROOT" check workflow "$CURRENT_WORKFLOW_SESSION" 2>/dev/null || true)
      wf_writes=""
      [ "$wf_hold" = "mine" ] && wf_writes=" - writes allowed (active session)"
      context="${context:+$context
}[Craft:Workflow '$wf_workflow' session '$wf_name' - stage $wf_stage/$wf_total${wf_writes}]"
    fi
  fi
fi

# Output context as system message if we have any
if [ -n "$context" ]; then
  echo "$context"
fi

# Append orchestration index (always, when .craft/ exists)
# Following Vercel AGENTS.md pattern: passive context > on-demand skills
# The plugin-root line pairs with the index so every relative path in it (and in
# raw-Read reference files) resolves against a root the reader can see.
if [ -f "$ORCH_INDEX" ]; then
  echo ""
  echo "[Craft plugin root: ${SCRIPT_DIR%/hooks/scripts}]"
  cat "$ORCH_INDEX"
fi

exit 0

#!/bin/bash
# Inject-craft-context: Add Craft's routing to user prompts
# Finds the project and prints the loop material: the routing index in a project,
# the cold-start index outside one. It says nothing about the project's state.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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

# Resolve the project root.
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

# The orchestration index, with the plugin-root line that pairs with it so every
# relative path in it (and in raw-Read reference files) resolves against a root
# the reader can see.
# Following Vercel AGENTS.md pattern: passive context > on-demand skills
if [ -f "$ORCH_INDEX" ]; then
  echo "[Craft plugin root: ${SCRIPT_DIR%/hooks/scripts}]"
  cat "$ORCH_INDEX"
fi

exit 0

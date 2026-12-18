#!/bin/bash
# Track token usage per chunk/agent invocation
# Usage: track-usage.sh <story_file> <chunk_number> <agent_type> <total_tokens> <tool_uses> <duration_ms>

set -e

story_file="$1"
chunk_num="$2"
agent_type="$3"
usage_total="$4"
tool_uses="$5"
duration_ms="$6"

if [ -z "$story_file" ] || [ -z "$chunk_num" ] || [ -z "$usage_total" ]; then
  echo "Usage: track-usage.sh <story_file> <chunk> <agent_type> <tokens> <tool_uses> <duration_ms>"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The story's build folder, from its path (story-cycle.sh): its cycle's, or the
# backlog's for a backlog story. A story in neither has no usage folder, so
# nothing is written.
# shellcheck source=story-cycle.sh
source "$SCRIPT_DIR/story-cycle.sh"
build_dir=$(story_build_dir "$story_file")
if [ -z "$build_dir" ]; then
  echo "Error: story is in no cycle or backlog: $story_file" >&2
  exit 1
fi
story_name=$(basename "$story_file" .md)

# Create usage directory
usage_dir="$build_dir/.usage"
mkdir -p "$usage_dir"

usage_file="$usage_dir/$story_name.log"
timestamp=$(date +"%Y-%m-%d %H:%M:%S")

# Append usage entry
cat >> "$usage_file" << EOF
$timestamp | chunk:$chunk_num | agent:$agent_type | tokens:$usage_total | tools:$tool_uses | duration:${duration_ms}ms
EOF

# Emit event (dual-write alongside .usage/ log). A resume reads it to tell a
# started chunk, so it is written whether or not the folder has a .state.
"$SCRIPT_DIR/append-event.sh" "$build_dir/.events" "usage_recorded" "$story_name" agent="$agent_type" tokens="$usage_total" tools="$tool_uses" duration="$duration_ms" chunk="$chunk_num" || true

exit 0

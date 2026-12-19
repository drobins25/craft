#!/usr/bin/env python3
"""Handle-tool-failure: Capture tool failure context during implementation.

Async PostToolUseFailure hook — logs failures for learning capture and provides
helpful hints. Follows hookify canonical pattern: json.load(sys.stdin), sys.exit(0) always.
"""
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone


def classify_failure(tool_name: str, error: str) -> tuple:
    """Classify failure as knowledge_gap or iteration_noise.

    Returns (category, pattern) tuple.
    Conservative default: unrecognized failures → iteration_noise to avoid
    false positives in the learnings pipeline.
    """

    error_lower = error.lower()

    # KNOWLEDGE GAP: Project doesn't have this npm/pnpm script
    if "missing script" in error_lower:
        match = re.search(r'[Mm]issing script:\s*"?(\w[\w-]*)"?', error)
        script = match.group(1) if match else "unknown"
        return ("knowledge_gap", f"missing-script-{script}")

    # KNOWLEDGE GAP: Shell command not installed / not on PATH
    if tool_name == "Bash" and "command not found" in error_lower:
        return ("knowledge_gap", "bash-command-not-found")

    # ITERATION NOISE: Test runner output (TDD working correctly — tests failing
    # before implementation is expected and not a signal worth learning from)
    if any(marker in error for marker in [
        "FAIL ", "Failed Tests", "Failed Suites",
        "vitest", "jest", "AssertionError", "TypeError:",
        "TestingLibraryElementError",
    ]):
        return ("iteration_noise", "test-failure")

    # ITERATION NOISE: TypeScript compilation errors during implementation
    if "error TS" in error:
        return ("iteration_noise", "typescript-error")

    # ITERATION NOISE: Trying to read a file being built (file doesn't exist yet)
    if tool_name == "Read" and "does not exist" in error_lower:
        return ("iteration_noise", "read-missing-file")

    # ITERATION NOISE: Vite/Next.js bundler can't resolve module not yet created
    if "Failed to resolve import" in error:
        return ("iteration_noise", "import-not-yet-created")

    # KNOWLEDGE GAP: Edit tool can't apply patch — agent has stale context
    if tool_name == "Edit":
        if "not unique" in error_lower:
            return ("knowledge_gap", "edit-unique-context")
        if "not found" in error_lower:
            return ("knowledge_gap", "edit-not-found")

    # DEFAULT: conservative — unknown failures are noise, not learnings
    return ("iteration_noise", f"{tool_name.lower()}-unknown")


def main():
    # Read hook input from stdin
    input_data = json.load(sys.stdin)

    tool_name = input_data.get("tool_name", "unknown")
    error = input_data.get("error", "")

    # Only log failures while this session builds a story: the story its own
    # write gate names, through the one lookup. The session id is the hook's
    # input field (https://code.claude.com/docs/en/hooks, "Common input fields"),
    # the same for a subagent's tool calls. It is read before the project is
    # resolved: at a monorepo top, the project this terminal picked is found by it.
    session_id = input_data.get("session_id", "")
    if not isinstance(session_id, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", session_id):
        return

    # Resolve project root (CRAFT_PROJECT_ROOT set by session-start, or find-workshop.sh fallback)
    project_root = os.environ.get("CRAFT_PROJECT_ROOT", "").rstrip("/")
    if not project_root:
        script_dir = os.path.dirname(os.path.abspath(__file__))
        result = subprocess.run(
            ["bash", "-c", f"source '{script_dir}/find-workshop.sh' && printf '%s' \"$PROJECT_ROOT\""],
            capture_output=True, text=True, env=dict(os.environ, CRAFT_SESSION_ID=session_id)
        )
        project_root = result.stdout.strip().rstrip("/")
    if not project_root:
        return

    # The lookup searches every root a gate can sit under (in a monorepo, another
    # sub-project than this hook's), so no single-root check comes first.
    script_dir = os.path.dirname(os.path.abspath(__file__))
    env = dict(os.environ, CLAUDE_CODE_SESSION_ID=session_id)
    described = subprocess.run(
        ["bash", os.path.join(script_dir, "session-story.sh"), "--root", project_root.rstrip("/"), "--describe"],
        capture_output=True, text=True, env=env, cwd=project_root, timeout=10
    ).stdout
    story = dict(line.split("=", 1) for line in described.splitlines() if "=" in line)
    current_story = story.get("name", "")
    # The story's own build folder: its cycle's, or the backlog's for a backlog
    # story built where it is (story_build_dir in story-cycle.sh).
    build_dir = story.get("build_dir", "")
    if not current_story or not build_dir:
        return
    # The chunk being built; once every chunk is closed, the failure is Story
    # Final's, so it is labelled "final" rather than a chunk that does not exist.
    done = int(story.get("done", "0") or 0)
    total = int(story.get("total", "0") or 0)
    current_chunk = "final" if total > 0 and done >= total else str(done + 1)

    # Log the failure for potential learning capture, in the story's own folder
    failure_log = os.path.join(build_dir, ".failures")
    timestamp = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")

    # Classify before writing so category/pattern land in the log entry
    category, pattern = classify_failure(tool_name, error)

    # Append to failures log (create if doesn't exist)
    with open(failure_log, "a") as f:
        f.write(f"""---
timestamp: "{timestamp}"
story: "{current_story}"
chunk: "{current_chunk}"
tool: "{tool_name}"
category: "{category}"
pattern: "{pattern}"
error: |
  {error}
""")

    # Emit event (dual-write alongside .failures)
    events_dir = os.path.join(build_dir, ".events")
    error_first_line = error.split("\n")[0][:200] if error else "unknown"
    try:
        result = subprocess.run(
            [os.path.join(script_dir, "append-event.sh"),
             events_dir, "tool_failure", current_story,
             f"tool={tool_name}", f"chunk={current_chunk}", f"error={error_first_line}"],
            capture_output=True, text=True, timeout=5
        )
        if result.returncode != 0 and result.stderr:
            print(f"Event log warning: {result.stderr.strip()}", file=sys.stderr)
    except Exception:
        pass  # Event logging must never block

    # Provide helpful context back to Claude based on failure type
    if tool_name == "Bash":
        if "command not found" in error:
            print("Bash failure: Command not found. Check if the tool is installed or use an alternative.")
        elif "Permission denied" in error:
            print("Bash failure: Permission denied. May need elevated permissions or different approach.")
        elif "No such file" in error:
            print("Bash failure: File not found. Verify the path exists before proceeding.")
    elif tool_name == "Edit":
        if "not unique" in error:
            print("Edit failure: String not unique. Add more context to old_string or use replace_all.")
        elif "not found" in error:
            print("Edit failure: String not found. Re-read the file to get current content.")
    elif tool_name == "Write":
        if "Permission" in error:
            print("Write failure: Permission denied. Check file permissions.")


if __name__ == "__main__":
    try:
        main()
    except Exception:
        pass  # Async hook — always exit cleanly
    sys.exit(0)

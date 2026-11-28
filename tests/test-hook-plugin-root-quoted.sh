#!/bin/bash
# test-hook-plugin-root-quoted.sh - every hook command in hooks/hooks.json keeps
# ${CLAUDE_PLUGIN_ROOT} inside double quotes, so craft's hooks still run when the
# plugin is installed under a path with a space in it.
#
# The check reads each command the way a shell would: it puts a plugin root that
# contains a space in place of ${CLAUDE_PLUGIN_ROOT}, splits the command into
# words, and requires every use of the root to survive as one unbroken word.
# Usage: bash tests/test-hook-plugin-root-quoted.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

HOOKS_JSON="$PLUGIN_ROOT/hooks/hooks.json"

# Prints "<event> <command>" for every hook command that uses the plugin root
# unquoted (the root is split into more than one word). Prints nothing when all
# uses are quoted.
unquoted() {
  python3 - "$1" <<'PY'
import json, shlex, sys
ROOT_VAR = "${CLAUDE_PLUGIN_ROOT}"
SPACED = "/tmp/plugin root with spaces/craft"
hooks = json.load(open(sys.argv[1], encoding="utf-8")).get("hooks", {})
for event, groups in hooks.items():
    for group in groups:
        for hook in group.get("hooks", []):
            cmd = hook.get("command", "")
            uses = cmd.count(ROOT_VAR)
            if not uses:
                continue
            try:
                words = shlex.split(cmd.replace(ROOT_VAR, SPACED))
            except ValueError:
                words = []
            intact = sum(w.count(SPACED) for w in words)
            if intact != uses:
                print(f"{event} {cmd}")
PY
}

# Number of hook commands that use the plugin root at all.
uses_root() {
  jq '[.hooks[][].hooks[] | select((.command // "") | contains("${CLAUDE_PLUGIN_ROOT}"))] | length' "$1"
}

begin_test "the check catches an unquoted plugin root (it can fail)"
FIXTURE="$(mktemp)"
trap 'rm -f "$FIXTURE"' EXIT
cat > "$FIXTURE" <<'JSON'
{"hooks": {
  "Stop": [{"hooks": [{"type": "command", "command": "${CLAUDE_PLUGIN_ROOT}/hooks/scripts/a.sh"}]}],
  "PreToolUse": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "python3 ${CLAUDE_PLUGIN_ROOT}/hooks/scripts/b.py"}]}],
  "PostToolUse": [{"hooks": [{"type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/c.sh\" mode"}]}],
  "PreCompact": [{"hooks": [{"type": "command", "command": "python3 \"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/d.py\""}]}],
  "SessionEnd": [{"hooks": [{"type": "command", "command": "\"${CLAUDE_PLUGIN_ROOT}\"/hooks/scripts/e.sh"}]}]
}}
JSON
assert_eq "the two unquoted commands are flagged, the three quoted ones are not" "Stop \${CLAUDE_PLUGIN_ROOT}/hooks/scripts/a.sh
PreToolUse python3 \${CLAUDE_PLUGIN_ROOT}/hooks/scripts/b.py" "$(unquoted "$FIXTURE")"

begin_test "hooks.json: every hook command quotes the plugin root"
assert_eq "hooks.json parses" "ok" "$(jq -e . "$HOOKS_JSON" >/dev/null 2>&1 && echo ok || echo bad)"
assert_not_eq "some hook commands use the plugin root" "0" "$(uses_root "$HOOKS_JSON")"
assert_eq "no hook command uses the plugin root unquoted" "" "$(unquoted "$HOOKS_JSON")"

finish_tests "test-hook-plugin-root-quoted"

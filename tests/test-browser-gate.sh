#!/bin/bash
# test-browser-gate.sh - the hook that keeps the walkthrough to its own pictures
# and its own browser, and keeps every caller's browser files out of the project
# (hooks/scripts/browser-gate.sh).
#
# The gate only denies: a call that passes prints nothing. Its input is the
# PreToolUse JSON, its state the live records under CRAFT_BROWSER_HOME.
# Usage: bash tests/test-browser-gate.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

GATE="$SCRIPTS_DIR/browser-gate.sh"
HOOKS_JSON="$PLUGIN_ROOT/hooks/hooks.json"
WALK_AGENT="$PLUGIN_ROOT/agents/walkthrough-analyzer.md"

READ_TEXT="The walkthrough opens only its own pictures and page outlines, in the SHOTS folder from its brief."
BASH_TEXT="The walkthrough runs only playwright-cli commands on the browser in its brief."

BASE="$(make_tmp)" || exit 1
trap 'rm_tmp "$BASE"' EXIT

export CRAFT_BROWSER_HOME="$BASE/bh"
B="cb0a1b2c3d"
PROJ="$BASE/proj"
SHOTS="$PROJ/.craft/.session/s1/browser/$B"
mkdir -p "$SHOTS" "$PROJ/src" "$CRAFT_BROWSER_HOME/live" "$BASE/outside"
echo png > "$SHOTS/01-initial.png"
echo "- heading" > "$SHOTS/page.yml"
echo "export default 1" > "$PROJ/src/App.tsx"
ln -s "$PROJ/src/App.tsx" "$SHOTS/linked.png"
ln -s "$PROJ/src" "$SHOTS/linked-dir"
printf 'folder=%s\nfrom=%s\nowner_pid=1\nstarted=1700000000\n' "$SHOTS" "$PROJ" > "$CRAFT_BROWSER_HOME/live/$B"
# A record cut off mid-write: no closing new line.
printf 'folder=%s\nfrom=%s\nstarted=17' "$PROJ" "$PROJ" > "$CRAFT_BROWSER_HOME/live/cbdeadbeef"

# run_gate <json> - "stdout|rc=N|err=..."
run_gate() {
  local out rc
  out="$(printf '%s' "$1" | bash "$GATE" 2>"$BASE/stderr")"; rc=$?
  [ -z "$out" ] || out="$(printf '%s' "$out" | jq -c .)"
  printf '%s|rc=%s|err=%s' "$out" "$rc" "$(cat "$BASE/stderr")"
}

# call <tool> <tool_input json> [agent_type] [agent_id]
call() {
  jq -nc --arg t "$1" --argjson ti "$2" --arg at "${3-}" --arg aid "${4-}" --arg cwd "$PROJ" \
    '{session_id:"s1", cwd:$cwd, hook_event_name:"PreToolUse", tool_name:$t, tool_input:$ti}
     + (if $at != "" then {agent_type:$at} else {} end)
     + (if $aid != "" then {agent_id:$aid} else {} end)'
}
walk_read() { run_gate "$(call Read "$(jq -nc --arg p "$1" '{file_path:$p}')" craft:walkthrough-analyzer ag1)"; }
walk_bash() { run_gate "$(call Bash "$(jq -nc --arg c "$1" '{command:$c}')" craft:walkthrough-analyzer ag1)"; }
main_bash() { run_gate "$(call Bash "$(jq -nc --arg c "$1" '{command:$c}')")"; }

deny() {
  jq -nc --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
}
SILENT="|rc=0|err="
DENY_READ="$(deny "$READ_TEXT")|rc=0|err="
DENY_BASH="$(deny "$BASH_TEXT")|rc=0|err="
DENY_FILE="$(deny "Leave out --filename, or give a path inside $SHOTS.")|rc=0|err="

begin_test "walkthrough Read of a picture in its run folder passes"
assert_eq "picture" "$SILENT" "$(walk_read "$SHOTS/01-initial.png")"
assert_eq "page outline" "$SILENT" "$(walk_read "$SHOTS/page.yml")"
assert_eq "relative path that stays inside" "$SILENT" "$(walk_read ".craft/.session/s1/browser/$B/page.yml")"

begin_test "walkthrough Read of src/App.tsx is denied with the exact sentence"
assert_eq "absolute" "$DENY_READ" "$(walk_read "$PROJ/src/App.tsx")"
assert_eq "no path at all" "$DENY_READ" "$(run_gate "$(call Read '{}' craft:walkthrough-analyzer ag1)")"
assert_eq "a half-written record allows nothing" "$DENY_READ" "$(walk_read "$PROJ/package.json")"

begin_test "a link inside the run folder that points at source is denied"
assert_eq "linked file" "$DENY_READ" "$(walk_read "$SHOTS/linked.png")"
assert_eq "linked folder" "$DENY_READ" "$(walk_read "$SHOTS/linked-dir/App.tsx")"
assert_eq ".. after a linked folder" "$DENY_READ" "$(walk_read "$SHOTS/linked-dir/../$B/../x")"

begin_test "a relative path and a path with .. that leave the folder are denied"
assert_eq "relative" "$DENY_READ" "$(walk_read "src/App.tsx")"
assert_eq "dot dot" "$DENY_READ" "$(walk_read "$SHOTS/../../../../../src/App.tsx")"
assert_eq "a sibling folder with the same beginning" "$DENY_READ" "$(walk_read "${SHOTS}-other/a.png")"

begin_test "the same Read from the main conversation, or another agent, passes"
SRC_READ="$(jq -nc --arg p "$PROJ/src/App.tsx" '{file_path:$p}')"
assert_eq "main conversation" "$SILENT" "$(run_gate "$(call Read "$SRC_READ")")"
assert_eq "another agent" "$SILENT" "$(run_gate "$(call Read "$SRC_READ" craft:qa-analyzer ag2)")"
assert_eq "no agent_id" "$SILENT" "$(run_gate "$(call Read "$SRC_READ" craft:walkthrough-analyzer)")"

begin_test "walkthrough playwright-cli commands on its browser pass"
assert_eq "click" "$SILENT" "$(walk_bash "playwright-cli click e5 -s=$B")"
assert_eq "-s= first" "$SILENT" "$(walk_bash "playwright-cli -s=$B click e5")"
assert_eq "quoted text holds anything" "$SILENT" "$(walk_bash "playwright-cli fill e3 'a; cat b | c && \$(d) > e
second line' -s=$B")"
assert_eq "double-quoted text with separators" "$SILENT" "$(walk_bash "playwright-cli fill e3 \"Tom; | & <b> costs \$5\" -s=$B")"
assert_eq "trailing new line" "$SILENT" "$(walk_bash "playwright-cli press Tab -s=$B
")"
assert_eq "&& at a line end" "$SILENT" "$(walk_bash "playwright-cli press Tab -s=$B &&
playwright-cli press Tab -s=$B")"
assert_eq "continued line" "$SILENT" "$(walk_bash "playwright-cli press Tab \\
-s=$B")"

begin_test "walkthrough cat, and a second command after an unquoted ;, |, new line or \$( ), are denied"
OK="playwright-cli press Tab -s=$B"
assert_eq "cat" "$DENY_BASH" "$(walk_bash "cat src/App.tsx")"
assert_eq ";" "$DENY_BASH" "$(walk_bash "$OK; cat src/App.tsx")"
assert_eq "|" "$DENY_BASH" "$(walk_bash "$OK | cat src/App.tsx")"
assert_eq "new line" "$DENY_BASH" "$(walk_bash "$OK
cat src/App.tsx")"
assert_eq "\$( )" "$DENY_BASH" "$(walk_bash "playwright-cli fill e1 \$(cat src/App.tsx) -s=$B")"
assert_eq "\$( ) inside double quotes" "$DENY_BASH" "$(walk_bash "playwright-cli fill e1 \"\$(cat src/App.tsx)\" -s=$B")"
assert_eq "backticks inside double quotes" "$DENY_BASH" "$(walk_bash "playwright-cli fill e1 \"\`cat src/App.tsx\`\" -s=$B")"
assert_eq "single &" "$DENY_BASH" "$(walk_bash "$OK & cat src/App.tsx")"
assert_eq "||" "$DENY_BASH" "$(walk_bash "$OK || cat src/App.tsx")"
assert_eq "input redirect" "$DENY_BASH" "$(walk_bash "playwright-cli fill e1 x -s=$B < src/App.tsx")"
assert_eq "output redirect" "$DENY_BASH" "$(walk_bash "$OK > src/App.tsx")"
assert_eq "open quote" "$DENY_BASH" "$(walk_bash "$OK 'abc")"
assert_eq "&& into cat" "$DENY_BASH" "$(walk_bash "$OK && cat src/App.tsx")"

begin_test "walkthrough commands on another browser, or commands it may not run, are denied"
assert_eq "no -s=" "$DENY_BASH" "$(walk_bash "playwright-cli press Tab")"
assert_eq "a name with no record" "$DENY_BASH" "$(walk_bash "playwright-cli press Tab -s=cbffffffff")"
assert_eq "a half-written record" "$DENY_BASH" "$(walk_bash "playwright-cli press Tab -s=cbdeadbeef")"
assert_eq "the user's browser" "$DENY_BASH" "$(walk_bash "playwright-cli press Tab -s=default")"
assert_eq "-s= only inside quotes" "$DENY_BASH" "$(walk_bash "playwright-cli fill e1 'x -s=$B'")"
assert_eq "a second session flag" "$DENY_BASH" "$(walk_bash "playwright-cli press Tab -s=$B --session=default")"
for verb in open close attach state-save state-load install install-browser close-all kill-all delete-data; do
  assert_eq "$verb" "$DENY_BASH" "$(walk_bash "playwright-cli $verb -s=$B")"
done

begin_test "each script fence in walkthrough-analyzer.md, sent as eval '...', passes the hook"
python3 -I - "$WALK_AGENT" "$BASE" "$B" "$SHOTS" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
fences = re.findall(r"^```javascript\n(.*?)^```", text, re.S | re.M)
for n, body in enumerate(fences):
    open("%s/fence-%d.cmd" % (sys.argv[2], n), "w").write("playwright-cli eval '%s' -s=%s" % (body.rstrip("\n"), sys.argv[3]))
lines = [l for block in re.findall(r"^```bash\n(.*?)^```", text, re.S | re.M)
         for l in block.splitlines() if l.startswith("playwright-cli")]
open(sys.argv[2] + "/lines.cmd", "w").write("".join(
    l.replace("<BROWSER>", sys.argv[3]).replace("<SHOTS>", sys.argv[4]) + "\n" for l in lines))
PY
assert_eq "two fences" "2" "$(ls "$BASE"/fence-*.cmd 2>/dev/null | wc -l | tr -d ' ')"
# A single quote inside would end the shell quoting and change the script.
assert_eq "no fence holds a single quote" "0" "$(for f in "$BASE"/fence-*.cmd; do [ "$(tr -cd "'" < "$f" | wc -c | tr -d ' ')" = 2 ] || echo "$f"; done | wc -l | tr -d ' ')"
for f in "$BASE"/fence-*.cmd; do
  assert_eq "fence $(basename "$f")" "$SILENT" "$(walk_bash "$(cat "$f")")"
done

begin_test "every command line the walkthrough prompt spells out passes the hook"
LINES=0; REFUSED=""
while IFS= read -r line; do
  LINES=$((LINES + 1))
  [ "$(walk_bash "$line")" = "$SILENT" ] || REFUSED="$REFUSED [$line]"
done < "$BASE/lines.cmd"
assert_eq "the prompt spells out its commands" "yes" "$([ "$LINES" -ge 8 ] && echo yes || echo "only $LINES")"
assert_eq "none refused" "" "$REFUSED"

begin_test "two playwright-cli commands joined by && pass"
assert_eq "two" "$SILENT" "$(walk_bash "playwright-cli click e5 -s=$B && playwright-cli screenshot --filename=\"$SHOTS/02.png\" -s=$B")"
assert_eq "the second is held to the same rule" "$DENY_BASH" "$(walk_bash "playwright-cli click e5 -s=$B && playwright-cli close -s=$B")"

begin_test "walkthrough goto or tab-new to a file: address is denied with the Read sentence"
SRC_URL="file://$PROJ/src/App.tsx"
assert_eq "goto" "$DENY_READ" "$(walk_bash "playwright-cli goto $SRC_URL -s=$B")"
assert_eq "any letter case" "$DENY_READ" "$(walk_bash "playwright-cli goto FiLe://$PROJ/src/App.tsx -s=$B")"
assert_eq "one slash" "$DENY_READ" "$(walk_bash "playwright-cli goto file:$PROJ/src/App.tsx -s=$B")"
assert_eq "leading space" "$DENY_READ" "$(walk_bash "playwright-cli goto \" $SRC_URL\" -s=$B")"
assert_eq "a tab inside the scheme" "$DENY_READ" "$(walk_bash "playwright-cli goto \"fi$(printf '\t')le://$PROJ/src/App.tsx\" -s=$B")"
assert_eq "view-source:" "$DENY_READ" "$(walk_bash "playwright-cli goto view-source:$SRC_URL -s=$B")"
assert_eq "tab-new" "$DENY_READ" "$(walk_bash "playwright-cli -s=$B tab-new $SRC_URL")"
assert_eq "second in a chain" "$DENY_READ" "$(walk_bash "playwright-cli click e2 -s=$B && playwright-cli goto $SRC_URL -s=$B")"
assert_eq "goto the app over http passes" "$SILENT" "$(walk_bash "playwright-cli goto http://localhost:3000/file:x -s=$B")"
assert_eq "clicking a link passes" "$SILENT" "$(walk_bash "playwright-cli click e2 -s=$B")"
assert_eq "text holding an address passes" "$SILENT" "$(walk_bash "playwright-cli fill e1 $SRC_URL -s=$B")"
assert_eq "the main conversation passes" "$SILENT" "$(main_bash "playwright-cli goto $SRC_URL -s=$B")"

begin_test "screenshot --filename=one.png on a cb browser is denied for any caller, and on the user's own browser passes"
assert_eq "walkthrough" "$DENY_FILE" "$(walk_bash "playwright-cli screenshot --filename=one.png -s=$B")"
assert_eq "main conversation" "$DENY_FILE" "$(main_bash "playwright-cli screenshot --filename=one.png -s=$B")"
assert_eq "another agent" "$DENY_FILE" "$(run_gate "$(call Bash "$(jq -nc --arg c "playwright-cli -s=$B screenshot --filename one.png" '{command:$c}')" craft:qa-analyzer ag2)")"
assert_eq "after cd and &&" "$DENY_FILE" "$(main_bash "cd /tmp && playwright-cli screenshot --filename=one.png -s=$B")"
assert_eq "inside \$( )" "$DENY_FILE" "$(main_bash "OUT=\$(playwright-cli screenshot --filename=one.png -s=$B)")"
assert_eq "--session=" "$DENY_FILE" "$(main_bash "playwright-cli screenshot --filename=one.png --session=$B")"
assert_eq "through npx, by its package name" "$DENY_FILE" "$(main_bash "npx @playwright/cli screenshot --filename=one.png -s=$B")"
assert_eq "outside path" "$DENY_FILE" "$(main_bash "playwright-cli screenshot --filename=$PROJ/one.png -s=$B")"
assert_eq "path that climbs out" "$DENY_FILE" "$(main_bash "playwright-cli screenshot --filename=$SHOTS/../one.png -s=$B")"
assert_eq "through a link" "$DENY_FILE" "$(main_bash "playwright-cli screenshot --filename=$SHOTS/linked-dir/one.png -s=$B")"
assert_eq "an unexpanded variable" "$DENY_FILE" "$(main_bash "playwright-cli screenshot --filename=\"\$SHOTS/one.png\" -s=$B")"
assert_eq "the folder itself" "$DENY_FILE" "$(main_bash "playwright-cli screenshot --filename=$SHOTS -s=$B")"
assert_eq "a second, bare --filename" "$DENY_FILE" "$(main_bash "playwright-cli screenshot --filename=$SHOTS/a.png --filename=one.png -s=$B")"
assert_eq "video-start with a bare file" "$DENY_FILE" "$(main_bash "playwright-cli video-start run.webm -s=$B")"
assert_eq "snapshot" "$DENY_FILE" "$(main_bash "playwright-cli snapshot --filename=page.yml -s=$B")"
assert_eq "absolute path inside" "$SILENT" "$(main_bash "playwright-cli screenshot --filename=$SHOTS/one.png -s=$B")"
assert_eq "no --filename" "$SILENT" "$(main_bash "playwright-cli screenshot -s=$B")"
assert_eq "video-start with no file" "$SILENT" "$(main_bash "playwright-cli video-start -s=$B")"
assert_eq "the user's own browser" "$SILENT" "$(main_bash "playwright-cli screenshot --filename=one.png -s=mine")"
assert_eq "the default browser" "$SILENT" "$(main_bash "playwright-cli screenshot --filename=one.png")"
assert_eq "a cb name craft has no record of" "$SILENT" "$(main_bash "playwright-cli screenshot --filename=one.png -s=cbffffffff")"

begin_test "text that only mentions such a command passes for other callers"
assert_eq "grep pattern" "$SILENT" "$(main_bash "grep -r 'playwright-cli screenshot --filename=one.png -s=$B' .")"
assert_eq "commit message" "$SILENT" "$(main_bash "git commit -m \"playwright-cli screenshot --filename=one.png -s=$B\"")"
assert_eq "heredoc body" "$SILENT" "$(main_bash "cat > notes.txt <<'EOF'
playwright-cli screenshot --filename=one.png -s=$B
EOF")"
assert_eq "a comment" "$SILENT" "$(main_bash "ls # ; playwright-cli screenshot --filename=one.png -s=$B")"
assert_eq "a command after the heredoc still counts" "$DENY_FILE" "$(main_bash "cat <<EOF
hello
EOF
playwright-cli screenshot --filename=one.png -s=$B")"

begin_test "input that is not JSON, or a missing python3, holds a walkthrough call and passes any other"
HELD_RC="rc=2"
BROKEN='{"agent_id":"ag1","agent_type":"craft:walkthrough-analyzer","tool_name":"Bash","tool_input":{"command":"cat x'
OUT="$(run_gate "$BROKEN")"
assert_contains_literal "walkthrough, not JSON: exit 2" "|$HELD_RC|err=" "$OUT"
assert_contains_literal "and says why" "could not check this call" "$OUT"
assert_eq "other call, not JSON" "$SILENT" "$(run_gate '{"tool_name":"Bash","tool_input":{"command":"playwright-cli x')"

EMPTY="$BASE/empty"; mkdir -p "$EMPTY"
nopython() {
  local out rc
  out="$(printf '%s' "$1" | PATH="$EMPTY" /bin/bash "$GATE" 2>"$BASE/stderr")"; rc=$?
  printf '%s|rc=%s' "$out" "$rc"
}
assert_eq "walkthrough, no python3" "|rc=2" "$(nopython "$(call Read '{"file_path":"/x"}' craft:walkthrough-analyzer ag1)")"
assert_eq "main conversation, no python3" "|rc=0" "$(nopython "$(call Bash "$(jq -nc --arg c "playwright-cli screenshot --filename=one.png -s=$B" '{command:$c}')")")"
assert_eq "a command that only names the walkthrough, no python3" "|rc=0" "$(nopython "$(call Bash '{"command":"grep walkthrough-analyzer playwright-cli"}')")"

begin_test "nothing starts python unless the input mentions the walkthrough or playwright-cli"
MARK="$BASE/python-ran"
mkdir -p "$BASE/spy"
printf '#!/bin/sh\ntouch "%s"\n' "$MARK" > "$BASE/spy/python3"
chmod +x "$BASE/spy/python3"
printf '%s' "$(call Bash '{"command":"ls"}')" | PATH="$BASE/spy:$PATH" bash "$GATE" >/dev/null 2>&1
assert_file_not_exists "an ordinary command starts nothing" "$MARK"
printf '%s' "$(call Bash '{"command":"playwright-cli list"}')" | PATH="$BASE/spy:$PATH" bash "$GATE" >/dev/null 2>&1
assert_file_exists "a playwright-cli command is checked" "$MARK"

begin_test "hooks.json runs the gate before Read and Bash"
assert_eq "one Read|Bash entry, quoted, timeout 10" "1" \
  "$(jq '[.hooks.PreToolUse[] | select(.matcher == "Read|Bash") | .hooks[] | select(.command == "\"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/browser-gate.sh\"" and .type == "command" and .timeout == 10)] | length' "$HOOKS_JSON")"
assert_eq "the script is executable" "yes" "$([ -x "$GATE" ] && echo yes || echo no)"

finish_tests "test-browser-gate"

#!/bin/bash
# test-wright-memory-gate.sh - Coverage for the hook that keeps Wright's local memory
# out of git (hooks/scripts/wright-memory-gate.sh): a .gitignore holding `*` inside
# .claude/agent-memory-local/craft-wright/ only, made before Wright runs (SubagentStart)
# and before a write into the folder (PreToolUse), refusing that one call when it
# cannot be made safe.
#
# Every case runs against a throwaway repo under mktemp, with no global, system or
# repo-level ignore rules, and grades exit codes, the .gitignore left behind and what
# git stages.
# Usage: bash tests/test-wright-memory-gate.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

SRC="$SCRIPTS_DIR"
HOOKS_JSON="$PLUGIN_ROOT/hooks/hooks.json"
REL=".claude/agent-memory-local/craft-wright"

BASE="$(mktemp -d)"
trap 'chmod -R u+rwx "$BASE" 2>/dev/null; rm -rf "$BASE"' EXIT
BASE="$(cd "$BASE" && pwd -P)"

# No user-level ignore rules or git settings may leak into a case.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

ROOT="$BASE/plug"
mkdir -p "$ROOT/hooks/scripts"
cp "$SRC/wright-memory-gate.sh" "$SRC/wright-memory-gate.py" "$ROOT/hooks/scripts/"
GATE="$ROOT/hooks/scripts/wright-memory-gate.sh"
EMPTY="$BASE/empty"; mkdir -p "$EMPTY"


newrepo() { # prints a fresh git repo path with one committed file
  local d; d="$(mktemp -d "$BASE/r.XXXXXX")"
  git -C "$d" init -q; echo hi > "$d/app.txt"
  git -C "$d" add app.txt; git -C "$d" commit -qm init
  printf '%s' "$d"
}
status() { git -C "$1" -c core.excludesFile=/dev/null status --porcelain -uall; }

# run <mode> <project> <json> - prints "rc=N|out=<compact json or empty>"
run() {
  local mode="$1" proj="$2" input="$3" out rc
  out="$(printf '%s' "$input" | CLAUDE_PROJECT_DIR="$proj" "$GATE" "$mode" 2>"$BASE/err")"; rc=$?
  [ -z "$out" ] || out="$(printf '%s' "$out" | jq -c .hookSpecificOutput.permissionDecision)"
  printf 'rc=%s|out=%s' "$rc" "$out"
}
run_nopython() {
  local mode="$1" proj="$2" input="$3" out rc
  out="$(printf '%s' "$input" | CLAUDE_PROJECT_DIR="$proj" PATH="$EMPTY" /bin/bash "$GATE" "$mode" 2>"$BASE/err")"; rc=$?
  printf 'rc=%s|out=%s' "$rc" "$out"
}
SILENT='rc=0|out='
DENY='rc=0|out="deny"'

call() { # call <tool> <tool_input json> <cwd> [agent_type] [agent_id]
  jq -nc --arg t "$1" --argjson ti "$2" --arg cwd "$3" --arg at "${4:-}" --arg aid "${5:-}" \
    '{tool_name:$t, tool_input:$ti, cwd:$cwd}
     + (if $at != "" then {agent_type:$at} else {} end)
     + (if $aid != "" then {agent_id:$aid} else {} end)'
}
fp() { jq -nc --arg p "$1" '{file_path:$p}'; }
cmd() { jq -nc --arg c "$1" '{command:$c}'; }
CRAFT_COMMENT="# craft keeps Wright's memory out of git."
# The .gitignore without craft's own comment line (checked exactly in its own test).
gi() { [ -f "$1/$REL/.gitignore" ] && { grep -vxF "$CRAFT_COMMENT" "$1/$REL/.gitignore" || true; } || echo MISSING; }

# --- cheap path -----------------------------------------------------------------
begin_test "calls that name neither Wright nor its folder pass untouched, with no python3 needed"
P="$(newrepo)"
assert_eq "Write elsewhere" "$SILENT" "$(run_nopython tool "$P" "$(call Write "$(fp "$P/src/a.txt")" "$P")")"
assert_eq "Bash ls" "$SILENT" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'ls -la')" "$P" craft:wright w1)")"
assert_eq "no folder created" "no" "$([ -e "$P/.claude" ] && echo yes || echo no)"

# --- a write into the folder -----------------------------------------------------
begin_test "a Write into the folder passes, leaves a * .gitignore, and git sees no memory files"
P="$(newrepo)"
assert_eq "passes" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/MEMORY.md")" "$P" craft:wright w1)")"
assert_eq ".gitignore is exactly *" "*" "$(gi "$P")"
echo "note" > "$P/$REL/MEMORY.md"; echo "topic" > "$P/$REL/project_x.md"
assert_eq "status shows nothing" "" "$(status "$P")"
git -C "$P" add . ; git -C "$P" commit -qm "all" 2>/dev/null || true
assert_eq "git add . + commit holds no memory file" "" "$(git -C "$P" ls-files -- .claude)"
assert_eq "check-ignore agrees" "0" "$(git -C "$P" -c core.excludesFile=/dev/null check-ignore -q --no-index "$REL/MEMORY.md" && echo 0 || echo 1)"
assert_eq "the project has no .gitignore of its own added" "no" "$([ -e "$P/.gitignore" ] && echo yes || echo no)"
assert_eq ".git/info/exclude untouched" "0" "$(grep -c 'agent-memory' "$P/.git/info/exclude" 2>/dev/null || true)"

begin_test "Edit and NotebookEdit into the folder are covered, from any caller"
P="$(newrepo)"
assert_eq "Edit from main session" "$SILENT" "$(run tool "$P" "$(call Edit "$(fp "$P/$REL/a.md")" "$P")")"
assert_eq "gitignore made" "*" "$(gi "$P")"
P="$(newrepo)"
assert_eq "NotebookEdit" "$SILENT" "$(run tool "$P" "$(call NotebookEdit "$(jq -nc --arg p "$P/$REL/n.ipynb" '{notebook_path:$p}')" "$P")")"
assert_eq "gitignore made" "*" "$(gi "$P")"

begin_test "path spellings: relative, ./ segments and case reach the folder; .. out of it does not"
P="$(newrepo)"
assert_eq "relative path under cwd" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$REL/MEMORY.md")" "$P")")"
assert_eq "relative reached the folder" "*" "$(gi "$P")"
P="$(newrepo)"
run tool "$P" "$(call Write "$(fp "$P/.claude/agent-memory-local/./craft-wright/x.md")" "$P")" >/dev/null
assert_eq "./ segment" "*" "$(gi "$P")"
P="$(newrepo)"
run tool "$P" "$(call Write "$(fp "$P/.Claude/Agent-Memory-Local/Craft-Wright/x.md")" "$P")" >/dev/null
assert_eq "other case: a folder made, gitignore inside" "*" "$(grep -vxF "$CRAFT_COMMENT" "$P"/.[Cc]laude/[Aa]gent-[Mm]emory-[Ll]ocal/[Cc]raft-[Ww]right/.gitignore)"
P="$(newrepo)"
assert_eq "path that leaves the folder passes" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/../../../src/craft-wright-notes.md")" "$P")")"
assert_eq "nothing created" "no" "$([ -e "$P/.claude" ] && echo yes || echo no)"

# --- existing .gitignore -----------------------------------------------------------
begin_test "an existing .gitignore keeps its lines and gets * only when missing"
P="$(newrepo)"; mkdir -p "$P/$REL"; printf '# mine\n*.tmp' > "$P/$REL/.gitignore"
run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")" >/dev/null
assert_eq "lines kept, * appended on its own line" "$(printf '# mine\n*.tmp\n*')" "$(gi "$P")"
run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")" >/dev/null
assert_eq "a second call adds nothing" "$(printf '# mine\n*.tmp\n*')" "$(gi "$P")"
P="$(newrepo)"; mkdir -p "$P/$REL"; printf '*\n!MEMORY.md\n' > "$P/$REL/.gitignore"
assert_eq "a later ! rule is overridden" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/MEMORY.md")" "$P")")"
echo n > "$P/$REL/MEMORY.md"
assert_eq "MEMORY.md is ignored" "" "$(status "$P")"

begin_test "a .gitignore the gate creates reads exactly the comment and *; an existing one gets no comment"
P="$(newrepo)"
run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")" >/dev/null
assert_eq "fresh folder: exactly two lines" "$(printf "%s\n*" "$CRAFT_COMMENT")" "$(cat "$P/$REL/.gitignore")"
assert_eq "two newline-ended lines" "2" "$(wc -l < "$P/$REL/.gitignore" | tr -d ' ')"
run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")" >/dev/null
assert_eq "a second call leaves it as is" "2" "$(wc -l < "$P/$REL/.gitignore" | tr -d ' ')"
echo n > "$P/$REL/MEMORY.md"
assert_eq "the comment does not stop the file ignoring" "" "$(status "$P")"
P="$(newrepo)"; mkdir -p "$P/$REL"; printf 'keep.me\n' > "$P/$REL/.gitignore"
run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")" >/dev/null
assert_eq "existing file: only * appended, no comment" "$(printf 'keep.me\n*\n')" "$(cat "$P/$REL/.gitignore")"
P="$(newrepo)"; mkdir -p "$P/$REL"; : > "$P/$REL/.gitignore"
run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")" >/dev/null
assert_eq "existing empty file counts as existing: only *" "$(printf '*\n')" "$(cat "$P/$REL/.gitignore")"
P="$(newrepo)"; mkdir -p "$P/$REL"; printf '# craft keeps Wright'"'"'s memory out of git.\n*\n!MEMORY.md\n' > "$P/$REL/.gitignore"
run tool "$P" "$(call Write "$(fp "$P/$REL/MEMORY.md")" "$P")" >/dev/null
echo n > "$P/$REL/MEMORY.md"
assert_eq "comment plus a later ! rule: still ends ignored" "" "$(status "$P")"
P="$(newrepo)"; mkdir -p "$P/$REL"; printf '*\n!private.md\n' > "$P/$REL/.gitignore"
run tool "$P" "$(call Write "$(fp "$P/$REL/private.md")" "$P")" >/dev/null
echo secret > "$P/$REL/private.md"
assert_eq "a ! rule after * for another name: * is re-added last" "$(printf '*\n!private.md\n*')" "$(gi "$P")"
assert_eq "a ! rule after * for another name: the note is not staged" "" "$(status "$P")"

begin_test "the project's own ignore rules and root .gitignore are preserved"
P="$(newrepo)"; printf 'node_modules/\n' > "$P/.gitignore"; git -C "$P" add .gitignore; git -C "$P" commit -qm gi
run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")" >/dev/null
assert_eq "root .gitignore unchanged" "node_modules/" "$(cat "$P/.gitignore")"

# --- scoping -----------------------------------------------------------------------
begin_test "other agents' memory folders and other .claude folders are never touched"
P="$(newrepo)"
assert_eq "other agent's folder" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/.claude/agent-memory-local/craft-other/MEMORY.md")" "$P")")"
assert_eq "shared memory folder" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/.claude/agent-memory/craft-wright/MEMORY.md")" "$P")")"
assert_eq "nothing created" "no" "$([ -e "$P/.claude" ] && echo yes || echo no)"

# --- fail closed ---------------------------------------------------------------------
begin_test "git already tracks a file in the folder: refused, and nothing is written"
P="$(newrepo)"; mkdir -p "$P/$REL"; echo old > "$P/$REL/MEMORY.md"; git -C "$P" add -f "$REL/MEMORY.md"; git -C "$P" commit -qm tracked
assert_eq "Write refused" "$DENY" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/new.md")" "$P")")"
assert_eq ".gitignore is written first and the tracked file is left alone" "*|old" "$(gi "$P")|$(cat "$P/$REL/MEMORY.md")"
assert_eq "a normal write elsewhere passes" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/src/x.ts")" "$P" craft:wright w1)")"
assert_eq "Wright Bash naming the folder refused" "$DENY" "$(run tool "$P" "$(call Bash "$(cmd "echo x > $REL/n.md")" "$P" craft:wright w1)")"
assert_eq "the user's own Bash (git rm --cached) is not refused" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd "git rm -r --cached $REL")" "$P")")"
assert_eq "the reason says how to untrack" "yes" "$(printf '{"tool_name":"Write","tool_input":{"file_path":"%s"},"cwd":"%s"}' "$P/$REL/n.md" "$P" | CLAUDE_PROJECT_DIR="$P" "$GATE" tool | grep -q 'git rm -r --cached' && echo yes || echo no)"

begin_test "a .gitignore that cannot be ensured refuses the memory write only"
P="$(newrepo)"; mkdir -p "$P/$REL/.gitignore"
assert_eq ".gitignore is a folder: refused" "$DENY" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")")"
assert_eq "other writes pass" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/src/a.ts")" "$P" craft:wright w1)")"
P="$(newrepo)"; mkdir -p "$P/$REL"; ln -s "$BASE/elsewhere" "$P/$REL/.gitignore"
assert_eq ".gitignore is a symlink: refused" "$DENY" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")")"
assert_eq "the link target was not written" "no" "$([ -e "$BASE/elsewhere" ] && echo yes || echo no)"
P="$(newrepo)"; mkdir -p "$P/.claude"; chmod 555 "$P/.claude"
assert_eq "folder cannot be created: refused" "$DENY" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")")"
chmod 755 "$P/.claude"

begin_test "a write to the folder's own .gitignore is refused"
P="$(newrepo)"
assert_eq "Write" "$DENY" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/.gitignore")" "$P")")"
assert_eq "Edit" "$DENY" "$(run tool "$P" "$(call Edit "$(fp "$P/$REL/.gitignore")" "$P")")"

begin_test "python3 missing or the input unreadable holds only writes to Wright's memory"
P="$(newrepo)"
assert_eq "folder write held with no python3" "rc=2|out=" "$(run_nopython tool "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")")"
assert_eq "hold says why" "yes" "$(grep -q 'needs python3' "$BASE/err" && echo yes || echo no)"
assert_eq "not-JSON input naming both the memory area and the folder is held" "rc=2|out=" "$(run tool "$P" "agent-memory-local/craft-wright but not json")"
assert_eq "not-JSON input naming only the folder passes" "$SILENT" "$(run tool "$P" "craft-wright but not json")"
assert_eq "an unrelated call is not held" "$SILENT" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'git status')" "$P")")"
assert_eq "ls, no python3" "$SILENT" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'ls')" "$P")")"
assert_eq "main-session Bash that only mentions craft-wright, no python3" "$SILENT" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'git log --grep craft-wright')" "$P")")"
assert_eq "main-session Write whose text mentions craft-wright, no python3" "$SILENT" "$(run_nopython tool "$P" "$(call Write "$(jq -nc --arg p "$P/notes.md" '{file_path:$p,content:"craft-wright"}')" "$P")")"
assert_eq "main-session Write whose text names both craft:wright and craft-wright, no python3" "$SILENT" "$(run_nopython tool "$P" "$(call Write "$(jq -nc --arg p "$P/notes.md" '{file_path:$p,content:"craft:wright craft-wright"}')" "$P")")"
assert_eq "main-session Bash commit message naming both, no python3" "$SILENT" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'git commit -m "docs: craft:wright keeps notes in craft-wright folder"')" "$P")")"
assert_eq "main-session Write quoting Wright's agent field and the folder name, no python3" "$SILENT" "$(run_nopython tool "$P" "$(call Write "$(jq -nc --arg p "$P/notes.md" '{file_path:$p,content:"\"agent_type\":\"craft:wright\" craft-wright"}')" "$P")")"
assert_eq "Wright's call with a space after the colon in agent_type, naming the memory area, no python3" "rc=2|out=" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'cd .claude/agent-memory-local')" "$P" craft:wright w1 | sed 's/"agent_type":/"agent_type": /')")"
assert_eq "another agent saving its own memory, no python3" "$SILENT" "$(run_nopython tool "$P" "$(call Write "$(fp "$P/.claude/agent-memory-local/helper/MEMORY.md")" "$P" helper h1)")"
assert_eq "another agent saving its own memory, python3 present" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/.claude/agent-memory-local/helper/MEMORY.md")" "$P" helper h1)")"
assert_eq "Wright writing its own folder, no python3" "rc=2|out=" "$(run_nopython tool "$P" "$(call Write "$(fp "$P/$REL/MEMORY.md")" "$P" craft:wright w1)")"
assert_eq "main session writing into the folder, no python3" "rc=2|out=" "$(run_nopython tool "$P" "$(call Write "$(fp "$P/$REL/MEMORY.md")" "$P")")"
assert_eq "Wright's split-path write in one command, no python3" "rc=2|out=" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'cd .claude/agent-memory-local && echo x >> craft-wright/MEMORY.md')" "$P" craft:wright w1)")"
assert_eq "Wright's split path across two calls, second call, no python3" "rc=2|out=" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'echo x >> craft-wright/MEMORY.md')" "$P" craft:wright w1)")"
MISSING="$BASE/nopy"; mkdir -p "$MISSING/hooks/scripts"; cp "$SRC/wright-memory-gate.sh" "$MISSING/hooks/scripts/"
run_nopy_file() { # the gate with no wright-memory-gate.py beside it
  local rc
  printf '%s' "$2" | CLAUDE_PROJECT_DIR="$1" "$MISSING/hooks/scripts/wright-memory-gate.sh" tool >/dev/null 2>&1; rc=$?
  printf 'rc=%s|out=' "$rc"
}
assert_eq "program missing: a folder write is held" "rc=2|out=" "$(run_nopy_file "$P" "$(call Write "$(fp "$P/$REL/a.md")" "$P")")"
assert_eq "program missing: a call that only mentions craft-wright passes" "$SILENT" "$(run_nopy_file "$P" "$(call Bash "$(cmd 'git log --grep craft-wright')" "$P")")"

# --- Bash --------------------------------------------------------------------------
begin_test "a Wright Bash command naming the folder protects it first; other callers and commands are left alone"
P="$(newrepo)"
assert_eq "Wright echo into the folder passes" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd "mkdir -p $REL && echo x > $REL/MEMORY.md")" "$P" craft:wright w1)")"
assert_eq "gitignore made before the command ran" "*" "$(gi "$P")"
P="$(newrepo)"
run tool "$P" "$(call Bash "$(cmd "cp /tmp/n.md $P/$REL/n.md")" "$P" craft:wright w1)" >/dev/null
assert_eq "absolute path form" "*" "$(gi "$P")"
P="$(newrepo)"
assert_eq "main session Bash naming the folder" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd "ls $REL")" "$P")")"
assert_eq "main session Bash creates nothing" "no" "$([ -e "$P/.claude" ] && echo yes || echo no)"
assert_eq "Wright Bash that only mentions the name passes, after protecting" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd 'npm test # craft-wright')" "$P" craft:wright w1)")"
assert_eq "folder protected" "*" "$(gi "$P")"

begin_test "a split-path Wright shell command (cd, then a relative name) is checked like the full path"
SPLIT="cd .claude/agent-memory-local && echo FALCON >> craft-wright/MEMORY.md"
P="$(newrepo)"; mkdir -p "$P/$REL"; echo old > "$P/$REL/MEMORY.md"; git -C "$P" add -f "$REL/MEMORY.md"; git -C "$P" commit -qm tracked
assert_eq "tracked folder: refused" "$DENY" "$(run tool "$P" "$(call Bash "$(cmd "$SPLIT")" "$P" craft:wright a1)")"
assert_eq "tracked folder: the ignore file is in place, the command still refused" "*" "$(gi "$P")"
assert_eq "only the folder name, no craft-wright: refused too" "$DENY" "$(run tool "$P" "$(call Bash "$(cmd 'cd .claude/AGENT-MEMORY-LOCAL && ls')" "$P" craft:wright a1)")"
assert_eq "main session, same command: untouched" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd "$SPLIT")" "$P")")"
P="$(newrepo)"
assert_eq "untracked folder: allowed" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd "$SPLIT")" "$P" craft:wright a1)")"
assert_eq "untracked folder: .gitignore present before the command runs" "*" "$(gi "$P")"
echo FALCON >> "$P/$REL/MEMORY.md"
assert_eq "status empty" "" "$(status "$P")"
assert_eq "no python3 holds a command that names agent-memory-local" "rc=2|out=" "$(run_nopython tool "$P" "$(call Bash "$(cmd 'cd .claude/agent-memory-local')" "$P" craft:wright a1)")"

begin_test "an ordinary Wright shell command is untouched"
P="$(newrepo)"
assert_eq "npm test" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd 'npm test && git status')" "$P" craft:wright a1)")"
assert_eq "nothing created" "no" "$([ -e "$P/.claude" ] && echo yes || echo no)"

begin_test "a different cwd: protection covers both the launch folder and the cwd"
P="$(newrepo)"; mkdir -p "$P/packages/web"
SUB="$P/packages/web"
run start "$SUB" "$(jq -nc --arg c "$SUB" '{agent_type:"craft:wright",agent_id:"w1",cwd:$c}')" >/dev/null
assert_eq "launch folder in a repo subfolder: gitignore lands there" "*" "$(gi "$SUB")"
echo n > "$SUB/$REL/MEMORY.md"
assert_eq "status from the repo root is empty" "" "$(status "$P")"
assert_eq "status from the subfolder is empty" "" "$(git -C "$SUB" -c core.excludesFile=/dev/null status --porcelain -uall)"
assert_eq "root has no memory folder of its own" "no" "$([ -e "$P/.claude" ] && echo yes || echo no)"
assert_eq "Write by path from the subfolder passes" "$SILENT" "$(run tool "$SUB" "$(call Write "$(fp "$SUB/$REL/MEMORY.md")" "$SUB" craft:wright w1)")"
P="$(newrepo)"; mkdir -p "$P/packages/web"
assert_eq "launched at the root, Wright cd'd into the subfolder: allowed" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd 'echo x >> craft-wright/MEMORY.md')" "$P/packages/web" craft:wright w1)")"
assert_eq "root folder protected" "*" "$(gi "$P")"
assert_eq "cwd folder protected too" "*" "$(gi "$P/packages/web")"
P="$(newrepo)"; mkdir -p "$P/packages/web/$REL"; echo old > "$P/packages/web/$REL/MEMORY.md"; git -C "$P" add -f "packages/web/$REL/MEMORY.md"; git -C "$P" commit -qm t
assert_eq "tracked memory in the cwd's folder: refused" "$DENY" "$(run tool "$P" "$(call Bash "$(cmd 'echo x >> craft-wright/MEMORY.md')" "$P/packages/web" craft:wright w1)")"

# --- SubagentStart --------------------------------------------------------------------
begin_test "SubagentStart for craft:wright protects the folder before any write; other agents do nothing"
P="$(newrepo)"
assert_eq "other agent" "$SILENT" "$(run start "$P" "$(jq -nc --arg c "$P" '{hook_event_name:"SubagentStart",agent_type:"craft:implementer",agent_id:"a1",cwd:$c}')")"
assert_eq "other agent: nothing created" "no" "$([ -e "$P/.claude" ] && echo yes || echo no)"
assert_eq "wright" "$SILENT" "$(run start "$P" "$(jq -nc --arg c "$P" '{hook_event_name:"SubagentStart",agent_type:"craft:wright",agent_id:"a2",cwd:$c}')")"
assert_eq "gitignore made" "*" "$(gi "$P")"
echo n > "$P/$REL/MEMORY.md"
assert_eq "a write that bypasses the hooks is still ignored" "" "$(status "$P")"
P="$(newrepo)"
run start "" "$(jq -nc --arg c "$P" '{agent_type:"craft:wright",agent_id:"a3",cwd:$c}')" >/dev/null
assert_eq "falls back to cwd without CLAUDE_PROJECT_DIR" "*" "$(gi "$P")"
P="$(newrepo)"; mkdir -p "$P/$REL"; echo old > "$P/$REL/MEMORY.md"; git -C "$P" add -f "$REL/MEMORY.md"; git -C "$P" commit -qm tracked
assert_eq "tracked memory: start still lets Wright run" "$SILENT" "$(run start "$P" "$(jq -nc --arg c "$P" '{agent_type:"craft:wright",agent_id:"a4",cwd:$c}')")"
assert_eq "tracked memory: the ignore file is in place" "*" "$(gi "$P")"
P="$(newrepo)"
assert_eq "no python3: start never blocks" "$SILENT" "$(run_nopython start "$P" "$(jq -nc --arg c "$P" '{agent_type:"craft:wright",agent_id:"a5",cwd:$c}')")"

begin_test "outside a git repository the .gitignore is still made and writes pass"
D="$BASE/plain"; mkdir -p "$D"
assert_eq "passes" "$SILENT" "$(run tool "$D" "$(call Write "$(fp "$D/$REL/a.md")" "$D")")"
assert_eq "gitignore made" "*" "$(gi "$D")"

# --- separate sessions ---------------------------------------------------------------
begin_test "slow git: the .gitignore exists before any git call, the call is refused inside the hook budget, start never blocks"
FAKE="$BASE/fakebin"; mkdir -p "$FAKE"
REALGIT="$(command -v git)"
printf '#!/bin/bash\nsleep 4\nexec "%s" "$@"\n' "$REALGIT" > "$FAKE/git"; chmod +x "$FAKE/git"
P="$(newrepo)"
T0=$SECONDS
OUT="$(printf '%s' "$(call Write "$(fp "$P/$REL/a.md")" "$P")" | CLAUDE_PROJECT_DIR="$P" PATH="$FAKE:$PATH" "$GATE" tool 2>/dev/null | jq -r .hookSpecificOutput.permissionDecision)"
T1=$((SECONDS - T0))
assert_eq "memory write refused when git runs out of time" "deny" "$OUT"
assert_eq "finished inside the 10-second hook budget" "yes" "$([ "$T1" -lt 10 ] && echo yes || echo no)"
assert_eq ".gitignore was already written" "*" "$(gi "$P")"
P="$(newrepo)"
OUT="$(printf '%s' "$(jq -nc --arg c "$P" '{agent_type:"craft:wright",agent_id:"s1",cwd:$c}')" | CLAUDE_PROJECT_DIR="$P" PATH="$FAKE:$PATH" "$GATE" start 2>/dev/null; echo "rc=$?")"
assert_eq "SubagentStart under slow git does not block" "rc=0" "$OUT"
assert_eq "SubagentStart still left the .gitignore" "*" "$(gi "$P")"

begin_test "a Wright shell command protects nothing outside the project folder; inside it the cwd still counts"
P="$(newrepo)"; mkdir -p "$P/packages/web"; OTHER="$(mktemp -d "$BASE/o.XXXXXX")"
assert_eq "read-only command naming the folder, cwd inside the project" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd 'git log --grep=craft-wright')" "$P/packages/web" craft:wright w1)")"
assert_eq "cwd inside the project is still protected" "*" "$(gi "$P/packages/web")"
assert_eq "cwd outside the project" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd 'git log --grep=craft-wright')" "$OTHER" craft:wright w1)")"
assert_eq "absolute path in another project" "$SILENT" "$(run tool "$P" "$(call Bash "$(cmd "cat $OTHER/$REL/MEMORY.md")" "$P" craft:wright w1)")"
assert_eq "nothing created outside the project" "0" "$(find "$OTHER" -name .gitignore | wc -l | tr -d ' ')"
assert_eq "an absolute path inside the project is protected" "*" "$(gi "$P")"
P="$(newrepo)"; mkdir -p "$P/packages/web"
run tool "$P" "$(call Bash "$(cmd "cat $P/packages/web/$REL/MEMORY.md")" "$P" craft:wright w1)" >/dev/null
assert_eq "an absolute path in a project subfolder is protected" "*" "$(gi "$P/packages/web")"

begin_test "git runs with English messages: a translated git is still told apart from a failure"
# A fake git that answers in German unless LC_ALL=C and LANGUAGE=C are set.
printf '#!/bin/bash\nif [ "$LC_ALL" = C ] && [ "$LANGUAGE" = C ]; then echo "fatal: not a git repository" >&2; else echo "fatal: kein Git-Repository" >&2; fi\nexit 128\n' > "$FAKE/git"
D="$BASE/plain2"; mkdir -p "$D"
assert_eq "non-repo with a locale-sensitive git: write passes" "$SILENT" "$(printf '%s' "$(call Write "$(fp "$D/$REL/a.md")" "$D")" | CLAUDE_PROJECT_DIR="$D" LC_ALL=de_DE.UTF-8 LANGUAGE=de PATH="$FAKE:$PATH" "$GATE" tool 2>/dev/null | { read -r l; printf 'rc=0|out=%s' "$l"; })"
assert_eq "gitignore made" "*" "$(gi "$D")"

begin_test "a folder left by an earlier session keeps its protection across new sessions"
P="$(newrepo)"
run start "$P" "$(jq -nc --arg c "$P" '{agent_type:"craft:wright",agent_id:"s1",cwd:$c}')" >/dev/null
echo "session one" > "$P/$REL/MEMORY.md"
run start "$P" "$(jq -nc --arg c "$P" '{agent_type:"craft:wright",agent_id:"s2",cwd:$c}')" >/dev/null
assert_eq "second session: gitignore still just *" "*" "$(gi "$P")"
assert_eq "second session: memory still readable" "session one" "$(cat "$P/$REL/MEMORY.md")"
assert_eq "second session write passes" "$SILENT" "$(run tool "$P" "$(call Write "$(fp "$P/$REL/MEMORY.md")" "$P" craft:wright s2)")"
assert_eq "status clean" "" "$(status "$P")"

# --- wiring --------------------------------------------------------------------------
begin_test "hooks.json wires the gate for SubagentStart and PreToolUse; the script is executable"
assert_eq "executable" "yes" "$([ -x "$SRC/wright-memory-gate.sh" ] && echo yes || echo no)"
assert_eq "SubagentStart entry runs start mode" "1" \
  "$(jq '[.hooks.SubagentStart[] | .hooks[] | select(.command == "\"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/wright-memory-gate.sh\" start" and .timeout == 10)] | length' "$HOOKS_JSON")"
assert_eq "PreToolUse entry runs tool mode on every tool that can write into the folder" "1" \
  "$(jq '[.hooks.PreToolUse[] | select(.matcher == "Write|Edit|MultiEdit|NotebookEdit|Bash") | .hooks[] | select(.command == "\"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/wright-memory-gate.sh\" tool" and .timeout == 10)] | length' "$HOOKS_JSON")"

finish_tests "test-wright-memory-gate"

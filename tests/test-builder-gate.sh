#!/bin/bash
# test-builder-gate.sh - Coverage for the hook that keeps the background builder
# behind /craft:story-implement (hooks/scripts/builder-gate.sh): refuses the builder
# skill, a Read of its installed file and a shell command naming its installed
# folder, from every caller that is not a Wright subagent.
#
# Each case runs the gate from a fixture plugin root built under mktemp, so the
# "installed" builder file is one the test controls.
# Usage: bash tests/test-builder-gate.sh

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

SRC="$SCRIPTS_DIR"
HOOKS_JSON="$PLUGIN_ROOT/hooks/hooks.json"

SKILL_TEXT="craft:story-build runs only inside Wright, the background builder that /craft:story-implement launches. Do not run it or follow it another way. Tell the user to run /craft:story-implement, which builds the story in the background and reports back."
READ_TEXT="This file is the background builder's own flow, and it runs only inside Wright, which /craft:story-implement launches. Do not follow it by hand. Tell the user to run /craft:story-implement, which builds the story in the background and reports back."
HELD_TEXT="The background builder's gate could not check this call, so it is held. Tell the user /craft:story-implement needs python3 to build a story."

BASE="$(mktemp -d)"
trap 'rm -rf "$BASE"' EXIT
BASE="$(cd "$BASE" && pwd -P)"

# Fixture plugin root with both scripts and an installed builder file.
ROOT="$BASE/plug"
mkdir -p "$ROOT/hooks/scripts" "$ROOT/skills/story-build/references"
cp "$SRC/builder-gate.sh" "$SRC/builder-gate.py" "$ROOT/hooks/scripts/"
echo "builder flow" > "$ROOT/skills/story-build/SKILL.md"
echo "rules" > "$ROOT/skills/story-build/references/story-done.md"
GATE="$ROOT/hooks/scripts/builder-gate.sh"

# A clean personal and project skills area, so the bare-name rule starts unshadowed.
CFG="$BASE/cfg"; PROJ="$BASE/proj"
mkdir -p "$CFG/skills" "$PROJ/.claude/skills"
export CLAUDE_CONFIG_DIR="$CFG" CLAUDE_PROJECT_DIR="$PROJ"

# An empty folder as PATH: no python3, and nothing else but shell builtins.
EMPTY="$BASE/empty"; mkdir -p "$EMPTY"

# run_gate <script> <json> [agent fields json] - prints stdout, then "|rc=N|err=..."
run_gate() {
  local script="$1" input="$2" out err rc
  err="$BASE/stderr"
  out="$(printf '%s' "$input" | "$script" 2>"$err")"; rc=$?
  [ -z "$out" ] || out="$(printf '%s' "$out" | jq -c .)"
  printf '%s|rc=%s|err=%s' "$out" "$rc" "$(cat "$err")"
}
run_gate_nopython() {
  local script="$1" input="$2" out err rc
  err="$BASE/stderr"
  out="$(printf '%s' "$input" | PATH="$EMPTY" /bin/bash "$script" 2>"$err")"; rc=$?
  [ -z "$out" ] || out="$(printf '%s' "$out" | jq -c .)"
  printf '%s|rc=%s|err=%s' "$out" "$rc" "$(cat "$err")"
}

# call <tool> <tool_input json> [agent_type] [agent_id] - the hook input
call() {
  local tool="$1" ti="$2" at="${3:-}" aid="${4:-}"
  jq -nc --arg t "$tool" --argjson ti "$ti" --arg at "$at" --arg aid "$aid" --arg cwd "$BASE" \
    '{tool_name:$t, tool_input:$ti, cwd:$cwd}
     + (if $at != "" then {agent_type:$at} else {} end)
     + (if $aid != "" then {agent_id:$aid} else {} end)'
}
skill_in() { jq -nc --arg s "$1" '{skill:$s}'; }
read_in() { jq -nc --arg p "$1" '{file_path:$p}'; }
bash_in() { jq -nc --arg c "$1" '{command:$c}'; }

deny_json() { # the exact deny line for a reason text
  jq -nc --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
}
DENY_SKILL="$(deny_json "$SKILL_TEXT")|rc=0|err="
DENY_READ="$(deny_json "$READ_TEXT")|rc=0|err="
SILENT="|rc=0|err="
HELD="|rc=2|err=$HELD_TEXT"

g() { run_gate "$GATE" "$1"; }

# --- Skill calls ----------------------------------------------------------------
begin_test "main session Skill craft:story-build is refused with the exact Skill text"
assert_eq "no agent fields" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in craft:story-build)")")"

begin_test "a Wright subagent running craft:story-build passes with no output"
assert_eq "craft:wright with an agent id" "$SILENT" "$(g "$(call Skill "$(skill_in craft:story-build)" craft:wright agent-1)")"

begin_test "agent_type craft:wright with no agent_id is refused"
assert_eq "the --agent case" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in craft:story-build)" craft:wright)")"

begin_test "an empty or non-text agent_id is refused"
assert_eq "empty string id" "$DENY_SKILL" "$(g '{"tool_name":"Skill","tool_input":{"skill":"craft:story-build"},"agent_type":"craft:wright","agent_id":""}')"
assert_eq "numeric id" "$DENY_SKILL" "$(g '{"tool_name":"Skill","tool_input":{"skill":"craft:story-build"},"agent_type":"craft:wright","agent_id":7}')"
assert_eq "null id" "$DENY_SKILL" "$(g '{"tool_name":"Skill","tool_input":{"skill":"craft:story-build"},"agent_type":"craft:wright","agent_id":null}')"

begin_test "craft:implementer and general-purpose subagents are refused"
assert_eq "implementer" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in craft:story-build)" craft:implementer agent-2)")"
assert_eq "general-purpose" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in craft:story-build)" general-purpose agent-3)")"

begin_test "name forms: refused and passing"
assert_eq "/craft:story-build" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in /craft:story-build)")")"
assert_eq "padded and upper-case" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in '  Craft:Story-Build ')")")"
assert_eq "bare story-build, no own skill" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in story-build)")")"
assert_eq "/story-build, no own skill" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in /story-build)")")"
assert_eq "craft:story-implement passes" "$SILENT" "$(g "$(call Skill "$(skill_in craft:story-implement)")")"
assert_eq "other:story-build passes" "$SILENT" "$(g "$(call Skill "$(skill_in other:story-build)")")"
assert_eq "craft:plan-chunks passes" "$SILENT" "$(g "$(call Skill "$(skill_in craft:plan-chunks)")")"

begin_test "bare story-build passes when the person has a skill by that name; craft:story-build is still refused"
mkdir -p "$CFG/skills/story-build"; echo x > "$CFG/skills/story-build/SKILL.md"
assert_eq "personal skill: bare passes" "$SILENT" "$(g "$(call Skill "$(skill_in story-build)")")"
assert_eq "personal skill: craft:story-build refused" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in craft:story-build)")")"
rm -rf "$CFG/skills/story-build"
mkdir -p "$PROJ/.claude/skills/story-build"; echo x > "$PROJ/.claude/skills/story-build/SKILL.md"
assert_eq "project skill: bare passes" "$SILENT" "$(g "$(call Skill "$(skill_in story-build)")")"
assert_eq "project skill: craft:story-build refused" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in craft:story-build)")")"
rm -rf "$PROJ/.claude/skills/story-build"
assert_eq "skill folder gone: bare refused again" "$DENY_SKILL" "$(g "$(call Skill "$(skill_in story-build)")")"

begin_test "the name under a field other than skill is still caught"
assert_eq "{name: craft:story-build}" "$DENY_SKILL" "$(g "$(call Skill '{"name":"craft:story-build"}')")"

begin_test "a call's arguments are not the skill: a story named like the builder starts through the coordinator"
assert_eq "story-implement, args craft:story-build" "$SILENT" "$(g "$(call Skill '{"skill":"craft:story-implement","args":"craft:story-build"}')")"
assert_eq "story-implement, args story-build" "$SILENT" "$(g "$(call Skill '{"skill":"craft:story-implement","args":"story-build"}')")"
assert_eq "Wright, craft:story-build, args story-implement" "$SILENT" "$(g "$(call Skill '{"skill":"craft:story-build","args":"story-implement"}' craft:wright agent-1)")"
assert_eq "craft:story-build with args is still refused" "$DENY_SKILL" "$(g "$(call Skill '{"skill":"craft:story-build","args":"my-story"}')")"

# --- Read -----------------------------------------------------------------------
INSTALLED="$ROOT/skills/story-build/SKILL.md"
begin_test "main-session Read of the builder file is refused with the exact Read text; Wright's Read passes"
assert_eq "main session" "$DENY_READ" "$(g "$(call Read "$(read_in "$INSTALLED")")")"
assert_eq "wright" "$SILENT" "$(g "$(call Read "$(read_in "$INSTALLED")" craft:wright agent-1)")"

begin_test "a symlink to the builder file, a relative path with cwd, and a path through .. are refused"
ln -s "$INSTALLED" "$BASE/story-build-link.md"
assert_eq "symlink" "$DENY_READ" "$(g "$(call Read "$(read_in "$BASE/story-build-link.md")")")"
assert_eq "relative path joined to cwd" "$DENY_READ" "$(g "$(call Read "$(read_in "plug/skills/story-build/SKILL.md")")")"
assert_eq "through .." "$DENY_READ" "$(g "$(call Read "$(read_in "$ROOT/hooks/../skills/story-build/SKILL.md")")")"

begin_test "an upper-case variant of the path is refused on a case-insensitive file system"
if [ -e "$BASE/PLUG/SKILLS/STORY-BUILD/SKILL.MD" ]; then
  assert_eq "upper-case path" "$DENY_READ" "$(g "$(call Read "$(read_in "$BASE/PLUG/SKILLS/STORY-BUILD/SKILL.MD")")")"
else
  echo "  SKIP: file system is case-sensitive"
fi

begin_test "Read of references/story-done.md passes, and so does a copy of SKILL.md at another path"
assert_eq "story-done.md" "$SILENT" "$(g "$(call Read "$(read_in "$ROOT/skills/story-build/references/story-done.md")")")"
cp "$INSTALLED" "$BASE/copy-of-builder.md"
assert_eq "copy elsewhere" "$SILENT" "$(g "$(call Read "$(read_in "$BASE/copy-of-builder.md")")")"

begin_test "a Read naming a story-build/SKILL.md that does not exist passes"
assert_eq "missing file" "$SILENT" "$(g "$(call Read "$(read_in "$BASE/nowhere/skills/story-build/SKILL.md")")")"

# --- Cost and failure -----------------------------------------------------------
begin_test "a call whose input has no story-build passes with python3 off PATH"
assert_eq "plain Read" "$SILENT" "$(run_gate_nopython "$GATE" "$(call Read "$(read_in /tmp/x.txt)")")"

begin_test "a builder call with python3 off PATH is refused with exit 2 and the held text on stderr"
assert_eq "Skill call, no python3" "$HELD" "$(run_gate_nopython "$GATE" "$(call Skill "$(skill_in craft:story-build)")")"

begin_test "input that is not JSON but contains story-build is refused"
assert_eq "plain text" "$HELD" "$(g 'craft:story-build please')"
assert_eq "JSON array" "$HELD" "$(g '["craft:story-build"]')"
assert_eq "truncated JSON" "$HELD" "$(g '{"tool_name":"Skill","tool_input":{"skill":"craft:story-build"')"

begin_test "a missing builder-gate.py with story-build in the input is held"
BROKEN="$BASE/broken"; mkdir -p "$BROKEN/hooks/scripts"; cp "$SRC/builder-gate.sh" "$BROKEN/hooks/scripts/"
assert_eq "no .py beside the script" "$HELD" "$(run_gate "$BROKEN/hooks/scripts/builder-gate.sh" "$(call Skill "$(skill_in craft:story-build)")")"

# --- Bash -----------------------------------------------------------------------
begin_test "main-session Bash cat of the installed builder path is refused with the Read text"
assert_eq "cat <abs>" "$DENY_READ" "$(g "$(call Bash "$(bash_in "cat $INSTALLED")")")"

begin_test "main-session Bash grep of the installed builder path is refused"
assert_eq "grep -n Questions <abs>" "$DENY_READ" "$(g "$(call Bash "$(bash_in "grep -n Questions $INSTALLED")")")"

begin_test "main-session Bash naming the plugin-root variable forms is refused"
assert_eq '${CLAUDE_PLUGIN_ROOT}/.../SKILL.md' "$DENY_READ" "$(g "$(call Bash "$(bash_in 'cat ${CLAUDE_PLUGIN_ROOT}/skills/story-build/SKILL.md')")")"
assert_eq '$CLAUDE_PLUGIN_ROOT/.../ (folder)' "$DENY_READ" "$(g "$(call Bash "$(bash_in 'ls $CLAUDE_PLUGIN_ROOT/skills/story-build/')")")"
assert_eq 'quoted, folder at the end' "$DENY_READ" "$(g "$(call Bash "$(bash_in 'ls "$CLAUDE_PLUGIN_ROOT/skills/story-build"')")")"
assert_eq 'followed by ;' "$DENY_READ" "$(g "$(call Bash "$(bash_in 'ls $CLAUDE_PLUGIN_ROOT/skills/story-build; true')")")"

begin_test "a Bash command naming the installed path through a symlinked plugin root, and through its ~/ form, is refused"
ln -s "$ROOT" "$BASE/plug-link"
assert_eq "gate started through the symlink, command names the real path" "$DENY_READ" \
  "$(run_gate "$BASE/plug-link/hooks/scripts/builder-gate.sh" "$(call Bash "$(bash_in "cat $ROOT/skills/story-build/SKILL.md")")")"
assert_eq "gate started through the symlink, command names the symlink path" "$DENY_READ" \
  "$(run_gate "$BASE/plug-link/hooks/scripts/builder-gate.sh" "$(call Bash "$(bash_in "cat $BASE/plug-link/skills/story-build/SKILL.md")")")"
HOMEROOT="$HOME/.craft-builder-gate-test-$$"
mkdir -p "$HOMEROOT/hooks/scripts" "$HOMEROOT/skills/story-build"
cp "$SRC/builder-gate.sh" "$SRC/builder-gate.py" "$HOMEROOT/hooks/scripts/"
echo x > "$HOMEROOT/skills/story-build/SKILL.md"
assert_eq "~/ form" "$DENY_READ" \
  "$(run_gate "$HOMEROOT/hooks/scripts/builder-gate.sh" "$(call Bash "$(bash_in "cat ~/.craft-builder-gate-test-$$/skills/story-build/SKILL.md")")")"
rm -rf "$HOMEROOT"

begin_test "Wright's Bash cat of the installed builder path passes with no output"
assert_eq "wright cat" "$SILENT" "$(g "$(call Bash "$(bash_in "cat $INSTALLED")" craft:wright agent-1)")"

begin_test "a Bash command naming only a working-tree copy passes"
assert_eq "relative working-tree path" "$SILENT" "$(g "$(call Bash "$(bash_in 'cat plugins/craft/skills/story-build/SKILL.md')")")"
assert_eq "this repo's absolute path" "$SILENT" "$(g "$(call Bash "$(bash_in "cat $REPO_ROOT/plugins/craft/skills/story-build/SKILL.md")")")"
assert_eq "a longer path that contains the plugin root" "$SILENT" "$(g "$(call Bash "$(bash_in "cat /elsewhere$ROOT/skills/story-build/SKILL.md")")")"

begin_test "a Bash command naming <plugin root>/skills/story-builder/x passes"
assert_eq "story-builder boundary" "$SILENT" "$(g "$(call Bash "$(bash_in "cat $ROOT/skills/story-builder/x")")")"

# Spellings a model writes by habit. The fixture root sits under $BASE, so HOME=$BASE
# makes $HOME/plug the same folder.
begin_test "main-session Bash naming the builder folder in a habitual spelling is refused; Wright's passes"
REL="${ROOT#$BASE/}"
for sp in \
  'quoted $CLAUDE_PLUGIN_ROOT|cat "$CLAUDE_PLUGIN_ROOT"/skills/story-build/SKILL.md' \
  'quoted ${CLAUDE_PLUGIN_ROOT}|cat "${CLAUDE_PLUGIN_ROOT}"/skills/story-build/SKILL.md' \
  "\$HOME|cat \$HOME/$REL/skills/story-build/SKILL.md" \
  "\${HOME}|cat \${HOME}/$REL/skills/story-build/SKILL.md" \
  "quoted \$HOME|cat \"\$HOME\"/$REL/skills/story-build/SKILL.md" \
  "&& after the folder|cd $ROOT/skills/story-build&&ls" \
  "> after the folder|ls $ROOT/skills/story-build>out" \
  "< after the folder|cat $ROOT/skills/story-build<in" \
  "backtick after the folder|echo \`ls $ROOT/skills/story-build\`" \
  "} after the folder|echo \${X:+$ROOT/skills/story-build}" \
  "mixed case folder|cat $ROOT/skills/Story-Build/SKILL.md" \
  "mixed case path|cat ${ROOT}/SKILLS/STORY-BUILD/skill.md" \
  "doubled slash|cat $ROOT/skills//story-build/SKILL.md" \
  "doubled slash in the root|cat $BASE//plug/skills/story-build/SKILL.md"; do
  label="${sp%%|*}"; cmd="${sp#*|}"
  assert_eq "main session, $label" "$DENY_READ" "$(HOME="$BASE" g "$(call Bash "$(bash_in "$cmd")")")"
  assert_eq "Wright, $label" "$SILENT" "$(HOME="$BASE" g "$(call Bash "$(bash_in "$cmd")" craft:wright agent-1)")"
done

begin_test "the limits stay open: a wildcard and cd then a relative path pass, as DESIGN.md lists"
assert_eq "wildcard folder" "$SILENT" "$(g "$(call Bash "$(bash_in "cat $ROOT/skills/story-b*/SKILL.md")")")"
assert_eq "cd to the plugin root, then a relative path" "$SILENT" "$(g "$(call Bash "$(bash_in "cd $ROOT && cat skills/story-build/SKILL.md")")")"
assert_eq "story-builder in a habitual spelling" "$SILENT" "$(HOME="$BASE" g "$(call Bash "$(bash_in "cat \"\$HOME\"/$REL/skills/Story-Builder/x&&ls")")")"
assert_eq "a working-tree copy with a doubled slash and mixed case" "$SILENT" "$(g "$(call Bash "$(bash_in "cat /elsewhere//plug/Skills/Story-Build/SKILL.md")")")"

begin_test "an unrelated Bash command passes with python3 off PATH"
assert_eq "git status" "$SILENT" "$(run_gate_nopython "$GATE" "$(call Bash "$(bash_in 'git status')")")"

begin_test "a main-session Bash command naming the installed path with python3 off PATH is refused with exit 2"
assert_eq "cat <abs>, no python3" "$HELD" "$(run_gate_nopython "$GATE" "$(call Bash "$(bash_in "cat $INSTALLED")")")"

# --- The coordinator inside Wright ------------------------------------------------
IMPLEMENT_TEXT="Wright runs the build with craft:story-build. craft:story-implement launches Wright and must never run inside it. Run craft:story-build on your story instead."
DENY_IMPLEMENT="$(deny_json "$IMPLEMENT_TEXT")|rc=0|err="

begin_test "Wright calling craft:story-implement is refused with the exact text; the main session calling it passes"
assert_eq "Wright, craft:story-implement" "$DENY_IMPLEMENT" "$(g "$(call Skill "$(skill_in craft:story-implement)" craft:wright agent-1)")"
assert_eq "Wright, /Craft:Story-Implement with spaces" "$DENY_IMPLEMENT" "$(g "$(call Skill "$(skill_in ' /Craft:Story-Implement ')" craft:wright agent-1)")"
assert_eq "Wright, bare story-implement" "$DENY_IMPLEMENT" "$(g "$(call Skill "$(skill_in story-implement)" craft:wright agent-1)")"
assert_eq "main session, craft:story-implement" "$SILENT" "$(g "$(call Skill "$(skill_in craft:story-implement)")")"
assert_eq "main session, bare story-implement" "$SILENT" "$(g "$(call Skill "$(skill_in story-implement)")")"
assert_eq "another subagent, craft:story-implement" "$SILENT" "$(g "$(call Skill "$(skill_in craft:story-implement)" craft:implementer agent-2)")"
assert_eq "Wright, craft:story-build still passes" "$SILENT" "$(g "$(call Skill "$(skill_in craft:story-build)" craft:wright agent-1)")"
assert_eq "Wright, craft:story-implementer is not the coordinator" "$SILENT" "$(g "$(call Skill "$(skill_in craft:story-implementer)" craft:wright agent-1)")"
assert_eq "Wright's Bash naming story-implement passes" "$SILENT" "$(g "$(call Bash "$(bash_in 'echo story-implement')" craft:wright agent-1)")"
assert_eq "no python3: an unrelated call passes" "$SILENT" "$(run_gate_nopython "$GATE" "$(call Bash "$(bash_in 'git status')")")"
assert_eq "no python3: Wright naming story-implement passes unchecked" "$SILENT" "$(run_gate_nopython "$GATE" "$(call Skill "$(skill_in craft:story-implement)" craft:wright agent-1)")"

begin_test "a call that only mentions story-implement passes with and without python3; one naming story-build is still held without it"
for name_case in \
  "git log --grep|$(call Bash "$(bash_in 'git log --grep story-implement')")" \
  "Read of story-implement SKILL.md|$(call Read "$(read_in "$BASE/skills/story-implement/SKILL.md")")" \
  "main session Skill craft:story-implement|$(call Skill "$(skill_in craft:story-implement)")"; do
  assert_eq "${name_case%%|*}, python3 present" "$SILENT" "$(g "${name_case#*|}")"
  assert_eq "${name_case%%|*}, no python3" "$SILENT" "$(run_gate_nopython "$GATE" "${name_case#*|}")"
done
assert_eq "ls, no python3" "$SILENT" "$(run_gate_nopython "$GATE" "$(call Bash "$(bash_in 'ls')")")"
assert_eq "story-build and story-implement together, no python3" "$HELD" "$(run_gate_nopython "$GATE" "$(call Bash "$(bash_in 'echo story-implement story-build')")")"
assert_eq "story-implement with the .py missing passes" "$SILENT" "$(run_gate "$BROKEN/hooks/scripts/builder-gate.sh" "$(call Skill "$(skill_in craft:story-implement)")")"

# --- Wiring ---------------------------------------------------------------------
begin_test "hooks.json has the Skill|Read|Bash entry with the quoted command and timeout 10, and the script is executable"
assert_eq "entry present" "1" \
  "$(jq '[.hooks.PreToolUse[] | select(.matcher == "Skill|Read|Bash") | .hooks[] | select(.command == "\"${CLAUDE_PLUGIN_ROOT}/hooks/scripts/builder-gate.sh\"" and .type == "command" and .timeout == 10)] | length' "$HOOKS_JSON")"
assert_eq "script is executable" "yes" "$([ -x "$SRC/builder-gate.sh" ] && echo yes || echo no)"

finish_tests "test-builder-gate"

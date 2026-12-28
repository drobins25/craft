#!/bin/bash
# test-write-gate-windows-paths.sh - The write gate under Windows path rules.
#
# Runs check-write-permission.py on any system the way Windows Python would see
# the world: paths go through Python's own Windows path code (ntpath), the
# session's folder is reported with backslashes, and file checks are answered
# from a temp folder that stands in for drive C:, matched without regard to
# letter case. It is a stand-in, not a Windows machine.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

HOOK="${GATE_HOOK:-$SCRIPTS_DIR/check-write-permission.py}"
WORK=$(mktemp -d)
WORK=$(cd "$WORK" && pwd -P)
DRIVE="$WORK/c"
RUNNER="$WORK/as-windows.py"

cat > "$RUNNER" <<'PY'
"""as-windows.py <hook> <drive folder> <git top|-> <cwd> <session id> <tool> <file>
Prints blocked or allowed. Exits 3 if the hook raised (on a real run that is an
allow; here it would hide a mistake)."""
import importlib.util, io, json, ntpath, os, posixpath, sys, types

hook, drive, top, cwd, sid, tool, file_path = sys.argv[1:8]
drive = posixpath.realpath(drive)


def real(p):
    """The folder or file on this system that a Windows path names."""
    p = ntpath.normpath(ntpath.join(cwd, p))
    here = drive
    for part in [x for x in p[2:].split("\\") if x]:
        names = os.listdir(here) if posixpath.isdir(here) else []
        match = [n for n in names if n.lower() == part.lower()]
        here = posixpath.join(here, match[0] if match else part)
    return here


def win(r):
    rel = posixpath.relpath(r, drive)
    return "C:\\" if rel == "." else "C:\\" + rel.replace("/", "\\")


path = types.SimpleNamespace(
    join=ntpath.join, dirname=ntpath.dirname, normpath=ntpath.normpath,
    normcase=ntpath.normcase, isabs=ntpath.isabs, expandvars=ntpath.expandvars,
    isfile=lambda p: posixpath.isfile(real(p)),
    isdir=lambda p: posixpath.isdir(real(p)),
    islink=lambda p: posixpath.islink(real(p)),
    realpath=lambda p: win(posixpath.realpath(real(p))),
)
windows = types.SimpleNamespace(
    path=path, sep="\\", getcwd=lambda: cwd, environ={"HOME": "C:\\Users\\me"},
)

spec = importlib.util.spec_from_file_location("gate", hook)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)
gate.os = windows
gate.open = lambda p, *a, **k: open(real(p), *a, **k)
gate._git_repo_root = lambda: None if top == "-" else top
# The project and its worktree are one repository; nothing else here is in git.
gate._git_checkout = lambda d: (
    (ntpath.normcase(ntpath.normpath(d)), "C:\\Users\\me\\proj\\.git")
    if ntpath.normcase(ntpath.normpath(d)) in (
        "c:\\users\\me\\proj", "c:\\users\\me\\proj-worktrees\\w")
    else None
)

sys.stdin = io.StringIO(json.dumps({
    "session_id": sid, "tool_name": tool,
    "tool_input": {"file_path": file_path}, "cwd": cwd,
}))
out = io.StringIO()
sys.stdout = out
try:
    gate.main()
except Exception as e:  # noqa: BLE001
    sys.stderr.write("the hook raised: %r\n" % (e,))
    sys.exit(3)
sys.stdout = sys.__stdout__
print("blocked" if '"deny"' in out.getvalue() else "allowed")
PY

# gate_says <cwd> <session id> <tool> <file> [git top]
gate_says() {
  (unset CRAFT_PROJECT_ROOT; python3 "$RUNNER" "$HOOK" "$DRIVE" "${5:--}" "$1" "$2" "$3" "$4")
}

PROJ='C:\Users\me\proj'

# Drive C: a project, a second project, a plain folder, a folder whose name
# starts like the project's, and a stray .craft above the home folder.
mkdir -p "$DRIVE/Users/me/proj/.craft/design" "$DRIVE/Users/me/proj/src" \
  "$DRIVE/Users/me/other/.craft" "$DRIVE/Users/me/other/src" \
  "$DRIVE/Users/me/plain" "$DRIVE/Users/me/project2" "$DRIVE/Users/.craft"
: > "$DRIVE/Users/me/proj/.craft/.global-state"
: > "$DRIVE/Users/me/proj/.craft/design/tokens.yaml"
: > "$DRIVE/Users/me/other/.craft/.global-state"
: > "$DRIVE/Users/.craft/.global-state"

echo "=== test-write-gate-windows-paths.sh ==="
echo ""

begin_test "No gate: a project file is blocked however Windows writes its path"
assert_eq "backslashes" "blocked" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\proj\src\app.ts')"
assert_eq "forward slashes" "blocked" "$(gate_says "$PROJ" s1 Edit 'C:/Users/me/proj/src/app.ts')"
assert_eq "other letter case" "blocked" "$(gate_says "$PROJ" s1 Edit 'c:\users\ME\proj\src\app.ts')"
assert_eq "relative, backslash" "blocked" "$(gate_says "$PROJ" s1 Edit 'src\app.ts')"
assert_eq "relative, forward slash" "blocked" "$(gate_says "$PROJ" s1 Write 'src/app.ts')"
assert_eq "session folder reported with a small drive letter" "blocked" "$(gate_says 'c:\Users\me\proj' s1 Edit 'C:\Users\me\proj\src\app.ts')"
assert_eq "session in a sub-folder" "blocked" "$(gate_says 'C:\Users\me\proj\src' s1 Edit 'app.ts')"
assert_eq "git names the repository top with forward slashes" "blocked" "$(gate_says 'C:\Users\me\proj\src' s1 Edit 'app.ts' 'C:/Users/me/proj')"
echo ""

begin_test "No gate: Craft's own files and Claude's own files stay writable"
assert_eq ".craft file, backslashes" "allowed" "$(gate_says "$PROJ" s1 Write 'C:\Users\me\proj\.craft\notes.md')"
assert_eq ".craft file, relative" "allowed" "$(gate_says "$PROJ" s1 Write '.craft\notes.md')"
assert_eq ".claude file" "allowed" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\proj\.claude\settings.json')"
assert_eq "Edit of the existing tokens file" "allowed" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\proj\.craft\design\tokens.yaml')"
assert_eq "Write over the existing tokens file" "blocked" "$(gate_says "$PROJ" s1 Write 'C:\Users\me\proj\.craft\design\tokens.yaml')"
echo ""

begin_test "No gate: a file outside the project is allowed"
assert_eq "a plain folder" "allowed" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\plain\a.ts')"
assert_eq "another Craft project" "allowed" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\other\src\a.ts')"
assert_eq "a folder whose name starts like the project's" "allowed" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\project2\a.ts')"
assert_eq "a stray .craft above the home folder makes no project" "allowed" "$(gate_says 'C:\Users' s1 Edit 'C:\Users\notes.txt')"
echo ""

begin_test "A gate file opens the project for the session that holds it"
mkdir -p "$DRIVE/Users/me/proj/.craft/.gate"
: > "$DRIVE/Users/me/proj/.craft/.gate/s1"
assert_eq "the holder writes" "allowed" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\proj\src\app.ts')"
assert_eq "the holder writes, relative path" "allowed" "$(gate_says "$PROJ" s1 Edit 'src\app.ts')"
assert_eq "another session does not" "blocked" "$(gate_says "$PROJ" s2 Edit 'C:\Users\me\proj\src\app.ts')"
rm -f "$DRIVE/Users/me/proj/.craft/.gate/s1"
echo ""

begin_test "dev_mode: true turns the gate off"
echo "dev_mode: true" > "$DRIVE/Users/me/proj/.craft/settings.yaml"
assert_eq "no gate, project file" "allowed" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\proj\src\app.ts')"
rm -f "$DRIVE/Users/me/proj/.craft/settings.yaml"
echo ""

begin_test "A worktree that links the project's .craft is under the same gate"
mkdir -p "$DRIVE/Users/me/proj-worktrees/w/src"
ln -s "$DRIVE/Users/me/proj/.craft" "$DRIVE/Users/me/proj-worktrees/w/.craft"
assert_eq "no gate: from the project, a worktree file" "blocked" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\proj-worktrees\w\src\a.ts')"
assert_eq "no gate: from the worktree, a project file" "blocked" "$(gate_says 'C:\Users\me\proj-worktrees\w' s1 Edit 'C:\Users\me\proj\src\app.ts')"
: > "$DRIVE/Users/me/proj/.craft/.gate/s1"
assert_eq "gate held: from the project, a worktree file" "allowed" "$(gate_says "$PROJ" s1 Edit 'C:\Users\me\proj-worktrees\w\src\a.ts')"
rm -f "$DRIVE/Users/me/proj/.craft/.gate/s1" "$DRIVE/Users/me/proj-worktrees/w/.craft"
echo ""

rm_tmp "$WORK"

finish_tests

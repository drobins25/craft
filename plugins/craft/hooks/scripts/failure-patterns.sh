#!/bin/bash
# failure-patterns.sh - The aggregated tool-failure patterns /craft:reflect reads.
#
# A finished story's knowledge gaps are aggregated into the folder it was built
# in (complete-story.sh runs aggregate-failures.py on its build folder): its
# cycle's, or the backlog's for a backlog story, which is built where it is. So
# reflect reads every such file, not one cycle's.
#
# Usage:
#   failure-patterns.sh list
#     One line per patterns file that holds at least one pattern, `<N> <path>`,
#     cycles first by folder name, then the backlog; then `total <sum>`. Prints
#     `total 0` outside a project. Exits 0.
#   failure-patterns.sh clear <file>...
#     Removes each named file, once reflect has processed it, but only a
#     `.failure-patterns.yaml` that sits directly in one of this project's cycle
#     folders or its backlog folder. Prints `cleared <path>` or `kept <path>: ...`
#     per file; exits 1 when any was kept.
#
# The project is CRAFT_PROJECT_ROOT, else the one find-workshop.sh finds.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ROOT=""
if [ -n "${CRAFT_PROJECT_ROOT:-}" ] && [ -d "${CRAFT_PROJECT_ROOT%/}/.craft" ]; then
  ROOT="${CRAFT_PROJECT_ROOT%/}"
else
  unset PROJECT_ROOT
  # shellcheck source=find-workshop.sh
  if source "$SCRIPT_DIR/find-workshop.sh" >/dev/null 2>&1 && [ -n "${PROJECT_ROOT:-}" ] && [ -d "${PROJECT_ROOT}.craft" ]; then
    ROOT="${PROJECT_ROOT%/}"
  fi
fi
[ -z "$ROOT" ] || ROOT="$(cd "$ROOT" && pwd -P)"
# The project's .craft as it really is on disk: a worktree's .craft can be a link
# to another folder, and a file's folder is compared resolved.
CRAFT=""
[ -z "$ROOT" ] || CRAFT="$(cd "$ROOT/.craft" && pwd -P)"

# The one rule list and clear share: a .failure-patterns.yaml directly in one of
# this project's cycle folders or its backlog folder.
is_pattern_file() { # <path>
  local f="$1" dir
  [ -n "$CRAFT" ] && [ "$(basename "$f")" = ".failure-patterns.yaml" ] || return 1
  dir="$(cd "$(dirname "$f")" 2>/dev/null && pwd -P)" || return 1
  case "$dir" in
    "$CRAFT/backlog") return 0 ;;
    "$CRAFT/cycles/"*) [ "$(dirname "$dir")" = "$CRAFT/cycles" ] ;;
    *) return 1 ;;
  esac
}

# The files reflect reads: one per cycle folder, and the backlog's.
pattern_files() {
  local f
  for f in "$ROOT"/.craft/cycles/*/.failure-patterns.yaml "$ROOT"/.craft/backlog/.failure-patterns.yaml; do
    [ -f "$f" ] && is_pattern_file "$f" && printf '%s\n' "$f"
  done
  return 0
}

case "${1:-}" in
  list)
    total=0
    if [ -n "$ROOT" ]; then
      while IFS= read -r f; do
        n=$(grep -c '^  - pattern:' "$f" 2>/dev/null || true)
        n="${n:-0}"
        [ "$n" -gt 0 ] || continue
        printf '%s %s\n' "$n" "$f"
        total=$((total + n))
      done < <(pattern_files)
    fi
    echo "total $total"
    exit 0
    ;;
  clear)
    shift
    rc=0
    for arg in "$@"; do
      case "$arg" in /*) f="$arg" ;; *) f="$PWD/$arg" ;; esac
      if is_pattern_file "$f"; then
        rm -f -- "$f" && echo "cleared $arg"
      else
        echo "kept $arg: not a failure patterns file of this project's cycles or backlog"
        rc=1
      fi
    done
    exit "$rc"
    ;;
  *)
    echo "Usage: failure-patterns.sh list | clear <file>..." >&2
    exit 2
    ;;
esac

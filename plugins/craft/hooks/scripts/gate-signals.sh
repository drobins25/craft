#!/bin/bash
# gate-signals.sh - fingerprint the project's stack signals.
#
# One action:
#
#   scan (default)     -> print one line per manifest glob PRESENT in the
#                         project (package.json, *.csproj, *.sln, composer.json,
#                         pyproject.toml, go.mod, Cargo.toml, Makefile, pom.xml,
#                         build.gradle, build.gradle.kts, Gemfile, mix.exs,
#                         deno.json, deno.jsonc):
#                           manifest <glob> <count>                  (unrecorded)
#                           manifest <glob> <count> <state> <date>   (recorded)
#                         where <state> is a recorded decision (declined|wired)
#                         joined from .craft/.gate-signals in the same sweep, so
#                         consumers can render "uncovered by choice" without a
#                         second lookup. Counts only, never file paths.
#                         Dependency/build dirs are pruned and the search depth
#                         is capped so nested vendored manifests never drown the
#                         output.
#
# Pure filesystem read - this script never executes a toolchain command.
# No set -e: a grep/find with no match returns non-zero, which under set -e
# would abort a command substitution; every read below tolerates empty results.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Resolve the project root (handles monorepo + CRAFT_PROJECT_ROOT); exports
# PROJECT_ROOT with a trailing slash.
source "$SCRIPT_DIR/find-workshop.sh" 2>/dev/null || {
  echo "Error: could not resolve project root" >&2
  exit 1
}

STATE_FILE="${PROJECT_ROOT}.craft/.gate-signals"

MANIFEST_GLOBS=(
  "package.json"
  "*.csproj"
  "*.sln"
  "composer.json"
  "pyproject.toml"
  "go.mod"
  "Cargo.toml"
  "Makefile"
  "pom.xml"
  "build.gradle"
  "build.gradle.kts"
  "Gemfile"
  "mix.exs"
  "deno.json"
  "deno.jsonc"
)

# Dirs that hold vendored/generated copies of manifests, never the project's own.
PRUNE_EXPR=( \( -name node_modules -o -name vendor -o -name dist -o -name build -o -name .git -o -name .venv -o -name target \) -prune )

ACTION="${1:-scan}"

case "$ACTION" in
  scan)
    for glob in "${MANIFEST_GLOBS[@]}"; do
      count=$(find "$PROJECT_ROOT" -maxdepth 3 "${PRUNE_EXPR[@]}" -o -name "$glob" -type f -print 2>/dev/null | wc -l | tr -d ' ')
      if [ "$count" -ge 1 ] 2>/dev/null; then
        record=""
        if [ -f "$STATE_FILE" ]; then
          # Literal prefix match; emits "<state> <date>" when a record exists.
          record=$(awk -v name="$glob" 'index($0, name ": ") == 1 { print $(NF-1), $NF; exit }' "$STATE_FILE")
        fi
        if [ -n "$record" ]; then
          echo "manifest $glob $count $record"
        else
          echo "manifest $glob $count"
        fi
      fi
    done
    ;;

  *)
    echo "Error: unknown action '$ACTION' (expected scan)" >&2
    exit 1
    ;;
esac

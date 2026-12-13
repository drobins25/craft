#!/bin/bash
# test-gate-signals.sh - fixture-driven coverage for the stack-signal probe.
#
# The scan contract (present-manifests-only, prune list, depth cap, counts not
# paths, recorded states joined from the record file) is load-bearing for gate
# coverage reporting, so it is unit
# tested here rather than trusted.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/test_helper.sh"

SIGNALS_SH="$SCRIPT_DIR/../plugins/craft/hooks/scripts/gate-signals.sh"

echo "=== test-gate-signals.sh ==="
echo ""

new_root() {
  local tr
  tr=$(mktemp -d)
  mkdir -p "$tr/.craft"
  touch "$tr/.craft/.global-state"
  echo "$tr"
}

run_signals() {
  # <root> <args...> - invoke from within the fixture with the env override
  # cleared, so root resolution exercises the walk-up path.
  local root="$1"
  shift
  (cd "$root" && unset CRAFT_PROJECT_ROOT && bash "$SIGNALS_SH" "$@")
}

# --- scan: present manifests only ---
begin_test "scan reports present manifests only"
TR=$(new_root)
touch "$TR/package.json"
mkdir -p "$TR/backend"
touch "$TR/backend/App.csproj"
OUT=$(run_signals "$TR" scan)
assert_contains "package.json reported" "manifest package.json 1" "$OUT"
assert_contains "csproj reported" "manifest \*.csproj 1" "$OUT"
assert_not_contains "absent go.mod emits no line" "go.mod" "$OUT"
rm -rf "$TR"
echo ""

# --- scan: JVM, Ruby, Elixir and Deno manifests ---
begin_test "scan reports Maven, Gradle, Ruby, Elixir and Deno manifests"
TR=$(new_root)
mkdir -p "$TR/api" "$TR/svc" "$TR/web"
touch "$TR/pom.xml" "$TR/api/build.gradle" "$TR/svc/build.gradle.kts" \
  "$TR/Gemfile" "$TR/mix.exs" "$TR/deno.json" "$TR/web/deno.jsonc"
OUT=$(run_signals "$TR" scan)
assert_contains "pom.xml reported" "manifest pom.xml 1" "$OUT"
assert_contains "build.gradle reported" "manifest build.gradle 1" "$OUT"
assert_contains "build.gradle.kts reported" "manifest build.gradle.kts 1" "$OUT"
assert_contains "Gemfile reported" "manifest Gemfile 1" "$OUT"
assert_contains "mix.exs reported" "manifest mix.exs 1" "$OUT"
assert_contains "deno.json reported" "manifest deno.json 1" "$OUT"
assert_contains "deno.jsonc reported" "manifest deno.jsonc 1" "$OUT"
rm -rf "$TR"
echo ""

# --- scan: prune list ---
begin_test "scan excludes node_modules"
TR=$(new_root)
mkdir -p "$TR/node_modules/somepkg"
touch "$TR/node_modules/somepkg/package.json"
OUT=$(run_signals "$TR" scan)
assert_not_contains "vendored package.json not counted" "package.json" "$OUT"
rm -rf "$TR"
echo ""

# --- scan: depth cap ---
begin_test "scan caps depth at 3"
TR=$(new_root)
mkdir -p "$TR/a/b/c/d"
touch "$TR/a/b/c/d/go.mod"
OUT=$(run_signals "$TR" scan)
assert_not_contains "manifest deeper than the cap not counted" "go.mod" "$OUT"
rm -rf "$TR"
echo ""

# --- scan: counts, not paths ---
begin_test "scan emits counts, never file paths"
TR=$(new_root)
mkdir -p "$TR/frontend" "$TR/tools"
touch "$TR/package.json" "$TR/frontend/package.json" "$TR/tools/Makefile"
OUT=$(run_signals "$TR" scan)
assert_contains "package.json counted twice" "manifest package.json 2" "$OUT"
assert_contains "Makefile counted once" "manifest Makefile 1" "$OUT"
assert_not_contains "no path strings in output" "frontend" "$OUT"
rm -rf "$TR"
echo ""

# --- scan joins reconcile state ---
begin_test "scan annotates recorded signals with state and date"
TR=$(new_root)
touch "$TR/go.mod" "$TR/Makefile"
printf 'go.mod: declined %s\n' "$(date +%Y-%m-%d)" > "$TR/.craft/.gate-signals"
OUT=$(run_signals "$TR" scan)
assert_contains "declined signal annotated" "manifest go.mod 1 declined $(date +%Y-%m-%d)" "$OUT"
assert_contains "unrecorded signal stays bare" "manifest Makefile 1" "$OUT"
assert_not_contains "unrecorded signal carries no state" "Makefile 1 declined" "$OUT"
rm -rf "$TR"
echo ""

# --- root scoping ---
begin_test "lookup and record exit 1 with the unknown-action line"
TR=$(new_root)
for ACT in lookup record; do
  set +e
  ERR=$(run_signals "$TR" "$ACT" "go.mod" declined 2>&1 >/dev/null)
  EXIT_CODE=$?
  set -e
  assert_eq "$ACT exits 1" "1" "$EXIT_CODE"
  assert_eq "$ACT prints the unknown-action line" "Error: unknown action '$ACT' (expected scan)" "$ERR"
done
assert_file_not_exists "no record file written" "$TR/.craft/.gate-signals"
rm -rf "$TR"
echo ""

finish_tests

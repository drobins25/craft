#!/bin/bash
# push-gate.sh - PreToolUse gate for `git push` (plugin-shipped).
#
# Denies a push while either custody signal is live:
#   1. Untriaged leftovers - ledger entries with decision: pending. The deny
#      reason instructs the orchestrator to run the leftover triage and retry.
#   2. Secret-shaped paths in the outgoing range @{u}..HEAD, matched against
#      the shared deny-pattern list (secret-deny-patterns.sh).
#
# On a clean tree with a triaged ledger it stays SILENT - no allow, no deny.
# The gate only ever blocks; it never grants push approval. A clean push
# falls through to the user's own permission flow (prompt, their allowlist,
# or auto mode's classifier). Craft never decides that a push is approved -
# only the user does.
#
# Output is exit-0 JSON (hookSpecificOutput.permissionDecision) - NEVER
# exit 2, which can make the model stop instead of acting on the reason.
#
# Fails OPEN on every tooling gap: missing jq, missing helper scripts,
# unresolvable project root, no upstream (the secret scan is impossible
# without @{u} - documented boundary for local-only repos), or an
# unreadable/unparseable ledger. A custody gate that wedged every push on
# its own tooling would train users to bypass it.

set -uo pipefail

INPUT="$(cat)"

command -v jq >/dev/null 2>&1 || exit 0
COMMAND="$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty')"

# Anchor to `git push` as a command prefix (start, or after whitespace) so a
# stray "git push" inside an argument (e.g. grep "git push" log) never triggers.
case "$COMMAND" in
  git\ push*|*[[:space:]]git\ push*) ;;
  *) exit 0 ;;
esac

# Locate the project: CLAUDE_PROJECT_DIR env var first, stdin-JSON cwd as
# fallback - never the hook process cwd.
ROOT="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$ROOT" ]; then
  ROOT="$(printf '%s' "$INPUT" | jq -r '.cwd // empty')"
fi
{ [ -n "$ROOT" ] && [ -d "$ROOT" ]; } || exit 0

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -f "$SCRIPT_DIR/triage-ledger.sh" ] || exit 0
[ -f "$SCRIPT_DIR/secret-deny-patterns.sh" ] || exit 0
source "$SCRIPT_DIR/triage-ledger.sh"
source "$SCRIPT_DIR/secret-deny-patterns.sh"

deny() {
  jq -n --arg r "$1" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: $r
    }
  }'
  exit 0
}

# --- Check 1: untriaged leftovers (bounded query - pending entries only) ---
UNTRIAGED="$(ledger_list_untriaged "$ROOT" 2>/dev/null || true)"
if [ -n "$UNTRIAGED" ]; then
  deny "Push blocked - untriaged leftover files in the triage ledger:
$UNTRIAGED
For each file, ask the user one AskUserQuestion (Ignore / Claim / Leave), do what the answer says, then record it with \`bash \"$SCRIPT_DIR/triage-ledger.sh\" append \"<path exactly as listed above>\" <ignore|claim|leave> push-gate \"$ROOT\"\`. Ignore: \`printf '# craft: ignored\n%s\n' \"<path>\" >> \"$ROOT/.gitignore\"\`. Claim: when \`bash -c 'source \"$SCRIPT_DIR/secret-deny-patterns.sh\" && matches_denied_pattern \"\$1\" && echo REFUSED' _ \"<path>\"\` prints REFUSED the path is secret-shaped, so refuse the claim and offer Ignore or Leave instead; otherwise \`git -C \"$ROOT\" add -- \"<path>\"\` and commit that file on its own. Leave: keep it untracked. Then retry the push in a separate command."
fi

# --- Check 2: secret-shaped paths in the outgoing range ---
# Requires an upstream; a local-only repo skips this scan (documented boundary).
if git -C "$ROOT" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
  FLAGGED_FILES=""
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    if matches_denied_pattern "$f"; then
      FLAGGED_FILES="${FLAGGED_FILES}${f}
"
    fi
  done < <(git -C "$ROOT" diff --name-only '@{u}..HEAD' 2>/dev/null || true)
  if [ -n "$FLAGGED_FILES" ]; then
    deny "Push blocked - secret-shaped paths in outgoing commits (@{u}..HEAD):
${FLAGGED_FILES}Remove these from the outgoing history before pushing. The pattern list lives in hooks/scripts/secret-deny-patterns.sh."
  fi
fi

# --- Clean: abstain. Approving a push is never craft's call - the user's own
# permission flow (prompt or allowlist) decides.
exit 0

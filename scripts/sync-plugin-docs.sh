#!/bin/bash
# sync-plugin-docs.sh - copy the repo-root README.md and LICENSE into plugins/craft/.
#
# The root copies are the ones people edit. plugins/craft/ is the folder a
# user's install is made from, so it carries identical copies that ship with
# the plugin. Run this after editing either root file;
# tests/test-plugin-docs-sync.sh fails while the copies differ.
#
# Usage: bash scripts/sync-plugin-docs.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_DIR="$ROOT/plugins/craft"

for f in README.md LICENSE; do
  cp "$ROOT/$f" "$PLUGIN_DIR/$f"
  echo "synced $f -> plugins/craft/$f"
done

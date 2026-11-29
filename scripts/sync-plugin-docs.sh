#!/bin/bash
# sync-plugin-docs.sh - copy the repo-root README.md and LICENSE into plugins/craft/.
#
# The root copies are the ones people edit. plugins/craft/ is the folder a
# user's install is made from (a git-subdir marketplace entry ships only that
# folder and drops symbolic links), so it carries identical regular-file copies
# that ship with the plugin. Run this after editing either root file;
# tests/test-plugin-docs-sync.sh and scripts/check-doc-drift.sh fail while the
# copies differ.
#
# Usage: bash scripts/sync-plugin-docs.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUGIN_DIR="$ROOT/plugins/craft"

for f in README.md LICENSE; do
  # A link at the destination would make cp write through it into the root file.
  rm -f "$PLUGIN_DIR/$f"
  cp "$ROOT/$f" "$PLUGIN_DIR/$f"
  echo "synced $f -> plugins/craft/$f"
done

#!/bin/bash
# test-scripts-load-helpers-by-named-folder.sh - every script Craft runs loads a
# helper from a folder it named first (X_DIR="$(cd ... && pwd)" then
# source "$X_DIR/helper.sh"), never from a path built inside the same line
# (source "$(cd ... && pwd)/helper.sh"). Anthropic's plugin directory check
# cannot follow the one-line form and refuses the script that uses it.

source "$(dirname "${BASH_SOURCE[0]}")/test_helper.sh"

begin_test "No shipped script loads a helper through a path built on the same line"
offenders=$(grep -rnE '(^|[;&|([:space:]])(source|\.)[[:space:]]+"?\$\(' "$PLUGIN_ROOT" \
  --include='*.sh' 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' \
  | sed "s|^$PLUGIN_ROOT/||" || true)
assert_eq "one-line helper loads in plugins/craft" "" "$offenders"

begin_test "The guard catches the one-line form"
probe=$(make_tmp)
printf '#!/bin/bash\nsource "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/x.sh"\n' > "$probe/bad.sh"
printf '#!/bin/bash\nD="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"\nsource "$D/x.sh"\n' > "$probe/good.sh"
hits=$(grep -rlE '(^|[;&|([:space:]])(source|\.)[[:space:]]+"?\$\(' "$probe" --include='*.sh' | xargs -n1 basename)
assert_eq "only the one-line form is flagged" "bad.sh" "$hits"
rm_tmp "$probe"

begin_test "No script a command runs directly climbs parent folders to reach a helper"
# skills/*/scripts and hooks/scripts hold the scripts commands, skills and hooks
# start; the directory check cannot follow a "../" path in them.
climbs=$(grep -rnE '\$\{?[A-Za-z_]+\}?/\.\./' "$PLUGIN_ROOT/hooks/scripts" "$PLUGIN_ROOT"/skills/*/scripts \
  --include='*.sh' 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' \
  | sed "s|^$PLUGIN_ROOT/||" || true)
assert_eq "parent-folder climbs in hooks/scripts and skills/*/scripts" "" "$climbs"

finish_tests

#!/bin/bash
# story-field.sh - The one writer of a story's own frontmatter field. Sourced by
# planning-stage.sh, build-stopped.sh, update-story-status.sh and start-story.sh;
# each keeps its own command and its own last stdout line.
#
# Usage (after sourcing):
#   story_field <story-file> <field> <value>   set the field to the value
#   story_field <story-file> <field>           clear the field
#
# Edits that one line in the story's first frontmatter block (line 1 opens it,
# the next --- closes it) and nothing else: no updated: date, no state files, no
# dashboard refresh. A set replaces the field's line, else goes under status:,
# else just before the closing ---. A field line or a --- rule in the body is
# never touched. The progress band in every terminal reads these fields, so the
# write is atomic (temp file, then mv), and a write that changes nothing leaves
# the file's bytes alone: a clear with no field, or a set to the same value.
#
# The temp file goes in the project's .craft/.gate folder, never the stories
# folder: that folder ignores everything in it, so a write killed between the
# temp file and the mv leaves nothing a story's commit or git status can pick up,
# and it sits in the same .craft tree, so the mv stays one rename. The folder's
# readers skip dot files, so the temp file is never taken for a gate.
#
# Returns 0 when done. Prints one "Error: ..." line and returns 1, changing
# nothing, when the file is missing, is not under a .craft folder, or has no
# closed frontmatter block.

story_field() {
  local file="$1" name="$2" value="${3-}" action=set tmp craft gate
  [ "$#" -ge 3 ] || action=clear

  if [ ! -f "$file" ]; then
    echo "Error: Story file not found: $file"
    return 1
  fi
  if [ "$(head -n 1 "$file" | tr -d '\r')" != "---" ] \
     || ! awk 'NR > 1 && /^---[[:space:]]*$/ { found = 1; exit } END { exit !found }' "$file"; then
    echo "Error: Story file has no frontmatter block: $file"
    return 1
  fi
  # The story's own .craft folder, the nearest one above it on the path as given,
  # so a .craft linked in from a folder with another name still counts, and the
  # temp file reaches the story's own filesystem through the same link.
  craft="$(cd "$(dirname "$file")" && pwd)"
  while [ "${craft##*/}" != ".craft" ] && [ "$craft" != "/" ]; do craft="$(dirname "$craft")"; done
  if [ "${craft##*/}" != ".craft" ]; then
    echo "Error: Story file is not under a .craft folder: $file"
    return 1
  fi

  # The field's line in the block as it stands, or nothing: a clear with no field
  # and a set to the value it holds change nothing, so the file is not rewritten.
  local current
  current="$(awk -v name="$name" 'NR == 1 { next } /^---[[:space:]]*$/ { exit } index($0, name ":") == 1 { print; exit }' "$file")"
  if { [ "$action" = clear ] && [ -z "$current" ]; } || { [ "$action" = set ] && [ "$current" = "$name: $value" ]; }; then
    return 0
  fi

  # Made the way write-gate.sh makes it: only the run that creates the folder
  # seeds its ignore file, so a user who deletes that file keeps the choice.
  gate="$craft/.gate"
  if [ ! -d "$gate" ]; then
    mkdir -p "$gate" || return 1
    [ -e "$gate/.gitignore" ] || printf '*\n' > "$gate/.gitignore" 2>/dev/null || true
  fi
  tmp="$(mktemp "$gate/.story-field.XXXXXX")" || return 1
  # One sweep: a set replaces the field's line, else goes under status:, else
  # just before the closing ---; a clear drops the line. Only the first block.
  if ! awk -v name="$name" -v value="$value" -v action="$action" -v hasfield="${current:+1}" '
    function own(line) { return index(line, name ":") == 1 }
    FNR == 1 { inblock = 1; print; next }
    inblock && /^---[[:space:]]*$/ {
      if (action == "set" && !done) { print name ": " value; done = 1 }
      inblock = 0; print; next
    }
    inblock && own($0) {
      if (action == "set" && !done) { print name ": " value; done = 1 }
      next
    }
    { print }
    inblock && /^status:/ && !hasfield && action == "set" && !done { print name ": " value; done = 1 }
  ' "$file" > "$tmp"; then
    rm -f "$tmp"
    echo "Error: Story file could not be rewritten: $file"
    return 1
  fi

  # Past the no-op check above, the rewrite always changes the file.
  chmod --reference="$file" "$tmp" 2>/dev/null \
    || chmod "$(stat -c '%a' "$file" 2>/dev/null || stat -f '%Lp' "$file")" "$tmp"
  mv "$tmp" "$file"
}

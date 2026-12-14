#!/bin/bash
# story-field.sh - The one writer of a story's own frontmatter field. Sourced by
# planning-stage.sh and build-stopped.sh; each keeps its own command and its own
# last stdout line.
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
# Returns 0 when done. Prints one "Error: ..." line and returns 1, changing
# nothing, when the file is missing or has no closed frontmatter block.

story_field() {
  local file="$1" name="$2" value="${3-}" action=set tmp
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

  # The field's line in the block as it stands, or nothing: a clear with no field
  # and a set to the value it holds change nothing, so the file is not rewritten.
  local current
  current="$(awk -v name="$name" 'NR == 1 { next } /^---[[:space:]]*$/ { exit } index($0, name ":") == 1 { print; exit }' "$file")"
  if { [ "$action" = clear ] && [ -z "$current" ]; } || { [ "$action" = set ] && [ "$current" = "$name: $value" ]; }; then
    return 0
  fi

  tmp="$(mktemp "$(dirname "$file")/.story-field.XXXXXX")" || return 1
  # Two sweeps over the file: the first notes whether the block holds the field,
  # the second rewrites.
  if ! awk -v name="$name" -v value="$value" -v action="$action" '
    function own(line) { return index(line, name ":") == 1 }
    BEGIN { hasfield = 0 }
    NR == FNR {
      if (FNR == 1) { inblock = 1; next }
      if (inblock && /^---[[:space:]]*$/) { inblock = 0; next }
      if (inblock && own($0)) hasfield = 1
      next
    }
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
  ' "$file" "$file" > "$tmp"; then
    rm -f "$tmp"
    echo "Error: Story file could not be rewritten: $file"
    return 1
  fi

  if cmp -s "$tmp" "$file"; then
    rm -f "$tmp"
    return 0
  fi
  chmod --reference="$file" "$tmp" 2>/dev/null \
    || chmod "$(stat -c '%a' "$file" 2>/dev/null || stat -f '%Lp' "$file")" "$tmp"
  mv "$tmp" "$file"
}

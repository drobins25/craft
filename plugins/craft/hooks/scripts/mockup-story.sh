#!/bin/bash
# mockup-story.sh - The one shell lookup of which story a mockup's record names.
# Sourced; it defines functions and runs nothing.
#
#   mockup_record_field <record.md> <field>
#                        one value from the record's header block, without
#                        quotes, a trailing comment or a carriage return; returns
#                        1 when the file cannot be read or its header never closes
#   mockup_record_story <record.md>
#                        the story the record names, or nothing when the line is
#                        missing, empty or still the template's [...] words;
#                        returns 1 as above
#   stories_named <root> <name>
#                        every matching story file in the backlog and the cycles,
#                        one a line: those whose name: is exactly <name>; only
#                        when no story has that name:, those whose file name is
#                        it, with or without its leading number
#   mockup_story_answer <record.md>
#                        what `session-story.sh --for-mockup` prints (it needs
#                        that file's session_story)

MS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The one decoder of a header line, so a record's value and a story's own can
# never be read two ways.
_MS_AWK='
  function hval(l,   q, i, rest, v) {
    sub(/^[^:]*:/, "", l); sub(/^[[:space:]]+/, "", l); sub(/[[:space:]]+$/, "", l)
    q = substr(l, 1, 1)
    if (q == "\"" || q == "\047")
      for (i = 2; i <= length(l); i++) {
        if (substr(l, i, 1) != q) continue
        rest = substr(l, i + 1)
        if (rest != "" && rest !~ /^[[:space:]]+#/) continue
        v = substr(l, 2, i - 2)
        if (q == "\047") gsub(/\047\047/, "\047", v)
        return v
      }
    if (q == "#") return ""
    sub(/[[:space:]]#.*$/, "", l); sub(/[[:space:]]+$/, "", l)
    return l
  }
'

mockup_record_field() { # <record.md> <field>
  [ -f "$1" ] && [ -r "$1" ] || return 1
  LC_ALL=C MS_FIELD="$2" awk "$_MS_AWK"'
    BEGIN { key = ENVIRON["MS_FIELD"] ":" }
    NR == 1 { sub(/^\357\273\277/, ""); if ($0 !~ /^---[[:space:]]*$/) exit; next }
    /^---[[:space:]]*$/ { closed = 1; exit }
    !seen && index($0, key) == 1 { v = hval($0); seen = 1 }
    END { if (!closed) exit 1; print v }
  ' < "$1"
}

mockup_record_story() { # <record.md>
  local v
  v=$(mockup_record_field "$1" story) || return 1
  case "$v" in
    ''|\[*\]|none|None|null|'~'|n/a|N/A) ;;
    *) printf '%s\n' "$v" ;;
  esac
}

# One awk reads every story file, so a large project costs no more processes
# than a small one. The name is compared as a string, never as a pattern.
stories_named() { # <root> <name>
  local root="${1%/}" f files=()
  [ -n "${2:-}" ] || return 0
  for f in "$root"/.craft/backlog/*.md "$root"/.craft/cycles/*/stories/*.md; do
    [ -f "$f" ] && [ -r "$f" ] && files+=("$f")
  done
  [ "${#files[@]}" -gt 0 ] || return 0
  LC_ALL=C MS_WANT="$2" awk "$_MS_AWK"'
    BEGIN {
      want = "" ENVIRON["MS_WANT"]
      for (i = 1; i < ARGC; i++) {
        f = ARGV[i]; n = 0; closed = 0; seen = 0; v = ""
        while ((getline l < f) > 0) {
          if (++n == 1) { sub(/^\357\273\277/, "", l); if (l !~ /^---[[:space:]]*$/) break; continue }
          if (l ~ /^---[[:space:]]*$/) { closed = 1; break }
          if (!seen && index(l, "name:") == 1) { v = hval(l); seen = 1 }
        }
        close(f)
        # "" keeps 1.0 and 1.00 from being compared as numbers.
        if (closed && seen && ("" v) == want) named = named f "\n"
        base = f; sub(/.*\//, "", base); sub(/\.md$/, "", base)
        bare = base; sub(/^[0-9]+-/, "", bare)
        if (("" base) == want || ("" bare) == want) filed = filed f "\n"
      }
      printf "%s", (named != "" ? named : filed)
    }
  ' "${files[@]}"
}

# The "linked:" lines for a story: every other mockup it already carries, or,
# for a story with no mockup and no chunks yet, the direction picked earlier.
_mockup_linked() { # <story file> <this mockup's folder name>
  LC_ALL=C MS_SELF="$2" awk "$_MS_AWK"'
    function carry(name) {
      sub(/\/+$/, "", name); sub(/\/mockup\.html$/, "", name); sub(/^.*mockups\//, "", name)
      if (name == "" || name ~ /^(none|None|null|~|n\/a|N\/A)$/ || substr(name, 1, 1) == "[") return
      if (("" name) == self) { mine = 1; return }
      if (!(name in seen)) { seen[name] = 1; print "linked: " name }
      others = 1
    }
    function header_list(v,   i, n, a) {
      gsub(/["\047]/, "", v); sub(/^\[/, "", v); sub(/\]$/, "", v)
      n = split(v, a, /[[:space:],]+/)
      for (i = 1; i <= n; i++) carry(a[i])
    }
    # A value the template left in brackets, or one that says there is none.
    function real(v) {
      sub(/^[[:space:]]+/, "", v); sub(/[[:space:]]+$/, "", v)
      if (v == "" || v ~ /^\[[^]]*\]$/ || v ~ /^\{\{.*\}\}$/) return 0
      return tolower(v) !~ /^(none|n\/a)\.?$/
    }
    BEGIN { self = "" ENVIRON["MS_SELF"] }
    { sub(/\r$/, "") }
    NR == 1 { sub(/^\357\273\277/, ""); if ($0 ~ /^---[[:space:]]*$/) { fm = 1; next } }
    fm {
      if ($0 ~ /^---[[:space:]]*$/) fm = 0
      else if ($0 ~ /^mockup:/) { v = hval($0); list = (v == ""); header_list(v) }
      else if (list && $0 ~ /^[[:space:]]+-[[:space:]]/) { v = $0; sub(/^[[:space:]]+-/, "", v); header_list(hval(":" v)) }
      else list = 0
      next
    }
    /^[[:space:]]*```/ { fence = !fence; next }
    !fence {
      if (comment) {
        at = index($0, "-->")
        if (!at) next
        $0 = substr($0, at + 3); comment = 0
      }
      while ((at = index($0, "<!--")) && (len = index(substr($0, at + 4), "-->")))
        $0 = substr($0, 1, at - 1) substr($0, at + len + 6)
      if ($0 ~ /^[[:space:]]*<!--/) { comment = 1; next }
      if ($0 ~ /^### Chunk /) planned = 1
      if ($0 ~ /^## Chunks/) plan = 1
    }
    plan { next }
    !fence && /^##+[[:space:]]/ {
      if ($0 ~ /^## /) visual = ($0 ~ /^## Visual Direction/)
      wire = ($0 ~ /^##+[[:space:]]+Wireframe/)
      label = ""; table = 0
      next
    }
    !fence && /^[[:space:]]*([-*][[:space:]]+)?\*\*Source mockup:?\*\*/ {
      rest = $0
      while (match(rest, /mockups\/[^\/`"[:space:]),]+/)) {
        name = substr(rest, RSTART, RLENGTH); sub(/\.+$/, "", name)
        carry(name)
        rest = substr(rest, RSTART + RLENGTH)
      }
      next
    }
    wire {
      if ($0 ~ /[^[:space:]]/ && $0 !~ /^[[:space:]]*\[(Chosen wireframe ASCII art|Paste the chosen wireframe option here)\][[:space:]]*$/ && real($0)) has_wire = 1
      next
    }
    # The same rows count here as in the story rules: not the template
    # placeholder row, and not a row whose last cell says nothing.
    !fence && /^\|[[:space:]]*(Part|Element)[[:space:]]*\|/ { table = 1; next }
    table && !fence && /^\|/ {
      if ($0 !~ /^\|[-:|[:space:]]+\|[[:space:]]*$/ && $0 !~ /^\|[[:space:]]*\[[^]|]*\][[:space:]]*\|/ && $0 !~ /\|[[:space:]]*-?[[:space:]]*\|[[:space:]]*$/) has_table = 1
      next
    }
    { table = 0 }
    visual && /^[[:space:]]*([-*][[:space:]]+)?\*\*(Vibe|Motion)([[:space:]]*\([^)]*\))?(:\*\*|\*\*:)/ {
      label = index($0, "**Vibe") ? "Vibe" : "Motion"
      v = $0; sub(/^[^*]*([*-][[:space:]]+)?\*\*(Vibe|Motion)([[:space:]]*\([^)]*\))?(:\*\*|\*\*:)/, "", v)
      if (v ~ /[^[:space:]]/) {
        if (real(v) && !(label == "Motion" && tolower(v) ~ /^[[:space:]]*(none|no (motion|animation)|n\/a)([^a-z]|$)/)) has[label] = 1
        label = ""
      }
      next
    }
    # A label with nothing after it may carry its words on the lines below.
    label != "" {
      if ($0 !~ /[^[:space:]]/ || $0 ~ /^(\*\*|\|)/) label = ""
      else if (real($0)) has[label] = 1
    }
    END {
      if (others || mine || planned) exit
      if (has["Vibe"]) what = what ", Vibe"
      if (has["Motion"]) what = what ", Motion"
      if (has_wire) what = what ", Wireframe"
      if (has_table) what = what ", table"
      if (what != "") print "linked: a direction picked earlier (" substr(what, 3) ")"
    }
  ' < "$1"
}

# A name or title goes into a one-line answer, so no line break or other
# control character of its own may reach it.
_ms_clean() { printf '%s' "${1//[[:cntrl:]]/}"; }

mockup_story_answer() { # <record.md>
  local unreadable="note: This mockup's record can't be read, so Craft can't tell which story it's for."
  local dir record root name found count title held line

  # The folder is made absolute but not resolved: .craft can be a link to a
  # folder with another name, and the project is what comes before /.craft/.
  if ! dir=$(cd "$(dirname "$1")" 2>/dev/null && pwd); then
    echo "$unreadable"
    return 0
  fi
  record="$dir/$(basename "$1")"
  case "$record" in
    */.craft/*) root="${record%/.craft/*}" ;;
    *) echo "$unreadable"; return 0 ;;
  esac
  if ! name=$(mockup_record_story "$record" 2>/dev/null); then
    echo "$unreadable"
    return 0
  fi

  if [ -n "$name" ]; then
    # Only the named story is ever offered: a mockup made for one story must
    # not be put into whichever one this session happens to be building.
    found=$(stories_named "$root" "$name")
    count=0
    while IFS= read -r line; do
      [ -n "$line" ] && count=$((count + 1))
    done <<< "$found"
    if [ "$count" -eq 0 ]; then
      printf 'note: The story this mockup was made for, "%s", wasn'\''t found. It may have been renamed or deleted.\n' "$(_ms_clean "$name")"
      return 0
    fi
    if [ "$count" -gt 1 ]; then
      printf 'note: %s stories are named "%s", so Craft can'\''t tell which one this mockup is for.\n' "$count" "$(_ms_clean "$name")"
      return 0
    fi
    if [ "$(mockup_record_field "$found" status)" = "complete" ]; then
      title=$(mockup_record_field "$found" title)
      printf 'note: The story this mockup was made for, "%s", is already finished.\n' "$(_ms_clean "${title:-$name}")"
      return 0
    fi
    held=$(bash "$MS_DIR/story-held.sh" "$found") || true
    if [ -n "$held" ]; then
      printf 'note: %s\n' "$(_ms_clean "${held//$'\n'/ }")"
      return 0
    fi
  else
    [ "$(mockup_record_field "$record" status)" = "parked" ] && return 0
    [ -n "${PROJECT_ROOT:-}" ] || PROJECT_ROOT="$root/"
    session_story "${CLAUDE_CODE_SESSION_ID:-}" || return 0
    [ "$(mockup_record_field "$SS_FILE" status)" = "active" ] || return 0
    found="$SS_FILE"
  fi

  printf '%s\n' "$found"
  _mockup_linked "$found" "$(basename "$dir")"
}

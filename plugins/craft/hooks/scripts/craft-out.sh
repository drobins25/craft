#!/bin/bash
# craft-out.sh - The one definition of what a snapshot, every comparison of
# two snapshots and Story Final's fingerprint leave out: every .craft/ under the
# project root, its own and any sub-project's. Sourced by fix-checks.sh,
# story-snapshot.sh, complete-chunk.sh and check-packet.sh; it defines
# CRAFT_OUT and runs nothing on source.
#
# CRAFT_OUT
#   Two git pathspecs, written after "." on a git add or git diff run from the
#   project root.
#
# A .craft/ is Craft's state, never the project's work. Other terminals' lock
# files appear and vanish there, so a snapshot that listed one could meet it
# gone and fail; a snapshot leaves it out without reading it.
#
# The patterns are globs: git refuses an exclude that names an ignored folder
# outright (".craft"), but not one a wildcard matches, so they hold whether or
# not the project ignores .craft/. The first keeps git out of every .craft/
# folder; the second drops a .craft that is a link, which the first cannot see
# into.

CRAFT_OUT=(':(exclude,glob)**/.craft/**' ':(exclude,glob)**/.craft')

#!/bin/sh
# Every grammar of extensions/grammars/ starts with the three lines of
# comments that tell its license, who wrote it and the document it is
# written from (root ADR 0887 I3), and has no negated class, which peg-hs
# does not have (root ADR 0856 I10).
#
#   grammar-headers.sh FILE...
#
# Writes FILE: what is missing of each, and exits with 1.
set -eu
STATUS=0
# line N PATTERN WHAT: line N of $f is one of the pattern
line() {
  sed -n "$1p" "$f" | grep -Eq "$2" || {
    printf '%s: line %s is not "%s"\n' "$f" "$1" "$3" >&2
    STATUS=1
  }
}
for f in "$@"; do
  line 1 '^# SPDX-License-Identifier: MIT$' '# SPDX-License-Identifier: MIT'
  line 2 '^# Copyright \(c\) [0-9]{4} [^ ]' '# Copyright (c) YEAR NAME'
  line 3 '^# Source: .*https?://[^ ]+$' '# Source: NAME, VERSION, URL'
done
sh "$(dirname "$0")/negated-classes.sh" "$@" || STATUS=1
exit "$STATUS"

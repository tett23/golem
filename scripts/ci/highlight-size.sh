#!/bin/sh
# Prints the size of the code and the data of golem-highlight in MB (10^6
# bytes), whose budget is in docs/budgets.md (root ADR 0856).
#
#   highlight-size.sh             builds the library in dist-newstyle
#   highlight-size.sh BUILDDIR    reads that of a build that is there
#
# The size is the sum of the column dec of size(1), the text, the data and
# the bss, over the objects of the library.
set -eu
cd "$(dirname "$0")/../.."
if [ $# -eq 0 ]; then
  "${CABAL:-cabal}" build -v0 golem-highlight:lib:golem-highlight
  set -- dist-newstyle
fi
A=$(find "$1/build" -path '*golem-highlight-*' -name 'libHSgolem-highlight-*.a' ! -name '*_p.a' | head -1)
[ -n "$A" ] || {
  echo "highlight-size: no library of golem-highlight under $1" >&2
  exit 1
}
"${SIZE:-size}" "$A" | awk '
  /dec/ { for (i = 1; i <= NF; i++) if ($i == "dec") column = i; next }
  column { sum += $column; n++ }
  END {
    if (n == 0) { print "highlight-size: size(1) tells of no object" >"/dev/stderr"; exit 1 }
    printf "%.2f\n", sum / 1e6
  }'

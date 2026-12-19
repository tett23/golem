#!/bin/sh
# Checks the fixtures of the PDF/X-4 file rules against the rule ledger
# (acceptance criterion A2 of golem-pdf ADR 0017, refined by root ADR 0751).
#
#   x4-fixtures.sh [--all] [ROOT]
#
# modules/golem-pdf/test/x4-fixtures.tsv has the header 規則 fixture 期待 and
# rows of a rule, a fixture of the golem-pdf test X4FixturesSpec and the
# state 適合, 違反, 非該当 (or 判定不能 only for ADR-backed exception rules)
# the checker gives the rule on it; the test checks the states and reasons.
# This script checks the other direction:
#   - every rule of the table is a file rule (ファイルの規則) of the ledger
#     whose state is 確定 or 判定不能;
#   - every rule of the table has a fixture that conforms and one that
#     violates, except ADR-backed partial-knowledge rules listed below, which
#     instead require 適合, 判定不能, and 非該当.
# With --all it also requires a fixture of every file rule of the ledger
# that is 確定 or 判定不能; without it, it prints how many have none on
# stdout. A2 holds when --all passes.
#
# Each problem is a line on stderr; the exit code is 1 when there is one and
# 2 when the repository cannot be read.
set -eu
ALL=false
if [ "${1:-}" = --all ]; then
  ALL=true
  shift
fi
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "${1:-$HERE/../..}" && pwd) || exit 2
LEDGER=$ROOT/docs/golem-pdf/x4-ledger
TABLE=$ROOT/modules/golem-pdf/test/x4-fixtures.tsv
[ -d "$LEDGER" ] && [ -f "$TABLE" ] || {
  echo "x4-fixtures: no ledger or fixture table under $ROOT" >&2
  exit 2
}
export LC_ALL=C

RULES=$(mktemp "${TMPDIR:-/tmp}/x4-fixtures.XXXXXX")
trap 'rm -f "$RULES"' EXIT
for f in "$LEDGER"/*.tsv; do
  case ${f##*/} in
    decisions.tsv | limits.tsv | spot-name-patterns.tsv | process-color-words.tsv | icc-registry-names.tsv) continue ;;
  esac
  awk -F '\t' 'NR > 1 && $3 == "ファイルの規則" && ($9 == "確定" || $9 ~ /^判定不能:/) { print $1 }' "$f"
done | sort -u >"$RULES"

awk -F '\t' -v all="$ALL" -v rules="$RULES" '
  BEGIN {
    while ((getline line < rules) > 0) { known[line] = 1; total++ }
    # ADR-backed partial-knowledge rules without violating fixtures (root ADR 0751 I4):
    # - X4-IDX-6.4.2.1-11: golem-pdf ADR 0021, root ADR 0751
    undetermined_exc["X4-IDX-6.4.2.1-11"] = 1
    bad = 0
  }
  NR == 1 {
    if ($0 != "規則\tfixture\t期待") { print "x4-fixtures: the header of the table is not 規則 fixture 期待" > "/dev/stderr"; bad = 1 }
    next
  }
  {
    if (NF != 3) { print "x4-fixtures: line " NR " does not have 3 columns" > "/dev/stderr"; bad = 1; next }
    if (!($1 in known)) { print "x4-fixtures: " $1 " is not a file rule of the ledger that is 確定 or 判定不能" > "/dev/stderr"; bad = 1 }
    if ($1 in undetermined_exc) {
      if ($3 != "適合" && $3 != "判定不能" && $3 != "非該当") { print "x4-fixtures: line " NR " expects " $3 > "/dev/stderr"; bad = 1 }
    } else {
      if ($3 != "適合" && $3 != "違反" && $3 != "非該当") { print "x4-fixtures: line " NR " expects " $3 > "/dev/stderr"; bad = 1 }
    }
    seen[$1] = 1
    has[$1, $3] = 1
  }
  END {
    for (r in seen) {
      if (!has[r, "適合"]) { print "x4-fixtures: " r " has no fixture that conforms" > "/dev/stderr"; bad = 1 }
      if (r in undetermined_exc) {
        if (!has[r, "判定不能"]) { print "x4-fixtures: " r " has no fixture that is undetermined" > "/dev/stderr"; bad = 1 }
        if (!has[r, "非該当"]) { print "x4-fixtures: " r " has no fixture that is not applicable" > "/dev/stderr"; bad = 1 }
      } else {
        if (!has[r, "違反"]) { print "x4-fixtures: " r " has no fixture that violates" > "/dev/stderr"; bad = 1 }
      }
    }
    missing = 0
    for (r in known) if (!(r in seen)) {
      missing++
      if (all == "true") { print "x4-fixtures: " r " has no fixture" > "/dev/stderr"; bad = 1 }
    }
    if (all != "true") print "x4-fixtures: " missing " of " total " file rules have no fixture"
    exit bad
  }
' "$TABLE"

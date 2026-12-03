#!/bin/sh
# The limits of the test suites of CI, scripts/ci/suite-limits.tsv, which
# the test wrapper suite-timeout.sh holds each suite to (docs/adr ADR 0292),
# by architecture and cloud of the runner (root ADR 0532).
#
#   suite-limits.sh [--previous TABLE] < LINES   writes the table
#   suite-limits.sh --fetch N > LINES            the lines of the last N pushes to main
#   suite-limits.sh --check [TABLE [MODULES]]
#   suite-limits.sh --set ARCH CLOUD SUITE SECONDS [TABLE]
#
# The input is the lines that suite-timeout.sh writes for a suite that
# finished ("SUITE: finished in SECONDS seconds", with or without ", over
# its limit ..."), each after its architecture (uname -m), a tab, its cloud
# (aws, azure or other) and a tab; other lines, the lines of the cloud
# other, and the text before the name of the suite (the time of a log), are
# left out. For each architecture a, cloud c and suite s of 5 or more
# seconds the limit is max(10, ceil(2 m)) seconds, where m is the median of
# the seconds; the median of an even number of values is the mean of the
# two in the middle, as in timings.sh. A row of fewer than 5 seconds, or a
# row of the table --previous of a suite of the input that the input has
# no seconds of on that a and c, is the largest of its row of --previous
# and the rows of the other clouds of a and s that have 5 or more seconds;
# without any of them, the table is not written, and the rows are said on
# stderr. The table is ARCHITECTURE<tab>CLOUD<tab>SUITE<tab>SECONDS, one
# row an architecture, cloud and suite, sorted, after a comment line.
#
# --fetch chooses the last N successful runs of ci.yml for a push to main
# that ran the tests, and writes those lines of the logs of their runners of
# the tests (the jobs build (RUNNER, tests-...)), the architecture read from
# the runner (aarch64 for ubuntu-24.04-arm, x86_64 for the others) and the
# cloud from the first line "Cloud: VALUE" of the log (aws for AWS, azure
# for Azure, other for another value or no such line). The runs and jobs
# are read with gh, the logs with curl from the same API, as the ci job does
# (docs/adr/0245 section 6). GH_REPO chooses the repository, tett23/golem
# unless given.
#
# --set rewrites the row of ARCH, CLOUD and SUITE of TABLE
# (scripts/ci/suite-limits.tsv unless given) to the limit max(10, ceil(2 t))
# of SECONDS t, for a suite that grew by added tests: t is the seconds of
# the CI of the pull request, which runs on one cloud. Each row of another
# cloud of the same ARCH and SUITE becomes max(its value, ceil(2 t r)), r
# its value over the old value of the row of CLOUD. Other rows stay
# (root ADR 0532). Without exactly one row of ARCH, CLOUD and SUITE it
# changes nothing and fails.
#
# --check fails unless TABLE (scripts/ci/suite-limits.tsv unless given) has
# exactly one row for each suite of test-suites.sh driver and rest (of
# MODULES, modules/ unless given) on each of x86_64 aws, x86_64 azure and
# aarch64 azure, and no other row.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
TAB=$(printf '\t')

case "${1-}" in
  --check)
    TABLE=${2:-$HERE/suite-limits.tsv}
    MODULES=${3:-$HERE/../../modules}
    [ -f "$TABLE" ] || { echo "suite-limits: no table $TABLE" >&2; exit 1; }
    SUITES=$({ sh "$HERE/test-suites.sh" driver "$MODULES"; sh "$HERE/test-suites.sh" rest "$MODULES"; } | sed 's/.*:test://')
    printf '%s\n' "$SUITES" | awk -F '\t' '
      NR == FNR {
        if ($0 != "") { want["x86_64\taws\t" $0] = 1; want["x86_64\tazure\t" $0] = 1; want["aarch64\tazure\t" $0] = 1 }
        next
      }
      /^#/ || $0 == "" { next }
      NF != 4 { printf "suite-limits: %s is not a row of four columns\n", $0 > "/dev/stderr"; bad = 1; next }
      { k = $1 "\t" $2 "\t" $3; seen[k]++ }
      END {
        for (k in want) if (seen[k] != 1) { split(k, p, "\t"); printf "suite-limits: %s on %s %s has %d rows, not one\n", p[3], p[1], p[2], seen[k] + 0 > "/dev/stderr"; bad = 1 }
        for (k in seen) if (!(k in want)) { split(k, p, "\t"); printf "suite-limits: %s on %s %s is not a suite of test-suites.sh on x86_64 aws, x86_64 azure or aarch64 azure\n", p[3], p[1], p[2] > "/dev/stderr"; bad = 1 }
        exit bad
      }' - "$TABLE"
    exit
    ;;
  --fetch)
    [ $# -eq 2 ] || { echo "usage: suite-limits.sh --fetch N" >&2; exit 2; }
    N=$2
    REPO=${GH_REPO:-tett23/golem}
    TOKEN=$(gh auth token)
    LOGS=$(mktemp -d)
    trap 'rm -rf "${LOGS:?}"' EXIT
    found=0
    for run in $(gh run list --repo "$REPO" --workflow ci.yml --branch main --event push --status success --limit 200 --json databaseId --jq '.[].databaseId'); do
      [ "$found" -lt "$N" ] || break
      jobs=$(gh api "repos/$REPO/actions/runs/$run/jobs?per_page=100" --paginate \
        --jq '.jobs[] | select(.name | test("^build \\(.*, tests-")) | select(.conclusion == "success") | "\(.id)\t\(.name)"')
      [ -n "$jobs" ] || continue
      found=$((found + 1))
      printf '%s\n' "$jobs" | while IFS="$TAB" read -r id name; do
        case "$name" in *ubuntu-24.04-arm*) arch=aarch64 ;; *) arch=x86_64 ;; esac
        curl -fsSL --retry 5 --retry-all-errors -H "Authorization: Bearer $TOKEN" \
          "https://api.github.com/repos/$REPO/actions/jobs/$id/logs" -o "$LOGS/$id.log"
        tr -d '\r' <"$LOGS/$id.log" >"$LOGS/$id.txt"
        case "$(sed -n 's/^[^ ]* Cloud: //p' "$LOGS/$id.txt" | head -n 1)" in
          AWS) cloud=aws ;;
          Azure) cloud=azure ;;
          *) cloud=other ;;
        esac
        grep -E '[^ ]+: finished in [0-9.]+ seconds' "$LOGS/$id.txt" | sed "s/^/$arch$TAB$cloud$TAB/" || :
      done
    done
    [ "$found" -eq "$N" ] || { echo "suite-limits: only $found runs of the tests found" >&2; exit 1; }
    exit 0
    ;;
  --set)
    [ $# -eq 5 ] || [ $# -eq 6 ] || { echo "usage: suite-limits.sh --set ARCH CLOUD SUITE SECONDS [TABLE]" >&2; exit 2; }
    ARCH=$2 CLOUD=$3 SUITE=$4 T=$5
    TABLE=${6:-$HERE/suite-limits.tsv}
    case $T in
      '' | .* | *. | *[!0-9.]* | *.*.*) echo "suite-limits: $T is not a number of seconds" >&2; exit 2 ;;
    esac
    [ -f "$TABLE" ] || { echo "suite-limits: no table $TABLE" >&2; exit 1; }
    NEW=$(awk -F '\t' -v a="$ARCH" -v c="$CLOUD" -v s="$SUITE" -v t="$T" '
      function ceil(x) { return (int(x) < x) ? int(x) + 1 : int(x) }
      BEGIN { OFS = "\t"; lim = ceil(2 * t); if (lim < 10) lim = 10 }
      { line[NR] = $0 }
      !/^#/ && $1 == a && $2 == c && $3 == s { old = $4; n++ }
      END {
        if (n != 1) exit 1
        for (i = 1; i <= NR; i++) {
          $0 = line[i]
          if (!/^#/ && $1 == a && $3 == s) {
            if ($2 == c) $4 = lim
            else { v = ceil(2 * t * $4 / old); if (v > $4 + 0) $4 = v }
          }
          print
        }
      }' "$TABLE") || { echo "suite-limits: $TABLE has no one row of $SUITE on $ARCH $CLOUD" >&2; exit 1; }
    printf '%s\n' "$NEW" >"$TABLE"
    exit 0
    ;;
  --previous)
    [ $# -eq 2 ] || { echo "usage: suite-limits.sh [--previous TABLE] < LINES" >&2; exit 2; }
    PREVIOUS=$2
    [ -f "$PREVIOUS" ] || { echo "suite-limits: no table $PREVIOUS" >&2; exit 1; }
    ;;
  "") PREVIOUS=/dev/null ;;
  *) echo "usage: suite-limits.sh [--previous TABLE] < LINES | --fetch N | --check [TABLE [MODULES]] | --set ARCH CLOUD SUITE SECONDS [TABLE]" >&2; exit 2 ;;
esac

# the rows, or the lines "missing ARCH CLOUD SUITE" of the rows it cannot give
OUT=$(awk -F '\t' -v pf="$PREVIOUS" '
  function ceil(x) { return (int(x) < x) ? int(x) + 1 : int(x) }
  FILENAME == pf {
    if (!/^#/ && NF == 4) { prev[$1 "\t" $2 "\t" $3] = $4 + 0 }
    next
  }
  {
    if ($2 == "other" || NF < 3) next
    if (!match($3, /[^ ]+: finished in [0-9.]+ seconds/)) next
    line = substr($3, RSTART, RLENGTH)
    suite = line; sub(/: finished in .*/, "", suite)
    secs = line; sub(/.*: finished in /, "", secs); sub(/ seconds$/, "", secs)
    k = $1 "\t" $2 "\t" suite
    n[k]++
    v[k, n[k]] = secs + 0
    as[$1 "\t" suite] = 1
    sui[suite] = 1
  }
  END {
    for (k in n) {
      if (n[k] < 5) continue
      m = n[k]
      for (i = 1; i <= m; i++) w[i] = v[k, i]
      for (i = 2; i <= m; i++) {
        t = w[i]
        for (j = i - 1; j >= 1 && w[j] > t; j--) w[j + 1] = w[j]
        w[j + 1] = t
      }
      med = (m % 2 == 1) ? w[(m + 1) / 2] : (w[m / 2] + w[m / 2 + 1]) / 2
      lim = ceil(2 * med)
      if (lim < 10) lim = 10
      got[k] = lim
    }
    # the rows: those of the input, and those of --previous of a suite of the input
    for (k in n) want[k] = 1
    for (k in prev) { split(k, p, "\t"); if (p[3] in sui) want[k] = 1 }
    for (k in want) {
      if (k in got) { print k "\t" got[k]; continue }
      split(k, p, "\t")
      best = (k in prev) ? prev[k] : -1
      for (o in got) { split(o, q, "\t"); if (q[1] == p[1] && q[3] == p[3] && q[2] != p[2] && got[o] > best) best = got[o] }
      if (best < 0) print "missing\t" k
      else print k "\t" best
    }
  }' "$PREVIOUS" -)
[ -n "$OUT" ] || { echo "suite-limits: no line of a suite that finished" >&2; exit 1; }
if printf '%s\n' "$OUT" | grep -q '^missing'; then
  printf '%s\n' "$OUT" | LC_ALL=C sort | awk -F '\t' '$1 == "missing" { printf "suite-limits: %s on %s %s has fewer than 5 seconds, no row of --previous, and no other cloud of 5\n", $4, $2, $3 }' >&2
  exit 1
fi
printf '# architecture, cloud, suite, seconds: max(10, ceil(2 m)), m the median of the last runs; fewer than 5 runs: the largest of the previous row and the other clouds (scripts/ci/suite-limits.sh, docs/adr ADR 0292, root ADR 0532)\n'
printf '%s\n' "$OUT" | LC_ALL=C sort

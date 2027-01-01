#!/bin/sh
# run-laws.sh FROM TO JOBS OUT: as run-wide.sh, for the hypotheses of the Lean proof.
cd "$(dirname "$0")"
from=$1; to=$2; jobs=$3; out=$4
t=$(mktemp -d "${TMPDIR:-/tmp}/laws.XXXXXX")
step=$(( (to - from + jobs) / jobs )); i=0; pids=
while [ $i -lt $jobs ]; do
  a=$((from + i * step)); b=$((a + step - 1)); [ $b -gt $to ] && b=$to
  ./laws $a $b > "$t/$i" 2>/dev/null & pids="$pids $!"; i=$((i + 1))
done
for p in $pids; do wait $p || echo "process $p failed"; done
{ cat "$t"/* | grep -v '^#'
  cat "$t"/* | awk -F'\t' '/^#/{n[$2]+=$3} END{for(k in n) print "#\t" k "\t" n[k]}' | LC_ALL=C sort; } > "$t/all"
mv "$t/all" "$out"; rm -r "$t"

#!/bin/sh
# run-wide.sh FROM TO JOBS OUT: the seeds FROM..TO in JOBS processes, the counts added up in OUT.
cd "$(dirname "$0")"
from=$1; to=$2; jobs=$3; out=$4
t=$(mktemp -d "${TMPDIR:-/tmp}/wide.XXXXXX")
step=$(( (to - from + jobs) / jobs )); i=0; pids=
while [ $i -lt $jobs ]; do
  a=$((from + i * step)); b=$((a + step - 1)); [ $b -gt $to ] && b=$to
  ./wide $a $b > "$t/$i" 2>/dev/null & pids="$pids $!"; i=$((i + 1))
done
for p in $pids; do wait $p || echo "process $p failed"; done
{ cat "$t"/* | grep -v '^#' | sort -u
  cat "$t"/* | awk -F'\t' '/^#/{n[$2]+=$3} END{for(k in n) print "#\t" k "\t" n[k]}' | LC_ALL=C sort; } > "$out"
rm -r "$t"

#!/bin/sh
# short.sh PID : after the build PID, the last two books without the versions whose output was that of p4 in every other book (it0, emt1, p15-off)
B="sh $(dirname $0)/build.sh"; F=/private/tmp/claude-clones/ps-logs/reading/flow
while kill -0 $1 2>/dev/null; do sleep 1; done
$B d3-runs golem-d3 chemistry GOLEM_IR_RUNS=1
for k in manual chemistry; do
  [ $k = manual ] && { $B d3-off golem-d3 $k; $B d3-runs golem-d3 $k GOLEM_IR_RUNS=1; }
  $B p4 golem-p4 $k; $B p12 golem-p12 $k; $B p14 golem-p14 $k
  rm -rf $F/$k; mkdir -p $F/$k; $B p15-1 golem-p15 $k GOLEM_POC_FLOW_CACHE=$F/$k; KEEP=1 $B p15-2 golem-p15 $k GOLEM_POC_FLOW_CACHE=$F/$k; echo "$k flow-cache files $(find $F/$k -type f | wc -l)"
  $B d3-rounds golem-d3 $k GOLEM_IR_ROUNDS=1; $B it3 golem-it3 $k; $B emt8 golem-emt8 $k
done; echo ALLDONE

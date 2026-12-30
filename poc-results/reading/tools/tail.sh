#!/bin/sh
# tail.sh PID : after short.sh is stopped at the build PID: the versions left of the manual, then five of chemistry
B="sh $(dirname $0)/build.sh"; F=/private/tmp/claude-clones/ps-logs/reading/flow; k=manual
while kill -0 $1 2>/dev/null; do sleep 1; done
KEEP=1 $B p15-2 golem-p15 $k GOLEM_POC_FLOW_CACHE=$F/$k; echo "$k flow-cache files $(find $F/$k -type f | wc -l)"
$B d3-rounds golem-d3 $k GOLEM_IR_ROUNDS=1; $B it3 golem-it3 $k; $B emt8 golem-emt8 $k
k=chemistry; $B emt8 golem-emt8 $k; $B p14 golem-p14 $k; $B it3 golem-it3 $k; $B p4 golem-p4 $k; $B d3-rounds golem-d3 $k GOLEM_IR_ROUNDS=1; echo ALLDONE

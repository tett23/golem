#!/bin/sh
# all.sh BOOK... : every binary on every book, one build at a time
B="sh $(dirname $0)/build.sh"; F=/private/tmp/claude-clones/ps-logs/reading/flow
for k in "$@"; do
  $B d3-off golem-d3 $k; $B d3-runs golem-d3 $k GOLEM_IR_RUNS=1; $B d3-rounds golem-d3 $k GOLEM_IR_ROUNDS=1
  $B p4 golem-p4 $k; $B p12 golem-p12 $k; $B p14 golem-p14 $k; $B p15-off golem-p15 $k
  rm -rf $F/$k; mkdir -p $F/$k; $B p15-1 golem-p15 $k GOLEM_POC_FLOW_CACHE=$F/$k
  KEEP=1 $B p15-2 golem-p15 $k GOLEM_POC_FLOW_CACHE=$F/$k; echo "$k flow-cache files $(find $F/$k -type f | wc -l)"
  $B it0 golem-it0 $k; $B it3 golem-it3 $k; $B emt1-on golem-emt1 $k; $B emt1 golem-emt1 $k EMET_TRIALS=; $B emt8 golem-emt8 $k
done; echo ALLDONE

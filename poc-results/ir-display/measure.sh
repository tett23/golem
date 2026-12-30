#!/bin/sh
# measure.sh BINARY ROUNDS : trials one on top of another, interleaved
cd /private/tmp/claude-clones/ps-logs/ir-display; B=$1
R=GOLEM_IR_RUNS=1; S=GOLEM_IR_STATE=1; T=GOLEM_IR_TJ=7,0; O=GOLEM_IR_ROUNDS=1
for b in ${BOOKS:-samples/kanikosen samples/math/logic samples/golem-suite-slides manual}; do
 python3 dab.py $2 $b off:$B "runs:$B:$R" "state:$B:$R;$S" "tj:$B:$R;$S;$T" "rounds:$B:$O" "all:$B:$R;$S;$T;$O"
done; echo MEASURED

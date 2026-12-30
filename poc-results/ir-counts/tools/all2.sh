#!/bin/sh
# all.sh : every run of the survey, one after another; needs bin/golem-base (2c2265efd) and bin/golem-poc3 (the branch)
P=/private/tmp/claude-clones/ps-logs/ir-counts; cd $P || exit 1; T="$P/tools/ab.py books xdg"
M=GOLEM_IR_MERGE=1; J=$M,GOLEM_IR_TJ=1; V=GOLEM_IR_NOVIEWS=1; S=GOLEM_IR_SKIP=1
for b in ${BOOKS:-samples/kanikosen samples/math/logic manual}; do n=$(basename $b); rm -f counts-$n.tsv as-$n.bin; mkdir -p xdg/$n
 A=GOLEM_IR_ASSUMED=$P/as-$n.bin
 python3 $T 1 $b warm:golem-base counts:golem-poc3:GOLEM_IR_COUNTS=$P/counts-$n.tsv
 cp books/$b/build/pdf/layout-map.json lm-$n.json; cp books/$b/build/pdf/*.pdf pdf-$n.pdf
 python3 $T 1 $b seed:golem-poc3:$A
 R=3; [ $n = manual ] && R=2
 python3 $T $R $b base:golem-base off:golem-poc3 skip:golem-poc3:$S assumed:golem-poc3:$A merge:golem-poc3:$M tj:golem-poc3:$J noviews:golem-poc3:$V all:golem-poc3:$J,$V,$S,$A
 for i in 1 2; do (cd books/$b && XDG_CACHE_HOME=$P/xdg/$n $P/bin/golem-base build --target pdf --format json --no-notices --source-map --timings $P/tm-$n-$i.json --timings-detail +RTS -N1 -RTS >/dev/null 2>$P/tm-$n-$i.err); done
done; echo ALL DONE

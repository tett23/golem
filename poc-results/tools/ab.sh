#!/bin/sh
# ab.sh N BIN... : interleaved warm builds; prints load, times, Ginstr and output hashes
P=/private/tmp/claude-clones/ps-logs; M=$P/books20/manual; n=$1; shift
for i in $(seq $n); do for b in "$@"; do
  L=$(sysctl -n vm.loadavg | cut -d' ' -f2)
  R=$(python3 $P/measure.py $P/bin20/$b $M $b --cache $P/xdg20 -- --source-map $EXTRA | cut -f1-6 | tr '\t' ' ')
  H=$(cd $M/build/pdf && cat *.pdf layout-map.json pages.json | shasum -a 256 | cut -c1-10)
  echo "load=$L $R $H"
done; done

#!/bin/sh
# e2e.sh GOLEM SHEM LABEL cold|warm N : golem build + shem render of all pages at 150 dpi, wall seconds of each
P=/private/tmp/claude-clones/ps-logs; M=$P/books20/manual
for i in $(seq $5); do
  L=$(sysctl -n vm.loadavg | cut -d' ' -f2)
  G=$(python3 $P/measure.py $P/bin20/$1 $M $3 $( [ $4 = cold ] && echo --cold) --cache $P/xdg20 -- --source-map $EXTRA | cut -f3-6 | tr '\t' ' ')
  rm -rf $P/out20/r; mkdir -p $P/out20/r
  S=$( { /usr/bin/time -p $P/bin20/$2 render --dpi 150 $M/build/pdf/*.pdf $P/out20/r; } 2>&1 | awk '/^real/{print $2}')
  echo "$3 $4 load=$L $G shem=$S"
done

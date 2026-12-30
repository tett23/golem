#!/bin/sh
# build.sh LABEL BINARY BOOK [ENV=VAL...] : one cold build of a fresh copy of src/BOOK at the same path; keeps out/BOOK/LABEL.{pdf,json}
R=/private/tmp/claude-clones/ps-logs/reading; l=$1; b=$2; k=$3; shift 3
w=0; until [ $(df -g /private/tmp | awk 'NR==2{print $4}') -ge 10 ]; do w=$((w+1)); [ $w -le 120 ] || { echo "$k $l not built: disk under 10 GB for an hour"; exit 9; }; sleep 30; done  # nothing is built under 10 GB
[ -n "$KEEP" ] || { rm -rf $R/work/$k; mkdir -p $R/work; cp -Rc $R/src/$k $R/work/$k; cp $R/src/VERSION $R/ 2>/dev/null; }
mkdir -p $R/out/$k $R/xdg/$l; cd $R/work/$k; rm -rf build/pdf
env -u GOLEM_POC_FLOW_CACHE -u GOLEM_IR_RUNS -u GOLEM_IR_ROUNDS -u GOLEM_IR_STATE -u GOLEM_IR_TJ -u EMET_TRIALS -u GOLEM_POC_IR XDG_CACHE_HOME=$R/xdg/$l "$@" $R/../bin20/$b build --target pdf --no-notices --source-map > $R/out/$k/$l.log 2>&1; e=$?
[ $e = 0 ] || { echo "$k $l EXIT $e"; tail -5 $R/out/$k/$l.log | cut -c1-300; exit $e; }
[ $(ls build/pdf/*.pdf | wc -l) = 1 ] || ls build/pdf
O=$R/out/$k; H=$(shasum -a 256 build/pdf/*.pdf | cut -c1-64); Z=$(stat -f %z build/pdf/*.pdf)
M=$(sed "s/$H/PDF/g" build/pdf/layout-map.json | shasum -a 256 | cut -c1-10); G=$(shasum -a 256 build/pdf/pages.json | cut -c1-10)
# a PDF with the bytes of the first (d3-off) is not kept
if [ $l != d3-off ] && cmp -s build/pdf/*.pdf $O/d3-off.pdf; then c=same; rm -f $O/$l.pdf; else c=kept; cp -c build/pdf/*.pdf $O/$l.pdf; fi
printf '%s\t%s\t%s\t%s\tpages:%s\tmap:%s\t%s\n' $k $l $H $Z $G $M $c | tee -a $R/out/hashes.tsv

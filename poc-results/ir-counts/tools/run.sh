#!/bin/sh
# run.sh BIN LABEL RUNS BOOKS... ; extra golem args in $X. Appends to runs.tsv and sha.tsv
P=/private/tmp/claude-clones/ps-logs/ir-counts; B=$1; L=$2; N=$3; shift 3
for b in "$@"; do n=$(basename $b)
 python3 $P/../measure.py $P/bin/$B $P/books/$b $L/$n --runs $N --cache $P/xdg/$n -- --source-map $X | tee -a $P/runs.tsv
 (cd $P/books/$b/build && find . -type f \( -name '*.pdf' -o -name '*.json' \) | sort | while read f; do printf '%s\t%s\t%s\n' "$L/$n" "$(shasum -a 256 "$f" | cut -c1-64)" "$f"; done) >> $P/sha.tsv
done

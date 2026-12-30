#!/bin/sh
# follow.sh BOOK... : tagcmp and the extractors for 0868 A as each book is built
cd /private/tmp/claude-clones/ps-logs/reading
for k in "$@"; do until [ -s out/$k/d3-runs.pdf ] && grep -q "^$k.d3-runs" out/hashes.tsv; do grep -q "^$k d3-.* EXIT" out/all.log && break; sleep 5; done
 python3 tools/tagcmp.py out/$k/d3-off.pdf out/$k/d3-runs.pdf --dump out/$k/dump > out/$k/tagcmp.txt 2>&1; echo "$k tagcmp $(tail -1 out/$k/tagcmp.txt)"
 sh tools/extract.sh $k d3-off d3-runs; done; echo FOLLOWDONE

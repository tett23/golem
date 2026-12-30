#!/bin/sh
# save.sh MESSAGE : keeps the tables in the branch and pushes
P=/private/tmp/claude-clones/ps-logs/ir-counts; D=/private/tmp/claude-clones/golem-ir-counts/poc-results/ir-counts
cd $P; python3 tools/ab_sum.py ab.tsv > ab-summary.tsv
cp *.txt ab.tsv ab-summary.tsv $D/ 2>/dev/null; cp tm-*.json $D/ 2>/dev/null; rm -rf tools/__pycache__; cp tools/* $D/tools/
cd $D && git add . && git commit -qm "$1

Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>" && git push 2>&1 | tail -1

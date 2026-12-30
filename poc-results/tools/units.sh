#!/bin/sh
# units.sh BIN EDIT... : each edit with the kept units and without, with the hash of the output
P=/private/tmp/claude-clones/ps-logs; b=$P/bin20/$1; shift
for e in "$@"; do
  GOLEM_POC_FLOW_CACHE=$P/flowc-edits-$e python3 $P/edits.py $b $P/books20/manual $e
  env -u GOLEM_POC_FLOW_CACHE python3 $P/edits.py $b $P/books20/manual $e
done

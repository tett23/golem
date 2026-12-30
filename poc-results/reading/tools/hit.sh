#!/bin/sh
# hit.sh BOOK : golem-p15 twice with the flow cache in +RTS -s : the second must allocate less, and give the same PDF
R=/private/tmp/claude-clones/ps-logs/reading; k=$1; rm -rf $R/work/$k $R/flow/$k; mkdir -p $R/work $R/flow/$k; cp -Rc $R/src/$k $R/work/$k; cd $R/work/$k
one() { env "$@" XDG_CACHE_HOME=$R/xdg/hit $R/../bin20/golem-p15 build --target pdf --no-notices --source-map +RTS -N1 -s -RTS 2>&1 | grep 'bytes allocated'; shasum -a 256 build/pdf/*.pdf | cut -c1-16; }
echo first; one GOLEM_POC_FLOW_CACHE=$R/flow/$k; echo second, cache; one GOLEM_POC_FLOW_CACHE=$R/flow/$k; echo third, no cache; one A=1; rm -rf $R/work/$k $R/flow/$k
